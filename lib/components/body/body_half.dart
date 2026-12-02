import 'package:flutter/material.dart';

import '../../models/muscle.dart';

/// Half-body drawing: the front half sits on the left (body axis on its
/// right edge) and the back half on the right (axis on its left edge), so
/// side by side they read as one body split down the middle.
///
/// Shapes are drawn in "front-left" units: x from [_minX] (hand) to 100
/// (axis), y from 0 (head) to [_maxY] (feet). The back half mirrors them.
const double _minX = 44;
const double _maxY = 272;
const double bodyHalfAspect = (100 - _minX) / _maxY;

typedef _Pts = List<Offset>;

/// Region shapes per view. A muscle may be missing from a view.
const Map<BodyView, Map<Muscle, _Pts>> _regions = {
  BodyView.front: {
    Muscle.ombros: [
      Offset(73, 56),
      Offset(63, 60),
      Offset(57, 70),
      Offset(56, 86),
      Offset(63, 88),
      Offset(68, 78),
      Offset(75, 63),
    ],
    Muscle.peito: [
      Offset(100, 60),
      Offset(77, 60),
      Offset(70, 74),
      Offset(70, 88),
      Offset(80, 96),
      Offset(100, 96),
    ],
    Muscle.biceps: [
      Offset(56, 90),
      Offset(63, 90),
      Offset(68, 100),
      Offset(66, 120),
      Offset(56, 120),
      Offset(53, 104),
    ],
    Muscle.antebraco: [
      Offset(54, 124),
      Offset(66, 124),
      Offset(64, 140),
      Offset(59, 162),
      Offset(51, 162),
      Offset(51, 142),
    ],
    Muscle.core: [
      Offset(100, 99),
      Offset(81, 99),
      Offset(74, 112),
      Offset(76, 142),
      Offset(82, 152),
      Offset(100, 154),
    ],
    Muscle.quadriceps: [
      Offset(74, 172),
      Offset(94, 172),
      Offset(95, 190),
      Offset(91, 216),
      Offset(80, 218),
      Offset(73, 198),
    ],
    Muscle.adutores: [
      Offset(99, 170),
      Offset(97, 172),
      Offset(97, 196),
      Offset(94, 212),
      Offset(99, 188),
    ],
  },
  BodyView.back: {
    Muscle.trapezio: [
      Offset(100, 44),
      Offset(92, 45),
      Offset(74, 56),
      Offset(84, 62),
      Offset(100, 68),
    ],
    Muscle.ombros: [
      Offset(73, 56),
      Offset(63, 60),
      Offset(57, 70),
      Offset(56, 86),
      Offset(63, 88),
      Offset(68, 78),
      Offset(75, 63),
    ],
    Muscle.costas: [
      Offset(100, 70),
      Offset(84, 64),
      Offset(76, 64),
      Offset(70, 78),
      Offset(71, 96),
      Offset(79, 114),
      Offset(100, 122),
    ],
    Muscle.triceps: [
      Offset(56, 90),
      Offset(63, 90),
      Offset(68, 100),
      Offset(66, 120),
      Offset(56, 120),
      Offset(53, 104),
    ],
    Muscle.gluteos: [
      Offset(100, 152),
      Offset(80, 150),
      Offset(73, 160),
      Offset(74, 176),
      Offset(86, 182),
      Offset(100, 178),
    ],
    Muscle.posterior: [
      Offset(74, 180),
      Offset(86, 184),
      Offset(97, 182),
      Offset(95, 196),
      Offset(91, 216),
      Offset(80, 218),
      Offset(73, 198),
    ],
    Muscle.panturrilhas: [
      Offset(79, 230),
      Offset(92, 230),
      Offset(93, 244),
      Offset(89, 258),
      Offset(83, 258),
      Offset(78, 244),
    ],
  },
};

/// Outer outline of the half body (same for front and back).
const _Pts _silhouette = [
  Offset(100, 40),
  Offset(93, 41),
  Offset(92, 47),
  Offset(74, 54),
  Offset(61, 59),
  Offset(54, 71),
  Offset(53, 90),
  Offset(51, 104),
  Offset(52, 122),
  Offset(49, 142),
  Offset(48, 164),
  Offset(47, 178),
  Offset(52, 187),
  Offset(59, 185),
  Offset(61, 168),
  Offset(65, 142),
  Offset(69, 122),
  Offset(70, 100),
  Offset(71, 92),
  Offset(73, 112),
  Offset(74, 140),
  Offset(72, 158),
  Offset(71, 172),
  Offset(72, 198),
  Offset(79, 220),
  Offset(77, 244),
  Offset(81, 259),
  Offset(75, 270),
  Offset(93, 270),
  Offset(92, 258),
  Offset(94, 230),
  Offset(95, 216),
  Offset(98, 192),
  Offset(100, 172),
];

/// Parts drawn as outline only, to complete the silhouette.
const Map<BodyView, List<_Pts>> _plain = {
  BodyView.front: [
    [
      Offset(100, 44),
      Offset(92, 45),
      Offset(74, 56),
      Offset(77, 60),
      Offset(100, 60)
    ], // neck to shoulder
    [Offset(54, 124), Offset(51, 142), Offset(51, 124)], // keeps elbow line
    [
      Offset(51, 166),
      Offset(59, 166),
      Offset(58, 182),
      Offset(52, 184),
      Offset(49, 176)
    ], // hand
    [
      Offset(100, 156),
      Offset(82, 154),
      Offset(74, 162),
      Offset(74, 170),
      Offset(96, 170),
      Offset(100, 167)
    ], // hips
    [Offset(80, 221), Offset(91, 221), Offset(90, 228), Offset(81, 228)],
    [Offset(80, 231), Offset(91, 231), Offset(90, 258), Offset(83, 258)],
    [Offset(82, 261), Offset(91, 261), Offset(92, 268), Offset(77, 268)],
  ],
  BodyView.back: [
    [
      Offset(54, 124),
      Offset(66, 124),
      Offset(64, 140),
      Offset(59, 162),
      Offset(51, 162),
      Offset(51, 142)
    ], // forearm
    [
      Offset(51, 166),
      Offset(59, 166),
      Offset(58, 182),
      Offset(52, 184),
      Offset(49, 176)
    ], // hand
    [
      Offset(100, 124),
      Offset(79, 117),
      Offset(76, 140),
      Offset(80, 148),
      Offset(100, 150)
    ], // lower back
    [Offset(80, 221), Offset(91, 221), Offset(90, 228), Offset(81, 228)],
    [Offset(82, 261), Offset(91, 261), Offset(92, 268), Offset(77, 268)],
  ],
};

/// Where an arrow leaves each muscle, in front-left units.
const Map<BodyView, Map<Muscle, Offset>> _anchors = {
  BodyView.front: {
    Muscle.ombros: Offset(63, 72),
    Muscle.peito: Offset(86, 78),
    Muscle.biceps: Offset(60, 104),
    Muscle.antebraco: Offset(58, 140),
    Muscle.core: Offset(88, 124),
    Muscle.quadriceps: Offset(84, 192),
    Muscle.adutores: Offset(97, 190),
  },
  BodyView.back: {
    Muscle.trapezio: Offset(90, 54),
    Muscle.ombros: Offset(63, 72),
    Muscle.costas: Offset(86, 92),
    Muscle.triceps: Offset(60, 104),
    Muscle.gluteos: Offset(87, 164),
    Muscle.posterior: Offset(86, 198),
    Muscle.panturrilhas: Offset(86, 244),
  },
};

/// Fill colors for the week status (none = outline only).
class BodyColors {
  const BodyColors({
    required this.outline,
    this.primary = const Color(0xFF3DDC84),
    this.secondary = const Color(0xFFFF8A00),
  });

  final Color outline;
  final Color primary;
  final Color secondary;
}

/// Converts front-left units to pixels for a half of [size].
Offset _toPixels(BodyView view, Offset point, Size size) {
  final scale = size.height / _maxY;
  final x = view == BodyView.front ? point.dx - _minX : 100 - point.dx;
  return Offset(x * scale, point.dy * scale);
}

/// Anchor of [muscle] in a half of [size], or null if not drawn there.
Offset? bodyAnchor(BodyView view, Muscle muscle, Size size) {
  final point = _anchors[view]?[muscle];
  return point == null ? null : _toPixels(view, point, size);
}

class BodyHalfPainter extends CustomPainter {
  BodyHalfPainter({
    required this.view,
    required this.status,
    required this.colors,
  });

  final BodyView view;
  final Map<Muscle, MuscleStatus> status;
  final BodyColors colors;

  Path _path(_Pts points, Size size) => Path()
    ..addPolygon([for (final p in points) _toPixels(view, p, size)], true);

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..strokeJoin = StrokeJoin.round
      ..color = colors.outline;
    final faint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = colors.outline.withValues(alpha: 0.45);

    // Head: half an oval against the axis.
    final scale = size.height / _maxY;
    final headWidth = 15 * scale;
    final headRect = Rect.fromLTWH(
      view == BodyView.front ? size.width - headWidth : -headWidth,
      4 * scale,
      headWidth * 2,
      36 * scale,
    );
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.drawOval(headRect, stroke);
    canvas.restore();

    canvas.drawPath(
      _path(_silhouette, size),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..strokeJoin = StrokeJoin.round
        ..color = colors.outline.withValues(alpha: 0.6),
    );
    for (final points in _plain[view]!) {
      canvas.drawPath(_path(points, size), faint);
    }
    for (final entry in _regions[view]!.entries) {
      final path = _path(entry.value, size);
      final fill = switch (status[entry.key] ?? MuscleStatus.none) {
        MuscleStatus.primary => colors.primary,
        MuscleStatus.secondary => colors.secondary,
        MuscleStatus.none => null,
      };
      if (fill != null) {
        canvas.drawPath(path, Paint()..color = fill.withValues(alpha: 0.8));
      }
      canvas.drawPath(path, stroke);
    }
    // Body axis.
    final axisX = view == BodyView.front ? size.width : 0.0;
    canvas.drawLine(
      Offset(axisX, 4 * scale),
      Offset(axisX, size.height),
      faint..color = colors.outline.withValues(alpha: 0.25),
    );
  }

  @override
  bool shouldRepaint(BodyHalfPainter old) =>
      old.view != view || old.colors != colors || !_sameStatus(old.status);

  bool _sameStatus(Map<Muscle, MuscleStatus> other) =>
      other.length == status.length &&
      status.entries.every((e) => other[e.key] == e.value);
}
