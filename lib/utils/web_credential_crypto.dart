// SPDX-FileCopyrightText: 2026 Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:pointycastle/export.dart';

/// Envelope prefix for WebCrypto AES-256-GCM ciphertexts protected by a
/// non-extractable `CryptoKey` stored in IndexedDB (HTTPS / localhost).
const String webCredentialWebCryptoPrefix = 'enc:wc1:';

/// Envelope prefix for pure-Dart AES-256-GCM ciphertexts derived from the
/// active Matrix session credentials (used on non-secure LAN HTTP origins).
const String webCredentialSessionPrefix = 'enc:ms1:';

const int _aesGcmIvBytes = 12;
const int _aesGcmTagBits = 128;
const int _aesGcmTagBytes = _aesGcmTagBits ~/ 8;
const int _hkdfSaltBytes = 16;
const int _aes256KeyBytes = 32;

bool isEncryptedWebCredential(String value) =>
    value.startsWith(webCredentialWebCryptoPrefix) ||
    value.startsWith(webCredentialSessionPrefix);

/// Builds deterministic key material for the active Matrix session. Returns
/// `null` if the client is not fully logged in.
String? buildWebCredentialSessionMaterial({
  required String? userId,
  required String? deviceId,
  required String? accessToken,
}) {
  final u = userId?.trim();
  final d = deviceId?.trim();
  final t = accessToken?.trim();
  if (u == null || u.isEmpty || d == null || d.isEmpty || t == null || t.isEmpty) {
    return null;
  }
  return 'v1|$u|$d|$t';
}

/// Generates [length] cryptographically secure random bytes.
Uint8List generateSecureRandomBytes(int length, [Random? random]) {
  final rng = random ?? Random.secure();
  final bytes = Uint8List(length);
  for (var i = 0; i < length; i++) {
    bytes[i] = rng.nextInt(256);
  }
  return bytes;
}

/// RFC 5869 HKDF-SHA256 key derivation.
Uint8List hkdfSha256({
  required List<int> ikm,
  required List<int> salt,
  required List<int> info,
  int length = _aes256KeyBytes,
}) {
  if (length <= 0 || length > 255 * 32) {
    throw ArgumentError.value(length, 'length', 'Invalid HKDF output length');
  }
  final effectiveSalt = salt.isEmpty ? Uint8List(32) : salt;
  final prk = Hmac(sha256, effectiveSalt).convert(ikm).bytes;

  final okm = BytesBuilder(copy: false);
  var previous = const <int>[];
  var counter = 1;
  while (okm.length < length) {
    final input = BytesBuilder(copy: false)
      ..add(previous)
      ..add(info)
      ..addByte(counter);
    previous = Hmac(sha256, prk).convert(input.toBytes()).bytes;
    okm.add(previous);
    counter++;
  }
  return Uint8List.fromList(okm.toBytes().sublist(0, length));
}

String _b64UrlEncode(Uint8List bytes) =>
    base64Url.encode(bytes).replaceAll('=', '');

Uint8List? _b64UrlDecode(String raw) {
  if (raw.isEmpty) return null;
  try {
    final normalized = base64Url.normalize(raw);
    return Uint8List.fromList(base64Url.decode(normalized));
  } catch (_) {
    return null;
  }
}

/// Formats an `enc:wc1:` WebCrypto envelope.
String formatWebCryptoEnvelope(Uint8List iv, Uint8List ciphertextWithTag) =>
    '$webCredentialWebCryptoPrefix${_b64UrlEncode(iv)}.${_b64UrlEncode(ciphertextWithTag)}';

/// Parses an `enc:wc1:` WebCrypto envelope. Returns `null` if malformed.
({Uint8List iv, Uint8List ciphertext})? parseWebCryptoEnvelope(String encoded) {
  if (!encoded.startsWith(webCredentialWebCryptoPrefix)) return null;
  final body = encoded.substring(webCredentialWebCryptoPrefix.length);
  final parts = body.split('.');
  if (parts.length != 2) return null;
  final iv = _b64UrlDecode(parts[0]);
  final ciphertext = _b64UrlDecode(parts[1]);
  if (iv == null ||
      ciphertext == null ||
      iv.length != _aesGcmIvBytes ||
      ciphertext.length < _aesGcmTagBytes) {
    return null;
  }
  return (iv: iv, ciphertext: ciphertext);
}

/// Encrypts [plaintext] using pure-Dart HKDF-SHA256 + AES-256-GCM keyed by
/// [sessionMaterial], binding the ciphertext to [storageKey] via both HKDF info
/// and AES-GCM AAD.
String encryptWithSessionMaterial({
  required String storageKey,
  required String plaintext,
  required String sessionMaterial,
  Random? random,
}) {
  final salt = generateSecureRandomBytes(_hkdfSaltBytes, random);
  final iv = generateSecureRandomBytes(_aesGcmIvBytes, random);
  final aad = Uint8List.fromList(utf8.encode(storageKey));
  final key = hkdfSha256(
    ikm: utf8.encode(sessionMaterial),
    salt: salt,
    info: utf8.encode('fluffychat.web_cred.v1:$storageKey'),
  );
  final cipher = GCMBlockCipher(AESEngine())
    ..init(
      true,
      AEADParameters(KeyParameter(key), _aesGcmTagBits, iv, aad),
    );
  final ciphertextWithTag = cipher.process(
    Uint8List.fromList(utf8.encode(plaintext)),
  );
  return '$webCredentialSessionPrefix'
      '${_b64UrlEncode(salt)}.${_b64UrlEncode(iv)}.${_b64UrlEncode(ciphertextWithTag)}';
}

/// Attempts to decrypt an `enc:ms1:` envelope against each active Matrix
/// session in [sessionMaterials]. Returns `null` if malformed, tampered, or no
/// session matches.
String? decryptWithSessionMaterials({
  required String storageKey,
  required String encoded,
  required Iterable<String> sessionMaterials,
}) {
  if (!encoded.startsWith(webCredentialSessionPrefix)) return null;
  final body = encoded.substring(webCredentialSessionPrefix.length);
  final parts = body.split('.');
  if (parts.length != 3) return null;

  final salt = _b64UrlDecode(parts[0]);
  final iv = _b64UrlDecode(parts[1]);
  final ciphertextWithTag = _b64UrlDecode(parts[2]);
  if (salt == null ||
      iv == null ||
      ciphertextWithTag == null ||
      salt.length != _hkdfSaltBytes ||
      iv.length != _aesGcmIvBytes ||
      ciphertextWithTag.length < _aesGcmTagBytes) {
    return null;
  }

  final aad = Uint8List.fromList(utf8.encode(storageKey));
  final info = utf8.encode('fluffychat.web_cred.v1:$storageKey');
  for (final material in sessionMaterials) {
    if (material.isEmpty) continue;
    try {
      final key = hkdfSha256(
        ikm: utf8.encode(material),
        salt: salt,
        info: info,
      );
      final cipher = GCMBlockCipher(AESEngine())
        ..init(
          false,
          AEADParameters(KeyParameter(key), _aesGcmTagBits, iv, aad),
        );
      final plaintextBytes = cipher.process(ciphertextWithTag);
      return utf8.decode(plaintextBytes);
    } on InvalidCipherTextException {
      // Wrong session key or tampered ciphertext; try next session.
    } catch (_) {
      // Malformed UTF-8 or other error; try next session.
    }
  }
  return null;
}
