// SPDX-FileCopyrightText: 2026 pnutowo
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:io';

import 'package:cross_file/cross_file.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/chat.dart';
import 'package:fluffychat/utils/voice_dictation.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:path/path.dart' as path_lib;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

class VoiceDictationViewModel extends StatefulWidget {
  final Widget Function(BuildContext, VoiceDictationViewModelState) builder;

  const VoiceDictationViewModel({required this.builder, super.key});

  @override
  VoiceDictationViewModelState createState() => VoiceDictationViewModelState();
}

class VoiceDictationViewModelState extends State<VoiceDictationViewModel> {
  static const int _maxConsecutiveSilentRestarts = 6;
  static const int _maxBusyRetries = 2;

  final AndroidSpeechDictationService _service =
      AndroidSpeechDictationService();

  StreamSubscription<VoiceDictationEvent>? _eventSub;
  Timer? _durationTimer;
  Timer? _finishFallbackTimer;
  Timer? _segmentFallbackTimer;
  Timer? _restartTimer;
  Timer? _amplitudeTimer;

  AudioRecorder? _sttRecorder;
  String? _sttTempPath;
  String _sttFilename = 'audio.wav';
  bool _usingCustomStt = false;

  bool isListening = false;
  bool isFinishing = false;
  Duration duration = Duration.zero;
  final List<double> rmsLevels = List<double>.filled(10, 0.12, growable: true);

  bool get isActive => isListening || isFinishing;

  ChatController? _activeController;
  String _baseText = '';
  TextSelection _baseSelection = const TextSelection.collapsed(offset: 0);
  String _committedText = '';
  String _currentSegmentText = '';
  bool _userRequestedStop = false;
  bool _nativeSegmentRunning = false;
  int _consecutiveSilentRestarts = 0;
  int _busyRetries = 0;

  @override
  void dispose() {
    _cleanupTimersAndSub();
    unawaited(_disposeSttRecorder(deleteTemp: true));
    unawaited(_service.cancel());
    super.dispose();
  }

  Future<void> toggle(ChatController controller) async {
    if (isActive) {
      await stop();
    } else {
      await start(controller);
    }
  }

  Future<void> start(ChatController controller) async {
    if (isActive) return;

    final l10n = L10n.of(context);
    if (!VoiceDictationConfig.isAvailableOnThisPlatform) {
      _showSnack(l10n.voiceDictationUnavailable);
      return;
    }

    if (VoiceDictationConfig.usesCustomStt) {
      await _startCustomStt(controller);
      return;
    }

    // Reuse `record`'s runtime RECORD_AUDIO permission request flow, and await
    // disposal before opening Android's SpeechRecognizer so audio sessions do
    // not overlap.
    final recorder = AudioRecorder();
    var hasPermission = false;
    try {
      hasPermission = await recorder.hasPermission();
    } catch (e, s) {
      Logs().w('Failed to check microphone permission for dictation', e, s);
    } finally {
      try {
        await recorder.dispose();
      } catch (_) {}
    }
    if (!mounted) return;
    if (!hasPermission) {
      _showSnack(l10n.noPermission);
      return;
    }

    final available = await _service.isAvailable();
    if (!mounted) return;
    if (!available) {
      _showSnack(l10n.voiceDictationUnavailable);
      return;
    }

    _usingCustomStt = false;
    _activeController = controller;
    _baseText = controller.sendController.text;
    _baseSelection = controller.sendController.selection;
    _committedText = '';
    _currentSegmentText = '';
    _userRequestedStop = false;
    _nativeSegmentRunning = false;
    _consecutiveSilentRestarts = 0;
    _busyRetries = 0;

    setState(() {
      isListening = true;
      isFinishing = false;
      duration = Duration.zero;
      rmsLevels
        ..clear()
        ..addAll(List<double>.filled(10, 0.12));
    });

    _startDurationTimer();

    _eventSub?.cancel();
    _eventSub = _service.events.listen(
      _onDictationEvent,
      onError: (Object error, StackTrace stack) {
        Logs().w('Voice dictation stream error', error, stack);
        if (!mounted) return;
        _finishWithError('stream_error');
      },
    );

    await _startNativeSegment();
  }

  Future<void> _startCustomStt(ChatController controller) async {
    final l10n = L10n.of(context);
    final recorder = AudioRecorder();
    var hasPermission = false;
    try {
      hasPermission = await recorder.hasPermission();
    } catch (e, s) {
      Logs().w('Failed to check microphone permission for STT', e, s);
    }
    if (!mounted) {
      unawaited(recorder.dispose());
      return;
    }
    if (!hasPermission) {
      unawaited(recorder.dispose());
      _showSnack(l10n.noPermission);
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

    String? tempPath;
    final filename =
        'dictation_${DateTime.now().millisecondsSinceEpoch}.$ext';
    if (!kIsWeb) {
      try {
        final dir = await getTemporaryDirectory();
        tempPath = path_lib.join(dir.path, filename);
      } catch (e, s) {
        Logs().w('Failed to resolve temp directory for STT recording', e, s);
        unawaited(recorder.dispose());
        if (mounted) _showSnack(l10n.voiceDictationFailed('temp_dir'));
        return;
      }
    }

    try {
      await recorder.start(
        RecordConfig(
          encoder: encoder,
          bitRate: 64000,
          sampleRate: 16000,
          numChannels: 1,
        ),
        path: tempPath ?? '',
      );
    } catch (e, s) {
      Logs().w('Failed to start audio recording for STT', e, s);
      unawaited(recorder.dispose());
      if (mounted) _showSnack(l10n.voiceDictationFailed(e.toString()));
      return;
    }

    if (!mounted) {
      unawaited(recorder.stop().whenComplete(recorder.dispose));
      return;
    }

    _usingCustomStt = true;
    _sttRecorder = recorder;
    _sttTempPath = tempPath;
    _sttFilename = 'audio.$ext';
    _activeController = controller;
    _baseText = controller.sendController.text;
    _baseSelection = controller.sendController.selection;
    _committedText = '';
    _currentSegmentText = '';
    _userRequestedStop = false;

    setState(() {
      isListening = true;
      isFinishing = false;
      duration = Duration.zero;
      rmsLevels
        ..clear()
        ..addAll(List<double>.filled(10, 0.12));
    });

    _startDurationTimer();
    _amplitudeTimer?.cancel();
    _amplitudeTimer = Timer.periodic(const Duration(milliseconds: 140), (
      _,
    ) async {
      final activeRec = _sttRecorder;
      if (!mounted || !isListening || activeRec == null) return;
      try {
        final amp = await activeRec.getAmplitude();
        if (!mounted || !isListening) return;
        final level = normalizeRecorderAmplitude(amp.current);
        setState(() {
          if (rmsLevels.length >= 10) rmsLevels.removeAt(0);
          rmsLevels.add(level);
        });
      } catch (_) {}
    });
  }

  Future<void> _stopCustomStt() async {
    _amplitudeTimer?.cancel();
    _amplitudeTimer = null;
    _durationTimer?.cancel();
    _durationTimer = null;

    setState(() {
      isListening = false;
      isFinishing = true;
    });

    final recorder = _sttRecorder;
    _sttRecorder = null;
    final tempPath = _sttTempPath;
    _sttTempPath = null;

    String? recordedPath;
    try {
      recordedPath = await recorder?.stop();
    } catch (e, s) {
      Logs().w('Failed to stop STT recorder', e, s);
    } finally {
      try {
        await recorder?.dispose();
      } catch (_) {}
    }

    final effectivePath = recordedPath ?? tempPath;
    if (effectivePath == null || effectivePath.isEmpty) {
      _finishWithError('no_match');
      return;
    }

    try {
      final bytes = await XFile(effectivePath).readAsBytes();
      if (!kIsWeb && tempPath != null) {
        unawaited(File(tempPath).delete().catchError((_) => File(tempPath)));
      }
      if (!mounted || !isActive) return;

      final apiKey = await VoiceDictationCredentials.instance.readApiKey();
      final text = await WhisperSttClient.transcribeBytes(
        baseUrl: AppSettings.voiceDictationSttBaseUrl.value,
        audioBytes: bytes,
        filename: _sttFilename,
        apiKey: apiKey,
        model: AppSettings.voiceDictationSttModel.value,
        language: AppSettings.voiceDictationLanguage.value,
      );
      if (!mounted || !isActive) return;
      if (text.trim().isEmpty) {
        _finishWithError('no_match');
        return;
      }
      _committedText = text.trim();
      _commitAllAndReset();
    } catch (e, s) {
      Logs().w('Custom STT transcription failed', e, s);
      if (!kIsWeb && tempPath != null) {
        unawaited(File(tempPath).delete().catchError((_) => File(tempPath)));
      }
      if (!mounted || !isActive) return;
      _finishWithError(e.toString());
    }
  }

  Future<void> _disposeSttRecorder({required bool deleteTemp}) async {
    final recorder = _sttRecorder;
    _sttRecorder = null;
    final tempPath = _sttTempPath;
    _sttTempPath = null;
    if (recorder != null) {
      try {
        await recorder.stop();
      } catch (_) {}
      try {
        await recorder.dispose();
      } catch (_) {}
    }
    if (deleteTemp && !kIsWeb && tempPath != null) {
      try {
        await File(tempPath).delete();
      } catch (_) {}
    }
  }

  void _startDurationTimer() {
    _durationTimer?.cancel();
    _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || !isActive) return;
      setState(() {
        duration += const Duration(seconds: 1);
      });
    });
  }

  Future<void> _startNativeSegment() async {
    if (!mounted || !isActive || _userRequestedStop) return;
    _segmentFallbackTimer?.cancel();
    _currentSegmentText = '';
    try {
      _nativeSegmentRunning = true;
      await _service.start(
        locale: AppSettings.voiceDictationLanguage.value,
        service: AppSettings.voiceDictationAndroidService.value,
      );
    } on PlatformException catch (e) {
      _nativeSegmentRunning = false;
      if (!mounted || !isActive) return;
      _finishWithError(e.code);
    } catch (e, s) {
      _nativeSegmentRunning = false;
      Logs().w('Failed to start Android SpeechRecognizer', e, s);
      if (!mounted || !isActive) return;
      _finishWithError('start_failed');
    }
  }

  void _scheduleSegmentRestart({
    Duration delay = const Duration(milliseconds: 120),
  }) {
    _restartTimer?.cancel();
    _restartTimer = Timer(delay, () {
      if (!mounted || !isActive || _userRequestedStop) return;
      unawaited(_startNativeSegment());
    });
  }

  Future<void> stop() async {
    if (!isActive || isFinishing) return;
    _userRequestedStop = true;
    _restartTimer?.cancel();
    _segmentFallbackTimer?.cancel();

    if (_usingCustomStt) {
      await _stopCustomStt();
      return;
    }

    // If we are between segments (e.g. during auto-continue restart delay),
    // commit immediately without waiting for a native callback.
    if (!_nativeSegmentRunning) {
      _commitAllAndReset();
      return;
    }

    setState(() {
      isListening = false;
      isFinishing = true;
    });
    _finishFallbackTimer?.cancel();
    _finishFallbackTimer = Timer(const Duration(milliseconds: 2000), () {
      if (!mounted || !isActive) return;
      _commitAllAndReset();
    });
    await _service.stop();
  }

  Future<void> cancel() async {
    if (!isActive) return;
    _userRequestedStop = true;
    final wasCustomStt = _usingCustomStt;
    final controller = _activeController;
    final baseText = _baseText;
    final baseSelection = _baseSelection;
    _resetState();
    if (controller != null) {
      controller.sendController.value = TextEditingValue(
        text: baseText,
        selection: baseSelection.isValid
            ? baseSelection
            : TextSelection.collapsed(offset: baseText.length),
      );
      controller.onInputBarChanged(baseText);
    }
    if (wasCustomStt) {
      await _disposeSttRecorder(deleteTemp: true);
    } else {
      await _service.cancel();
    }
  }

  void _onDictationEvent(VoiceDictationEvent event) {
    if (!mounted || !isActive || _usingCustomStt) return;

    switch (event.type) {
      case VoiceDictationEventType.ready:
      case VoiceDictationEventType.beginning:
        _busyRetries = 0;
        return;

      case VoiceDictationEventType.rms:
        final level = normalizeSpeechRms(event.rms);
        setState(() {
          if (rmsLevels.length >= 10) {
            rmsLevels.removeAt(0);
          }
          rmsLevels.add(level);
        });
        return;

      case VoiceDictationEventType.partial:
        final text = event.text.trim();
        if (text.isEmpty) return;
        _consecutiveSilentRestarts = 0;
        _currentSegmentText = text;
        _applyCombinedText(
          combineDictationSegments(_committedText, _currentSegmentText),
        );
        return;

      case VoiceDictationEventType.end:
        if (_userRequestedStop) {
          if (!isFinishing) {
            setState(() {
              isListening = false;
              isFinishing = true;
            });
            _finishFallbackTimer?.cancel();
            _finishFallbackTimer = Timer(
              const Duration(milliseconds: 2000),
              () {
                if (!mounted || !isActive) return;
                _commitAllAndReset();
              },
            );
          }
        } else {
          // Guard against OEM engines that fire onEndOfSpeech without onResults.
          _segmentFallbackTimer?.cancel();
          _segmentFallbackTimer = Timer(
            const Duration(milliseconds: 2500),
            () {
              if (!mounted || !isActive || _userRequestedStop) return;
              _nativeSegmentRunning = false;
              if (_currentSegmentText.isNotEmpty) {
                _committedText = combineDictationSegments(
                  _committedText,
                  _currentSegmentText,
                );
                _currentSegmentText = '';
                _applyCombinedText(_committedText);
              }
              _scheduleSegmentRestart();
            },
          );
        }
        return;

      case VoiceDictationEventType.finalResult:
        _nativeSegmentRunning = false;
        _segmentFallbackTimer?.cancel();
        final segmentText = event.text.trim().isNotEmpty
            ? event.text.trim()
            : _currentSegmentText;
        if (segmentText.isNotEmpty) {
          _committedText = combineDictationSegments(
            _committedText,
            segmentText,
          );
          _consecutiveSilentRestarts = 0;
        }
        _currentSegmentText = '';
        _applyCombinedText(_committedText);

        if (_userRequestedStop) {
          _resetState();
        } else {
          _scheduleSegmentRestart();
        }
        return;

      case VoiceDictationEventType.error:
        _nativeSegmentRunning = false;
        _segmentFallbackTimer?.cancel();
        final reason = event.errorReason ?? 'unknown';

        // In continuous listening mode, silently restart on short pauses.
        final isNoSpeech = reason == 'no_match' || reason == 'speech_timeout';
        if (!_userRequestedStop && isNoSpeech) {
          if (_currentSegmentText.isNotEmpty) {
            _committedText = combineDictationSegments(
              _committedText,
              _currentSegmentText,
            );
            _currentSegmentText = '';
            _applyCombinedText(_committedText);
            _consecutiveSilentRestarts = 0;
          } else {
            _consecutiveSilentRestarts += 1;
          }

          if (_consecutiveSilentRestarts <= _maxConsecutiveSilentRestarts) {
            _scheduleSegmentRestart(delay: const Duration(milliseconds: 180));
            return;
          }
          // Too many consecutive silent timeouts: stop gracefully.
          if (_committedText.isNotEmpty) {
            _commitAllAndReset();
            return;
          }
        }

        if (!_userRequestedStop &&
            reason == 'busy' &&
            _busyRetries < _maxBusyRetries) {
          _busyRetries += 1;
          _scheduleSegmentRestart(delay: const Duration(milliseconds: 320));
          return;
        }

        _finishWithError(reason, service: event.service);
        return;
    }
  }

  void _applyCombinedText(String recognizedText) {
    final controller = _activeController;
    if (controller == null) return;
    final merged = mergeDictationText(
      baseText: _baseText,
      baseSelection: _baseSelection,
      recognizedText: recognizedText,
    );
    controller.sendController.value = merged;
    controller.onInputBarChanged(merged.text);
  }

  void _commitAllAndReset() {
    final total = combineDictationSegments(_committedText, _currentSegmentText);
    if (total.isNotEmpty) {
      _applyCombinedText(total);
    }
    _resetState();
  }

  void _finishWithError(String reason, {String? service}) {
    final userStopped = _userRequestedStop;
    final total = combineDictationSegments(_committedText, _currentSegmentText);
    final hasAnyText = total.isNotEmpty;
    final isNoSpeech = reason == 'no_match' || reason == 'speech_timeout';
    if (hasAnyText && isNoSpeech) {
      _commitAllAndReset();
      return;
    }

    Logs().w(
      'Voice dictation failed: reason=$reason service=${service ?? 'unknown'} userStopped=$userStopped',
    );

    final controller = _activeController;
    final baseText = _baseText;
    final baseSelection = _baseSelection;
    if (hasAnyText) {
      _applyCombinedText(total);
    }
    _resetState();

    if (!hasAnyText && controller != null) {
      controller.sendController.value = TextEditingValue(
        text: baseText,
        selection: baseSelection.isValid
            ? baseSelection
            : TextSelection.collapsed(offset: baseText.length),
      );
      controller.onInputBarChanged(baseText);
    }

    if (!mounted) return;
    final l10n = L10n.of(context);
    final cleanService = service?.trim() ?? '';
    if (reason == 'insufficient_permissions' && cleanService.isEmpty) {
      _showSnack(l10n.noPermission);
    } else if (reason == 'recognizer_unavailable') {
      _showSnack(l10n.voiceDictationUnavailable);
    } else if (isNoSpeech) {
      _showSnack(l10n.voiceDictationNoMatch);
    } else if (!(userStopped && reason == 'client')) {
      final detail = cleanService.isNotEmpty ? '$reason: $cleanService' : reason;
      _showSnack(l10n.voiceDictationFailed(detail));
    }
  }

  void _cleanupTimersAndSub() {
    _durationTimer?.cancel();
    _durationTimer = null;
    _finishFallbackTimer?.cancel();
    _finishFallbackTimer = null;
    _segmentFallbackTimer?.cancel();
    _segmentFallbackTimer = null;
    _restartTimer?.cancel();
    _restartTimer = null;
    _amplitudeTimer?.cancel();
    _amplitudeTimer = null;
    _eventSub?.cancel();
    _eventSub = null;
  }

  void _resetState() {
    _cleanupTimersAndSub();
    _usingCustomStt = false;
    _activeController = null;
    _baseText = '';
    _committedText = '';
    _currentSegmentText = '';
    _userRequestedStop = false;
    _nativeSegmentRunning = false;
    _consecutiveSilentRestarts = 0;
    _busyRetries = 0;
    if (mounted) {
      setState(() {
        isListening = false;
        isFinishing = false;
        duration = Duration.zero;
      });
    } else {
      isListening = false;
      isFinishing = false;
      duration = Duration.zero;
    }
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          showCloseIcon: true,
          content: Text(message),
        ),
      );
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, this);
}
