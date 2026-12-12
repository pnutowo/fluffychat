// SPDX-FileCopyrightText: 2026 Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/l10n/l10n_en.dart';
import 'package:fluffychat/l10n/l10n_zh.dart';
import 'package:fluffychat/utils/client_download_content_extension.dart';
import 'package:fluffychat/utils/hermes_matrix_status.dart';
import 'package:fluffychat/utils/notifications/notification_avatar_extension.dart';
import 'package:fluffychat/utils/url_launcher.dart';
import 'package:fluffychat/widgets/grok_bot_engine.dart';
import 'package:fluffychat/widgets/grok_bot_indicator.dart';
import 'package:fluffychat/widgets/grok_widgets.dart';
import 'package:fluffychat/widgets/settings_switch_list_tile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
  });

  group('GrokBot 3D Engine & Avatar', () {
    test('all 13 shapes and 14 action states evaluate finite frames', () {
      for (final shape in GrokBotShape.values) {
        final sil = shape.toSilhouette();
        expect(sil.radii.length, GrokBotMath.profileSamples);
        for (final r in sil.radii) {
          expect(r.isFinite && r > 0, isTrue);
        }
        for (final action in GrokBotActionState.values) {
          final frame = GrokBotChoreographer.evaluateAction(
            action: action,
            progress: 0.45,
            baseSil: sil,
            eyeAnchorY: shape.eyeAnchorY,
            live: BotFaceMath.liveliness(3.2),
          );
          expect(frame.sil.radii.length, GrokBotMath.profileSamples);
          expect(frame.gaze.yaw.isFinite, isTrue);
        }
      }
    });

    testWidgets('GrokBotBlobAvatar animates and handles interactive taps', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: GrokBotBlobAvatar(
                width: 44,
                height: 36,
                animate: true,
                thinkingMode: true,
                thinkingMotion: GrokThinkingMotion.toolWorking,
                interactive: true,
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));
      await tester.tap(find.byType(GrokBotBlobAvatar));
      await tester.pump(const Duration(milliseconds: 250));
      expect(tester.takeException(), isNull);
    });
  });

  group('GrokThinkingStatusResolver', () {
    final l10nZh = L10nZh();
    final l10nEn = L10nEn();

    test('maps Hermes tool calls to semantic Chinese labels & motions', () {
      final single = GrokThinkingStatusResolver.resolveFromMatrixRuntime(
        l10n: l10nZh,
        runtime: const HermesMatrixRuntimeInfo(
          state: 'running',
          phase: 'tool',
          activeTools: [
            HermesMatrixActiveTool(toolCallId: '1', name: 'web_search'),
          ],
        ),
        elapsed: const Duration(seconds: 4),
        phraseTick: 0,
        isChinese: true,
      );
      expect(single.motion, GrokThinkingMotion.toolWorking);
      expect(single.label, '正在搜索网页资料');

      final multi = GrokThinkingStatusResolver.resolveFromMatrixRuntime(
        l10n: l10nZh,
        runtime: const HermesMatrixRuntimeInfo(
          state: 'running',
          phase: 'tool',
          activeTools: [
            HermesMatrixActiveTool(toolCallId: '1', name: 'read_file'),
            HermesMatrixActiveTool(toolCallId: '2', name: 'terminal'),
          ],
        ),
        elapsed: const Duration(seconds: 6),
        phraseTick: 0,
        isChinese: true,
      );
      expect(multi.motion, GrokThinkingMotion.toolWorking);
      expect(multi.label, '正在运行终端命令（2 项）');
    });

    test('resolves compressing, generating, queued and English fallback', () {
      final comp = GrokThinkingStatusResolver.resolveFromMatrixRuntime(
        l10n: l10nZh,
        runtime: const HermesMatrixRuntimeInfo(
          state: 'running',
          phase: 'compressing',
        ),
        elapsed: const Duration(seconds: 5),
        phraseTick: 0,
        isChinese: true,
      );
      expect(comp.motion, GrokThinkingMotion.synthesizing);
      expect(comp.label, contains('压缩'));

      final gen = GrokThinkingStatusResolver.resolveFromMatrixRuntime(
        l10n: l10nZh,
        runtime: const HermesMatrixRuntimeInfo(
          state: 'running',
          phase: 'generating',
        ),
        elapsed: const Duration(seconds: 5),
        phraseTick: 0,
        isChinese: true,
      );
      expect(gen.motion, GrokThinkingMotion.writing);

      final enTool = GrokThinkingStatusResolver.resolveFromMatrixRuntime(
        l10n: l10nEn,
        runtime: const HermesMatrixRuntimeInfo(
          state: 'running',
          phase: 'tool',
          activeTools: [
            HermesMatrixActiveTool(toolCallId: '1', name: 'terminal'),
          ],
        ),
        elapsed: const Duration(seconds: 3),
        phraseTick: 0,
        isChinese: false,
      );
      expect(enTool.label, contains('terminal'));

      // Elapsed tier thresholds: <30s regular thinking, 30-74s deep thinking,
      // >=75s long-duration reassurance.
      final regularAt20s = GrokThinkingStatusResolver.resolveFromMatrixRuntime(
        l10n: l10nZh,
        runtime: const HermesMatrixRuntimeInfo(
          state: 'running',
          phase: 'reasoning',
        ),
        elapsed: const Duration(seconds: 20),
        phraseTick: 0,
        isChinese: true,
      );
      expect(regularAt20s.label, '正在认真思考');

      final deepAt30s = GrokThinkingStatusResolver.resolveFromMatrixRuntime(
        l10n: l10nZh,
        runtime: const HermesMatrixRuntimeInfo(
          state: 'running',
          phase: 'reasoning',
        ),
        elapsed: const Duration(seconds: 30),
        phraseTick: 0,
        isChinese: true,
      );
      expect(deepAt30s.label, '这个问题有点深度，正在仔细推演');

      final longAt75s = GrokThinkingStatusResolver.resolveFromMatrixRuntime(
        l10n: l10nZh,
        runtime: const HermesMatrixRuntimeInfo(
          state: 'running',
          phase: 'reasoning',
        ),
        elapsed: const Duration(seconds: 75),
        phraseTick: 0,
        isChinese: true,
      );
      expect(longAt75s.motion, GrokThinkingMotion.toolWorking);
      expect(longAt75s.label, '任务步骤较多，仍在稳步推进');
    });

    testWidgets('GrokShimmerText renders cleanly', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: GrokShimmerText(
              text: '正在查阅相关文件 3s',
              baseColor: Colors.grey,
              highlightColor: Colors.white,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('正在查阅相关文件 3s'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('GrokShimmerText suffix ticks without crossfading main phrase', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: GrokShimmerText(
              text: '正在思考',
              suffix: '3s',
              baseColor: Colors.grey,
              highlightColor: Colors.white,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('正在思考'), findsOneWidget);
      expect(find.text('3s'), findsOneWidget);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: GrokShimmerText(
              text: '正在思考',
              suffix: '4s',
              baseColor: Colors.grey,
              highlightColor: Colors.white,
            ),
          ),
        ),
      );
      // Mid-transition frame: main phrase must stay at a single Text instance
      // (no outgoing fade-out duplicate in AnimatedSwitcher).
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.text('正在思考'), findsOneWidget);
      expect(find.text('4s'), findsOneWidget);
      expect(find.text('3s'), findsNothing);
    });
  });

  group('showGrokExternalLinkSheet', () {
    testWidgets('shows HTTP warning and returns true on Open tap', (
      tester,
    ) async {
      bool? result;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  result = await showGrokExternalLinkSheet(
                    context,
                    rawUrl: 'http://example.com/docs',
                    uri: Uri.parse('http://example.com/docs'),
                    displayName: '测试文档',
                  );
                },
                child: const Text('Trigger'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Trigger'));
      await tester.pumpAndSettle();

      expect(find.text('example.com · Unencrypted HTTP'), findsOneWidget);
      expect(find.text('测试文档'), findsOneWidget);
      expect(find.text('http://example.com/docs'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.open_in_new_rounded));
      await tester.pumpAndSettle();

      expect(result, isTrue);
      expect(tester.takeException(), isNull);
    });
  });

  group('Grok settings styling polish', () {
    testWidgets(
      'FluffyThemes.buildTheme applies Grok switches/sliders/buttons only in grok mode',
      (tester) async {
        late ThemeData grokTheme;
        late ThemeData classicTheme;

        await AppSettings.messageStyle.setItem('grok');
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) {
                grokTheme = FluffyThemes.buildTheme(context, Brightness.dark);
                return const SizedBox.shrink();
              },
            ),
          ),
        );

        expect(
          grokTheme.switchTheme.trackOutlineColor?.resolve(<WidgetState>{}),
          Colors.transparent,
        );
        expect(
          grokTheme.switchTheme.thumbColor?.resolve({WidgetState.selected}),
          Colors.white,
        );
        expect(grokTheme.sliderTheme.trackHeight, 4);
        expect(
          grokTheme.sliderTheme.inactiveTickMarkColor,
          Colors.transparent,
        );

        await AppSettings.messageStyle.setItem('classic');
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) {
                classicTheme = FluffyThemes.buildTheme(
                  context,
                  Brightness.dark,
                );
                return const SizedBox.shrink();
              },
            ),
          ),
        );

        expect(classicTheme.switchTheme.trackOutlineColor, isNull);
        expect(classicTheme.sliderTheme.trackHeight, isNull);
        await AppSettings.messageStyle.setItem('grok');
      },
    );

    testWidgets('GrokPage shows floating title and SettingsSwitchListTile toggles', (
      tester,
    ) async {
      await AppSettings.messageStyle.setItem('grok');
      await AppSettings.hermesRealtimeStatusEnabled.setItem(false);

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Theme(
              data: FluffyThemes.buildTheme(context, Brightness.dark),
              child: GrokPage(
                title: 'Hermes Settings',
                scrollBehindHeader: true,
                body: ListView(
                  padding: const EdgeInsets.only(
                    top: GrokStyle.floatingHeaderExtent,
                  ),
                  children: [
                    GrokColumn(
                      children: [
                        const GrokSection(title: 'Realtime'),
                        SettingsSwitchListTile.adaptive(
                          title: 'Live status',
                          subtitle: 'Show live phase updates',
                          setting: AppSettings.hermesRealtimeStatusEnabled,
                          defaultValue: false,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Hermes Settings'), findsOneWidget);
      expect(find.text('Live status'), findsOneWidget);
      expect(find.text('Show live phase updates'), findsOneWidget);

      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(AppSettings.hermesRealtimeStatusEnabled.value, isTrue);
      expect(tester.takeException(), isNull);
    });
  });

  group('High-res notification avatar rendering', () {
    Future<Uint8List> makeTestPng(int width, int height) async {
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      // Left/right margins red, center square green so we can verify center crop
      canvas.drawRect(
        ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
        ui.Paint()..color = const Color(0xFFFF0000),
      );
      final side = width < height ? width : height;
      final left = (width - side) / 2;
      final top = (height - side) / 2;
      canvas.drawRect(
        ui.Rect.fromLTWH(left, top, side.toDouble(), side.toDouble()),
        ui.Paint()..color = const Color(0xFF00CC44),
      );
      final pic = recorder.endRecording();
      final img = await pic.toImage(width, height);
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      pic.dispose();
      return data!.buffer.asUint8List();
    }

    test('renders crisp 256px circular PNG and 384px adaptive shortcut PNG', () async {
      expect(notificationAvatarDimension, 256);
      expect(notificationShortcutAvatarDimension, 384);

      final srcPng = await makeTestPng(320, 240);

      final circularBytes = await renderCircularAvatarPng(
        srcPng,
        notificationAvatarDimension,
      );
      final cCodec = await ui.instantiateImageCodec(circularBytes);
      final cImg = (await cCodec.getNextFrame()).image;
      expect(cImg.width, 256);
      expect(cImg.height, 256);
      final cRgba = await cImg.toByteData(format: ui.ImageByteFormat.rawRgba);
      // Corner (0,0) clipped transparent
      expect(cRgba!.getUint8(3), 0);
      // Center (128,128) opaque green from center square crop
      final centerOffset = (128 * 256 + 128) * 4;
      expect(cRgba.getUint8(centerOffset + 1), greaterThan(180));
      expect(cRgba.getUint8(centerOffset + 3), 255);
      cImg.dispose();
      cCodec.dispose();

      final adaptiveBytes = await renderAdaptiveShortcutIconPng(
        srcPng,
        notificationShortcutAvatarDimension,
      );
      final aCodec = await ui.instantiateImageCodec(adaptiveBytes);
      final aImg = (await aCodec.getNextFrame()).image;
      expect(aImg.width, 384);
      expect(aImg.height, 384);
      final aRgba = await aImg.toByteData(format: ui.ImageByteFormat.rawRgba);
      // Corner (0,0) must be opaque (no transparent corner gap in adaptive mask)
      expect(aRgba!.getUint8(3), 255);
      // Center (192,192) opaque green
      final aCenter = (192 * 384 + 192) * 4;
      expect(aRgba.getUint8(aCenter + 1), greaterThan(180));
      expect(aRgba.getUint8(aCenter + 3), 255);
      aImg.dispose();
      aCodec.dispose();
    });
  });
}
