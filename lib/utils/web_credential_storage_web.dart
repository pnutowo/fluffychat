// SPDX-FileCopyrightText: 2026 Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:fluffychat/utils/web_credential_crypto.dart';

@JS('window.localStorage')
external _JsStorage? get _localStorage;

@JS('window.sessionStorage')
external _JsStorage? get _sessionStorage;

@JS('window.isSecureContext')
external bool? get _isSecureContext;

@JS('window.crypto')
external _WebCrypto? get _webCrypto;

@JS('window.indexedDB')
external _IdbFactory? get _indexedDb;

extension type _JsStorage._(JSObject _) implements JSObject {
  external int get length;
  external JSString? key(int index);
  external JSString? getItem(JSString key);
  external void setItem(JSString key, JSString value);
  external void removeItem(JSString key);
}

extension type _WebCrypto._(JSObject _) implements JSObject {
  external _SubtleCrypto? get subtle;
}

extension type _SubtleCrypto._(JSObject _) implements JSObject {
  external JSPromise<JSObject> generateKey(
    JSAny algorithm,
    bool extractable,
    JSAny keyUsages,
  );

  external JSPromise<JSArrayBuffer> encrypt(
    JSAny algorithm,
    JSObject key,
    JSUint8Array data,
  );

  external JSPromise<JSArrayBuffer> decrypt(
    JSAny algorithm,
    JSObject key,
    JSUint8Array data,
  );
}

extension type _IdbFactory._(JSObject _) implements JSObject {
  external _IdbOpenRequest open(String name, int version);
}

extension type _IdbOpenRequest._(JSObject _) implements JSObject {
  external JSAny? get result;
  external set onupgradeneeded(JSFunction? handler);
  external set onsuccess(JSFunction? handler);
  external set onerror(JSFunction? handler);
  external set onblocked(JSFunction? handler);
}

extension type _IdbRequest._(JSObject _) implements JSObject {
  external JSAny? get result;
  external set onsuccess(JSFunction? handler);
  external set onerror(JSFunction? handler);
}

extension type _IdbDomStringList._(JSObject _) implements JSObject {
  external bool contains(String value);
}

extension type _IdbDatabase._(JSObject _) implements JSObject {
  external _IdbDomStringList get objectStoreNames;
  external void createObjectStore(String name);
  external _IdbTransaction transaction(String storeName, String mode);
  external void close();
}

extension type _IdbTransaction._(JSObject _) implements JSObject {
  external _IdbObjectStore objectStore(String name);
  external set oncomplete(JSFunction? handler);
  external set onerror(JSFunction? handler);
  external set onabort(JSFunction? handler);
}

extension type _IdbObjectStore._(JSObject _) implements JSObject {
  external _IdbRequest get(JSAny key);
  external _IdbRequest put(JSAny value, JSAny key);
}

const _idbName = 'fluffychat_web_credentials_v1';
const _idbStore = 'keys';
const _idbMasterKeyName = 'master';
const _idbLocalMasterKeyName = 'local_raw_master';

const _managedStoragePrefixes = [
  'chat.fluffy.cpa_management_key.',
  'chat.fluffy.hermes_api_key.',
  'chat.fluffy.voice_dictation.',
];

final Map<String, String> _memoryFallback = {};
List<String> _sessionMaterials = const [];
Future<JSObject?>? _cachedMasterKeyFuture;
Future<String?>? _cachedLocalMasterMaterialFuture;

bool get _hasWebCrypto =>
    (_isSecureContext ?? false) && _webCrypto?.subtle != null;

/// Updates the active Matrix session key materials held in memory for pure-Dart
/// LAN HTTP encryption (`enc:ms1:`).
///
/// When [purgeSessionEncryptedWhenEmpty] is true and no logged-in Matrix
/// sessions remain, any `enc:ms1:` ciphertexts in browser storage are removed.
void setWebCredentialSessions(
  Iterable<String> sessionMaterials, {
  bool purgeSessionEncryptedWhenEmpty = false,
}) {
  final unique = <String>[];
  for (final material in sessionMaterials) {
    if (material.isNotEmpty && !unique.contains(material)) {
      unique.add(material);
    }
  }
  _sessionMaterials = unique;
  if (_sessionMaterials.isEmpty && purgeSessionEncryptedWhenEmpty) {
    _memoryFallback.clear();
    _purgeSessionEncryptedEntries(_localStorage);
    _purgeSessionEncryptedEntries(_sessionStorage);
  }
}

void _purgeSessionEncryptedEntries(_JsStorage? storage) {
  if (storage == null) return;
  try {
    final toDelete = <String>[];
    final count = storage.length;
    for (var i = 0; i < count; i++) {
      final name = storage.key(i)?.toDart;
      if (name == null) continue;
      if (!_managedStoragePrefixes.any(name.startsWith)) continue;
      final raw = storage.getItem(name.toJS)?.toDart;
      if (raw != null && raw.startsWith(webCredentialSessionPrefix)) {
        toDelete.add(name);
      }
    }
    for (final name in toDelete) {
      storage.removeItem(name.toJS);
    }
  } catch (_) {
    // Ignore browser storage restriction errors.
  }
}

Future<_IdbDatabase?> _openKeyDatabase() {
  final idb = _indexedDb;
  if (idb == null) return Future.value(null);
  final completer = Completer<_IdbDatabase?>();
  try {
    final request = idb.open(_idbName, 1);
    request.onupgradeneeded = ((JSAny? _) {
      try {
        final db = request.result as _IdbDatabase;
        if (!db.objectStoreNames.contains(_idbStore)) {
          db.createObjectStore(_idbStore);
        }
      } catch (_) {}
    }).toJS;
    request.onsuccess = ((JSAny? _) {
      if (!completer.isCompleted) {
        completer.complete(request.result as _IdbDatabase?);
      }
    }).toJS;
    request.onerror = ((JSAny? _) {
      if (!completer.isCompleted) completer.complete(null);
    }).toJS;
    request.onblocked = ((JSAny? _) {
      if (!completer.isCompleted) completer.complete(null);
    }).toJS;
  } catch (_) {
    if (!completer.isCompleted) completer.complete(null);
  }
  return completer.future;
}

Future<JSObject?> _readMasterKeyFromIdb(_IdbDatabase db) {
  final completer = Completer<JSObject?>();
  try {
    final tx = db.transaction(_idbStore, 'readonly');
    final request = tx.objectStore(_idbStore).get(_idbMasterKeyName.toJS);
    request.onsuccess = ((JSAny? _) {
      if (!completer.isCompleted) {
        final result = request.result;
        completer.complete(
          result != null && result.isA<JSObject>() ? result as JSObject : null,
        );
      }
    }).toJS;
    request.onerror = ((JSAny? _) {
      if (!completer.isCompleted) completer.complete(null);
    }).toJS;
  } catch (_) {
    if (!completer.isCompleted) completer.complete(null);
  }
  return completer.future;
}

Future<bool> _writeMasterKeyToIdb(_IdbDatabase db, JSObject key) {
  final completer = Completer<bool>();
  try {
    final tx = db.transaction(_idbStore, 'readwrite');
    tx.objectStore(_idbStore).put(key, _idbMasterKeyName.toJS);
    tx.oncomplete = ((JSAny? _) {
      if (!completer.isCompleted) completer.complete(true);
    }).toJS;
    tx.onerror = ((JSAny? _) {
      if (!completer.isCompleted) completer.complete(false);
    }).toJS;
    tx.onabort = ((JSAny? _) {
      if (!completer.isCompleted) completer.complete(false);
    }).toJS;
  } catch (_) {
    if (!completer.isCompleted) completer.complete(false);
  }
  return completer.future;
}

Future<String?> _readStringFromIdb(_IdbDatabase db, String recordKey) {
  final completer = Completer<String?>();
  try {
    final tx = db.transaction(_idbStore, 'readonly');
    final request = tx.objectStore(_idbStore).get(recordKey.toJS);
    request.onsuccess = ((JSAny? _) {
      if (!completer.isCompleted) {
        final result = request.result;
        completer.complete(
          result != null && result.isA<JSString>()
              ? (result as JSString).toDart
              : null,
        );
      }
    }).toJS;
    request.onerror = ((JSAny? _) {
      if (!completer.isCompleted) completer.complete(null);
    }).toJS;
  } catch (_) {
    if (!completer.isCompleted) completer.complete(null);
  }
  return completer.future;
}

Future<bool> _writeStringToIdb(
  _IdbDatabase db,
  String recordKey,
  String value,
) {
  final completer = Completer<bool>();
  try {
    final tx = db.transaction(_idbStore, 'readwrite');
    tx.objectStore(_idbStore).put(value.toJS, recordKey.toJS);
    tx.oncomplete = ((JSAny? _) {
      if (!completer.isCompleted) completer.complete(true);
    }).toJS;
    tx.onerror = ((JSAny? _) {
      if (!completer.isCompleted) completer.complete(false);
    }).toJS;
    tx.onabort = ((JSAny? _) {
      if (!completer.isCompleted) completer.complete(false);
    }).toJS;
  } catch (_) {
    if (!completer.isCompleted) completer.complete(false);
  }
  return completer.future;
}

/// Stable 256-bit key material stored in IndexedDB for non-secure LAN HTTP
/// origins where `window.crypto.subtle` is unavailable. Isolated from
/// `localStorage` and unaffected by Matrix access token rotation.
Future<String?> _getOrCreateLocalMasterMaterial({
  required bool createIfMissing,
}) async {
  if (_cachedLocalMasterMaterialFuture != null) {
    final cached = await _cachedLocalMasterMaterialFuture;
    if (cached != null || !createIfMissing) return cached;
  }
  final future = _loadOrCreateLocalMasterMaterial(
    createIfMissing: createIfMissing,
  );
  _cachedLocalMasterMaterialFuture = future;
  final result = await future;
  if (result == null) {
    _cachedLocalMasterMaterialFuture = null;
  }
  return result;
}

Future<String?> _loadOrCreateLocalMasterMaterial({
  required bool createIfMissing,
}) async {
  final db = await _openKeyDatabase();
  if (db == null) return null;
  try {
    final existing = await _readStringFromIdb(db, _idbLocalMasterKeyName);
    if (existing != null && existing.isNotEmpty) return existing;
    if (!createIfMissing) return null;

    final rawKey = generateSecureRandomBytes(32);
    final material = 'idb1|${base64Url.encode(rawKey).replaceAll('=', '')}';
    final stored = await _writeStringToIdb(
      db,
      _idbLocalMasterKeyName,
      material,
    );
    return stored ? material : null;
  } catch (_) {
    return null;
  } finally {
    try {
      db.close();
    } catch (_) {}
  }
}

Future<JSObject?> _getOrCreateWebCryptoMasterKey({
  required bool createIfMissing,
}) async {
  if (!_hasWebCrypto) return null;
  if (_cachedMasterKeyFuture != null) {
    final cached = await _cachedMasterKeyFuture;
    if (cached != null || !createIfMissing) return cached;
  }
  final future = _loadOrCreateWebCryptoMasterKey(
    createIfMissing: createIfMissing,
  );
  _cachedMasterKeyFuture = future;
  final result = await future;
  if (result == null) {
    _cachedMasterKeyFuture = null;
  }
  return result;
}

Future<JSObject?> _loadOrCreateWebCryptoMasterKey({
  required bool createIfMissing,
}) async {
  final subtle = _webCrypto?.subtle;
  if (subtle == null) return null;
  final db = await _openKeyDatabase();
  if (db == null) return null;
  try {
    final existing = await _readMasterKeyFromIdb(db);
    if (existing != null) return existing;
    if (!createIfMissing) return null;

    final algorithm = JSObject()
      ..['name'] = 'AES-GCM'.toJS
      ..['length'] = 256.toJS;
    final usages = ['encrypt', 'decrypt'].jsify()!;
    final created = await subtle.generateKey(algorithm, false, usages).toDart;
    final stored = await _writeMasterKeyToIdb(db, created);
    return stored ? created : null;
  } catch (_) {
    return null;
  } finally {
    try {
      db.close();
    } catch (_) {}
  }
}

JSObject _aesGcmParams(Uint8List iv, Uint8List aad) => JSObject()
  ..['name'] = 'AES-GCM'.toJS
  ..['iv'] = iv.toJS
  ..['additionalData'] = aad.toJS;

Future<String?> _encryptWithWebCrypto(String storageKey, String value) async {
  final subtle = _webCrypto?.subtle;
  if (subtle == null) return null;
  final masterKey = await _getOrCreateWebCryptoMasterKey(createIfMissing: true);
  if (masterKey == null) return null;
  try {
    final iv = generateSecureRandomBytes(12);
    final aad = Uint8List.fromList(utf8.encode(storageKey));
    final plaintext = Uint8List.fromList(utf8.encode(value));
    final buffer = await subtle
        .encrypt(_aesGcmParams(iv, aad), masterKey, plaintext.toJS)
        .toDart;
    return formatWebCryptoEnvelope(iv, buffer.toDart.asUint8List());
  } catch (_) {
    return null;
  }
}

Future<String?> _decryptWithWebCrypto(String storageKey, String encoded) async {
  final subtle = _webCrypto?.subtle;
  if (subtle == null) return null;
  final envelope = parseWebCryptoEnvelope(encoded);
  if (envelope == null) return null;
  final masterKey = await _getOrCreateWebCryptoMasterKey(
    createIfMissing: false,
  );
  if (masterKey == null) return null;
  try {
    final aad = Uint8List.fromList(utf8.encode(storageKey));
    final buffer = await subtle
        .decrypt(
          _aesGcmParams(envelope.iv, aad),
          masterKey,
          envelope.ciphertext.toJS,
        )
        .toDart;
    return utf8.decode(buffer.toDart.asUint8List());
  } catch (_) {
    return null;
  }
}

String? _readRawStorage(String key) {
  final jsKey = key.toJS;
  try {
    final value = _localStorage?.getItem(jsKey)?.toDart;
    if (value != null && value.isNotEmpty) return value;
  } catch (_) {}
  try {
    final value = _sessionStorage?.getItem(jsKey)?.toDart;
    if (value != null && value.isNotEmpty) return value;
  } catch (_) {}
  return null;
}

void _writeRawStorage(String key, String value) {
  final jsKey = key.toJS;
  final jsValue = value.toJS;
  try {
    final storage = _localStorage;
    if (storage != null) {
      storage.setItem(jsKey, jsValue);
      return;
    }
  } catch (_) {}
  try {
    _sessionStorage?.setItem(jsKey, jsValue);
  } catch (_) {}
}

void _deleteRawStorage(String key) {
  final jsKey = key.toJS;
  try {
    _localStorage?.removeItem(jsKey);
  } catch (_) {}
  try {
    _sessionStorage?.removeItem(jsKey);
  } catch (_) {}
}

/// Reads a credential from encrypted browser storage:
/// - `enc:wc1:` via WebCrypto AES-256-GCM + IndexedDB non-extractable key
///   (HTTPS / localhost)
/// - `enc:ms1:` via pure-Dart HKDF-SHA256 + AES-256-GCM bound to the active
///   Matrix session (non-secure LAN HTTP)
/// - Legacy plaintext entries are returned and transparently migrated to
///   encrypted storage.
Future<String?> readWebCredential(String key) async {
  final raw = _readRawStorage(key);
  if (raw == null || raw.isEmpty) {
    return _memoryFallback[key];
  }

  if (raw.startsWith(webCredentialWebCryptoPrefix)) {
    if (_hasWebCrypto) {
      final decrypted = await _decryptWithWebCrypto(key, raw);
      if (decrypted != null) {
        _memoryFallback[key] = decrypted;
        return decrypted;
      }
      // IndexedDB master key was cleared or ciphertext was corrupted.
      _deleteRawStorage(key);
    }
    return _memoryFallback[key];
  }

  if (raw.startsWith(webCredentialSessionPrefix)) {
    final localMaterial = await _getOrCreateLocalMasterMaterial(
      createIfMissing: false,
    );
    final candidates = <String>[
      if (localMaterial != null && localMaterial.isNotEmpty) localMaterial,
      ..._sessionMaterials,
    ];
    if (candidates.isEmpty) {
      return _memoryFallback[key];
    }
    final decrypted = decryptWithSessionMaterials(
      storageKey: key,
      encoded: raw,
      sessionMaterials: candidates,
    );
    if (decrypted != null) {
      _memoryFallback[key] = decrypted;
      // Upgrade seamlessly to WebCrypto on HTTPS, or migrate old access-token
      // bound ciphertexts onto the stable IndexedDB master key on LAN HTTP.
      if (_hasWebCrypto) {
        final upgraded = await _encryptWithWebCrypto(key, decrypted);
        if (upgraded != null) {
          _writeRawStorage(key, upgraded);
        }
      } else {
        final decryptedWithIdb =
            localMaterial != null &&
            decryptWithSessionMaterials(
                  storageKey: key,
                  encoded: raw,
                  sessionMaterials: [localMaterial],
                ) !=
                null;
        if (!decryptedWithIdb) {
          final stableMaterial = await _getOrCreateLocalMasterMaterial(
            createIfMissing: true,
          );
          if (stableMaterial != null) {
            final migrated = encryptWithSessionMaterial(
              storageKey: key,
              plaintext: decrypted,
              sessionMaterial: stableMaterial,
            );
            _writeRawStorage(key, migrated);
          }
        }
      }
      return decrypted;
    }
    return _memoryFallback[key];
  }

  // Legacy plaintext value from earlier builds: cache and migrate transparently.
  _memoryFallback[key] = raw;
  await writeWebCredential(key, raw);
  return raw;
}

/// Encrypts and persists a credential in browser storage. Never writes
/// plaintext to `localStorage`/`sessionStorage`; uses WebCrypto on
/// HTTPS/localhost, and a stable IndexedDB-backed AES-256-GCM key (with
/// Matrix session fallback) on non-secure LAN HTTP origins.
Future<void> writeWebCredential(String key, String value) async {
  _memoryFallback[key] = value;

  if (_hasWebCrypto) {
    final encrypted = await _encryptWithWebCrypto(key, value);
    if (encrypted != null) {
      _writeRawStorage(key, encrypted);
      return;
    }
  }

  final localMaterial = await _getOrCreateLocalMasterMaterial(
    createIfMissing: true,
  );
  if (localMaterial != null && localMaterial.isNotEmpty) {
    final encrypted = encryptWithSessionMaterial(
      storageKey: key,
      plaintext: value,
      sessionMaterial: localMaterial,
    );
    _writeRawStorage(key, encrypted);
    return;
  }

  if (_sessionMaterials.isNotEmpty) {
    final encrypted = encryptWithSessionMaterial(
      storageKey: key,
      plaintext: value,
      sessionMaterial: _sessionMaterials.first,
    );
    _writeRawStorage(key, encrypted);
    return;
  }

  // Neither WebCrypto, IndexedDB, nor Matrix session material is available:
  // keep only in memory and remove any stale persisted plaintext.
  _deleteRawStorage(key);
}

/// Removes a credential from browser storage and the in-memory cache.
Future<void> deleteWebCredential(String key) async {
  _memoryFallback.remove(key);
  _deleteRawStorage(key);
}
