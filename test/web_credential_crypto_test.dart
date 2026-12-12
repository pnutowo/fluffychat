// SPDX-FileCopyrightText: 2026 Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/web_credential_crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('web_credential_crypto', () {
    const storageKey = 'chat.fluffy.cpa_management_key.aHR0cDovLzE5Mi4xNjguMS4xMDo4MzE3';
    const sessionA = 'v1|@alice:example.com|DEVAAA|syt_token_alpha_12345';
    const sessionB = 'v1|@bob:example.com|DEVBBB|syt_token_beta_67890';

    test('round-trips plaintext with enc:ms1: HKDF + AES-256-GCM', () {
      const secret = 'cpa_mgmt_live_密钥_!@#\$%^&*()_1234567890';
      final encoded = encryptWithSessionMaterial(
        storageKey: storageKey,
        plaintext: secret,
        sessionMaterial: sessionA,
      );

      expect(encoded.startsWith(webCredentialSessionPrefix), isTrue);
      expect(isEncryptedWebCredential(encoded), isTrue);
      expect(encoded.contains(secret), isFalse);

      final decrypted = decryptWithSessionMaterials(
        storageKey: storageKey,
        encoded: encoded,
        sessionMaterials: const [sessionA],
      );
      expect(decrypted, secret);
    });

    test('produces fresh random salt and IV for every encryption', () {
      const secret = 'same-secret-value';
      final first = encryptWithSessionMaterial(
        storageKey: storageKey,
        plaintext: secret,
        sessionMaterial: sessionA,
      );
      final second = encryptWithSessionMaterial(
        storageKey: storageKey,
        plaintext: secret,
        sessionMaterial: sessionA,
      );

      expect(first, isNot(second));
      expect(
        decryptWithSessionMaterials(
          storageKey: storageKey,
          encoded: first,
          sessionMaterials: const [sessionA],
        ),
        secret,
      );
      expect(
        decryptWithSessionMaterials(
          storageKey: storageKey,
          encoded: second,
          sessionMaterials: const [sessionA],
        ),
        secret,
      );
    });

    test('binds ciphertext to storageKey via HKDF info and GCM AAD', () {
      final encoded = encryptWithSessionMaterial(
        storageKey: storageKey,
        plaintext: 'secret-key',
        sessionMaterial: sessionA,
        random: Random(42),
      );

      expect(
        decryptWithSessionMaterials(
          storageKey: 'chat.fluffy.cpa_management_key.other',
          encoded: encoded,
          sessionMaterials: const [sessionA],
        ),
        isNull,
      );
    });

    test('supports multi-account session lookup and rejects wrong sessions', () {
      final encoded = encryptWithSessionMaterial(
        storageKey: storageKey,
        plaintext: 'multi-account-secret',
        sessionMaterial: sessionB,
      );

      expect(
        decryptWithSessionMaterials(
          storageKey: storageKey,
          encoded: encoded,
          sessionMaterials: const [sessionA],
        ),
        isNull,
      );
      expect(
        decryptWithSessionMaterials(
          storageKey: storageKey,
          encoded: encoded,
          sessionMaterials: const [sessionA, sessionB],
        ),
        'multi-account-secret',
      );
    });

    test('detects ciphertext tampering via GCM authentication tag', () {
      final encoded = encryptWithSessionMaterial(
        storageKey: storageKey,
        plaintext: 'tamper-check',
        sessionMaterial: sessionA,
      );
      final parts = encoded
          .substring(webCredentialSessionPrefix.length)
          .split('.');
      final rawCipher = Uint8List.fromList(
        base64Url.decode(base64Url.normalize(parts[2])),
      );
      rawCipher[0] ^= 0x01;
      final tampered =
          '$webCredentialSessionPrefix${parts[0]}.${parts[1]}.${base64Url.encode(rawCipher).replaceAll('=', '')}';

      expect(
        decryptWithSessionMaterials(
          storageKey: storageKey,
          encoded: tampered,
          sessionMaterials: const [sessionA],
        ),
        isNull,
      );
    });

    test('formats and parses enc:wc1: WebCrypto envelopes', () {
      final iv = Uint8List.fromList(List<int>.generate(12, (i) => i + 1));
      final ct = Uint8List.fromList(List<int>.generate(32, (i) => 255 - i));
      final encoded = formatWebCryptoEnvelope(iv, ct);

      expect(encoded.startsWith(webCredentialWebCryptoPrefix), isTrue);
      expect(isEncryptedWebCredential(encoded), isTrue);

      final parsed = parseWebCryptoEnvelope(encoded);
      expect(parsed, isNotNull);
      expect(parsed!.iv, iv);
      expect(parsed.ciphertext, ct);

      // Rejects truncated IV or ciphertext shorter than 16-byte GCM tag.
      expect(
        parseWebCryptoEnvelope(
          formatWebCryptoEnvelope(Uint8List(8), Uint8List(32)),
        ),
        isNull,
      );
      expect(
        parseWebCryptoEnvelope(
          formatWebCryptoEnvelope(Uint8List(12), Uint8List(15)),
        ),
        isNull,
      );
    });

    test('buildWebCredentialSessionMaterial validates required fields', () {
      expect(
        buildWebCredentialSessionMaterial(
          userId: '@u:ex',
          deviceId: 'DEV1',
          accessToken: 'tok',
        ),
        'v1|@u:ex|DEV1|tok',
      );
      expect(
        buildWebCredentialSessionMaterial(
          userId: '',
          deviceId: 'DEV1',
          accessToken: 'tok',
        ),
        isNull,
      );
      expect(
        buildWebCredentialSessionMaterial(
          userId: '@u:ex',
          deviceId: null,
          accessToken: 'tok',
        ),
        isNull,
      );
      expect(
        buildWebCredentialSessionMaterial(
          userId: '@u:ex',
          deviceId: 'DEV1',
          accessToken: '  ',
        ),
        isNull,
      );
    });
  });

  test('PlatformInfos.deviceDisplayName uses unified FluffyChat fork prefix', () {
    expect(PlatformInfos.deviceDisplayName, startsWith('FluffyChat fork '));
  });
}
