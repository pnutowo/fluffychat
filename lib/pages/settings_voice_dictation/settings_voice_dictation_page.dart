// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:io';

import 'package:cross_file/cross_file.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/url_launcher.dart';
import 'package:fluffychat/utils/voice_dictation.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:fluffychat/widgets/layouts/max_width_body.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path_lib;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

class SettingsVoiceDictationPage extends StatefulWidget {
  const SettingsVoiceDictationPage({super.key});

  @override
  State<SettingsVoiceDictationPage> createState() =>
      _SettingsVoiceDictationPageState();
}

class _SettingsVoiceDictationPageState
    extends State<SettingsVoiceDictationPage> {
  static const List<(String code, String shortLabel)> _languageOptions = [
    ('', ''),
    ('zh-CN', '简体中文'),
    ('zh-TW', '繁體中文'),
    ('en-US', 'English'),
    ('ja-JP', '日本語'),
  ];

  final AndroidSpeechDictationService _androidService =
      AndroidSpeechDictationService();

  final TextEditingController _apiKeyController = TextEditingController();
  final TextEditingController _urlController = TextEditingController();
  final TextEditingController _modelController = TextEditingController();
  final FocusNode _apiKeyFocusNode = FocusNode();

  List<AndroidSpeechServiceInfo> _services = const [];
  bool _loadingServices = false;

  bool _customMode = false;
  bool _showAdvanced = false;
  bool _obscureApiKey = true;
  bool _hasApiKey = false;
  bool _apiKeyDirty = false;
  bool _endpointDirty = false;
  String? _urlError;
  final Set<String> _savedPresetKeys = <String>{};

  // Live test state
  StreamSubscription<VoiceDictationEvent>? _testEventSub;
  AudioRecorder? _testRecorder;
  Timer? _testElapsedTimer;
  String? _testTempPath;
  String _testFilename = 'dictation.wav';
  Duration _testElapsed = Duration.zero;
  bool _testRunning = false;
  bool _testTranscribing = false;
  bool _testUsingStt = false;
  String? _testBoundEngine;
  String _testTranscript = '';
  String? _testError;

  @override
  void initState() {
    super.initState();
    final savedUrl = AppSettings.voiceDictationSttBaseUrl.value.trim();
    final savedModel = AppSettings.voiceDictationSttModel.value.trim();
    _urlController.text = savedUrl;
    _modelController.text = savedModel.isEmpty ? 'whisper-1' : savedModel;

    final matched = VoiceDictationSttPreset.match(savedUrl, savedModel);
    _customMode = savedUrl.isNotEmpty && matched == null;
    _showAdvanced = _customMode || matched?.id == 'local_whisper';

    _apiKeyFocusNode.addListener(_onApiKeyFocusChanged);
    unawaited(_initializeCredentials());
    if (PlatformInfos.isAndroid) {
      unawaited(_loadServices());
    }
  }

  @override
  void dispose() {
    _apiKeyFocusNode.removeListener(_onApiKeyFocusChanged);
    _apiKeyFocusNode.dispose();
    _apiKeyController.dispose();
    _urlController.dispose();
    _modelController.dispose();
    _testElapsedTimer?.cancel();
    unawaited(_stopTest(cancel: true));
    super.dispose();
  }

  void _onApiKeyFocusChanged() {
    if (!_apiKeyFocusNode.hasFocus && _apiKeyDirty) {
      unawaited(_saveApiKey(showFeedback: false));
    }
  }

  Future<void> _initializeCredentials() async {
    await VoiceDictationCredentials.instance.migrateLegacyKeyIfNeeded();
    await _refreshSavedPresetBadges();
    await _loadActiveApiKey();
  }

  Future<void> _refreshSavedPresetBadges() async {
    final found = <String>{};
    for (final preset in VoiceDictationSttPreset.builtIn) {
      if (!preset.requiresApiKey) continue;
      final key = await VoiceDictationCredentials.instance.readApiKey(
        presetId: preset.id,
      );
      if (key != null && key.trim().isNotEmpty) {
        found.add(preset.id);
      }
    }
    if (!mounted) return;
    setState(() {
      _savedPresetKeys
        ..clear()
        ..addAll(found);
    });
  }

  Future<void> _loadActiveApiKey({String? presetId}) async {
    final baseUrl = AppSettings.voiceDictationSttBaseUrl.value.trim();
    final model = AppSettings.voiceDictationSttModel.value.trim();
    final effectivePresetId =
        presetId ??
        (_customMode
            ? null
            : VoiceDictationSttPreset.match(baseUrl, model)?.id);
    final key = await VoiceDictationCredentials.instance.readApiKey(
      presetId: effectivePresetId,
      baseUrl: effectivePresetId == null ? baseUrl : null,
      model: effectivePresetId == null ? model : null,
    );
    if (!mounted) return;
    final clean = key?.trim() ?? '';
    _apiKeyController.text = clean;
    setState(() {
      _hasApiKey = clean.isNotEmpty;
      _apiKeyDirty = false;
    });
  }

  Future<void> _loadServices() async {
    if (!PlatformInfos.isAndroid) return;
    setState(() => _loadingServices = true);
    final list = await _androidService.listServices();
    if (!mounted) return;
    setState(() {
      _services = list;
      _loadingServices = false;
    });
  }

  String _languageDisplay(L10n l10n, String code) {
    final normalized = code.trim();
    if (normalized.isEmpty) return l10n.voiceDictationLanguageAuto;
    for (final option in _languageOptions) {
      if (option.$1 == normalized && option.$2.isNotEmpty) {
        return option.$2;
      }
    }
    return normalized;
  }

  String _formatElapsed(Duration d) {
    final mins = d.inMinutes.toString().padLeft(2, '0');
    final secs = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  Future<void> _selectBackend(String backend) async {
    if (_testRunning) {
      await _stopTest(cancel: true);
    }
    await AppSettings.voiceDictationBackend.setItem(backend);
    notifyVoiceDictationConfigChanged();
    if (mounted) setState(() {});
  }

  Future<void> _selectAndroidService(String serviceId) async {
    if (_testRunning) {
      await _stopTest(cancel: true);
    }
    await AppSettings.voiceDictationAndroidService.setItem(serviceId);
    notifyVoiceDictationConfigChanged();
    if (mounted) setState(() {});
  }

  Future<void> _selectPreset(VoiceDictationSttPreset preset) async {
    if (_testRunning) {
      await _stopTest(cancel: true);
    }
    if (_apiKeyDirty) {
      await _saveApiKey(showFeedback: false);
    }
    await AppSettings.voiceDictationSttBaseUrl.setItem(preset.baseUrl);
    await AppSettings.voiceDictationSttModel.setItem(preset.model);
    if (PlatformInfos.isAndroid) {
      await AppSettings.voiceDictationBackend.setItem('stt');
    }
    _urlController.text = preset.baseUrl;
    _modelController.text = preset.model;
    notifyVoiceDictationConfigChanged();
    if (!mounted) return;
    setState(() {
      _customMode = false;
      _showAdvanced = preset.id == 'local_whisper';
      _endpointDirty = false;
      _urlError = null;
      _testError = null;
    });
    await _loadActiveApiKey(presetId: preset.id);
  }

  Future<void> _selectCustomMode() async {
    if (_testRunning) {
      await _stopTest(cancel: true);
    }
    if (_apiKeyDirty) {
      await _saveApiKey(showFeedback: false);
    }
    if (PlatformInfos.isAndroid) {
      await AppSettings.voiceDictationBackend.setItem('stt');
    }
    final currentUrl = AppSettings.voiceDictationSttBaseUrl.value.trim();
    final matched = VoiceDictationSttPreset.match(
      currentUrl,
      AppSettings.voiceDictationSttModel.value,
    );
    if (matched != null) {
      // Clear preset URL from the input so the user can enter their custom one.
      _urlController.text = '';
      _modelController.text = 'whisper-1';
    }
    notifyVoiceDictationConfigChanged();
    if (!mounted) return;
    setState(() {
      _customMode = true;
      _showAdvanced = true;
      _endpointDirty = false;
      _urlError = null;
      _testError = null;
    });
    await _loadActiveApiKey();
  }

  Future<void> _selectLanguage(String code) async {
    await AppSettings.voiceDictationLanguage.setItem(code);
    notifyVoiceDictationConfigChanged();
    if (mounted) setState(() {});
  }

  Future<void> _saveApiKey({bool showFeedback = true}) async {
    final baseUrl = AppSettings.voiceDictationSttBaseUrl.value.trim();
    final model = AppSettings.voiceDictationSttModel.value.trim();
    final matched = _customMode
        ? null
        : VoiceDictationSttPreset.match(baseUrl, model);
    final raw = _apiKeyController.text.trim();
    await VoiceDictationCredentials.instance.writeApiKey(
      raw,
      presetId: matched?.id,
      baseUrl: matched == null ? baseUrl : null,
      model: matched == null ? model : null,
    );
    notifyVoiceDictationConfigChanged();
    if (!mounted) return;
    setState(() {
      _hasApiKey = raw.isNotEmpty;
      _apiKeyDirty = false;
      if (matched != null) {
        if (raw.isNotEmpty) {
          _savedPresetKeys.add(matched.id);
        } else {
          _savedPresetKeys.remove(matched.id);
        }
      }
    });
    if (showFeedback) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            raw.isEmpty
                ? L10n.of(context).voiceDictationApiKeyCleared
                : L10n.of(context).voiceDictationApiKeySaved,
          ),
        ),
      );
    }
  }

  Future<void> _pasteApiKey() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final pasted = data?.text?.trim() ?? '';
    if (!mounted) return;
    if (pasted.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(L10n.of(context).voiceDictationClipboardEmpty)),
      );
      return;
    }
    _apiKeyController.text = pasted;
    _apiKeyDirty = true;
    await _saveApiKey(showFeedback: true);
  }

  Future<void> _clearApiKey() async {
    _apiKeyController.clear();
    _apiKeyDirty = true;
    await _saveApiKey(showFeedback: true);
  }

  Future<void> _saveEndpointSettings() async {
    final l10n = L10n.of(context);
    final rawUrl = _urlController.text.trim();
    final rawModel = _modelController.text.trim();

    if (rawUrl.isNotEmpty && WhisperSttClient.resolveEndpoint(rawUrl) == null) {
      setState(() => _urlError = l10n.voiceDictationSttUrlInvalid);
      return;
    }

    await AppSettings.voiceDictationSttBaseUrl.setItem(rawUrl);
    await AppSettings.voiceDictationSttModel.setItem(
      rawModel.isEmpty ? 'whisper-1' : rawModel,
    );
    if (PlatformInfos.isAndroid && rawUrl.isNotEmpty) {
      await AppSettings.voiceDictationBackend.setItem('stt');
    }
    notifyVoiceDictationConfigChanged();

    final matched = VoiceDictationSttPreset.match(rawUrl, rawModel);
    if (!mounted) return;
    setState(() {
      _urlError = null;
      _endpointDirty = false;
      _customMode = rawUrl.isNotEmpty && matched == null;
    });
    await _loadActiveApiKey();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.voiceDictationEndpointSaved)),
    );
  }

  void _startElapsedTimer() {
    _testElapsedTimer?.cancel();
    _testElapsed = Duration.zero;
    _testElapsedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || !_testRunning) return;
      setState(() {
        _testElapsed += const Duration(seconds: 1);
      });
    });
  }

  void _stopElapsedTimer() {
    _testElapsedTimer?.cancel();
    _testElapsedTimer = null;
  }

  Future<void> _toggleTest() async {
    if (_testRunning) {
      await _stopTest(cancel: false);
    } else {
      if (_apiKeyDirty) {
        await _saveApiKey(showFeedback: false);
      }
      if (_endpointDirty) {
        await _saveEndpointSettings();
        if (_urlError != null) return;
      }
      await _startTest();
    }
  }

  Future<void> _startTest() async {
    final l10n = L10n.of(context);
    if (!VoiceDictationConfig.isAvailableOnThisPlatform) {
      setState(() => _testError = l10n.voiceDictationUnavailable);
      return;
    }

    setState(() {
      _testError = null;
      _testTranscript = '';
      _testBoundEngine = null;
    });

    if (VoiceDictationConfig.usesCustomStt) {
      await _startSttTest();
    } else {
      await _startAndroidTest();
    }
  }

  Future<void> _startAndroidTest() async {
    final l10n = L10n.of(context);
    final recorder = AudioRecorder();
    var hasPermission = false;
    try {
      hasPermission = await recorder.hasPermission();
    } catch (_) {
      hasPermission = false;
    } finally {
      try {
        await recorder.dispose();
      } catch (_) {}
    }

    if (!mounted) return;
    if (!hasPermission) {
      setState(() => _testError = l10n.noPermission);
      return;
    }

    _testEventSub?.cancel();
    _testEventSub = _androidService.events.listen(
      _onAndroidTestEvent,
      onError: (Object err) {
        _stopElapsedTimer();
        if (!mounted) return;
        setState(() {
          _testRunning = false;
          _testError = err.toString();
        });
      },
    );

    final configuredLocale = AppSettings.voiceDictationLanguage.value.trim();
    final fallbackLocale = Localizations.localeOf(context).toLanguageTag();
    final configuredService = AppSettings.voiceDictationAndroidService.value
        .trim();

    setState(() {
      _testRunning = true;
      _testUsingStt = false;
      _testTranscribing = false;
    });
    _startElapsedTimer();

    try {
      await _androidService.start(
        locale: configuredLocale.isNotEmpty ? configuredLocale : fallbackLocale,
        service: configuredService.isNotEmpty ? configuredService : null,
      );
    } on PlatformException catch (e) {
      _stopElapsedTimer();
      await _testEventSub?.cancel();
      _testEventSub = null;
      if (!mounted) return;
      setState(() {
        _testRunning = false;
        _testError = e.message ?? e.code;
      });
    }
  }

  void _onAndroidTestEvent(VoiceDictationEvent event) {
    if (!mounted) return;
    switch (event.type) {
      case VoiceDictationEventType.ready:
        setState(() {
          if (event.service != null && event.service!.isNotEmpty) {
            _testBoundEngine = event.service;
          }
        });
      case VoiceDictationEventType.partial:
        if (event.text.trim().isNotEmpty) {
          setState(() => _testTranscript = event.text.trim());
        }
      case VoiceDictationEventType.finalResult:
        _stopElapsedTimer();
        setState(() {
          if (event.text.trim().isNotEmpty) {
            _testTranscript = event.text.trim();
          }
          _testRunning = false;
        });
        unawaited(_testEventSub?.cancel());
        _testEventSub = null;
      case VoiceDictationEventType.error:
        _stopElapsedTimer();
        final detail = [
          if (event.errorReason != null && event.errorReason!.isNotEmpty)
            event.errorReason!,
          if (event.service != null && event.service!.isNotEmpty)
            event.service!,
        ].join(' · ');
        final hint =
            (event.errorReason == 'insufficient_permissions' ||
                event.errorReason == 'language_not_supported' ||
                event.errorReason == 'client')
            ? '\n${L10n.of(context).voiceDictationAndroidFallbackTip}'
            : '';
        setState(() {
          _testRunning = false;
          _testError =
              (detail.isEmpty
                  ? L10n.of(context).voiceDictationFailed('unknown')
                  : detail) +
              hint;
        });
        unawaited(_testEventSub?.cancel());
        _testEventSub = null;
      case VoiceDictationEventType.beginning:
      case VoiceDictationEventType.rms:
      case VoiceDictationEventType.end:
        break;
    }
  }

  Future<void> _startSttTest() async {
    final l10n = L10n.of(context);
    final recorder = AudioRecorder();
    var hasPermission = false;
    try {
      hasPermission = await recorder.hasPermission();
    } catch (_) {
      hasPermission = false;
    }
    if (!mounted) {
      await recorder.dispose();
      return;
    }
    if (!hasPermission) {
      await recorder.dispose();
      setState(() => _testError = l10n.noPermission);
      return;
    }

    var encoder = AudioEncoder.wav;
    var ext = 'wav';
    try {
      final supportsWav = await recorder.isEncoderSupported(AudioEncoder.wav);
      if (!supportsWav) {
        encoder = kIsWeb ? AudioEncoder.opus : AudioEncoder.aacLc;
        ext = kIsWeb ? 'webm' : 'm4a';
      }
    } catch (_) {
      encoder = kIsWeb ? AudioEncoder.opus : AudioEncoder.aacLc;
      ext = kIsWeb ? 'webm' : 'm4a';
    }

    var recordPath = '';
    if (!kIsWeb) {
      final tempDir = await getTemporaryDirectory();
      final ts = DateTime.now().millisecondsSinceEpoch;
      recordPath = path_lib.join(tempDir.path, 'dictation_test_$ts.$ext');
    }

    try {
      await recorder.start(
        RecordConfig(
          encoder: encoder,
          sampleRate: 16000,
          numChannels: 1,
          bitRate: 64000,
        ),
        path: recordPath,
      );
    } catch (e) {
      await recorder.dispose();
      if (!mounted) return;
      setState(() => _testError = e.toString());
      return;
    }

    if (!mounted) {
      await recorder.dispose();
      return;
    }

    _testRecorder = recorder;
    _testTempPath = recordPath.isEmpty ? null : recordPath;
    _testFilename = 'dictation.$ext';
    final resolved = WhisperSttClient.resolveEndpoint(
      AppSettings.voiceDictationSttBaseUrl.value,
    );
    setState(() {
      _testRunning = true;
      _testUsingStt = true;
      _testTranscribing = false;
      _testBoundEngine = resolved?.uri.host;
    });
    _startElapsedTimer();
  }

  Future<void> _stopTest({required bool cancel}) async {
    _stopElapsedTimer();
    if (!_testRunning && !_testTranscribing) {
      await _cleanupTestResources();
      return;
    }

    if (!_testUsingStt) {
      if (cancel) {
        await _androidService.cancel();
      } else {
        await _androidService.stop();
      }
      await _testEventSub?.cancel();
      _testEventSub = null;
      if (mounted) {
        setState(() {
          _testRunning = false;
          _testTranscribing = false;
        });
      }
      return;
    }

    final recorder = _testRecorder;
    final tempPath = _testTempPath;
    final filename = _testFilename;
    _testRecorder = null;
    _testTempPath = null;

    if (cancel) {
      if (recorder != null) {
        try {
          if (await recorder.isRecording()) await recorder.cancel();
        } catch (_) {}
        try {
          await recorder.dispose();
        } catch (_) {}
      }
      await _deleteTempFile(tempPath);
      if (mounted) {
        setState(() {
          _testRunning = false;
          _testTranscribing = false;
        });
      }
      return;
    }

    if (mounted) {
      setState(() {
        _testRunning = false;
        _testTranscribing = true;
      });
    }

    String? recordedPath;
    if (recorder != null) {
      try {
        recordedPath = await recorder.stop();
      } catch (_) {}
      try {
        await recorder.dispose();
      } catch (_) {}
    }

    final filePath = recordedPath ?? tempPath;
    if (filePath == null || filePath.isEmpty) {
      if (mounted) {
        setState(() {
          _testTranscribing = false;
          _testError = L10n.of(context).voiceDictationNoMatch;
        });
      }
      return;
    }

    try {
      final bytes = await XFile(filePath).readAsBytes();
      final apiKey = await VoiceDictationCredentials.instance.readApiKey();
      final configuredLang = AppSettings.voiceDictationLanguage.value.trim();
      final text = await WhisperSttClient.transcribeBytes(
        baseUrl: AppSettings.voiceDictationSttBaseUrl.value,
        audioBytes: bytes,
        filename: filename,
        apiKey: apiKey,
        model: AppSettings.voiceDictationSttModel.value,
        language: configuredLang.isNotEmpty ? configuredLang : null,
      );
      if (!mounted) return;
      setState(() {
        _testTranscribing = false;
        if (text.isEmpty) {
          _testError = L10n.of(context).voiceDictationNoMatch;
        } else {
          _testTranscript = text;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _testTranscribing = false;
        _testError = e.toString();
      });
    } finally {
      await _deleteTempFile(tempPath);
    }
  }

  Future<void> _cleanupTestResources() async {
    await _testEventSub?.cancel();
    _testEventSub = null;
    final recorder = _testRecorder;
    _testRecorder = null;
    if (recorder != null) {
      try {
        await recorder.dispose();
      } catch (_) {}
    }
    final tempPath = _testTempPath;
    _testTempPath = null;
    await _deleteTempFile(tempPath);
  }

  Future<void> _deleteTempFile(String? tempPath) async {
    if (!kIsWeb && tempPath != null && tempPath.isNotEmpty) {
      try {
        final file = File(tempPath);
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
  }

  Future<void> _copyTestTranscript() async {
    if (_testTranscript.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: _testTranscript));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(L10n.of(context).copiedToClipboard)));
  }

  Widget _buildInlineSttCard(
    BuildContext context, {
    required VoiceDictationSttPreset? matchedPreset,
    required SttResolvedEndpoint? resolvedEndpoint,
  }) {
    final theme = Theme.of(context);
    final l10n = L10n.of(context);
    final isLocalPreset = matchedPreset?.id == 'local_whisper';
    final needsApiKey = matchedPreset?.requiresApiKey ?? _customMode;
    final selectedPresetId = _customMode ? null : matchedPreset?.id;

    final liveResolved = WhisperSttClient.resolveEndpoint(_urlController.text);
    final protocolTag = liveResolved == null
        ? null
        : liveResolved.protocol == SttApiProtocol.chatCompletions
        ? 'Chat Completions (input_audio)'
        : 'Whisper (/audio/transcriptions)';

    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: theme.colorScheme.outlineVariant),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.voiceDictationSttPresetLabel,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final preset in VoiceDictationSttPreset.builtIn)
                ChoiceChip(
                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(preset.localizedShortLabel(l10n)),
                      if (preset.requiresApiKey &&
                          _savedPresetKeys.contains(preset.id)) ...[
                        const SizedBox(width: 4),
                        Icon(
                          Icons.vpn_key_rounded,
                          size: 13,
                          color: selectedPresetId == preset.id
                              ? theme.colorScheme.onSecondaryContainer
                              : theme.colorScheme.primary,
                        ),
                      ],
                    ],
                  ),
                  selected: selectedPresetId == preset.id,
                  onSelected: (_) => _selectPreset(preset),
                ),
              ChoiceChip(
                label: Text(l10n.voiceDictationSttCustomOption),
                selected: _customMode,
                onSelected: (_) => _selectCustomMode(),
              ),
            ],
          ),
          if (matchedPreset != null && !_customMode) ...[
            const SizedBox(height: 10),
            Text(
              '${matchedPreset.localizedName(l10n)} · ${matchedPreset.localizedBadge(l10n)}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ] else if (!_customMode) ...[
            const SizedBox(height: 10),
            Text(
              l10n.voiceDictationSttPresetHint,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (needsApiKey || _hasApiKey) ...[
            const SizedBox(height: 14),
            TextField(
              controller: _apiKeyController,
              focusNode: _apiKeyFocusNode,
              obscureText: _obscureApiKey,
              autocorrect: false,
              enableSuggestions: false,
              textInputAction: TextInputAction.done,
              onChanged: (_) {
                if (!_apiKeyDirty) setState(() => _apiKeyDirty = true);
              },
              onSubmitted: (_) => _saveApiKey(),
              decoration: InputDecoration(
                isDense: true,
                labelText: l10n.voiceDictationSttApiKeyLabel,
                hintText: isLocalPreset
                    ? l10n.voiceDictationSttApiKeyNotSet
                    : 'sk-...',
                border: inputBorder,
                enabledBorder: inputBorder,
                helperText: _hasApiKey && !_apiKeyDirty
                    ? l10n.voiceDictationApiKeySavedInline
                    : l10n.voiceDictationSttApiKeyDialogHint,
                helperMaxLines: 2,
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: l10n.voiceDictationPaste,
                      icon: const Icon(Icons.content_paste_rounded, size: 19),
                      onPressed: _pasteApiKey,
                    ),
                    IconButton(
                      tooltip: _obscureApiKey
                          ? l10n.voiceDictationShowKey
                          : l10n.voiceDictationHideKey,
                      icon: Icon(
                        _obscureApiKey
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        size: 19,
                      ),
                      onPressed: () =>
                          setState(() => _obscureApiKey = !_obscureApiKey),
                    ),
                    if (_apiKeyController.text.isNotEmpty)
                      IconButton(
                        tooltip: l10n.clear,
                        icon: const Icon(Icons.close_rounded, size: 19),
                        onPressed: _clearApiKey,
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (_apiKeyDirty)
                  FilledButton.tonalIcon(
                    onPressed: _saveApiKey,
                    icon: const Icon(Icons.check_rounded, size: 17),
                    label: Text(l10n.save),
                  ),
                if (matchedPreset != null &&
                    matchedPreset.keyPortalUrl != null &&
                    !_customMode)
                  TextButton.icon(
                    onPressed: () => UrlLauncher(
                      context,
                      matchedPreset.keyPortalUrl,
                    ).launchUrl(),
                    icon: const Icon(Icons.open_in_new_rounded, size: 16),
                    label: Text(
                      l10n.voiceDictationOpenKeyPortal(
                        matchedPreset.localizedName(l10n),
                      ),
                    ),
                  ),
              ],
            ),
          ],
          if (matchedPreset != null || _customMode) ...[
            const SizedBox(height: 6),
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => setState(() => _showAdvanced = !_showAdvanced),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Icon(
                      _showAdvanced
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      size: 18,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        _showAdvanced
                            ? l10n.voiceDictationAdvancedHide
                            : l10n.voiceDictationAdvancedShow(
                                _modelController.text.trim().isEmpty
                                    ? 'whisper-1'
                                    : _modelController.text.trim(),
                              ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (_showAdvanced && (matchedPreset != null || _customMode)) ...[
            const SizedBox(height: 10),
            TextField(
              controller: _urlController,
              keyboardType: TextInputType.url,
              autocorrect: false,
              enableSuggestions: false,
              onChanged: (_) {
                setState(() {
                  _endpointDirty = true;
                  _urlError = null;
                });
              },
              onSubmitted: (_) => _saveEndpointSettings(),
              decoration: InputDecoration(
                isDense: true,
                labelText: l10n.voiceDictationSttUrlLabel,
                hintText: l10n.voiceDictationSttUrlHint,
                errorText: _urlError,
                helperText: protocolTag != null
                    ? '${liveResolved!.uri} · $protocolTag'
                    : null,
                helperMaxLines: 2,
                border: inputBorder,
                enabledBorder: inputBorder,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _modelController,
              autocorrect: false,
              enableSuggestions: false,
              onChanged: (_) {
                if (!_endpointDirty) setState(() => _endpointDirty = true);
              },
              onSubmitted: (_) => _saveEndpointSettings(),
              decoration: InputDecoration(
                isDense: true,
                labelText: l10n.voiceDictationSttModelLabel,
                hintText: 'whisper-1',
                border: inputBorder,
                enabledBorder: inputBorder,
              ),
            ),
            if (_endpointDirty) ...[
              const SizedBox(height: 10),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: FilledButton.tonalIcon(
                  onPressed: _saveEndpointSettings,
                  icon: const Icon(Icons.check_rounded, size: 17),
                  label: Text(l10n.voiceDictationSaveEndpoint),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildLanguageChipsCard(BuildContext context, String currentLanguage) {
    final l10n = L10n.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final option in _languageOptions)
            ChoiceChip(
              label: Text(
                option.$1.isEmpty ? l10n.voiceDictationLanguageAuto : option.$2,
              ),
              selected: currentLanguage == option.$1,
              onSelected: (_) => _selectLanguage(option.$1),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = L10n.of(context);
    final isAndroid = PlatformInfos.isAndroid;
    final backend = AppSettings.voiceDictationBackend.value;
    final usingStt = !isAndroid || backend == 'stt';
    final selectedService = AppSettings.voiceDictationAndroidService.value
        .trim();
    final language = AppSettings.voiceDictationLanguage.value.trim();
    final sttBaseUrl = AppSettings.voiceDictationSttBaseUrl.value.trim();
    final sttModel = AppSettings.voiceDictationSttModel.value.trim();
    final resolvedEndpoint = WhisperSttClient.resolveEndpoint(sttBaseUrl);
    final matchedPreset = _customMode
        ? null
        : VoiceDictationSttPreset.match(sttBaseUrl, sttModel);

    final checkIcon = Icon(
      Icons.check_rounded,
      size: 20,
      color: theme.colorScheme.primary,
    );

    final statusReady =
        !usingStt ||
        (resolvedEndpoint != null &&
            (!(matchedPreset?.requiresApiKey ?? false) || _hasApiKey));
    final statusTitle = usingStt
        ? (matchedPreset != null
              ? '${matchedPreset.localizedName(l10n)} · ${statusReady ? l10n.voiceDictationStatusReady : l10n.voiceDictationStatusAlmostReady}'
              : resolvedEndpoint != null
              ? '${resolvedEndpoint.uri.host} · ${l10n.voiceDictationStatusReady}'
              : l10n.voiceDictationSttNotConfigured)
        : l10n.voiceDictationBackendAndroid;
    final statusSubtitle = usingStt
        ? (resolvedEndpoint == null
              ? l10n.voiceDictationStatusNeedPresetOrUrl
              : (matchedPreset?.requiresApiKey == true && !_hasApiKey)
              ? l10n.voiceDictationStatusNeedApiKey
              : '${sttModel.isEmpty ? 'whisper-1' : sttModel} · ${_languageDisplay(l10n, language)}')
        : '${selectedService.isEmpty ? l10n.voiceDictationEngineAuto : selectedService} · ${_languageDisplay(l10n, language)}';

    final androidEngineSection = <Widget>[
      GrokSection(title: l10n.voiceDictationSectionAndroidEngine),
      GrokRow(
        icon: Icons.auto_fix_high_outlined,
        title: l10n.voiceDictationEngineAuto,
        subtitle: l10n.voiceDictationEngineAutoDescription,
        subtitleMaxLines: 2,
        selected: selectedService.isEmpty,
        trailing: selectedService.isEmpty ? checkIcon : null,
        chevron: false,
        onTap: () => _selectAndroidService(''),
      ),
      if (_loadingServices)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 14),
          child: Center(
            child: SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator.adaptive(strokeWidth: 2),
            ),
          ),
        )
      else if (_services.isEmpty)
        GrokRow(
          icon: Icons.info_outline,
          title: l10n.voiceDictationNoEnginesFound,
          chevron: false,
        )
      else
        for (final service in _services)
          GrokRow(
            icon: service.id == 'on_device'
                ? Icons.offline_bolt_outlined
                : Icons.record_voice_over_outlined,
            title: service.isDefault
                ? '${service.label} (${l10n.voiceDictationEngineDefaultBadge})'
                : service.label,
            subtitle: service.id,
            subtitleMaxLines: 2,
            selected: selectedService == service.id,
            trailing: selectedService == service.id ? checkIcon : null,
            chevron: false,
            onTap: () => _selectAndroidService(service.id),
          ),
      GrokRow(
        icon: Icons.refresh_rounded,
        title: l10n.voiceDictationRefreshEngines,
        chevron: false,
        onTap: _loadingServices ? null : _loadServices,
      ),
    ];

    final testSubtitle = _testTranscribing
        ? l10n.voiceDictationFinishing
        : _testRunning
        ? '${_formatElapsed(_testElapsed)} · ${_testBoundEngine != null ? l10n.voiceDictationTestEngineActive(_testBoundEngine!) : l10n.voiceDictationListening}'
        : _testError != null
        ? _testError!
        : _testTranscript.isNotEmpty
        ? _testTranscript
        : l10n.voiceDictationTestIdleHint;

    return GrokPage(
      title: l10n.voiceDictation,
      scrollBehindHeader: true,
      body: ListTileTheme(
        iconColor: theme.textTheme.bodyLarge!.color,
        child: MaxWidthBody(
          scrollBehindGrokHeader: true,
          child: GrokColumn(
            children: [
              GrokSection(title: l10n.voiceDictationSectionCurrentStatus),
              GrokRow(
                leading: Icon(
                  statusReady
                      ? Icons.check_circle_outline_rounded
                      : Icons.info_outline_rounded,
                  size: GrokStyle.iconSize,
                  color: statusReady ? Colors.green : Colors.orange,
                ),
                title: statusTitle,
                subtitle: statusSubtitle,
                subtitleMaxLines: 2,
                chevron: false,
              ),
              if (isAndroid) ...[
                Divider(color: theme.dividerColor),
                GrokSection(title: l10n.voiceDictationSectionBackend),
                GrokRow(
                  icon: Icons.android_outlined,
                  title: l10n.voiceDictationBackendAndroid,
                  subtitle: l10n.voiceDictationBackendAndroidDescription,
                  subtitleMaxLines: 2,
                  selected: backend != 'stt',
                  trailing: backend != 'stt' ? checkIcon : null,
                  chevron: false,
                  onTap: () => _selectBackend('android'),
                ),
                GrokRow(
                  icon: Icons.cloud_outlined,
                  title: l10n.voiceDictationBackendCustomStt,
                  subtitle: matchedPreset != null
                      ? '${matchedPreset.localizedName(l10n)} · ${matchedPreset.localizedBadge(l10n)}'
                      : resolvedEndpoint != null
                      ? resolvedEndpoint.uri.host
                      : l10n.voiceDictationBackendCustomSttDescription,
                  subtitleMaxLines: 2,
                  selected: backend == 'stt',
                  trailing: backend == 'stt' ? checkIcon : null,
                  chevron: false,
                  onTap: () => _selectBackend('stt'),
                ),
              ],
              if (usingStt) ...[
                Divider(color: theme.dividerColor),
                GrokSection(title: l10n.voiceDictationSectionCustomStt),
                _buildInlineSttCard(
                  context,
                  matchedPreset: matchedPreset,
                  resolvedEndpoint: resolvedEndpoint,
                ),
              ] else ...[
                Divider(color: theme.dividerColor),
                ...androidEngineSection,
              ],
              Divider(color: theme.dividerColor),
              GrokSection(title: l10n.voiceDictationSectionLanguage),
              _buildLanguageChipsCard(context, language),
              Divider(color: theme.dividerColor),
              GrokSection(title: l10n.voiceDictationSectionTest),
              GrokRow(
                icon: _testRunning
                    ? Icons.stop_circle_outlined
                    : Icons.mic_none_outlined,
                title: _testRunning
                    ? l10n.voiceDictationTestStop
                    : l10n.voiceDictationTestStart,
                subtitle: testSubtitle,
                subtitleMaxLines: 5,
                destructive: _testError != null && !_testRunning,
                trailing: _testTranscribing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator.adaptive(
                          strokeWidth: 2,
                        ),
                      )
                    : null,
                chevron: false,
                onTap: _testTranscribing ? null : _toggleTest,
              ),
              if (_testTranscript.isNotEmpty && !_testRunning)
                GrokRow(
                  icon: Icons.copy_outlined,
                  title: l10n.copy,
                  subtitle: _testTranscript,
                  subtitleMaxLines: 2,
                  chevron: false,
                  onTap: _copyTestTranscript,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
