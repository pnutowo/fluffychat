// SPDX-FileCopyrightText: 2026 pnutowo
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/utils/voice_dictation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('mergeDictationText', () {
    test('inserts into empty input and places cursor at end', () {
      final result = mergeDictationText(
        baseText: '',
        baseSelection: const TextSelection.collapsed(offset: 0),
        recognizedText: '你好世界',
      );
      expect(result.text, '你好世界');
      expect(result.selection, const TextSelection.collapsed(offset: 4));
    });

    test('inserts at cursor position inside existing text', () {
      final result = mergeDictationText(
        baseText: 'Hello world',
        baseSelection: const TextSelection.collapsed(offset: 6),
        recognizedText: 'Flutter ',
      );
      expect(result.text, 'Hello Flutterworld');
      expect(result.selection, const TextSelection.collapsed(offset: 13));
    });

    test('replaces selected range', () {
      final result = mergeDictationText(
        baseText: '测试旧文本内容',
        baseSelection: const TextSelection(baseOffset: 2, extentOffset: 5),
        recognizedText: '新内容',
      );
      expect(result.text, '测试新内容内容');
      expect(result.selection, const TextSelection.collapsed(offset: 5));
    });

    test('keeps original text when recognized text is blank', () {
      final result = mergeDictationText(
        baseText: '保留原文',
        baseSelection: const TextSelection.collapsed(offset: 4),
        recognizedText: '   ',
      );
      expect(result.text, '保留原文');
      expect(result.selection, const TextSelection.collapsed(offset: 4));
    });
  });

  group('combineDictationSegments', () {
    test('joins Chinese segments without extra space', () {
      expect(combineDictationSegments('今天天气不错，', '我们去散步'), '今天天气不错，我们去散步');
      expect(combineDictationSegments('第一句', '第二句'), '第一句第二句');
    });

    test('inserts space between adjacent ASCII words', () {
      expect(combineDictationSegments('Hello', 'world'), 'Hello world');
      expect(combineDictationSegments('Flutter 3', 'release'), 'Flutter 3 release');
    });

    test('handles empty segments cleanly', () {
      expect(combineDictationSegments('', '第一段'), '第一段');
      expect(combineDictationSegments('第一段', '  '), '第一段');
    });
  });

  group('normalizeSpeechRms', () {
    test('clamps rms dB into 0.05..1.0', () {
      expect(normalizeSpeechRms(-10), 0.05);
      expect(normalizeSpeechRms(4), closeTo(0.5, 0.001));
      expect(normalizeSpeechRms(20), 1.0);
    });
  });

  group('VoiceDictationEvent.fromMap', () {
    test('parses partial, final, rms, and error payloads', () {
      final partial = VoiceDictationEvent.fromMap({
        'type': 'partial',
        'text': '正在说',
      });
      expect(partial.type, VoiceDictationEventType.partial);
      expect(partial.text, '正在说');

      final finalEvent = VoiceDictationEvent.fromMap({
        'type': 'final',
        'text': '最终结果',
      });
      expect(finalEvent.type, VoiceDictationEventType.finalResult);
      expect(finalEvent.text, '最终结果');

      final rms = VoiceDictationEvent.fromMap({'type': 'rms', 'rms': 6.5});
      expect(rms.type, VoiceDictationEventType.rms);
      expect(rms.rms, 6.5);

      final err = VoiceDictationEvent.fromMap({
        'type': 'error',
        'code': 5,
        'reason': 'client',
        'service': 'com.google.android.tts/.SpeechService',
      });
      expect(err.type, VoiceDictationEventType.error);
      expect(err.errorCode, 5);
      expect(err.errorReason, 'client');
      expect(err.service, 'com.google.android.tts/.SpeechService');

      final ready = VoiceDictationEvent.fromMap({
        'type': 'ready',
        'service': 'on_device',
      });
      expect(ready.type, VoiceDictationEventType.ready);
      expect(ready.service, 'on_device');
    });
  });

  group('AndroidSpeechServiceInfo.fromMap', () {
    test('parses service id, package, label, and default flag', () {
      final info = AndroidSpeechServiceInfo.fromMap({
        'id': 'com.google.android.tts/.SpeechService',
        'package': 'com.google.android.tts',
        'label': 'Google Speech Services',
        'isDefault': true,
      });
      expect(info.id, 'com.google.android.tts/.SpeechService');
      expect(info.packageName, 'com.google.android.tts');
      expect(info.label, 'Google Speech Services');
      expect(info.isDefault, isTrue);
    });
  });

  group('normalizeRecorderAmplitude', () {
    test('clamps dBFS into 0.08..1.0', () {
      expect(normalizeRecorderAmplitude(-80), 0.08);
      expect(normalizeRecorderAmplitude(-27.5), closeTo(0.5, 0.01));
      expect(normalizeRecorderAmplitude(0), 1.0);
    });
  });

  group('WhisperSttClient', () {
    test('resolveTranscriptionUri normalizes OpenAI-compatible base URLs', () {
      expect(
        WhisperSttClient.resolveTranscriptionUri(
          'http://192.168.1.100:8000',
        )?.toString(),
        'http://192.168.1.100:8000/v1/audio/transcriptions',
      );
      expect(
        WhisperSttClient.resolveTranscriptionUri(
          'https://api.openai.com/v1/',
        )?.toString(),
        'https://api.openai.com/v1/audio/transcriptions',
      );
      expect(
        WhisperSttClient.resolveTranscriptionUri(
          'https://stt.example.com/custom/v1/audio/transcriptions/',
        )?.toString(),
        'https://stt.example.com/custom/v1/audio/transcriptions',
      );
      expect(WhisperSttClient.resolveTranscriptionUri(''), isNull);
      expect(WhisperSttClient.resolveTranscriptionUri('ftp://host'), isNull);
    });

    test('normalizeWhisperLanguage extracts ISO-639-1 primary tag', () {
      expect(WhisperSttClient.normalizeWhisperLanguage('zh-CN'), 'zh');
      expect(WhisperSttClient.normalizeWhisperLanguage('en_US'), 'en');
      expect(WhisperSttClient.normalizeWhisperLanguage('  '), isNull);
      expect(WhisperSttClient.normalizeWhisperLanguage(null), isNull);
    });

    test('transcribeBytes uploads multipart audio and parses JSON text', () async {
      late http.BaseRequest capturedRequest;
      late String capturedBody;
      final client = MockClient.streaming((request, bodyStream) async {
        capturedRequest = request;
        final bytes = await bodyStream.toBytes();
        capturedBody = utf8.decode(bytes, allowMalformed: true);
        final payload = utf8.encode(jsonEncode({'text': '你好 Whisper'}));
        return http.StreamedResponse(Stream.value(payload), 200);
      });

      final text = await WhisperSttClient.transcribeBytes(
        baseUrl: 'http://192.168.1.100:8000/v1',
        audioBytes: Uint8List.fromList([1, 2, 3, 4]),
        filename: 'dictation.m4a',
        apiKey: 'secret-token',
        model: 'whisper-large-v3',
        language: 'zh-CN',
        client: client,
      );

      expect(text, '你好 Whisper');
      expect(
        capturedRequest.url.toString(),
        'http://192.168.1.100:8000/v1/audio/transcriptions',
      );
      expect(capturedRequest.headers['Authorization'], 'Bearer secret-token');
      expect(capturedBody, contains('whisper-large-v3'));
      expect(capturedBody, contains('name="language"'));
      expect(capturedBody, contains('zh'));
      expect(capturedBody, contains('filename="dictation.m4a"'));
    });

    test('transcribeBytes surfaces server JSON error messages', () async {
      final client = MockClient.streaming((request, bodyStream) async {
        await bodyStream.drain<void>();
        final payload = utf8.encode(
          jsonEncode({
            'error': {'message': 'Invalid API key'},
          }),
        );
        return http.StreamedResponse(Stream.value(payload), 401);
      });

      expect(
        () => WhisperSttClient.transcribeBytes(
          baseUrl: 'https://api.openai.com',
          audioBytes: Uint8List.fromList([1, 2, 3]),
          filename: 'clip.webm',
          client: client,
        ),
        throwsA(
          isA<WhisperSttException>()
              .having((e) => e.statusCode, 'statusCode', 401)
              .having((e) => e.message, 'message', 'Invalid API key'),
        ),
      );
    });

    test('resolveEndpoint detects Chat Completions vs audio transcriptions', () {
      final mimo = WhisperSttClient.resolveEndpoint(
        'https://api.xiaomimimo.com/v1/chat/completions',
      );
      expect(mimo, isNotNull);
      expect(mimo!.protocol, SttApiProtocol.chatCompletions);
      expect(
        mimo.uri.toString(),
        'https://api.xiaomimimo.com/v1/chat/completions',
      );

      final zhipu = WhisperSttClient.resolveEndpoint(
        'https://open.bigmodel.cn/api/paas/v4/audio/transcriptions',
      );
      expect(zhipu, isNotNull);
      expect(zhipu!.protocol, SttApiProtocol.audioTranscriptions);
      expect(
        zhipu.uri.toString(),
        'https://open.bigmodel.cn/api/paas/v4/audio/transcriptions',
      );
    });

    test('transcribeBytes supports Xiaomi MiMo Chat Completions input_audio', () async {
      late http.Request capturedRequest;
      final client = MockClient((request) async {
        capturedRequest = request;
        return http.Response(
          jsonEncode({
            'choices': [
              {
                'message': {'content': '<|zh|>你好小米 MiMo'},
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final audio = Uint8List.fromList([82, 73, 70, 70]);
      final text = await WhisperSttClient.transcribeBytes(
        baseUrl: 'https://api.xiaomimimo.com/v1/chat/completions',
        audioBytes: audio,
        filename: 'dictation.wav',
        apiKey: 'mimo-key',
        model: 'mimo-v2.5-asr',
        language: 'zh-CN',
        client: client,
      );

      expect(text, '你好小米 MiMo');
      expect(capturedRequest.headers['Authorization'], 'Bearer mimo-key');
      final decoded = jsonDecode(capturedRequest.body) as Map<String, Object?>;
      expect(decoded['model'], 'mimo-v2.5-asr');
      expect(decoded['asr_options'], {'language': 'zh'});
      final messages = decoded['messages']! as List<Object?>;
      final content =
          (messages.first! as Map<String, Object?>)['content']! as List<Object?>;
      final inputAudio =
          (content.first! as Map<String, Object?>)['input_audio']!
              as Map<String, Object?>;
      expect(inputAudio['format'], 'wav');
      expect(
        inputAudio['data'],
        'data:audio/wav;base64,${base64Encode(audio)}',
      );
    });

    test('VoiceDictationSttPreset matches built-in providers cleanly', () {
      expect(
        VoiceDictationSttPreset.match(
          'https://api.siliconflow.cn/v1',
          'FunAudioLLM/SenseVoiceSmall',
        )?.id,
        'siliconflow',
      );
      expect(
        VoiceDictationSttPreset.match(
          'https://api.groq.com/openai/v1/audio/transcriptions',
          'whisper-large-v3-turbo',
        )?.id,
        'groq',
      );
      expect(
        VoiceDictationSttPreset.match(
          'https://api.xiaomimimo.com/v1/chat/completions',
          'mimo-v2.5-asr',
        )?.id,
        'xiaomi_mimo',
      );
      expect(
        VoiceDictationSttPreset.match(
          'https://open.bigmodel.cn/api/paas/v4/audio/transcriptions',
          'glm-asr-2512',
        )?.id,
        'zhipu_glm',
      );
    });

    test('VoiceDictationCredentials scopes storage keys per provider or host', () {
      expect(
        VoiceDictationCredentials.storageKeyFor(presetId: 'siliconflow'),
        'chat.fluffy.voice_dictation.stt_api_key.siliconflow',
      );
      expect(
        VoiceDictationCredentials.storageKeyFor(
          baseUrl: 'https://api.xiaomimimo.com/v1/chat/completions',
          model: 'mimo-v2.5-asr',
        ),
        'chat.fluffy.voice_dictation.stt_api_key.xiaomi_mimo',
      );
      expect(
        VoiceDictationCredentials.storageKeyFor(
          baseUrl: 'http://192.168.1.100:8000',
        ),
        'chat.fluffy.voice_dictation.stt_api_key.host_192.168.1.100',
      );
      expect(
        VoiceDictationCredentials.storageKeyFor(),
        'chat.fluffy.voice_dictation.stt_api_key',
      );
    });
  });
}
