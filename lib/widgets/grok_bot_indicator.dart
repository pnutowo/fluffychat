// SPDX-FileCopyrightText: 2026 Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/hermes_matrix_status.dart';
import 'package:fluffychat/widgets/grok_bot_engine.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// All 13 organic Grok Bot shapes supported by the 64-sample radial morphing engine.
enum GrokBotShape {
  pill('胶囊'),
  drop('水滴'),
  cloud('云朵'),
  squircle('方圆'),
  triangle('三角'),
  circle('圆球'),
  diamondStar('四角星'),
  clover('四叶草'),
  heart('爱心'),
  flower('花朵'),
  house('小屋'),
  starburst('星云'),
  hexagon('六边形');

  final String label;
  const GrokBotShape(this.label);

  /// 64-sample normalized radial silhouette for liquid shape morphing.
  BotSilhouette toSilhouette() {
    return switch (this) {
      GrokBotShape.circle => BotSilhouette(radii: BotShapeCatalog.circle),
      GrokBotShape.pill => BotSilhouette(
        radii: BotShapeCatalog.pill,
        rot: -0.14,
      ),
      GrokBotShape.drop => BotSilhouette(radii: BotShapeCatalog.drop),
      GrokBotShape.cloud => BotSilhouette(radii: BotShapeCatalog.cloud),
      GrokBotShape.squircle => BotSilhouette(
        radii: BotShapeCatalog.squircle,
        rot: -0.18,
      ),
      GrokBotShape.triangle => BotSilhouette(radii: BotShapeCatalog.triangle),
      GrokBotShape.diamondStar => BotSilhouette(
        radii: BotShapeCatalog.diamondStar,
      ),
      GrokBotShape.clover => BotSilhouette(
        radii: BotShapeCatalog.clover,
        rot: -0.12,
      ),
      GrokBotShape.heart => BotSilhouette(
        radii: BotShapeCatalog.heart,
        rot: -0.08,
      ),
      GrokBotShape.flower => BotSilhouette(radii: BotShapeCatalog.flower),
      GrokBotShape.house => BotSilhouette(radii: BotShapeCatalog.house),
      GrokBotShape.starburst => BotSilhouette(radii: BotShapeCatalog.starburst),
      GrokBotShape.hexagon => BotSilhouette(radii: BotShapeCatalog.hexagon),
    };
  }

  /// Vertical optical-mass center for 3D spherical eye projection.
  double get eyeAnchorY {
    return switch (this) {
      GrokBotShape.drop => 0.12,
      GrokBotShape.triangle => 0.09,
      GrokBotShape.heart => -0.02,
      GrokBotShape.cloud => 0.02,
      GrokBotShape.house => 0.04,
      _ => 0.0,
    };
  }
}

/// Motion profile used by [GrokBotBlobAvatar] while [thinkingMode] is active.
enum GrokThinkingMotion {
  curious,
  thinking,
  toolWorking,
  synthesizing,
  writing,
}

/// Resolves real-time, context-aware thinking labels and synced 3D avatar
/// motions from Hermes Matrix SSE runtime state and elapsed duration.
class GrokThinkingStatusResolver {
  const GrokThinkingStatusResolver._();

  static const List<String> _connectingPhrasesZh = [
    '正在理解你的问题',
    '收到，正在看你的需求',
    '正在快速理清重点',
    '马上开始处理',
  ];

  static const List<String> _thinkingPhrasesZh = [
    '正在认真思考',
    '正在梳理思路与细节',
    '正在推敲更准确的回答',
    '正在组织回复框架',
  ];

  static const List<String> _deepThinkingPhrasesZh = [
    '这个问题有点深度，正在仔细推演',
    '正在全面核对细节，马上就好',
    '仍在专注思考中，请再稍候片刻',
    '正在反复确认关键信息',
  ];

  static const List<String> _generatingPhrasesZh = [
    '正在持续输出',
    '正在为你写下回复',
    '正在组织剩余内容',
    '正在补充细节',
  ];

  static const List<String> _compressingPhrasesZh = [
    '正在压缩整理上下文',
    '正在提炼历史记忆以释放空间',
  ];

  /// Semantic Chinese label for a Hermes Agent tool call.
  static String semanticToolLabelZh(String rawToolName) {
    final lower = rawToolName.trim().toLowerCase();
    if (lower.isEmpty) return '正在调用工具';
    if (lower.contains('web_search') ||
        lower.contains('search_web') ||
        lower.contains('duckduckgo') ||
        lower.contains('tavily') ||
        lower.contains('perplexity') ||
        lower == 'search') {
      return '正在搜索网页资料';
    }
    if (lower.contains('web_extract') ||
        lower.contains('fetch') ||
        lower.contains('scrape') ||
        lower.contains('crawl') ||
        lower.contains('browser') ||
        lower.contains('navigate') ||
        lower.contains('playwright')) {
      return '正在浏览网页内容';
    }
    if (lower.contains('terminal') ||
        lower.contains('bash') ||
        lower.contains('shell') ||
        lower.contains('run_command') ||
        lower.contains('exec_cmd')) {
      return '正在运行终端命令';
    }
    if (lower.contains('execute_code') ||
        lower.contains('python') ||
        lower.contains('code_execution') ||
        lower.contains('sandbox') ||
        lower.contains('repl')) {
      return '正在执行代码分析';
    }
    if (lower.contains('read_file') ||
        lower.contains('view_file') ||
        lower.contains('list_dir') ||
        lower.contains('find_file') ||
        lower.contains('search_file') ||
        lower.contains('grep') ||
        lower.contains('ripgrep')) {
      return '正在查阅相关文件';
    }
    if (lower.contains('write_file') ||
        lower.contains('edit_file') ||
        lower.contains('patch') ||
        lower.contains('replace')) {
      return '正在修改文件内容';
    }
    if (lower.contains('memory') ||
        lower.contains('recall') ||
        lower.contains('session_search')) {
      return '正在检索长期记忆';
    }
    if (lower.contains('skill')) {
      return '正在查阅技能说明';
    }
    if (lower.contains('generate_image') || lower.contains('image_gen')) {
      return '正在绘制图像';
    }
    if (lower.contains('vision') ||
        lower.contains('image') ||
        lower.contains('screenshot')) {
      return '正在查看图像内容';
    }
    if (lower.contains('tts') ||
        lower.contains('audio') ||
        lower.contains('transcribe') ||
        lower.contains('voice')) {
      return '正在处理语音内容';
    }
    if (lower.contains('cron') ||
        lower.contains('schedule') ||
        lower.contains('reminder')) {
      return '正在处理定时任务';
    }
    if (lower.contains('delegate') ||
        lower.contains('subagent') ||
        lower.contains('spawn')) {
      return '正在协同子任务处理';
    }
    return '正在调用 $rawToolName';
  }

  /// Resolves the best motion + display label from Hermes's Matrix status
  /// runtime snapshot (or falls back gracefully when only typing is present).
  static ({GrokThinkingMotion motion, String label}) resolveFromMatrixRuntime({
    required L10n l10n,
    required HermesMatrixRuntimeInfo? runtime,
    required Duration elapsed,
    required int phraseTick,
    required bool isChinese,
    String? fallbackText,
  }) {
    if (runtime != null && runtime.isQueued) {
      final count = runtime.queueDepth > 0 ? runtime.queueDepth : 1;
      return (
        motion: GrokThinkingMotion.curious,
        label: l10n.hermesStatusQueued(count),
      );
    }

    if (runtime != null && runtime.isRunning) {
      if (runtime.activeTools.isNotEmpty) {
        final primary = runtime.activeTools.last.name;
        final count = runtime.activeTools.length;
        if (isChinese) {
          final base = semanticToolLabelZh(primary);
          final suffix = count > 1 ? '（$count 项）' : '';
          return (
            motion: GrokThinkingMotion.toolWorking,
            label: '$base$suffix',
          );
        }
        final extra = count - 1;
        return (
          motion: GrokThinkingMotion.toolWorking,
          label: extra > 0
              ? '${l10n.hermesStatusPhaseTool}: $primary +$extra'
              : '${l10n.hermesStatusPhaseTool}: $primary',
        );
      }

      switch (runtime.phase) {
        case 'tool':
          return (
            motion: GrokThinkingMotion.toolWorking,
            label: isChinese ? '正在调用工具处理' : l10n.hermesStatusPhaseTool,
          );
        case 'generating':
          return (
            motion: GrokThinkingMotion.writing,
            label: isChinese
                ? _pick(_generatingPhrasesZh, phraseTick)
                : l10n.hermesStatusPhaseGenerating,
          );
        case 'compressing':
          return (
            motion: GrokThinkingMotion.synthesizing,
            label: isChinese
                ? _pick(_compressingPhrasesZh, phraseTick)
                : l10n.hermesStatusPhaseCompressing,
          );
        case 'preparing':
          return (
            motion: GrokThinkingMotion.curious,
            label: isChinese
                ? _pick(_connectingPhrasesZh, phraseTick)
                : l10n.hermesStatusPhasePreparing,
          );
        case 'waiting_approval':
          return (
            motion: GrokThinkingMotion.curious,
            label: l10n.hermesStatusPhaseWaitingApproval,
          );
        case 'waiting_user':
          return (
            motion: GrokThinkingMotion.curious,
            label: l10n.hermesStatusPhaseWaitingUser,
          );
        case 'retry_backoff':
          return (
            motion: GrokThinkingMotion.synthesizing,
            label: l10n.hermesStatusPhaseRetry,
          );
        case 'reasoning':
        case 'waiting_model':
        default:
          break;
      }
    }

    if (!isChinese) {
      final nonZh = fallbackText?.trim();
      return (
        motion: elapsed.inSeconds >= 75
            ? GrokThinkingMotion.toolWorking
            : (elapsed.inMilliseconds < 2800
                  ? GrokThinkingMotion.curious
                  : GrokThinkingMotion.thinking),
        label: (nonZh != null && nonZh.isNotEmpty)
            ? nonZh
            : l10n.hermesStatusPhaseReasoning,
      );
    }

    final sec = elapsed.inSeconds;
    if (sec >= 75) {
      return (
        motion: GrokThinkingMotion.toolWorking,
        label: _pick(const [
          '任务步骤较多，仍在稳步推进',
          '仍在后台认真处理中，请稍候',
          '内容较复杂，正在收尾整理',
        ], phraseTick),
      );
    }
    if (sec >= 30) {
      return (
        motion: GrokThinkingMotion.thinking,
        label: _pick(_deepThinkingPhrasesZh, phraseTick),
      );
    }
    if (elapsed.inMilliseconds < 2800) {
      return (
        motion: GrokThinkingMotion.curious,
        label: _pick(_connectingPhrasesZh, phraseTick),
      );
    }
    return (
      motion: GrokThinkingMotion.thinking,
      label: _pick(_thinkingPhrasesZh, phraseTick),
    );
  }

  static String _pick(List<String> pool, int tick) =>
      pool[tick.abs() % pool.length];
}

/// Grok Bot organic 3D avatar with 64-sample radial liquid morphing,
/// 3D spherical eye projection (`yaw/pitch/roll` tangent foreshortening),
/// true cutout mask-hole eyes, prime-period liveliness, and multi-state
/// choreography (3D depth-sorted rainbow orbit rings, 3-dot thinking morph,
/// wide-dash wink, eager wide eyes, blue notification notch, comet ribbons,
/// spiral burst, joyful `^ ^` squish, and calibrated expressions).
class GrokBotBlobAvatar extends StatefulWidget {
  final double width;
  final double height;
  final bool animate;
  final bool thinkingMode;
  final GrokThinkingMotion thinkingMotion;
  final bool happyEyes;
  final bool interactive;
  final bool reactOnChange;
  final Color? selectedOutlineColor;
  final Color? color;
  final GrokBotShape shape;
  final GrokBotActionState? previewAction;
  final double previewProgress;

  const GrokBotBlobAvatar({
    super.key,
    this.width = 28,
    this.height = 18,
    this.animate = false,
    this.thinkingMode = false,
    this.thinkingMotion = GrokThinkingMotion.thinking,
    this.happyEyes = false,
    this.interactive = false,
    this.reactOnChange = false,
    this.selectedOutlineColor,
    this.color,
    this.shape = GrokBotShape.pill,
    this.previewAction,
    this.previewProgress = 0.5,
  });

  @override
  State<GrokBotBlobAvatar> createState() => _GrokBotBlobAvatarState();
}

class _GrokBotBlobAvatarState extends State<GrokBotBlobAvatar>
    with TickerProviderStateMixin {
  static const List<GrokBotActionState> _tapCycle = [
    GrokBotActionState.happySquish,
    GrokBotActionState.swirl,
    GrokBotActionState.wink,
    GrokBotActionState.wide,
    GrokBotActionState.notify,
    GrokBotActionState.thinkingDots,
    GrokBotActionState.orbit,
    GrokBotActionState.comet,
    GrokBotActionState.burst,
    GrokBotActionState.curious,
    GrokBotActionState.proud,
    GrokBotActionState.surprised,
  ];

  static const double _idlePeriodSec = 38.0;
  static const List<(double start, GrokBotActionState action)> _idleSchedule = [
    (2.6, GrokBotActionState.wink),
    (6.8, GrokBotActionState.happySquish),
    (10.8, GrokBotActionState.curious),
    (15.2, GrokBotActionState.swirl),
    (19.8, GrokBotActionState.wide),
    (24.2, GrokBotActionState.notify),
    (29.0, GrokBotActionState.proud),
    (33.2, GrokBotActionState.orbit),
  ];

  late final AnimationController _clockCtrl;
  late final AnimationController _reactionCtrl;
  late final AnimationController _morphCtrl;

  late BotSilhouette _fromSil;
  late double _fromAnchorY;
  late double _phaseOffsetSec;

  GrokBotActionState _reactionAction = GrokBotActionState.happySquish;
  int _tapCursor = 0;

  @override
  void initState() {
    super.initState();
    _fromSil = widget.shape.toSilhouette();
    _fromAnchorY = widget.shape.eyeAnchorY;
    _phaseOffsetSec = (widget.shape.index * 3.7) % _idlePeriodSec;

    _clockCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 600),
    );
    _reactionCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    _morphCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
      value: 1.0,
    );

    if (widget.animate) {
      _clockCtrl.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant GrokBotBlobAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.animate && !_clockCtrl.isAnimating) {
      _clockCtrl.repeat();
    } else if (!widget.animate && _clockCtrl.isAnimating) {
      _clockCtrl.stop();
      _clockCtrl.value = 0;
    }

    if (widget.shape != oldWidget.shape) {
      _fromSil = _currentBaseSilhouette(oldWidget.shape);
      _fromAnchorY = _currentBaseAnchorY(oldWidget.shape);
      _morphCtrl.forward(from: 0.0);
      if (widget.reactOnChange) {
        _triggerReaction(
          action: GrokBotActionState.happySquish,
          haptic: false,
        );
      }
    } else if (widget.reactOnChange && widget.color != oldWidget.color) {
      _triggerReaction(action: GrokBotActionState.swirl, haptic: false);
    }
  }

  @override
  void dispose() {
    _clockCtrl.dispose();
    _reactionCtrl.dispose();
    _morphCtrl.dispose();
    super.dispose();
  }

  BotSilhouette _currentBaseSilhouette([GrokBotShape? shapeOverride]) {
    final target = (shapeOverride ?? widget.shape).toSilhouette();
    if (!_morphCtrl.isAnimating && _morphCtrl.value >= 1.0) {
      return target;
    }
    final t = GrokBotMath.easeOutCubic(_morphCtrl.value);
    return BotSilhouette.blend(_fromSil, target, t);
  }

  double _currentBaseAnchorY([GrokBotShape? shapeOverride]) {
    final target = (shapeOverride ?? widget.shape).eyeAnchorY;
    if (!_morphCtrl.isAnimating && _morphCtrl.value >= 1.0) {
      return target;
    }
    final t = GrokBotMath.easeOutCubic(_morphCtrl.value);
    return GrokBotMath.lerp(_fromAnchorY, target, t);
  }

  void _triggerReaction({GrokBotActionState? action, bool haptic = true}) {
    if (haptic) HapticFeedback.lightImpact();
    _reactionAction = action ?? _tapCycle[_tapCursor++ % _tapCycle.length];
    final ms = (GrokBotChoreographer.durationSeconds(_reactionAction) * 1000)
        .round();
    _reactionCtrl.duration = Duration(milliseconds: ms);
    _reactionCtrl.forward(from: 0.0);
  }

  BotFrame _computeFrame() {
    final baseSil = _currentBaseSilhouette();
    final anchorY = _currentBaseAnchorY();
    final elapsedSec = _clockCtrl.value * 600.0 + _phaseOffsetSec;

    if (widget.previewAction != null) {
      return GrokBotChoreographer.evaluateAction(
        action: widget.previewAction!,
        progress: widget.previewProgress,
        baseSil: baseSil,
        eyeAnchorY: anchorY,
        live: BotLiveliness.still,
      );
    }

    if (_reactionCtrl.isAnimating) {
      return GrokBotChoreographer.evaluateAction(
        action: _reactionAction,
        progress: _reactionCtrl.value,
        baseSil: baseSil,
        eyeAnchorY: anchorY,
        live: BotLiveliness.still,
      );
    }

    if (!widget.animate) {
      return GrokBotChoreographer.evaluateIdle(
        baseSil: baseSil,
        eyeAnchorY: anchorY,
        live: BotLiveliness.still,
        happyEyes: widget.happyEyes,
      );
    }

    final live = BotFaceMath.liveliness(elapsedSec);

    if (widget.thinkingMode) {
      switch (widget.thinkingMotion) {
        case GrokThinkingMotion.writing:
          final bob = math.sin(elapsedSec * math.pi * 2.2);
          final glance = math.sin(elapsedSec * math.pi * 0.9);
          return BotFrame(
            sil: baseSil.copyWith(
              sx: baseSil.sx * (1.0 + 0.035 * bob),
              sy: baseSil.sy * (1.0 - 0.03 * bob),
              rot: baseSil.rot + 0.035 * glance,
            ),
            offY: -0.025 * bob.abs(),
            gaze: BotHeadGaze(
              yaw: 4.0 + glance * 10.0,
              pitch: 6.0 + bob * 5.0,
              roll: -3.0 + glance * 3.0,
            ),
            lid: live.lid,
            eyeAnchorY: anchorY,
          );

        case GrokThinkingMotion.curious:
          final scan = math.sin(elapsedSec * math.pi * 1.5);
          final hop = math.sin(elapsedSec * math.pi * 2.6);
          return BotFrame(
            sil: baseSil.copyWith(
              sx: baseSil.sx * (1.0 + 0.045 * hop),
              sy: baseSil.sy * (1.0 - 0.04 * hop),
              rot: baseSil.rot + 0.07 * scan,
            ),
            offY: -0.035 * hop.abs(),
            gaze: BotHeadGaze(
              yaw: 4.0 + scan * 22.0,
              pitch: 8.0 + hop * 9.0,
              roll: -5.0 + scan * 7.0,
            ),
            lid: live.lid,
            eyeAnchorY: anchorY,
          );

        case GrokThinkingMotion.toolWorking:
          const cycleSec = 3.2;
          final local = elapsedSec % cycleSec;
          if (local < 2.0) {
            return GrokBotChoreographer.evaluateAction(
              action: GrokBotActionState.swirl,
              progress: local / 2.0,
              baseSil: baseSil,
              eyeAnchorY: anchorY,
              live: live,
            );
          }
          final scan = math.sin(local * math.pi * 2.0);
          return BotFrame(
            sil: baseSil.copyWith(rot: baseSil.rot + 0.06 * scan),
            gaze: BotHeadGaze(
              yaw: 4.0 + scan * 20.0,
              pitch: 6.0,
              roll: -4.0 + scan * 5.0,
            ),
            lid: live.lid,
            eyeAnchorY: anchorY,
          );

        case GrokThinkingMotion.synthesizing:
          const cycleSec = 4.4;
          final local = elapsedSec % cycleSec;
          if (local < 1.8) {
            return GrokBotChoreographer.evaluateAction(
              action: GrokBotActionState.swirl,
              progress: local / 1.8,
              baseSil: baseSil,
              eyeAnchorY: anchorY,
              live: live,
            );
          }
          final pulse = math.sin(local * math.pi * 1.8);
          return BotFrame(
            sil: baseSil.copyWith(
              sx: baseSil.sx * (1.0 + 0.04 * pulse),
              sy: baseSil.sy * (1.0 - 0.035 * pulse),
            ),
            gaze: BotHeadGaze(
              yaw: 5.0 + pulse * 14.0,
              pitch: 8.0 + pulse * 6.0,
              roll: -3.0,
            ),
            lid: live.lid,
            eyeAnchorY: anchorY,
          );

        case GrokThinkingMotion.thinking:
          const cycleSec = 7.4;
          final local = elapsedSec % cycleSec;
          if (local >= 2.2 && local < 4.7) {
            return GrokBotChoreographer.evaluateAction(
              action: GrokBotActionState.thinkingDots,
              progress: (local - 2.2) / 2.5,
              baseSil: baseSil,
              eyeAnchorY: anchorY,
              live: live,
            );
          }
          if (local >= 5.1 && local < 6.85) {
            return GrokBotChoreographer.evaluateAction(
              action: GrokBotActionState.swirl,
              progress: (local - 5.1) / 1.75,
              baseSil: baseSil,
              eyeAnchorY: anchorY,
              live: live,
            );
          }
          final scan = math.sin(local * math.pi * 1.4);
          final hop = math.sin(local * math.pi * 2.8);
          return BotFrame(
            sil: baseSil.copyWith(
              sx: baseSil.sx * (1.0 + 0.05 * hop),
              sy: baseSil.sy * (1.0 - 0.04 * hop),
              rot: baseSil.rot + 0.06 * scan,
            ),
            offY: -0.04 * hop.abs(),
            gaze: BotHeadGaze(
              yaw: 4.0 + scan * 22.0,
              pitch: 6.0 + hop * 9.0,
              roll: -4.0 + scan * 6.0,
            ),
            lid: live.lid,
            eyeAnchorY: anchorY,
          );
      }
    }

    final cycleT = elapsedSec % _idlePeriodSec;
    for (final (start, action) in _idleSchedule) {
      final dur = GrokBotChoreographer.durationSeconds(action);
      if (cycleT >= start && cycleT < start + dur) {
        return GrokBotChoreographer.evaluateAction(
          action: action,
          progress: (cycleT - start) / dur,
          baseSil: baseSil,
          eyeAnchorY: anchorY,
          live: live,
        );
      }
    }

    return GrokBotChoreographer.evaluateIdle(
      baseSil: baseSil,
      eyeAnchorY: anchorY,
      live: live,
      happyEyes: widget.happyEyes,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final defaultBlobColor = isDark
        ? const Color(0xFF15C3A2)
        : const Color(0xFF0E947A);
    final blobColor = widget.color ?? defaultBlobColor;
    final bgColor = theme.scaffoldBackgroundColor;

    final painted = AnimatedBuilder(
      animation: Listenable.merge([_clockCtrl, _reactionCtrl, _morphCtrl]),
      builder: (_, _) => CustomPaint(
        size: Size(widget.width, widget.height),
        painter: _GrokBotPainter(
          color: blobColor,
          frame: _computeFrame(),
          isDark: isDark,
          backgroundColor: bgColor,
          selectedOutlineColor: widget.selectedOutlineColor,
        ),
      ),
    );

    if (!widget.interactive) return painted;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _triggerReaction(),
      child: painted,
    );
  }
}

class _GrokBotPainter extends CustomPainter {
  final Color color;
  final BotFrame frame;
  final bool isDark;
  final Color backgroundColor;
  final Color? selectedOutlineColor;

  const _GrokBotPainter({
    required this.color,
    required this.frame,
    required this.isDark,
    required this.backgroundColor,
    this.selectedOutlineColor,
  });

  void _paintArcHalf(Canvas canvas, BotArcPath arc, Path halfPath) {
    if (arc.opacity <= 0.01) return;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = arc.strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          for (final c in arc.colors)
            c.withValues(alpha: GrokBotMath.clamp01(arc.opacity)),
        ],
      ).createShader(Rect.fromPoints(arc.gradStart, arc.gradEnd));
    canvas.drawPath(halfPath, paint);
  }

  void _paintDots(
    Canvas canvas,
    List<BotDotDecor> dots,
    Offset origin,
    double scale,
  ) {
    for (final d in dots) {
      if (d.opacity <= 0.01) continue;
      final baseCol = d.color ?? color;
      final mixed = d.depth < 0.99
          ? Color.lerp(backgroundColor, baseCol, d.depth) ?? baseCol
          : baseCol;
      final paint = Paint()
        ..color = mixed.withValues(alpha: GrokBotMath.clamp01(d.opacity));
      final cx = origin.dx + d.x * scale;
      final cy = origin.dy + d.y * scale;
      if (d.polygon != null && d.polygon!.length >= 3) {
        canvas.save();
        canvas.translate(cx, cy);
        canvas.rotate(d.rotRad);
        final path = Path()
          ..moveTo(d.polygon![0].dx * scale, d.polygon![0].dy * scale);
        for (var i = 1; i < d.polygon!.length; i++) {
          path.lineTo(d.polygon![i].dx * scale, d.polygon![i].dy * scale);
        }
        path.close();
        canvas.drawPath(path, paint);
        canvas.restore();
      } else {
        canvas.drawCircle(Offset(cx, cy), d.r * scale, paint);
      }
    }
  }

  void _paintEye(
    Canvas canvas, {
    required BotEyePose pose,
    required BotEyeCfg cfg,
    required Offset bodyOrigin,
    required double scale,
    required double eyeAlpha,
    required double lid,
    required bool punchCutout,
    required Color? opaqueEyeFill,
  }) {
    if (pose.depth <= 0.02 || eyeAlpha <= 0.01) return;

    var ux = pose.x / scale;
    var uy = (pose.y / scale) + frame.eyeAnchorY;
    final dist = math.sqrt(ux * ux + uy * uy);
    if (dist > 1e-4) {
      final angle = math.atan2(uy, ux) - frame.sil.rot;
      final edgeR = BotSilhouette.radiusAtAngle(frame.sil.radii, angle);
      final maxDist = math.max(0.26, edgeR * 0.72);
      if (dist > maxDist) {
        final pull = maxDist / dist;
        ux *= pull;
        uy *= pull;
      }
    }

    final tx = bodyOrigin.dx + (ux * frame.sil.sx + frame.sil.cx) * scale;
    final ty = bodyOrigin.dy + (uy * frame.sil.sy + frame.sil.cy) * scale;
    final bs = BotFaceMath.blinkScale(lid * cfg.open);
    final smallBoost = scale < 13.0 ? 1.15 : 1.0;

    final eyePaint = Paint();
    if (punchCutout && opaqueEyeFill == null) {
      eyePaint
        ..blendMode = BlendMode.dstOut
        ..color = Color.fromRGBO(0, 0, 0, GrokBotMath.clamp01(eyeAlpha));
    } else {
      final fill = opaqueEyeFill ?? const Color(0xFF141518);
      eyePaint
        ..blendMode = BlendMode.srcATop
        ..color = fill.withValues(alpha: GrokBotMath.clamp01(eyeAlpha));
    }

    canvas.save();

    if (cfg.happyArc) {
      canvas.translate(tx, ty);
      canvas.rotate((frame.gaze.roll + cfg.tilt) * math.pi / 180.0);
      final arcW = math.max(scale * 0.34 * smallBoost, 2.2);
      final arcH = math.max(scale * 0.30 * smallBoost, 2.0);
      eyePaint
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(scale * 0.145 * smallBoost, 1.4)
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        Rect.fromCenter(
          center: Offset(0, arcH * 0.22),
          width: arcW,
          height: arcH,
        ),
        math.pi * 1.08,
        math.pi * 0.84,
        false,
        eyePaint,
      );
      canvas.restore();
      return;
    }

    final matrix = Float64List.fromList([
      pose.a, pose.b * bs, 0, 0,
      pose.c, pose.d * bs, 0, 0,
      0, 0, 1, 0,
      tx, ty, 0, 1,
    ]);
    canvas.transform(matrix);
    if (cfg.tilt.abs() > 0.01) {
      canvas.rotate(cfg.tilt * math.pi / 180.0);
    }

    final ew = math.max(cfg.w * scale * smallBoost, 1.2);
    final eh = math.max(cfg.h * scale * smallBoost, 1.2);
    final radius = math.min(ew, eh) * 0.5;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: ew, height: eh),
        Radius.circular(radius),
      ),
      eyePaint,
    );
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final center = Offset(w * 0.5, h * 0.5);
    final scale = math.min(w, h) * 0.43;
    final bodyOrigin = Offset(
      center.dx + frame.offX * scale,
      center.dy + frame.offY * scale,
    );

    final bodyPath = frame.sil.toClosedPath(bodyOrigin, scale);

    if (selectedOutlineColor != null) {
      canvas.save();
      canvas.translate(bodyOrigin.dx, bodyOrigin.dy);
      canvas.scale(1.20, 1.20);
      canvas.translate(-bodyOrigin.dx, -bodyOrigin.dy);
      canvas.drawPath(
        bodyPath,
        Paint()
          ..color = selectedOutlineColor!
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.65
          ..strokeJoin = StrokeJoin.round,
      );
      canvas.restore();
    }

    final projectedArcs = frame.arcs.isEmpty
        ? const <BotArcPath>[]
        : [
            for (final spec in frame.arcs)
              if (spec.opacity > 0.01)
                BotDecorCatalog.projectArc(spec, bodyOrigin, scale),
          ];

    for (final arc in projectedArcs) {
      _paintArcHalf(canvas, arc, arc.back);
    }

    if (frame.dotsBehind && frame.dots.isNotEmpty) {
      _paintDots(canvas, frame.dots, bodyOrigin, scale);
    }

    final layerBounds = Rect.fromCenter(
      center: bodyOrigin,
      width: math.max(w, h) * 1.9,
      height: math.max(w, h) * 1.9,
    );
    canvas.saveLayer(layerBounds, Paint());

    final bodyPaint = Paint();
    if (scale >= 22.0) {
      final hi = Color.lerp(color, Colors.white, 0.09)!;
      final lo = Color.lerp(color, Colors.black, 0.07)!;
      bodyPaint.shader = RadialGradient(
        center: const Alignment(-0.35, -0.45),
        radius: 1.2,
        colors: [hi, color, lo],
        stops: const [0.0, 0.62, 1.0],
      ).createShader(Rect.fromCircle(center: bodyOrigin, radius: scale * 1.2));
    } else {
      bodyPaint.color = color;
    }
    canvas.drawPath(bodyPath, bodyPaint);

    final notif = frame.notif;
    if (notif != null && notif.notchR > 0.01 && notif.opacity > 0.01) {
      canvas.drawCircle(
        Offset(
          bodyOrigin.dx + notif.x * scale,
          bodyOrigin.dy + notif.y * scale,
        ),
        notif.notchR * scale,
        Paint()
          ..blendMode = BlendMode.dstOut
          ..color = Color.fromRGBO(0, 0, 0, GrokBotMath.clamp01(notif.opacity)),
      );
    }

    final hasBehindDecor =
        projectedArcs.isNotEmpty || (frame.dotsBehind && frame.dots.isNotEmpty);
    final punchCutout = isDark || color.computeLuminance() < 0.25;
    final Color? opaqueEyeFill = hasBehindDecor
        ? (punchCutout ? backgroundColor : const Color(0xFF141518))
        : null;

    if (frame.eyeAlpha > 0.01) {
      final (leftPose, rightPose) = BotFaceMath.eyePoses(
        frame.gaze,
        scale,
        split: frame.split,
      );
      _paintEye(
        canvas,
        pose: leftPose,
        cfg: frame.leftEye,
        bodyOrigin: bodyOrigin,
        scale: scale,
        eyeAlpha: frame.eyeAlpha,
        lid: frame.lid,
        punchCutout: punchCutout,
        opaqueEyeFill: opaqueEyeFill,
      );
      _paintEye(
        canvas,
        pose: rightPose,
        cfg: frame.rightEye,
        bodyOrigin: bodyOrigin,
        scale: scale,
        eyeAlpha: frame.eyeAlpha,
        lid: frame.lid,
        punchCutout: punchCutout,
        opaqueEyeFill: opaqueEyeFill,
      );
    }

    canvas.restore();

    if (!frame.dotsBehind && frame.dots.isNotEmpty) {
      _paintDots(canvas, frame.dots, bodyOrigin, scale);
    }

    if (notif != null && notif.r > 0.01 && notif.opacity > 0.01) {
      canvas.drawCircle(
        Offset(
          bodyOrigin.dx + notif.x * scale,
          bodyOrigin.dy + notif.y * scale,
        ),
        notif.r * scale,
        Paint()
          ..color = BotDecorCatalog.notifBlue.withValues(
            alpha: GrokBotMath.clamp01(notif.opacity),
          ),
      );
    }

    for (final arc in projectedArcs) {
      _paintArcHalf(canvas, arc, arc.front);
    }
  }

  @override
  bool shouldRepaint(covariant _GrokBotPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.isDark != isDark ||
      oldDelegate.backgroundColor != backgroundColor ||
      oldDelegate.selectedOutlineColor != selectedOutlineColor ||
      oldDelegate.frame != frame;
}

/// Horizontal sweeping shimmer text for Grok-style live Hermes thinking status.
class GrokShimmerText extends StatefulWidget {
  final String text;

  /// Optional ticking suffix (such as an elapsed duration `3s`) rendered next
  /// to [text] inside the same shimmer sweep without triggering the phrase
  /// crossfade animation every second.
  final String? suffix;
  final TextStyle? style;
  final Color baseColor;
  final Color highlightColor;

  const GrokShimmerText({
    super.key,
    required this.text,
    this.suffix,
    this.style,
    required this.baseColor,
    required this.highlightColor,
  });

  @override
  State<GrokShimmerText> createState() => _GrokShimmerTextState();
}

class _GrokShimmerTextState extends State<GrokShimmerText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _shimmerCtrl;

  @override
  void initState() {
    super.initState();
    _shimmerCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat();
  }

  @override
  void dispose() {
    _shimmerCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fontSize = widget.style?.fontSize ?? 14.5;
    final textStyle = (widget.style ?? const TextStyle()).copyWith(
      color: Colors.white,
      fontSize: fontSize,
      height: 1.25,
    );
    final strutStyle = StrutStyle(
      fontSize: fontSize,
      height: 1.25,
      forceStrutHeight: true,
    );
    const heightBehavior = TextHeightBehavior(
      applyHeightToFirstAscent: false,
      applyHeightToLastDescent: false,
      leadingDistribution: TextLeadingDistribution.even,
    );
    final suffix = widget.suffix;
    final phrase = AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      layoutBuilder: (currentChild, previousChildren) => Stack(
        alignment: AlignmentDirectional.centerStart,
        children: [...previousChildren, ?currentChild],
      ),
      child: Text(
        widget.text,
        key: ValueKey(widget.text),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: textStyle,
        strutStyle: strutStyle,
        textHeightBehavior: heightBehavior,
      ),
    );
    final content = suffix != null && suffix.isNotEmpty
        ? Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Flexible(child: phrase),
              const SizedBox(width: 6),
              Text(
                suffix,
                maxLines: 1,
                style: textStyle.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
                strutStyle: strutStyle,
                textHeightBehavior: heightBehavior,
              ),
            ],
          )
        : phrase;

    return AnimatedBuilder(
      animation: _shimmerCtrl,
      builder: (_, child) {
        final slide = -0.6 + (_shimmerCtrl.value * 2.2);
        return ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (bounds) => LinearGradient(
            begin: Alignment(slide - 0.5, 0),
            end: Alignment(slide + 0.5, 0),
            colors: [
              widget.baseColor,
              widget.highlightColor,
              widget.baseColor,
            ],
            stops: const [0.0, 0.5, 1.0],
          ).createShader(bounds),
          child: child,
        );
      },
      child: content,
    );
  }
}
