// SPDX-FileCopyrightText: 2026 pnutowo
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/secure_storage.dart';
import 'package:fluffychat/utils/web_credential_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

enum VoiceDictationEventType {
  ready,
  beginning,
  rms,
  partial,
  finalResult,
  end,
  error,
}

class VoiceDictationEvent {
  final VoiceDictationEventType type;
  final String text;
  final double rms;
  final int? errorCode;
  final String? errorReason;
  final String? service;

  const VoiceDictationEvent({
    required this.type,
    this.text = '',
    this.rms = 0,
    this.errorCode,
    this.errorReason,
    this.service,
  });

  factory VoiceDictationEvent.fromMap(Map<Object?, Object?> raw) {
    final typeName = raw['type']?.toString() ?? '';
    return switch (typeName) {
      'ready' => VoiceDictationEvent(
        type: VoiceDictationEventType.ready,
        service: raw['service']?.toString(),
      ),
      'beginning' => const VoiceDictationEvent(
        type: VoiceDictationEventType.beginning,
      ),
      'rms' => VoiceDictationEvent(
        type: VoiceDictationEventType.rms,
        rms: (raw['rms'] as num?)?.toDouble() ?? 0,
      ),
      'partial' => VoiceDictationEvent(
        type: VoiceDictationEventType.partial,
        text: raw['text']?.toString() ?? '',
      ),
      'final' => VoiceDictationEvent(
        type: VoiceDictationEventType.finalResult,
        text: raw['text']?.toString() ?? '',
      ),
      'end' => const VoiceDictationEvent(type: VoiceDictationEventType.end),
      'error' => VoiceDictationEvent(
        type: VoiceDictationEventType.error,
        errorCode: (raw['code'] as num?)?.toInt(),
        errorReason: raw['reason']?.toString(),
        service: raw['service']?.toString(),
      ),
      _ => const VoiceDictationEvent(
        type: VoiceDictationEventType.error,
        errorReason: 'unknown',
      ),
    };
  }
}

class AndroidSpeechServiceInfo {
  final String id;
  final String packageName;
  final String label;
  final bool isDefault;

  const AndroidSpeechServiceInfo({
    required this.id,
    required this.packageName,
    required this.label,
    required this.isDefault,
  });

  factory AndroidSpeechServiceInfo.fromMap(Map<Object?, Object?> raw) {
    return AndroidSpeechServiceInfo(
      id: raw['id']?.toString() ?? '',
      packageName: raw['package']?.toString() ?? '',
      label: raw['label']?.toString() ?? raw['package']?.toString() ?? '',
      isDefault: raw['isDefault'] == true,
    );
  }
}

/// Normalizes Android SpeechRecognizer RMS dB (typically -2..10 dB) into 0..1.
double normalizeSpeechRms(double rmsDb) {
  final normalized = (rmsDb + 2.0) / 12.0;
  return normalized.clamp(0.05, 1.0);
}

/// Normalizes `record` amplitude dBFS (typically -55..0 dB) into 0..1.
double normalizeRecorderAmplitude(double dbfs) {
  final normalized = (dbfs + 55.0) / 55.0;
  return normalized.clamp(0.08, 1.0);
}

final RegExp _asciiWordEnd = RegExp(r'[A-Za-z0-9]$');
final RegExp _asciiWordStart = RegExp(r'^[A-Za-z0-9]');

/// Combines finalized dictation segments with the current in-progress segment,
/// inserting a space only between adjacent ASCII alphanumeric tokens.
String combineDictationSegments(String committed, String current) {
  final a = committed.trim();
  final b = current.trim();
  if (a.isEmpty) return b;
  if (b.isEmpty) return a;
  if (_asciiWordEnd.hasMatch(a) && _asciiWordStart.hasMatch(b)) {
    return '$a $b';
  }
  return '$a$b';
}

/// Pure helper that inserts [recognizedText] into [baseText] at [baseSelection]
/// and returns the merged text + updated collapsed cursor offset.
TextEditingValue mergeDictationText({
  required String baseText,
  required TextSelection baseSelection,
  required String recognizedText,
}) {
  final cleanRecognized = recognizedText.trim();
  if (cleanRecognized.isEmpty) {
    return TextEditingValue(
      text: baseText,
      selection: baseSelection.isValid
          ? baseSelection
          : TextSelection.collapsed(offset: baseText.length),
    );
  }

  final int start;
  final int end;
  if (baseSelection.isValid) {
    start = baseSelection.start.clamp(0, baseText.length);
    end = baseSelection.end.clamp(start, baseText.length);
  } else {
    start = baseText.length;
    end = baseText.length;
  }

  final before = baseText.substring(0, start);
  final after = baseText.substring(end);
  final merged = '$before$cleanRecognized$after';
  final cursorOffset = before.length + cleanRecognized.length;
  return TextEditingValue(
    text: merged,
    selection: TextSelection.collapsed(offset: cursorOffset),
  );
}

/// Stores custom STT API keys scoped per provider/host using native secure
/// storage or encrypted Web credential storage, with transparent migration from
/// the legacy single-slot key.
class VoiceDictationCredentials {
  static final instance = VoiceDictationCredentials._();
  static const _legacyStorageKey = 'chat.fluffy.voice_dictation.stt_api_key';
  static final RegExp _unsafeSlotChars = RegExp(r'[^a-z0-9._-]+');

  VoiceDictationCredentials._();

  static String storageKeyFor({
    String? presetId,
    String? baseUrl,
    String? model,
  }) {
    final explicitPreset = presetId?.trim().toLowerCase() ?? '';
    if (explicitPreset.isNotEmpty) {
      final safe = explicitPreset.replaceAll(_unsafeSlotChars, '_');
      return '$_legacyStorageKey.$safe';
    }
    final cleanUrl = baseUrl?.trim() ?? '';
    if (cleanUrl.isNotEmpty) {
      final matched = VoiceDictationSttPreset.match(cleanUrl, model ?? '');
      if (matched != null) {
        return '$_legacyStorageKey.${matched.id}';
      }
      final resolved = WhisperSttClient.resolveEndpoint(cleanUrl);
      if (resolved != null && resolved.uri.host.isNotEmpty) {
        final safeHost = resolved.uri.host.toLowerCase().replaceAll(
          _unsafeSlotChars,
          '_',
        );
        return '$_legacyStorageKey.host_$safeHost';
      }
    }
    return _legacyStorageKey;
  }

  Future<String?> _readRaw(String key) async {
    if (kIsWeb) return readWebCredential(key);
    try {
      return await secureStorage.read(key: key);
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeRaw(String key, String value) async {
    if (kIsWeb) {
      await writeWebCredential(key, value);
      return;
    }
    await secureStorage.write(key: key, value: value);
  }

  Future<void> _deleteRaw(String key) async {
    if (kIsWeb) {
      await deleteWebCredential(key);
      return;
    }
    try {
      await secureStorage.delete(key: key);
    } catch (_) {}
  }

  /// Migrates a pre-r3.12 global API key into the scoped slot for the currently
  /// configured provider so switching providers later never leaks the old key.
  Future<void> migrateLegacyKeyIfNeeded({
    String? baseUrl,
    String? model,
  }) async {
    final effectiveUrl = (baseUrl ?? AppSettings.voiceDictationSttBaseUrl.value)
        .trim();
    final effectiveModel = (model ?? AppSettings.voiceDictationSttModel.value)
        .trim();
    final scopedKey = storageKeyFor(
      baseUrl: effectiveUrl,
      model: effectiveModel,
    );
    if (scopedKey == _legacyStorageKey) return;

    final legacyValue = (await _readRaw(_legacyStorageKey))?.trim();
    if (legacyValue == null || legacyValue.isEmpty) return;

    final existingScoped = (await _readRaw(scopedKey))?.trim();
    if (existingScoped == null || existingScoped.isEmpty) {
      await _writeRaw(scopedKey, legacyValue);
    }
    await _deleteRaw(_legacyStorageKey);
  }

  Future<String?> readApiKey({
    String? presetId,
    String? baseUrl,
    String? model,
  }) async {
    final effectiveUrl =
        baseUrl ?? (presetId == null ? AppSettings.voiceDictationSttBaseUrl.value : null);
    final effectiveModel =
        model ?? (presetId == null ? AppSettings.voiceDictationSttModel.value : null);
    if (presetId == null) {
      await migrateLegacyKeyIfNeeded(
        baseUrl: effectiveUrl,
        model: effectiveModel,
      );
    }
    final key = storageKeyFor(
      presetId: presetId,
      baseUrl: effectiveUrl,
      model: effectiveModel,
    );
    return _readRaw(key);
  }

  Future<void> writeApiKey(
    String value, {
    String? presetId,
    String? baseUrl,
    String? model,
  }) async {
    final effectiveUrl =
        baseUrl ?? (presetId == null ? AppSettings.voiceDictationSttBaseUrl.value : null);
    final effectiveModel =
        model ?? (presetId == null ? AppSettings.voiceDictationSttModel.value : null);
    final key = storageKeyFor(
      presetId: presetId,
      baseUrl: effectiveUrl,
      model: effectiveModel,
    );
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      await _deleteRaw(key);
      return;
    }
    await _writeRaw(key, trimmed);
    if (key != _legacyStorageKey) {
      await _deleteRaw(_legacyStorageKey);
    }
  }

  Future<void> deleteApiKey({
    String? presetId,
    String? baseUrl,
    String? model,
  }) async {
    final effectiveUrl =
        baseUrl ?? (presetId == null ? AppSettings.voiceDictationSttBaseUrl.value : null);
    final effectiveModel =
        model ?? (presetId == null ? AppSettings.voiceDictationSttModel.value : null);
    final key = storageKeyFor(
      presetId: presetId,
      baseUrl: effectiveUrl,
      model: effectiveModel,
    );
    await _deleteRaw(key);
  }
}

class WhisperSttException implements Exception {
  final String message;
  final int? statusCode;

  const WhisperSttException(this.message, {this.statusCode});

  @override
  String toString() => statusCode != null ? 'HTTP $statusCode: $message' : message;
}

enum SttApiProtocol {
  /// Standard OpenAI `POST .../audio/transcriptions` multipart upload.
  audioTranscriptions,

  /// OpenAI multimodal Chat Completions `POST .../chat/completions` with
  /// `input_audio` (used by Xiaomi `mimo-v2.5-asr`).
  chatCompletions,
}

class SttResolvedEndpoint {
  final Uri uri;
  final SttApiProtocol protocol;

  const SttResolvedEndpoint({required this.uri, required this.protocol});
}

class VoiceDictationSttPreset {
  final String id;
  final String name;
  final String shortLabel;
  final String badge;
  final String baseUrl;
  final String model;
  final SttApiProtocol protocol;
  final bool requiresApiKey;
  final String? keyPortalUrl;

  const VoiceDictationSttPreset({
    required this.id,
    required this.name,
    required this.shortLabel,
    required this.badge,
    required this.baseUrl,
    required this.model,
    required this.protocol,
    required this.requiresApiKey,
    this.keyPortalUrl,
  });

  static const List<VoiceDictationSttPreset> builtIn = [
    VoiceDictationSttPreset(
      id: 'siliconflow',
      name: 'SiliconFlow',
      shortLabel: 'SiliconFlow · Free',
      badge: 'Free · Fast Chinese & Multilingual',
      baseUrl: 'https://api.siliconflow.cn/v1/audio/transcriptions',
      model: 'FunAudioLLM/SenseVoiceSmall',
      protocol: SttApiProtocol.audioTranscriptions,
      requiresApiKey: true,
      keyPortalUrl: 'https://cloud.siliconflow.cn/account/ak',
    ),
    VoiceDictationSttPreset(
      id: 'groq',
      name: 'Groq Whisper Turbo',
      shortLabel: 'Groq · Free',
      badge: 'Free tier · Ultra-fast multilingual',
      baseUrl: 'https://api.groq.com/openai/v1/audio/transcriptions',
      model: 'whisper-large-v3-turbo',
      protocol: SttApiProtocol.audioTranscriptions,
      requiresApiKey: true,
      keyPortalUrl: 'https://console.groq.com/keys',
    ),
    VoiceDictationSttPreset(
      id: 'xiaomi_mimo',
      name: 'Xiaomi MiMo-V2.5-ASR',
      shortLabel: 'Xiaomi MiMo',
      badge: 'Free promo / low cost · Xiaomi Open Platform',
      baseUrl: 'https://api.xiaomimimo.com/v1/chat/completions',
      model: 'mimo-v2.5-asr',
      protocol: SttApiProtocol.chatCompletions,
      requiresApiKey: true,
      keyPortalUrl: 'https://platform.xiaomimimo.com',
    ),
    VoiceDictationSttPreset(
      id: 'zhipu_glm',
      name: 'Zhipu GLM-ASR',
      shortLabel: 'Zhipu GLM',
      badge: 'Starter free quota · Dialect support',
      baseUrl: 'https://open.bigmodel.cn/api/paas/v4/audio/transcriptions',
      model: 'glm-asr-2512',
      protocol: SttApiProtocol.audioTranscriptions,
      requiresApiKey: true,
      keyPortalUrl: 'https://open.bigmodel.cn/usercenter/apikeys',
    ),
    VoiceDictationSttPreset(
      id: 'openai',
      name: 'OpenAI Whisper',
      shortLabel: 'OpenAI',
      badge: 'Official standard API',
      baseUrl: 'https://api.openai.com/v1/audio/transcriptions',
      model: 'whisper-1',
      protocol: SttApiProtocol.audioTranscriptions,
      requiresApiKey: true,
      keyPortalUrl: 'https://platform.openai.com/api-keys',
    ),
    VoiceDictationSttPreset(
      id: 'local_whisper',
      name: 'Local / Self-hosted Whisper',
      shortLabel: 'Local Whisper',
      badge: 'Zero cost · faster-whisper / Speaches',
      baseUrl: 'http://127.0.0.1:8000/v1/audio/transcriptions',
      model: 'whisper-1',
      protocol: SttApiProtocol.audioTranscriptions,
      requiresApiKey: false,
    ),
  ];

  String localizedName(L10n l10n) => switch (id) {
    'siliconflow' => l10n.voiceDictationPresetSiliconFlowName,
    'groq' => l10n.voiceDictationPresetGroqName,
    'xiaomi_mimo' => l10n.voiceDictationPresetXiaomiMimoName,
    'zhipu_glm' => l10n.voiceDictationPresetZhipuGlmName,
    'openai' => l10n.voiceDictationPresetOpenAiName,
    'local_whisper' => l10n.voiceDictationPresetLocalWhisperName,
    _ => name,
  };

  String localizedShortLabel(L10n l10n) => switch (id) {
    'siliconflow' => l10n.voiceDictationPresetSiliconFlowShort,
    'groq' => l10n.voiceDictationPresetGroqShort,
    'xiaomi_mimo' => l10n.voiceDictationPresetXiaomiMimoShort,
    'zhipu_glm' => l10n.voiceDictationPresetZhipuGlmShort,
    'openai' => l10n.voiceDictationPresetOpenAiShort,
    'local_whisper' => l10n.voiceDictationPresetLocalWhisperShort,
    _ => shortLabel,
  };

  String localizedBadge(L10n l10n) => switch (id) {
    'siliconflow' => l10n.voiceDictationPresetSiliconFlowBadge,
    'groq' => l10n.voiceDictationPresetGroqBadge,
    'xiaomi_mimo' => l10n.voiceDictationPresetXiaomiMimoBadge,
    'zhipu_glm' => l10n.voiceDictationPresetZhipuGlmBadge,
    'openai' => l10n.voiceDictationPresetOpenAiBadge,
    'local_whisper' => l10n.voiceDictationPresetLocalWhisperBadge,
    _ => badge,
  };

  static VoiceDictationSttPreset? match(String rawBaseUrl, String rawModel) {
    final resolved = WhisperSttClient.resolveEndpoint(rawBaseUrl);
    if (resolved == null) return null;
    final uriText = resolved.uri.toString().toLowerCase();
    final modelText = rawModel.trim().toLowerCase();
    for (final preset in builtIn) {
      if (preset.baseUrl.toLowerCase() == uriText &&
          (modelText.isEmpty || preset.model.toLowerCase() == modelText)) {
        return preset;
      }
    }
    for (final preset in builtIn) {
      if (preset.baseUrl.toLowerCase() == uriText) {
        return preset;
      }
    }
    return null;
  }
}

/// Bumped whenever voice dictation settings change so parent menus refresh.
final ValueNotifier<int> voiceDictationConfigRevision = ValueNotifier<int>(0);

void notifyVoiceDictationConfigChanged() {
  voiceDictationConfigRevision.value++;
}

final RegExp _asrControlTagPattern = RegExp(r'<\|[^|>]+\|>');

/// OpenAI-compatible STT client supporting both `/v1/audio/transcriptions`
/// (Whisper, SenseVoiceSmall, Groq, Zhipu GLM-ASR, local faster-whisper) and
/// multimodal `/v1/chat/completions` `input_audio` (Xiaomi `mimo-v2.5-asr`).
class WhisperSttClient {
  const WhisperSttClient._();

  static SttResolvedEndpoint? resolveEndpoint(String rawBaseUrl) {
    final trimmed = rawBaseUrl.trim();
    if (trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.hasAuthority || uri.host.isEmpty) return null;
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return null;

    var path = uri.path;
    while (path.endsWith('/') && path.length > 1) {
      path = path.substring(0, path.length - 1);
    }
    if (path == '/') path = '';

    if (path.endsWith('/chat/completions')) {
      return SttResolvedEndpoint(
        uri: uri.replace(scheme: scheme, path: path, fragment: null),
        protocol: SttApiProtocol.chatCompletions,
      );
    }
    if (path.endsWith('/audio/transcriptions')) {
      return SttResolvedEndpoint(
        uri: uri.replace(scheme: scheme, path: path, fragment: null),
        protocol: SttApiProtocol.audioTranscriptions,
      );
    }
    if (path.endsWith('/v1')) {
      return SttResolvedEndpoint(
        uri: uri.replace(
          scheme: scheme,
          path: '$path/audio/transcriptions',
          fragment: null,
        ),
        protocol: SttApiProtocol.audioTranscriptions,
      );
    }
    return SttResolvedEndpoint(
      uri: uri.replace(
        scheme: scheme,
        path: '$path/v1/audio/transcriptions',
        fragment: null,
      ),
      protocol: SttApiProtocol.audioTranscriptions,
    );
  }

  static Uri? resolveTranscriptionUri(String rawBaseUrl) =>
      resolveEndpoint(rawBaseUrl)?.uri;

  static String? normalizeWhisperLanguage(String? rawLocale) {
    final trimmed = rawLocale?.trim() ?? '';
    if (trimmed.isEmpty) return null;
    final primary = trimmed.split(RegExp(r'[-_]')).first.toLowerCase();
    return primary.isEmpty ? null : primary;
  }

  static String cleanTranscript(String raw) {
    return raw.replaceAll(_asrControlTagPattern, '').trim();
  }

  static String _inferAudioFormat(String filename) {
    final lower = filename.trim().toLowerCase();
    if (lower.endsWith('.mp3')) return 'mp3';
    if (lower.endsWith('.wav')) return 'wav';
    if (lower.endsWith('.m4a')) return 'm4a';
    if (lower.endsWith('.ogg') || lower.endsWith('.opus')) return 'ogg';
    if (lower.endsWith('.webm')) return 'webm';
    return 'wav';
  }

  static String _mimeTypeForFormat(String format) {
    return switch (format) {
      'mp3' => 'audio/mpeg',
      'm4a' => 'audio/mp4',
      'ogg' => 'audio/ogg',
      'webm' => 'audio/webm',
      _ => 'audio/wav',
    };
  }

  static String _extractErrorDetail(String body) {
    var detail = body;
    try {
      final parsed = jsonDecode(body);
      if (parsed is Map) {
        final err = parsed['error'];
        if (err is Map && err['message'] != null) {
          detail = err['message'].toString();
        } else if (err != null) {
          detail = err.toString();
        } else if (parsed['message'] != null) {
          detail = parsed['message'].toString();
        }
      }
    } catch (_) {}
    return detail.isEmpty ? 'Request failed' : detail;
  }

  static Future<String> transcribeBytes({
    required String baseUrl,
    required Uint8List audioBytes,
    required String filename,
    String? apiKey,
    String model = 'whisper-1',
    String? language,
    http.Client? client,
  }) async {
    final endpoint = resolveEndpoint(baseUrl);
    if (endpoint == null) {
      throw const WhisperSttException('Invalid STT endpoint URL');
    }
    if (audioBytes.isEmpty) {
      throw const WhisperSttException('Empty audio recording');
    }

    final effectiveClient = client ?? http.Client();
    final ownsClient = client == null;
    try {
      if (endpoint.protocol == SttApiProtocol.chatCompletions) {
        return await _transcribeViaChatCompletions(
          uri: endpoint.uri,
          audioBytes: audioBytes,
          filename: filename,
          apiKey: apiKey,
          model: model,
          language: language,
          client: effectiveClient,
        );
      }
      return await _transcribeViaMultipart(
        uri: endpoint.uri,
        audioBytes: audioBytes,
        filename: filename,
        apiKey: apiKey,
        model: model,
        language: language,
        client: effectiveClient,
      );
    } finally {
      if (ownsClient) effectiveClient.close();
    }
  }

  static Future<String> _transcribeViaMultipart({
    required Uri uri,
    required Uint8List audioBytes,
    required String filename,
    String? apiKey,
    required String model,
    String? language,
    required http.Client client,
  }) async {
    final request = http.MultipartRequest('POST', uri);
    final cleanKey = apiKey?.trim() ?? '';
    if (cleanKey.isNotEmpty) {
      request.headers['Authorization'] = 'Bearer $cleanKey';
    }
    request.fields['model'] = model.trim().isEmpty ? 'whisper-1' : model.trim();
    final lang = normalizeWhisperLanguage(language);
    if (lang != null) {
      request.fields['language'] = lang;
    }
    request.files.add(
      http.MultipartFile.fromBytes('file', audioBytes, filename: filename),
    );

    final streamed = await client
        .send(request)
        .timeout(const Duration(seconds: 45));
    final response = await http.Response.fromStream(streamed);
    final body = utf8.decode(response.bodyBytes, allowMalformed: true).trim();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw WhisperSttException(
        _extractErrorDetail(body),
        statusCode: response.statusCode,
      );
    }

    if (body.isEmpty) return '';
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['text'] != null) {
        return cleanTranscript(decoded['text'].toString());
      }
    } catch (_) {
      // Plain-text transcription response.
    }
    return cleanTranscript(body);
  }

  static Future<String> _transcribeViaChatCompletions({
    required Uri uri,
    required Uint8List audioBytes,
    required String filename,
    String? apiKey,
    required String model,
    String? language,
    required http.Client client,
  }) async {
    final format = _inferAudioFormat(filename);
    final mime = _mimeTypeForFormat(format);
    final dataUrl = 'data:$mime;base64,${base64Encode(audioBytes)}';
    final lang = normalizeWhisperLanguage(language);

    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    final cleanKey = apiKey?.trim() ?? '';
    if (cleanKey.isNotEmpty) {
      headers['Authorization'] = 'Bearer $cleanKey';
    }

    final payload = <String, Object?>{
      'model': model.trim().isEmpty ? 'mimo-v2.5-asr' : model.trim(),
      'messages': [
        {
          'role': 'user',
          'content': [
            {
              'type': 'input_audio',
              'input_audio': {'data': dataUrl, 'format': format},
            },
          ],
        },
      ],
      'asr_options': {'language': lang ?? 'auto'},
    };

    final response = await client
        .post(uri, headers: headers, body: jsonEncode(payload))
        .timeout(const Duration(seconds: 45));
    final body = utf8.decode(response.bodyBytes, allowMalformed: true).trim();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw WhisperSttException(
        _extractErrorDetail(body),
        statusCode: response.statusCode,
      );
    }

    if (body.isEmpty) return '';
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) {
        if (decoded['text'] != null) {
          return cleanTranscript(decoded['text'].toString());
        }
        final choices = decoded['choices'];
        if (choices is List && choices.isNotEmpty) {
          final first = choices.first;
          if (first is Map) {
            final msg = first['message'];
            if (msg is Map) {
              final content = msg['content'];
              if (content is String) {
                return cleanTranscript(content);
              }
              if (content is List) {
                final parts = content
                    .whereType<Map>()
                    .map((p) => p['text']?.toString() ?? '')
                    .where((s) => s.isNotEmpty)
                    .join();
                return cleanTranscript(parts);
              }
            }
          }
        }
      }
    } catch (_) {}
    return cleanTranscript(body);
  }
}

/// High-level runtime configuration helper for voice-to-text across platforms.
class VoiceDictationConfig {
  const VoiceDictationConfig._();

  static bool get isCustomSttConfigured =>
      WhisperSttClient.resolveTranscriptionUri(
        AppSettings.voiceDictationSttBaseUrl.value,
      ) !=
      null;

  static bool get usesCustomStt =>
      isCustomSttConfigured &&
      (!PlatformInfos.isAndroid ||
          AppSettings.voiceDictationBackend.value == 'stt');

  static bool get isAvailableOnThisPlatform =>
      !kIsWeb && (PlatformInfos.isAndroid || isCustomSttConfigured);
}

/// Bridge to Android's built-in `android.speech.SpeechRecognizer`.
class AndroidSpeechDictationService {
  static const MethodChannel _methodChannel = MethodChannel(
    'chat.fluffy/speech_dictation',
  );
  static const EventChannel _eventChannel = EventChannel(
    'chat.fluffy/speech_dictation/events',
  );

  static bool get isSupportedPlatform => PlatformInfos.isAndroid;

  Stream<VoiceDictationEvent>? _events;

  Stream<VoiceDictationEvent> get events {
    return _events ??= _eventChannel.receiveBroadcastStream().map((dynamic e) {
      if (e is Map) {
        return VoiceDictationEvent.fromMap(e);
      }
      return const VoiceDictationEvent(
        type: VoiceDictationEventType.error,
        errorReason: 'invalid_event',
      );
    });
  }

  Future<bool> isAvailable() async {
    if (!isSupportedPlatform) return false;
    try {
      final result = await _methodChannel.invokeMethod<bool>('isAvailable');
      return result == true;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<List<AndroidSpeechServiceInfo>> listServices() async {
    if (!isSupportedPlatform) return const [];
    try {
      final raw = await _methodChannel.invokeMethod<List<Object?>>(
        'listServices',
      );
      if (raw == null) return const [];
      return raw
          .whereType<Map<Object?, Object?>>()
          .map(AndroidSpeechServiceInfo.fromMap)
          .where((s) => s.id.isNotEmpty)
          .toList(growable: false);
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }

  Future<void> start({String? locale, String? service}) async {
    if (!isSupportedPlatform) {
      throw PlatformException(
        code: 'unsupported_platform',
        message: 'Native speech recognition is only supported on Android.',
      );
    }
    await _methodChannel.invokeMethod<bool>('start', <String, Object?>{
      if (locale != null && locale.trim().isNotEmpty) 'locale': locale.trim(),
      if (service != null && service.trim().isNotEmpty)
        'service': service.trim(),
    });
  }

  Future<void> stop() async {
    if (!isSupportedPlatform) return;
    try {
      await _methodChannel.invokeMethod<void>('stop');
    } on PlatformException {
      // Ignore stop errors.
    } on MissingPluginException {
      // Ignore on unsupported hosts.
    }
  }

  Future<void> cancel() async {
    if (!isSupportedPlatform) return;
    try {
      await _methodChannel.invokeMethod<void>('cancel');
    } on PlatformException {
      // Ignore cancel errors.
    } on MissingPluginException {
      // Ignore on unsupported hosts.
    }
  }
}
