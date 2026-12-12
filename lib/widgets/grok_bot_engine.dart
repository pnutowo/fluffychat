// SPDX-FileCopyrightText: 2026 Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math' as math;
import 'dart:ui' show Color, Offset, Path;

/// Pure-Dart math & animation engine for the Grok Bot organic avatar.
///
/// Architectural credit: 3D spherical eye projection, 64-sample radial-profile
/// liquid morphing, prime-period liveliness noise, and orthographic 3D
/// depth-sorted orbit arcs are inspired by the MIT-licensed open-source
/// recreation `jeremy-prt/bloub`, extended with all 13 Grok Bot customizer
/// shapes and Android Grok Bot's joyful `^ ^` squish reaction.
class GrokBotMath {
  const GrokBotMath._();

  static const double tau = math.pi * 2;
  static const int profileSamples = 64;

  static final List<double> angles = List<double>.unmodifiable(
    List<double>.generate(
      profileSamples,
      (i) => (i / profileSamples) * tau,
    ),
  );
  static final List<double> cosTable = List<double>.unmodifiable(
    angles.map(math.cos),
  );
  static final List<double> sinTable = List<double>.unmodifiable(
    angles.map(math.sin),
  );

  static double clamp01(double v) => v < 0 ? 0 : (v > 1 ? 1 : v);

  static double lerp(double a, double b, double t) => a + (b - a) * t;

  static double easeOutCubic(double t) {
    final u = 1.0 - clamp01(t);
    return 1.0 - u * u * u;
  }

  static double easeInOutCubic(double t) {
    final c = clamp01(t);
    if (c < 0.5) return 4 * c * c * c;
    final u = -2 * c + 2;
    return 1.0 - (u * u * u) / 2.0;
  }

  static double easeOutQuint(double t) {
    final u = 1.0 - clamp01(t);
    return 1.0 - u * u * u * u * u;
  }

  /// Seamless periodic 1D noise for non-repeating prime-period gaze drift.
  static double loopNoise(double t, double period, [double seed = 0]) {
    final p = (t / period) * tau;
    return 0.55 * math.sin(p + seed) +
        0.30 * math.sin(2 * p + seed * 1.7 + 1.1) +
        0.15 * math.sin(3 * p + seed * 2.3 + 2.4);
  }

  /// Deterministic Mulberry32 PRNG for reproducible blink/ring/particle layouts.
  static double Function() createRng(int seed) {
    var a = seed & 0xFFFFFFFF;
    return () {
      a = (a + 0x6D2B79F5) & 0xFFFFFFFF;
      var t = _imul(a ^ (a >>> 15), 1 | a);
      t = (t + _imul(t ^ (t >>> 7), 61 | t)) ^ t;
      return ((t ^ (t >>> 14)) & 0xFFFFFFFF) / 4294967296.0;
    };
  }

  static int _imul(int a, int b) {
    final aHi = (a >>> 16) & 0xFFFF;
    final aLo = a & 0xFFFF;
    final bHi = (b >>> 16) & 0xFFFF;
    final bLo = b & 0xFFFF;
    return ((aLo * bLo) + (((aHi * bLo + aLo * bHi) & 0xFFFF) << 16)) &
        0xFFFFFFFF;
  }

  /// Constant-lightness HSL rainbow wheel color (matches Grok Bot orbit rings).
  static Color wheelColor(double hue, {double s = 0.58, double l = 0.62}) {
    final h = ((hue % 360) + 360) % 360;
    final c = (1 - (2 * l - 1).abs()) * s;
    final x = c * (1 - (((h / 60) % 2) - 1).abs());
    final m = l - c / 2;
    final (r, g, b) = switch (h) {
      < 60 => (c, x, 0.0),
      < 120 => (x, c, 0.0),
      < 180 => (0.0, c, x),
      < 240 => (0.0, x, c),
      < 300 => (x, 0.0, c),
      _ => (c, 0.0, x),
    };
    return Color.fromARGB(
      255,
      ((r + m) * 255).round().clamp(0, 255),
      ((g + m) * 255).round().clamp(0, 255),
      ((b + m) * 255).round().clamp(0, 255),
    );
  }
}

/// 64-sample radial profile `r(theta)` plus affine pose.
class BotSilhouette {
  final List<double> radii;
  final double rot; // radians
  final double cx; // unit-radius coordinates
  final double cy;
  final double sx;
  final double sy;

  const BotSilhouette({
    required this.radii,
    this.rot = 0,
    this.cx = 0,
    this.cy = 0,
    this.sx = 1,
    this.sy = 1,
  });

  static BotSilhouette circle(
    double radius, {
    double rot = 0,
    double cx = 0,
    double cy = 0,
    double sx = 1,
    double sy = 1,
  }) {
    return BotSilhouette(
      radii: List<double>.filled(GrokBotMath.profileSamples, radius),
      rot: rot,
      cx: cx,
      cy: cy,
      sx: sx,
      sy: sy,
    );
  }

  BotSilhouette copyWith({
    List<double>? radii,
    double? rot,
    double? cx,
    double? cy,
    double? sx,
    double? sy,
  }) {
    return BotSilhouette(
      radii: radii ?? this.radii,
      rot: rot ?? this.rot,
      cx: cx ?? this.cx,
      cy: cy ?? this.cy,
      sx: sx ?? this.sx,
      sy: sy ?? this.sy,
    );
  }

  /// Smoothly morphs any two 64-sample silhouettes via shortest-arc rotation.
  static BotSilhouette blend(BotSilhouette a, BotSilhouette b, double t) {
    final c = GrokBotMath.clamp01(t);
    final out = List<double>.generate(
      GrokBotMath.profileSamples,
      (i) => GrokBotMath.lerp(a.radii[i], b.radii[i], c),
    );
    var dRot = b.rot - a.rot;
    while (dRot > math.pi) {
      dRot -= GrokBotMath.tau;
    }
    while (dRot < -math.pi) {
      dRot += GrokBotMath.tau;
    }
    return BotSilhouette(
      radii: out,
      rot: a.rot + dRot * c,
      cx: GrokBotMath.lerp(a.cx, b.cx, c),
      cy: GrokBotMath.lerp(a.cy, b.cy, c),
      sx: GrokBotMath.lerp(a.sx, b.sx, c),
      sy: GrokBotMath.lerp(a.sy, b.sy, c),
    );
  }

  /// Interpolates profile radius at an arbitrary angle (radians).
  static double radiusAtAngle(List<double> radii, double angle) {
    final n = radii.length;
    final norm = (((angle / GrokBotMath.tau) % 1.0) + 1.0) % 1.0;
    final t = norm * n;
    final i = t.floor();
    return GrokBotMath.lerp(radii[i % n], radii[(i + 1) % n], t - i);
  }

  /// Builds a smooth closed Catmull-Rom cubic `Path` centered at `origin`.
  Path toClosedPath(Offset origin, double scale, {double tension = 1 / 6}) {
    const n = GrokBotMath.profileSamples;
    final cr = math.cos(rot);
    final sr = math.sin(rot);
    final pts = List<Offset>.generate(n, (i) {
      final r = radii[i];
      final x = r * GrokBotMath.cosTable[i];
      final y = r * GrokBotMath.sinTable[i];
      final rx = x * cr - y * sr;
      final ry = x * sr + y * cr;
      return Offset(
        origin.dx + (rx * sx + cx) * scale,
        origin.dy + (ry * sy + cy) * scale,
      );
    }, growable: false);

    final path = Path()..moveTo(pts[0].dx, pts[0].dy);
    for (var i = 0; i < n; i++) {
      final p0 = pts[(i - 1 + n) % n];
      final p1 = pts[i];
      final p2 = pts[(i + 1) % n];
      final p3 = pts[(i + 2) % n];
      final c1x = p1.dx + (p2.dx - p0.dx) * tension;
      final c1y = p1.dy + (p2.dy - p0.dy) * tension;
      final c2x = p2.dx - (p3.dx - p1.dx) * tension;
      final c2y = p2.dy - (p3.dy - p1.dy) * tension;
      path.cubicTo(c1x, c1y, c2x, c2y, p2.dx, p2.dy);
    }
    path.close();
    return path;
  }
}

/// Analytical 64-sample profile builders (computed once at startup).
class BotProfileBuilders {
  const BotProfileBuilders._();

  static List<double> normalize(List<double> radii, [double maxR = 1.0]) {
    var peak = 0.0;
    for (final r in radii) {
      if (r > peak) peak = r;
    }
    if (peak <= 1e-6) return radii;
    final k = maxR / peak;
    return List<double>.unmodifiable(radii.map((r) => r * k));
  }

  static List<double> superellipse(
    double n, {
    double sx = 1.0,
    double sy = 1.0,
  }) {
    return List<double>.generate(GrokBotMath.profileSamples, (i) {
      final c = math.pow((GrokBotMath.cosTable[i] / sx).abs(), n).toDouble();
      final s = math.pow((GrokBotMath.sinTable[i] / sy).abs(), n).toDouble();
      return math.pow(c + s, -1.0 / n).toDouble();
    });
  }

  static List<double> unionOfCircles(
    List<({double x, double y, double r})> circles,
  ) {
    final out = List<double>.filled(GrokBotMath.profileSamples, 0);
    for (var i = 0; i < GrokBotMath.profileSamples; i++) {
      final dx = GrokBotMath.cosTable[i];
      final dy = GrokBotMath.sinTable[i];
      var best = 0.0;
      for (final c in circles) {
        final b = dx * c.x + dy * c.y;
        final disc = b * b - (c.x * c.x + c.y * c.y - c.r * c.r);
        if (disc < 0) continue;
        final t = b + math.sqrt(disc);
        if (t > best) best = t;
      }
      out[i] = best;
    }
    return out;
  }

  static List<Offset> hullOfCircles(
    double x1,
    double y1,
    double r1,
    double x2,
    double y2,
    double r2, {
    int steps = 96,
  }) {
    final dx = x2 - x1;
    final dy = y2 - y1;
    final dist = math.max(math.sqrt(dx * dx + dy * dy), 1e-6);
    final base = math.atan2(dy, dx);
    final ratio = ((r1 - r2) / dist).clamp(-1.0, 1.0);
    final spread = math.acos(ratio);
    final pts = <Offset>[];
    final half = steps ~/ 2;
    for (var i = 0; i <= half; i++) {
      final a = base + spread + ((GrokBotMath.tau - 2 * spread) * i) / half;
      pts.add(Offset(x1 + math.cos(a) * r1, y1 + math.sin(a) * r1));
    }
    for (var i = 0; i <= half; i++) {
      final a = base - spread + ((2 * spread) * i) / half;
      pts.add(Offset(x2 + math.cos(a) * r2, y2 + math.sin(a) * r2));
    }
    return pts;
  }

  static List<double> profileFromPolygon(
    List<Offset> poly, {
    double cx = 0,
    double cy = 0,
  }) {
    final radii = List<double>.filled(GrokBotMath.profileSamples, 0);
    final n = poly.length;
    for (var k = 0; k < GrokBotMath.profileSamples; k++) {
      final dx = GrokBotMath.cosTable[k];
      final dy = GrokBotMath.sinTable[k];
      var best = 0.0;
      for (var i = 0; i < n; i++) {
        final a = poly[i];
        final b = poly[(i + 1) % n];
        final ex = b.dx - a.dx;
        final ey = b.dy - a.dy;
        final den = dx * ey - dy * ex;
        if (den.abs() < 1e-9) continue;
        final px = a.dx - cx;
        final py = a.dy - cy;
        final t = (px * ey - py * ex) / den;
        final u = (px * dy - py * dx) / den;
        if (t > best && u >= 0 && u <= 1) best = t;
      }
      radii[k] = best;
    }
    return radii;
  }

  /// Minkowski-sum rounded polygon (clockwise vertices in y-down screen space).
  static List<Offset> roundedPolygon(
    List<Offset> verts,
    double rc, {
    int arcSteps = 10,
  }) {
    final n = verts.length;
    final out = <Offset>[];
    double normalAngle(Offset a, Offset b) {
      final dx = b.dx - a.dx;
      final dy = b.dy - a.dy;
      final len = math.max(math.sqrt(dx * dx + dy * dy), 1e-6);
      return math.atan2(-dx / len, dy / len);
    }

    for (var i = 0; i < n; i++) {
      final prev = verts[(i - 1 + n) % n];
      final cur = verts[i];
      final next = verts[(i + 1) % n];
      final a0 = normalAngle(prev, cur);
      final a1 = normalAngle(cur, next);
      var d = a1 - a0;
      while (d > math.pi) {
        d -= GrokBotMath.tau;
      }
      while (d < -math.pi) {
        d += GrokBotMath.tau;
      }
      for (var k = 0; k <= arcSteps; k++) {
        final a = a0 + (d * k) / arcSteps;
        out.add(Offset(cur.dx + math.cos(a) * rc, cur.dy + math.sin(a) * rc));
      }
    }
    return out;
  }

  static List<double> regularPolygonProfile(
    int sides,
    double radius,
    double rc, {
    double rotationDeg = 0,
  }) {
    final rot = rotationDeg * math.pi / 180;
    final verts = List<Offset>.generate(sides, (i) {
      final a = rot + (i / sides) * GrokBotMath.tau;
      return Offset(
        math.cos(a) * (radius - rc),
        math.sin(a) * (radius - rc),
      );
    });
    return profileFromPolygon(roundedPolygon(verts, rc));
  }

  static List<double> polarLobes({
    required int lobes,
    required double amp,
    double phaseOffset = 0,
    double maxR = 1.06,
  }) {
    final raw = List<double>.generate(GrokBotMath.profileSamples, (i) {
      final th = GrokBotMath.angles[i];
      return 1.0 + amp * math.cos(th * lobes + phaseOffset);
    });
    return normalize(raw, maxR);
  }

  /// Plush star-shaped Grok Bot heart profile (sampled around interior center).
  static List<double> heartProfile() {
    const steps = 128;
    final poly = List<Offset>.generate(steps, (i) {
      final t = (i / steps) * GrokBotMath.tau;
      final s = math.sin(t);
      final x = 16 * s * s * s;
      // Softened classic heart with rounder bottom & plumper lobes
      final y = -(13 * math.cos(t) -
          4.4 * math.cos(2 * t) -
          1.8 * math.cos(3 * t) -
          0.8 * math.cos(4 * t));
      // Shift center down slightly so origin sits well inside both lobes and tip
      return Offset(x / 16.5, (y + 2.2) / 16.5);
    });
    return normalize(profileFromPolygon(poly), 1.06);
  }
}

/// Precomputed 64-sample radial silhouettes for all 13 Grok Bot shapes
/// plus measured xAI animation silhouettes (`egg`, `hexagon`, `triangle`, `!`).
class BotShapeCatalog {
  const BotShapeCatalog._();

  static final List<double> circle = List<double>.filled(
    GrokBotMath.profileSamples,
    1.0,
  );

  static final List<double> pill = BotProfileBuilders.normalize(
    BotProfileBuilders.profileFromPolygon(
      BotProfileBuilders.hullOfCircles(-0.40, 0, 0.62, 0.40, 0, 0.62),
    ),
    1.06,
  );

  static final List<double> drop = BotProfileBuilders.normalize(
    BotProfileBuilders.profileFromPolygon(
      BotProfileBuilders.hullOfCircles(0, 0.28, 0.66, 0, -0.96, 0.055),
    ),
    1.06,
  );

  static final List<double> cloud = BotProfileBuilders.normalize(
    BotProfileBuilders.unionOfCircles(const [
      (x: -0.44, y: 0.20, r: 0.54),
      (x: 0.46, y: 0.20, r: 0.50),
      (x: 0.02, y: 0.30, r: 0.60),
      (x: -0.24, y: -0.30, r: 0.48),
      (x: 0.30, y: -0.24, r: 0.44),
    ]),
    1.05,
  );

  static final List<double> squircle = BotProfileBuilders.normalize(
    BotProfileBuilders.superellipse(4.2, sx: 1.03, sy: 0.98),
    1.14,
  );

  static final List<double> triangle = BotProfileBuilders.regularPolygonProfile(
    3,
    1.12,
    0.34,
    rotationDeg: -90,
  );

  static final List<double> diamondStar = BotProfileBuilders.polarLobes(
    lobes: 4,
    amp: 0.23,
    maxR: 1.08,
  );

  static final List<double> clover = BotProfileBuilders.normalize(
    BotProfileBuilders.unionOfCircles(const [
      (x: -0.33, y: -0.33, r: 0.57),
      (x: 0.33, y: -0.33, r: 0.57),
      (x: -0.33, y: 0.33, r: 0.57),
      (x: 0.33, y: 0.33, r: 0.57),
    ]),
    1.06,
  );

  static final List<double> heart = BotProfileBuilders.heartProfile();

  static final List<double> flower = BotProfileBuilders.normalize(
    BotProfileBuilders.unionOfCircles([
      (x: 0.0, y: 0.0, r: 0.56),
      for (var i = 0; i < 6; i++)
        (
          x: math.cos(i * math.pi / 3 - 0.16) * 0.46,
          y: math.sin(i * math.pi / 3 - 0.16) * 0.46,
          r: 0.44,
        ),
    ]),
    1.06,
  );

  static final List<double> house = BotProfileBuilders.normalize(
    BotProfileBuilders.profileFromPolygon(
      BotProfileBuilders.roundedPolygon(
        const [
          Offset(0.0, -0.78),
          Offset(0.66, -0.22),
          Offset(0.58, 0.64),
          Offset(-0.58, 0.64),
          Offset(-0.66, -0.22),
        ],
        0.24,
      ),
    ),
    1.08,
  );

  static final List<double> starburst = BotProfileBuilders.polarLobes(
    lobes: 6,
    amp: 0.21,
    phaseOffset: 0.45,
    maxR: 1.06,
  );

  static final List<double> hexagon = BotProfileBuilders.regularPolygonProfile(
    6,
    1.04,
    0.26,
    rotationDeg: -30,
  );

  /// Measured animation profiles (exact 64-sample Grok Bot keyframes).
  static const List<double> measuredTriangle = [
    0.7819, 0.8211, 0.8747, 0.9440, 1.0223, 1.0960, 1.1401, 1.1340,
    1.0808, 1.0047, 0.9265, 0.8603, 0.8104, 0.7730, 0.7450, 0.7273,
    0.7151, 0.7118, 0.7148, 0.7245, 0.7427, 0.7680, 0.8037, 0.8518,
    0.9148, 0.9876, 1.0583, 1.1073, 1.1109, 1.0667, 0.9940, 0.9164,
    0.8482, 0.7948, 0.7555, 0.7261, 0.7056, 0.6925, 0.6859, 0.6869,
    0.6938, 0.7084, 0.7305, 0.7615, 0.8040, 0.8595, 0.9311, 1.0092,
    1.0791, 1.1171, 1.1054, 1.0501, 0.9779, 0.9050, 0.8450, 0.7990,
    0.7656, 0.7413, 0.7258, 0.7160, 0.7146, 0.7204, 0.7330, 0.7528,
  ];

  static final List<double> barItalic = BotProfileBuilders.profileFromPolygon(
    BotProfileBuilders.hullOfCircles(0, -0.2535, 0.1345, 0, 0.2535, 0.1345),
  );

  static final List<Offset> tearPolygon = BotProfileBuilders.hullOfCircles(
    0,
    0,
    0.118,
    0,
    0.172,
    0.012,
    steps: 48,
  );
}

/// 3D head orientation on the unit sphere (degrees).
class BotHeadGaze {
  final double yaw; // + = look right
  final double pitch; // + = look up
  final double roll; // head tilt

  const BotHeadGaze({
    required this.yaw,
    required this.pitch,
    required this.roll,
  });

  /// Nearly front-facing Grok Bot resting gaze: centered and friendly on all
  /// 13 shapes while keeping subtle 3D spherical volume.
  static const rest = BotHeadGaze(yaw: 3.5, pitch: 2.0, roll: -2.0);

  static BotHeadGaze lerp(BotHeadGaze a, BotHeadGaze b, double t) {
    return BotHeadGaze(
      yaw: GrokBotMath.lerp(a.yaw, b.yaw, t),
      pitch: GrokBotMath.lerp(a.pitch, b.pitch, t),
      roll: GrokBotMath.lerp(a.roll, b.roll, t),
    );
  }

  BotHeadGaze add(double dYaw, double dPitch, double dRoll) {
    return BotHeadGaze(
      yaw: yaw + dYaw,
      pitch: pitch + dPitch,
      roll: roll + dRoll,
    );
  }
}

/// Orthographically projected 3D tangent frame for one eye on the unit sphere.
class BotEyePose {
  final double x;
  final double y;
  final double a;
  final double b;
  final double c;
  final double d;
  final double depth;

  const BotEyePose({
    required this.x,
    required this.y,
    required this.a,
    required this.b,
    required this.c,
    required this.d,
    required this.depth,
  });
}

/// Per-eye proportions & expression controls (in unit-radius coordinates).
class BotEyeCfg {
  final double w;
  final double h;
  final double open; // 1 = open, 0 = closed (screen-space vertical squash)
  final double tilt; // degrees, mirrored for expressions
  final bool happyArc; // Android Grok Bot joyful `^ ^` curved cutout

  const BotEyeCfg({
    this.w = BotFaceMath.eyeW,
    this.h = BotFaceMath.eyeH,
    this.open = 1.0,
    this.tilt = 0.0,
    this.happyArc = false,
  });

  static const rest = BotEyeCfg();

  static BotEyeCfg lerp(BotEyeCfg a, BotEyeCfg b, double t) {
    return BotEyeCfg(
      w: GrokBotMath.lerp(a.w, b.w, t),
      h: GrokBotMath.lerp(a.h, b.h, t),
      open: GrokBotMath.lerp(a.open, b.open, t),
      tilt: GrokBotMath.lerp(a.tilt, b.tilt, t),
      happyArc: t > 0.35 ? b.happyArc : a.happyArc,
    );
  }
}

class BotLiveliness {
  final double dYaw;
  final double dPitch;
  final double dRoll;
  final double lid;
  final double driftX;
  final double driftY;
  final double breath;

  const BotLiveliness({
    required this.dYaw,
    required this.dPitch,
    required this.dRoll,
    required this.lid,
    required this.driftX,
    required this.driftY,
    required this.breath,
  });

  static const still = BotLiveliness(
    dYaw: 0,
    dPitch: 0,
    dRoll: 0,
    lid: 1,
    driftX: 0,
    driftY: 0,
    breath: 1,
  );
}

/// 3D spherical eye projection & prime-period liveliness math.
class BotFaceMath {
  const BotFaceMath._();

  static const double eyeSplit = 15.46;
  static const double eyeW = 0.186;
  static const double eyeH = 0.412;
  static const double _blinkDuration = 0.18;

  static final List<double> _blinkSchedule = _buildBlinkSchedule();

  static List<double> _buildBlinkSchedule() {
    final rng = GrokBotMath.createRng(0x5EED);
    final out = <double>[];
    var t = 1.4;
    while (t < 600) {
      out.add(t);
      t += 1.9 + rng() * 2.7;
      if (rng() < 0.18) {
        out.add(t);
        t += 0.24;
      }
    }
    return List<double>.unmodifiable(out);
  }

  static (List<double>, List<double>) _spin(
    List<double> u,
    List<double> v,
    double rad,
  ) {
    final c = math.cos(rad);
    final s = math.sin(rad);
    return (
      [u[0] * c + v[0] * s, u[1] * c + v[1] * s, u[2] * c + v[2] * s],
      [v[0] * c - u[0] * s, v[1] * c - u[1] * s, v[2] * c - u[2] * s],
    );
  }

  /// Projects inner (left) and outer (right) eyes onto the unit sphere.
  /// Outer eye naturally foreshortens and tilts along sphere curvature.
  static (BotEyePose, BotEyePose) eyePoses(
    BotHeadGaze gaze,
    double scale, {
    double split = eyeSplit,
  }) {
    var f = <double>[0, 0, 1];
    var right = <double>[1, 0, 0];
    var down = <double>[0, 1, 0];

    const degToRad = math.pi / 180;
    (f, right) = _spin(f, right, gaze.yaw * degToRad);
    (down, f) = _spin(down, f, gaze.pitch * degToRad);
    (right, down) = _spin(right, down, gaze.roll * degToRad);

    BotEyePose build(double side) {
      final (ef, er) = _spin(f, right, split * side * degToRad);
      return BotEyePose(
        x: ef[0] * scale,
        y: ef[1] * scale,
        a: er[0],
        b: er[1],
        c: down[0],
        d: down[1],
        depth: ef[2],
      );
    }

    return (build(-1), build(1));
  }

  static double blinkLid(double t) {
    final wrapped = t % 600.0;
    for (final start in _blinkSchedule) {
      if (wrapped < start) break;
      final k = (wrapped - start) / _blinkDuration;
      if (k >= 0 && k <= 1) {
        // Fast close (45%), slightly slower open (55%)
        return k < 0.45 ? 1.0 - k / 0.45 : (k - 0.45) / 0.55;
      }
    }
    return 1.0;
  }

  static double blinkScale(double lid) =>
      0.06 + 0.94 * GrokBotMath.clamp01(lid);

  static BotLiveliness liveliness(
    double t, {
    double wander = 1.0,
    bool blink = true,
    bool floatMotion = true,
  }) {
    return BotLiveliness(
      dYaw: (GrokBotMath.loopNoise(t, 11.3, 0.4) * 14.0 +
              GrokBotMath.loopNoise(t, 3.7, 2.1) * 4.5) *
          wander,
      dPitch: (GrokBotMath.loopNoise(t, 9.1, 1.3) * 9.5 +
              GrokBotMath.loopNoise(t, 4.3, 0.7) * 3.0) *
          wander,
      dRoll: GrokBotMath.loopNoise(t, 13.7, 3.2) * 4.2 * wander,
      lid: blink ? blinkLid(t) : 1.0,
      driftX: floatMotion ? GrokBotMath.loopNoise(t, 7.9, 1.9) * 0.012 : 0.0,
      driftY: floatMotion ? GrokBotMath.loopNoise(t, 5.3, 0.3) * 0.016 : 0.0,
      breath: floatMotion
          ? 1.0 + math.sin((t / 3.4) * GrokBotMath.tau) * 0.014
          : 1.0,
    );
  }
}

/* ------------------------------------------------------------------ 3D Decor */

class BotDotDecor {
  final double x; // unit-radius
  final double y;
  final double r;
  final double opacity;
  final double depth; // 0..1 depth fog mix
  final Color? color;
  final List<Offset>? polygon;
  final double rotRad;

  const BotDotDecor({
    required this.x,
    required this.y,
    required this.r,
    this.opacity = 1.0,
    this.depth = 1.0,
    this.color,
    this.polygon,
    this.rotRad = 0.0,
  });
}

class BotNotifDecor {
  final double x;
  final double y;
  final double r;
  final double notchR;
  final double opacity;

  const BotNotifDecor({
    required this.x,
    required this.y,
    required this.r,
    required this.notchR,
    this.opacity = 1.0,
  });
}

class BotArcSeed {
  final double a; // semi-major axis in unit-radius
  final double k; // flattening b/a (<= 0.45)
  final double tilt; // radians
  final double speed; // turns/sec
  final double phase; // radians
  final double sweep; // fraction of full turn
  final double hue;
  final double hueSpan;
  final double width;
  final double cx;
  final double cy;

  const BotArcSeed({
    required this.a,
    required this.k,
    required this.tilt,
    required this.speed,
    required this.phase,
    required this.sweep,
    required this.hue,
    required this.hueSpan,
    required this.width,
    this.cx = 0,
    this.cy = 0,
  });
}

class BotArcSpec {
  final BotArcSeed seed;
  final double t;
  final double opacity;

  const BotArcSpec({
    required this.seed,
    required this.t,
    required this.opacity,
  });
}

class BotArcPath {
  final Path front;
  final Path back;
  final double strokeWidth;
  final double opacity;
  final Offset gradStart;
  final Offset gradEnd;
  final List<Color> colors;

  const BotArcPath({
    required this.front,
    required this.back,
    required this.strokeWidth,
    required this.opacity,
    required this.gradStart,
    required this.gradEnd,
    required this.colors,
  });
}

/// Orthographic 3D depth-sorted orbit arcs, thinking dots, particles & notif.
class BotDecorCatalog {
  const BotDecorCatalog._();

  static const Color notifBlue = Color(0xFF2496E8);
  static const double notifAngleRad = -42.0 * math.pi / 180.0;
  static const double notifDist = 1.003;
  static const double notifR = 0.165;
  static const double notifPop = 1.16;
  static const double notifMargin = 0.056;

  static const List<double> dotX = [-0.557, -0.013, 0.532];
  static const double dotR = 0.185;
  static const double dotPeak = 1.28;
  static const double cometDotR = 0.145;

  static final List<BotArcSeed> rings = _buildRings();
  static final List<BotArcSeed> cometRibbons = _buildCometRibbons();
  static final List<({double birth, double angle, double rho})> _particles =
      _buildParticles();

  static List<BotArcSeed> _buildRings() {
    final rng = GrokBotMath.createRng(0xA11CE);
    return List<BotArcSeed>.unmodifiable(
      List<BotArcSeed>.generate(6, (i) {
        return BotArcSeed(
          a: 1.26 + rng() * 0.11,
          k: 0.07 + rng() * 0.36,
          tilt: (i / 6) * math.pi + rng() * 0.5,
          speed: 2.6 + rng() * 0.65,
          phase: rng() * GrokBotMath.tau,
          sweep: 0.58 + rng() * 0.25,
          hue: (i * 360.0) / 6.0 + rng() * 30.0,
          hueSpan: 60.0 + rng() * 60.0,
          width: 0.058 + rng() * 0.015,
          cx: 0,
          cy: 0.06,
        );
      }),
    );
  }

  static List<BotArcSeed> _buildCometRibbons() {
    final rng = GrokBotMath.createRng(0xC0E7);
    return List<BotArcSeed>.unmodifiable(
      List<BotArcSeed>.generate(4, (i) {
        final d = i - 1.5;
        return BotArcSeed(
          a: 0.88 * (1 + d * 0.035),
          k: (0.16 / 0.85) * (1 + d * 0.16),
          tilt: (34.0 * math.pi) / 180.0 + d * 0.04,
          speed: 215.0 / 360.0,
          phase: -i * 0.045 + rng() * 0.012,
          sweep: 0.36,
          hue: i * 85.0 + rng() * 20.0,
          hueSpan: 85.0,
          width: 0.092,
        );
      }),
    );
  }

  static List<({double birth, double angle, double rho})> _buildParticles() {
    final rng = GrokBotMath.createRng(0xBEEF);
    return List.unmodifiable(
      List.generate(6, (i) {
        return (
          birth: i * 0.18,
          angle: rng() * GrokBotMath.tau,
          rho: 0.64 + rng() * 0.24,
        );
      }),
    );
  }

  static List<BotDotDecor> spiralParticles(double t) {
    final out = <BotDotDecor>[];
    for (final p in _particles) {
      final u = t - p.birth;
      if (u < 0 || u > 0.66) continue;
      final rho = p.rho * math.pow(0.75, u * 10.0).toDouble();
      final a = p.angle + (u * 105.0 * math.pi) / 180.0;
      out.add(
        BotDotDecor(
          x: math.cos(a) * rho,
          y: math.sin(a) * rho,
          r: 0.055 + 0.032 * GrokBotMath.clamp01(u / 0.55),
          depth: GrokBotMath.clamp01(1.0 - rho / 0.9),
          opacity: GrokBotMath.clamp01(u / 0.06) *
              GrokBotMath.clamp01((0.66 - u) / 0.08),
        ),
      );
    }
    return out;
  }

  /// Orthographic 3D tilted ellipse split by `z < 0` into `back` and `front`.
  static BotArcPath projectArc(
    BotArcSpec spec,
    Offset origin,
    double scale,
  ) {
    final seed = spec.seed;
    final spin = seed.phase + spec.t * seed.speed * GrokBotMath.tau;
    final cu = math.cos(seed.tilt);
    final su = math.sin(seed.tilt);
    final kz = math.sqrt(math.max(0.0, 1.0 - seed.k * seed.k));

    const n = 48;
    final span = seed.sweep * GrokBotMath.tau;
    final front = Path();
    final back = Path();
    bool? prevBehind;

    for (var i = 0; i <= n; i++) {
      final th = spin + (i / n) * span;
      final ct = math.cos(th);
      final st = math.sin(th);
      final x = seed.a * (ct * cu + st * -su * seed.k) + seed.cx;
      final y = seed.a * (ct * su + st * cu * seed.k) + seed.cy;
      final z = seed.a * st * kz;

      final behind = z < 0;
      final sx = origin.dx + x * scale;
      final sy = origin.dy + y * scale;
      final target = behind ? back : front;
      if (behind != prevBehind) {
        target.moveTo(sx, sy);
      } else {
        target.lineTo(sx, sy);
      }
      prevBehind = behind;
    }

    final gx = cu * seed.a * scale;
    final gy = su * seed.a * scale;
    final cx = origin.dx + seed.cx * scale;
    final cy = origin.dy + seed.cy * scale;

    return BotArcPath(
      front: front,
      back: back,
      strokeWidth: math.max(1.4, seed.width * scale),
      opacity: spec.opacity,
      gradStart: Offset(cx - gx, cy - gy),
      gradEnd: Offset(cx + gx, cy + gy),
      colors: [
        GrokBotMath.wheelColor(seed.hue),
        GrokBotMath.wheelColor(seed.hue + seed.hueSpan * 0.5),
        GrokBotMath.wheelColor(seed.hue + seed.hueSpan),
      ],
    );
  }
}

/* ------------------------------------------------------------------- States */

enum GrokBotActionState {
  idle,
  happySquish,
  swirl,
  wink,
  wide,
  notify,
  thinkingDots,
  orbit,
  comet,
  burst,
  curious,
  proud,
  surprised,
  sleepy,
}

/// Fully resolved frame ready for `CustomPainter` rasterization.
class BotFrame {
  final BotSilhouette sil;
  final double offX;
  final double offY;
  final BotHeadGaze gaze;
  final double split;
  final BotEyeCfg leftEye;
  final BotEyeCfg rightEye;
  final double eyeAlpha;
  final double lid;
  final List<BotDotDecor> dots;
  final bool dotsBehind;
  final List<BotArcSpec> arcs;
  final BotNotifDecor? notif;
  final double eyeAnchorY;

  const BotFrame({
    required this.sil,
    this.offX = 0,
    this.offY = 0,
    this.gaze = BotHeadGaze.rest,
    this.split = BotFaceMath.eyeSplit,
    this.leftEye = BotEyeCfg.rest,
    this.rightEye = BotEyeCfg.rest,
    this.eyeAlpha = 1.0,
    this.lid = 1.0,
    this.dots = const [],
    this.dotsBehind = false,
    this.arcs = const [],
    this.notif,
    this.eyeAnchorY = 0.0,
  });

  /// Smoothly interpolates two frames (liquid silhouette morph + 3D gaze blend).
  static BotFrame blend(BotFrame a, BotFrame b, double t) {
    final c = GrokBotMath.clamp01(t);
    return BotFrame(
      sil: BotSilhouette.blend(a.sil, b.sil, c),
      offX: GrokBotMath.lerp(a.offX, b.offX, c),
      offY: GrokBotMath.lerp(a.offY, b.offY, c),
      gaze: BotHeadGaze.lerp(a.gaze, b.gaze, c),
      split: GrokBotMath.lerp(a.split, b.split, c),
      leftEye: BotEyeCfg.lerp(a.leftEye, b.leftEye, c),
      rightEye: BotEyeCfg.lerp(a.rightEye, b.rightEye, c),
      eyeAlpha: GrokBotMath.lerp(a.eyeAlpha, b.eyeAlpha, c),
      lid: GrokBotMath.lerp(a.lid, b.lid, c),
      dots: c > 0.25 ? b.dots : a.dots,
      dotsBehind: c > 0.25 ? b.dotsBehind : a.dotsBehind,
      arcs: c > 0.15 ? b.arcs : a.arcs,
      notif: c > 0.2 ? b.notif : a.notif,
      eyeAnchorY: GrokBotMath.lerp(a.eyeAnchorY, b.eyeAnchorY, c),
    );
  }
}

/// Evaluates authentic Grok Bot action states at normalized progress `p` in `0..1`
/// (or local seconds `sec`). Every action smoothly enters from & exits back to
/// the user's chosen `baseSil` so there are zero jarring snaps!
class GrokBotChoreographer {
  const GrokBotChoreographer._();

  static double durationSeconds(GrokBotActionState state) {
    return switch (state) {
      GrokBotActionState.idle => 2.0,
      GrokBotActionState.happySquish => 1.05,
      GrokBotActionState.swirl => 1.65,
      GrokBotActionState.wink => 1.55,
      GrokBotActionState.wide => 1.65,
      GrokBotActionState.notify => 2.10,
      GrokBotActionState.thinkingDots => 2.50,
      GrokBotActionState.orbit => 2.85,
      GrokBotActionState.comet => 2.40,
      GrokBotActionState.burst => 2.45,
      GrokBotActionState.curious => 1.75,
      GrokBotActionState.proud => 1.60,
      GrokBotActionState.surprised => 1.45,
      GrokBotActionState.sleepy => 1.90,
    };
  }

  static double _dotPulse(double t, int index) {
    final p = ((((t - index * 0.45) / 1.35) % 1.0) + 1.0) % 1.0;
    final k = p < 0.5 ? 0.5 - 0.5 * math.cos(p * GrokBotMath.tau) : 0.0;
    return GrokBotMath.clamp01(k * 2.0);
  }

  static BotSilhouette _spinningTriangle(double rot) {
    const triOrbit = 0.19;
    return BotSilhouette(
      radii: BotShapeCatalog.measuredTriangle,
      rot: rot,
      cx: -triOrbit * math.sin(rot),
      cy: triOrbit * math.cos(rot),
    );
  }

  /// Evaluates a resting/lively idle frame for `baseSil`.
  static BotFrame evaluateIdle({
    required BotSilhouette baseSil,
    required double eyeAnchorY,
    required BotLiveliness live,
    bool happyEyes = false,
  }) {
    final sil = baseSil.copyWith(
      sy: baseSil.sy * live.breath,
    );
    return BotFrame(
      sil: sil,
      offX: live.driftX,
      offY: live.driftY,
      gaze: BotHeadGaze.rest.add(live.dYaw, live.dPitch, live.dRoll),
      leftEye: happyEyes
          ? const BotEyeCfg(w: 0.24, h: 0.26, happyArc: true)
          : BotEyeCfg.rest,
      rightEye: happyEyes
          ? const BotEyeCfg(w: 0.24, h: 0.26, happyArc: true)
          : BotEyeCfg.rest,
      lid: happyEyes ? 1.0 : live.lid,
      eyeAnchorY: eyeAnchorY,
    );
  }

  /// Evaluates any signature Grok Bot action over `progress` in `[0, 1]`.
  static BotFrame evaluateAction({
    required GrokBotActionState action,
    required double progress,
    required BotSilhouette baseSil,
    required double eyeAnchorY,
    required BotLiveliness live,
  }) {
    final p = GrokBotMath.clamp01(progress);
    final dur = durationSeconds(action);
    final t = p * dur;
    final restFrame = evaluateIdle(
      baseSil: baseSil,
      eyeAnchorY: eyeAnchorY,
      live: live,
    );

    // Smooth entry/exit envelope (first 22% morph in, last 22% morph back out)
    final envIn = GrokBotMath.easeOutCubic(GrokBotMath.clamp01(p / 0.22));
    final envOut =
        GrokBotMath.easeOutCubic(GrokBotMath.clamp01((1.0 - p) / 0.22));
    final env = math.min(envIn, envOut);

    switch (action) {
      case GrokBotActionState.idle:
        return restFrame;

      case GrokBotActionState.happySquish:
        // Android Grok Bot joyful squish (`^ ^` curved cutout eyes + jelly bounce)
        final pop = math.sin(p * math.pi);
        final bounce = math.sin(p * math.pi * 2) * 0.035 * pop;
        final showArc = p > 0.14 && p < 0.86;
        final sil = baseSil.copyWith(
          sx: baseSil.sx * (1.0 + 0.13 * pop - bounce),
          sy: baseSil.sy * (1.0 - 0.10 * pop + bounce),
          rot: baseSil.rot - 0.06 * math.sin(p * math.pi * 2),
        );
        return BotFrame(
          sil: sil,
          offY: 0.05 * pop - 0.04 * math.sin(p * math.pi * 2).abs() * pop,
          gaze: BotHeadGaze.lerp(
            BotHeadGaze.rest,
            const BotHeadGaze(yaw: 4.0, pitch: 18.0, roll: -4.0),
            pop,
          ),
          split: GrokBotMath.lerp(BotFaceMath.eyeSplit, 18.5, pop),
          leftEye: BotEyeCfg(
            w: 0.26,
            h: 0.28,
            happyArc: showArc,
          ),
          rightEye: BotEyeCfg(
            w: 0.26,
            h: 0.28,
            happyArc: showArc,
          ),
          eyeAnchorY: eyeAnchorY,
        );

      case GrokBotActionState.swirl:
        // Authentic Grok Bot 3D depth-sorted rainbow orbit rings around user shape!
        final gazeSpin = math.sin(p * math.pi * 2) * 32.0 * env;
        return BotFrame(
          sil: baseSil.copyWith(
            rot: baseSil.rot + math.sin(p * math.pi * 2) * 0.08 * env,
            sy: baseSil.sy * (1.0 + 0.025 * math.sin(p * math.pi * 3) * env),
          ),
          gaze: BotHeadGaze(
            yaw: BotHeadGaze.rest.yaw + gazeSpin,
            pitch: BotHeadGaze.rest.pitch - 14.0 * env,
            roll: -11.0 + 6.0 * math.sin(p * math.pi * 2),
          ),
          arcs: [
            for (var i = 0; i < 4; i++)
              BotArcSpec(
                seed: BotDecorCatalog.rings[i],
                t: t,
                opacity: GrokBotMath.clamp01((t - i * 0.06) / 0.18) *
                    GrokBotMath.clamp01((dur - t) / 0.36),
              ),
          ],
          eyeAnchorY: eyeAnchorY,
        );

      case GrokBotActionState.wink:
        // Exact bloub/xAI measured wink: closed eye is a WIDE horizontal dash!
        final blinkMask = (p < 0.12)
            ? 1.0 - math.sin((p / 0.12) * math.pi) * 0.85
            : 1.0;
        final target = BotFrame(
          sil: baseSil.copyWith(
            sx: baseSil.sx * 1.04,
            sy: baseSil.sy * 0.96,
            rot: baseSil.rot - 0.07,
          ),
          gaze: const BotHeadGaze(yaw: -5.37, pitch: 4.55, roll: 6.7),
          split: 16.25,
          leftEye: const BotEyeCfg(w: 0.236, h: 0.464),
          rightEye: const BotEyeCfg(w: 0.447, h: 0.089),
          lid: blinkMask,
          eyeAnchorY: eyeAnchorY,
        );
        return BotFrame.blend(restFrame, target, env);

      case GrokBotActionState.wide:
        // Exact bloub/xAI measured eager wide eyes
        final target = BotFrame(
          sil: baseSil.copyWith(
            sx: baseSil.sx * 0.97,
            sy: baseSil.sy * 1.04,
          ),
          offY: -0.04,
          gaze: const BotHeadGaze(yaw: 6.92, pitch: -21.96, roll: 11.6),
          split: 18.43,
          leftEye: const BotEyeCfg(w: 0.356, h: 0.84),
          rightEye: const BotEyeCfg(w: 0.356, h: 0.84),
          eyeAnchorY: eyeAnchorY,
        );
        return BotFrame.blend(restFrame, target, env);

      case GrokBotActionState.notify:
        // Blue dot pops at -42° with a circular cutout notch, eyes glance away!
        final popPhase = GrokBotMath.clamp01(t / 0.45);
        final pop = 1.0 +
            (BotDecorCatalog.notifPop - 1.0) *
                math.sin(popPhase * math.pi) *
                (1.0 - popPhase * 0.35);
        final fadeOut = GrokBotMath.clamp01((dur - t) / 0.32);
        final r = BotDecorCatalog.notifR *
            (popPhase < 1.0 ? pop : 1.0) *
            GrokBotMath.easeOutCubic(GrokBotMath.clamp01(t / 0.18)) *
            fadeOut;
        final edgeR = BotSilhouette.radiusAtAngle(
          baseSil.radii,
          BotDecorCatalog.notifAngleRad - baseSil.rot,
        );
        final dist = edgeR * 0.98;
        final nx = math.cos(BotDecorCatalog.notifAngleRad) * dist;
        final ny = math.sin(BotDecorCatalog.notifAngleRad) * dist;
        final target = BotFrame(
          sil: baseSil,
          gaze: const BotHeadGaze(yaw: -21.94, pitch: -5.82, roll: -12.2),
          split: 18.89,
          leftEye: const BotEyeCfg(w: 0.45, h: 0.46),
          rightEye: const BotEyeCfg(w: 0.45, h: 0.46),
          notif: r > 0.01
              ? BotNotifDecor(
                  x: nx,
                  y: ny,
                  r: r,
                  notchR: r + BotDecorCatalog.notifMargin,
                  opacity: fadeOut,
                )
              : null,
          eyeAnchorY: eyeAnchorY,
        );
        return BotFrame.blend(restFrame, target, env);

      case GrokBotActionState.thinkingDots:
        // Blob liquid-morphs into center dot while two flanking dots emerge `•••`!
        final mid = _dotPulse(t, 1);
        final emergeIn = GrokBotMath.easeOutCubic(GrokBotMath.clamp01(t / 0.36));
        final retractOut =
            GrokBotMath.easeOutCubic(GrokBotMath.clamp01((dur - t) / 0.38));
        final emerge = math.min(emergeIn, retractOut);
        final centerSil = BotSilhouette.circle(
          BotDecorCatalog.dotR * (1.0 + (BotDecorCatalog.dotPeak - 1.0) * mid),
          cx: BotDecorCatalog.dotX[1],
        );
        final morphedSil = BotSilhouette.blend(baseSil, centerSil, emerge);
        final dots = emerge > 0.05
            ? [
                for (final i in const [0, 2])
                  (() {
                    final k = _dotPulse(t, i);
                    return BotDotDecor(
                      x: BotDecorCatalog.dotX[i] * (0.28 + 0.72 * emerge),
                      y: 0,
                      r: BotDecorCatalog.dotR *
                          (1.0 + (BotDecorCatalog.dotPeak - 1.0) * k) *
                          emerge,
                      opacity: (0.55 + 0.45 * k) * emerge,
                    );
                  })(),
              ]
            : const <BotDotDecor>[];
        return BotFrame(
          sil: morphedSil,
          gaze: BotHeadGaze.rest,
          eyeAlpha: GrokBotMath.clamp01(1.0 - emerge * 1.8),
          dots: dots,
          eyeAnchorY: eyeAnchorY,
        );

      case GrokBotActionState.orbit:
        // Morph into orbiting rounded triangle + 6 depth-sorted 3D rainbow rings!
        final ramp = GrokBotMath.easeInOutCubic(GrokBotMath.clamp01(t / 0.35));
        final rot = -GrokBotMath.tau * 1.15 * t * ramp;
        final enterTri =
            GrokBotMath.easeOutCubic(GrokBotMath.clamp01(t / 0.35));
        final backToBase = GrokBotMath.easeInOutCubic(
          GrokBotMath.clamp01((t - 1.75) / 0.85),
        );
        final triWeight = enterTri * (1.0 - backToBase);
        final tri = _spinningTriangle(rot);
        final sil = BotSilhouette.blend(
          baseSil.copyWith(rot: baseSil.rot + rot * triWeight * 0.25),
          tri,
          triWeight,
        );
        final fade = GrokBotMath.clamp01(t / 0.45) *
            GrokBotMath.clamp01((dur - t) / 0.55);
        return BotFrame(
          sil: sil,
          gaze: BotHeadGaze(
            yaw: BotHeadGaze.rest.yaw + math.sin(t * 6.0) * 58.0 * triWeight,
            pitch: GrokBotMath.lerp(BotHeadGaze.rest.pitch, -4.0, triWeight),
            roll: -13.0,
          ),
          leftEye: BotEyeCfg(
            w: 0.184,
            h: GrokBotMath.lerp(BotFaceMath.eyeH, 0.34, triWeight),
          ),
          rightEye: BotEyeCfg(
            w: 0.184,
            h: GrokBotMath.lerp(BotFaceMath.eyeH, 0.34, triWeight),
          ),
          arcs: [
            for (var i = 0; i < BotDecorCatalog.rings.length; i++)
              BotArcSpec(
                seed: BotDecorCatalog.rings[i],
                t: t,
                opacity: fade * GrokBotMath.clamp01((t - i * 0.10) / 0.24),
              ),
          ],
          eyeAnchorY: eyeAnchorY * (1.0 - triWeight),
        );

      case GrokBotActionState.comet:
        // Core collapses while 4 tight rainbow ribbons orbit in 3D!
        final collapse = GrokBotMath.easeOutQuint(GrokBotMath.clamp01(t / 0.50));
        final regrow =
            GrokBotMath.easeOutQuint(GrokBotMath.clamp01((t - 1.75) / 0.60));
        final dotMix = collapse * (1.0 - regrow);
        final coreSil = BotSilhouette.circle(
          BotDecorCatalog.cometDotR,
          cy: math.sin(GrokBotMath.clamp01(t / 1.7) * math.pi) * 0.04,
        );
        final fade = GrokBotMath.clamp01((t - 0.12) / 0.24) *
            GrokBotMath.clamp01((1.95 - t) / 0.32);
        return BotFrame(
          sil: BotSilhouette.blend(baseSil, coreSil, dotMix),
          gaze: BotHeadGaze.rest,
          eyeAlpha: GrokBotMath.clamp01(1.0 - dotMix * 1.7),
          arcs: [
            for (final seed in BotDecorCatalog.cometRibbons)
              BotArcSpec(seed: seed, t: t, opacity: fade),
          ],
          eyeAnchorY: eyeAnchorY,
        );

      case GrokBotActionState.burst:
        // Core collapses while depth-faded particles spiral inward behind it!
        final collapse = GrokBotMath.easeOutQuint(GrokBotMath.clamp01(t / 0.60));
        final regrow =
            GrokBotMath.easeOutQuint(GrokBotMath.clamp01((t - 1.65) / 0.65));
        final mix = collapse * (1.0 - regrow);
        final coreSil = BotSilhouette.circle(0.18);
        return BotFrame(
          sil: BotSilhouette.blend(baseSil, coreSil, mix),
          gaze: BotHeadGaze.rest,
          eyeAlpha: GrokBotMath.clamp01(1.0 - mix * 1.7),
          dots: BotDecorCatalog.spiralParticles(t),
          dotsBehind: true,
          eyeAnchorY: eyeAnchorY,
        );

      case GrokBotActionState.curious:
        // Calibrated bloub `curieux`: playful head tilt + asymmetric eyes
        final target = BotFrame(
          sil: baseSil.copyWith(rot: baseSil.rot - 0.11),
          gaze: const BotHeadGaze(yaw: 16.0, pitch: -9.0, roll: -16.0),
          split: 16.5,
          leftEye: const BotEyeCfg(w: 0.24, h: 0.46, tilt: -8.0),
          rightEye: const BotEyeCfg(w: 0.20, h: 0.38, tilt: -8.0),
          eyeAnchorY: eyeAnchorY,
        );
        return BotFrame.blend(restFrame, target, env);

      case GrokBotActionState.proud:
        // Calibrated bloub `fier`: chin up + confident mirrored squinting smile
        final target = BotFrame(
          sil: baseSil.copyWith(sx: baseSil.sx * 1.04, sy: baseSil.sy * 0.97),
          offY: -0.04,
          gaze: const BotHeadGaze(yaw: 5.0, pitch: 17.0, roll: 0.0),
          split: 17.0,
          leftEye: const BotEyeCfg(w: 0.30, h: 0.15, tilt: 18.0),
          rightEye: const BotEyeCfg(w: 0.30, h: 0.15, tilt: -18.0),
          eyeAnchorY: eyeAnchorY,
        );
        return BotFrame.blend(restFrame, target, env);

      case GrokBotActionState.surprised:
        final target = BotFrame(
          sil: baseSil.copyWith(sx: baseSil.sx * 0.95, sy: baseSil.sy * 1.07),
          offY: -0.07,
          gaze: const BotHeadGaze(yaw: 3.0, pitch: -3.0, roll: 0.0),
          split: 19.0,
          leftEye: const BotEyeCfg(w: 0.42, h: 0.46),
          rightEye: const BotEyeCfg(w: 0.42, h: 0.46),
          eyeAnchorY: eyeAnchorY,
        );
        return BotFrame.blend(restFrame, target, env);

      case GrokBotActionState.sleepy:
        // Half-closed drooping screen-space lids + gentle dip
        final target = BotFrame(
          sil: baseSil.copyWith(sx: baseSil.sx * 1.05, sy: baseSil.sy * 0.94),
          offY: 0.04,
          gaze: const BotHeadGaze(yaw: 6.0, pitch: -10.0, roll: -4.0),
          split: 16.0,
          leftEye: const BotEyeCfg(w: 0.20, h: 0.42, open: 0.40),
          rightEye: const BotEyeCfg(w: 0.20, h: 0.42, open: 0.40),
          eyeAnchorY: eyeAnchorY,
        );
        return BotFrame.blend(restFrame, target, env);
    }
  }
}
