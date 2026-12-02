import 'package:flutter/material.dart';

import '../../models/muscle.dart';

/// Half-body drawing, split down the middle with the cut facing out: the
/// front half sits on the left (body axis on its left edge) and the back
/// half on the right (axis on its right edge), arms toward the center.
///
/// Shapes are drawn in "axis" units: x from 0 (body axis) to 42 (hand), y
/// from 0 (top of the head) to [_maxY] (soles), 8 heads tall. The back half
/// mirrors them.
const double _minX = -1;
const double _maxX = 44;
const double _maxY = 272;
const double bodyHalfAspect = (_maxX - _minX) / _maxY;

typedef _Pts = List<Offset>;

const _Pts _deltoid = [
  Offset(25, 52),
  Offset(34, 55),
  Offset(38, 61),
  Offset(40, 70),
  Offset(38, 77),
  Offset(33, 78),
  Offset(30, 70),
  Offset(28, 60),
];
const _Pts _upperArm = [
  Offset(30, 80),
  Offset(34, 79),
  Offset(39, 81),
  Offset(40, 90),
  Offset(38, 99),
  Offset(33, 101),
  Offset(31, 94),
  Offset(29, 86),
];
const _Pts _forearm = [
  Offset(32, 104),
  Offset(39, 103),
  Offset(42, 110),
  Offset(42, 121),
  Offset(40, 133),
  Offset(34, 134),
  Offset(33, 124),
  Offset(32, 114),
];
const _Pts _hand = [
  Offset(33, 138),
  Offset(40, 138),
  Offset(42, 146),
  Offset(41, 155),
  Offset(38, 160),
  Offset(35, 160),
  Offset(33, 152),
  Offset(32, 144),
];

/// Region shapes per view. A muscle may be missing from a view.
const Map<BodyView, Map<Muscle, _Pts>> _regions = {
  BodyView.front: {
    Muscle.ombros: _deltoid,
    Muscle.peito: [
      Offset(0, 50),
      Offset(10, 48),
      Offset(20, 51),
      Offset(26, 57),
      Offset(29, 66),
      Offset(28, 74),
      Offset(22, 80),
      Offset(12, 82),
      Offset(4, 81),
      Offset(0, 80),
    ],
    Muscle.biceps: _upperArm,
    Muscle.antebraco: _forearm,
    Muscle.core: [
      Offset(0, 84),
      Offset(10, 85),
      Offset(20, 83),
      Offset(25, 88),
      Offset(24, 104),
      Offset(25, 116),
      Offset(23, 126),
      Offset(14, 131),
      Offset(0, 133),
    ],
    Muscle.quadriceps: [
      Offset(12, 138),
      Offset(18, 134),
      Offset(26, 130),
      Offset(28, 146),
      Offset(27, 162),
      Offset(24, 178),
      Offset(21, 191),
      Offset(13, 195),
      Offset(8, 186),
      Offset(6, 178),
      Offset(8, 168),
      Offset(11, 152),
    ],
    Muscle.adutores: [
      Offset(2, 142),
      Offset(12, 138),
      Offset(11, 152),
      Offset(8, 168),
      Offset(6, 178),
      Offset(4, 160),
    ],
  },
  BodyView.back: {
    Muscle.trapezio: [
      Offset(0, 36),
      Offset(9, 40),
      Offset(10, 46),
      Offset(20, 49),
      Offset(28, 53),
      Offset(20, 58),
      Offset(12, 66),
      Offset(5, 80),
      Offset(0, 92),
    ],
    Muscle.ombros: _deltoid,
    Muscle.costas: [
      Offset(0, 94),
      Offset(5, 82),
      Offset(12, 68),
      Offset(20, 60),
      Offset(27, 60),
      Offset(29, 68),
      Offset(28, 78),
      Offset(26, 90),
      Offset(24, 104),
      Offset(15, 114),
      Offset(0, 118),
    ],
    Muscle.triceps: _upperArm,
    Muscle.gluteos: [
      Offset(0, 126),
      Offset(12, 124),
      Offset(25, 122),
      Offset(28, 134),
      Offset(27, 146),
      Offset(20, 154),
      Offset(10, 156),
      Offset(0, 153),
    ],
    Muscle.posterior: [
      Offset(3, 157),
      Offset(10, 158),
      Offset(20, 156),
      Offset(27, 151),
      Offset(27, 162),
      Offset(24, 178),
      Offset(21, 191),
      Offset(14, 195),
      Offset(7, 190),
      Offset(5, 174),
    ],
    Muscle.panturrilhas: [
      Offset(8, 206),
      Offset(15, 204),
      Offset(22, 207),
      Offset(23, 220),
      Offset(20, 233),
      Offset(14, 239),
      Offset(9, 236),
      Offset(7, 222),
    ],
  },
};

/// Outer outline of the half body, from the chin around the arm and down
/// to the crotch (same for front and back). The axis closes it.
const _Pts _silhouette = [
  Offset(0, 34),
  Offset(7, 35),
  Offset(9, 40),
  Offset(10, 45),
  Offset(18, 48),
  Offset(28, 51),
  Offset(34, 55),
  Offset(38, 61),
  Offset(40, 70),
  Offset(40, 80),
  Offset(39, 92),
  Offset(40, 100),
  Offset(42, 110),
  Offset(42, 121),
  Offset(40, 134),
  Offset(42, 142),
  Offset(42, 152),
  Offset(40, 159),
  Offset(36, 162),
  Offset(33, 158),
  Offset(32, 148),
  Offset(33, 138),
  Offset(33, 128),
  Offset(32, 116),
  Offset(31, 106),
  Offset(30, 96),
  Offset(29, 86),
  Offset(28, 75),
  Offset(27, 80),
  Offset(26, 92),
  Offset(24, 104),
  Offset(25, 116),
  Offset(27, 126),
  Offset(28, 136),
  Offset(28, 148),
  Offset(27, 162),
  Offset(25, 177),
  Offset(22, 192),
  Offset(21, 201),
  Offset(22, 212),
  Offset(22, 223),
  Offset(19, 237),
  Offset(16, 251),
  Offset(16, 259),
  Offset(19, 266),
  Offset(19, 271),
  Offset(3, 271),
  Offset(3, 264),
  Offset(4, 256),
  Offset(6, 240),
  Offset(7, 224),
  Offset(6, 212),
  Offset(5, 200),
  Offset(6, 186),
  Offset(5, 168),
  Offset(3, 150),
  Offset(0, 141),
];

/// Parts drawn as outline only, to complete the body.
const Map<BodyView, List<_Pts>> _plain = {
  BodyView.front: [
    [
      Offset(0, 35),
      Offset(7, 36),
      Offset(9, 41),
      Offset(10, 46),
      Offset(18, 49),
      Offset(25, 52),
      Offset(10, 48),
      Offset(0, 49),
    ], // neck
    _hand,
    [
      Offset(0, 133),
      Offset(14, 131),
      Offset(23, 126),
      Offset(27, 129),
      Offset(18, 134),
      Offset(12, 138),
      Offset(2, 142),
      Offset(0, 140),
    ], // hips
    [
      Offset(9, 197),
      Offset(20, 195),
      Offset(21, 203),
      Offset(15, 207),
      Offset(9, 204),
    ], // knee
    [
      Offset(8, 208),
      Offset(21, 206),
      Offset(22, 219),
      Offset(19, 235),
      Offset(16, 251),
      Offset(8, 254),
      Offset(7, 237),
      Offset(7, 221),
    ], // shin
    [
      Offset(4, 257),
      Offset(16, 257),
      Offset(19, 266),
      Offset(19, 271),
      Offset(3, 271),
    ], // foot
  ],
  BodyView.back: [
    _forearm,
    _hand,
    [
      Offset(0, 118),
      Offset(15, 114),
      Offset(24, 104),
      Offset(25, 116),
      Offset(25, 122),
      Offset(12, 124),
      Offset(0, 126),
    ], // lower back
    [
      Offset(8, 196),
      Offset(21, 194),
      Offset(21, 203),
      Offset(8, 204),
    ], // back of the knee
    [
      Offset(9, 238),
      Offset(14, 240),
      Offset(19, 237),
      Offset(16, 252),
      Offset(8, 255),
    ], // achilles
    [
      Offset(4, 257),
      Offset(16, 257),
      Offset(17, 266),
      Offset(16, 271),
      Offset(3, 271),
    ], // heel
  ],
};

/// Open lines inside the shapes (abs, muscle heads, shoulder blade...).
const Map<BodyView, List<_Pts>> _details = {
  BodyView.front: [
    [Offset(9, 86), Offset(9, 128)],
    [Offset(0, 96), Offset(9, 96)],
    [Offset(0, 107), Offset(9, 107)],
    [Offset(0, 118), Offset(9, 118)],
    [Offset(17, 140), Offset(19, 160), Offset(17, 186)],
    [Offset(12, 212), Offset(11, 240)],
  ],
  BodyView.back: [
    [
      Offset(6, 62),
      Offset(18, 60),
      Offset(22, 68),
      Offset(15, 82),
      Offset(6, 77),
    ], // shoulder blade
    [Offset(14, 158), Offset(15, 192)],
    [Offset(15, 206), Offset(15, 234)],
    [Offset(8, 200), Offset(20, 199)],
    [Offset(3, 154), Offset(24, 152)],
  ],
};

/// Where an arrow leaves each muscle, in axis units.
const Map<BodyView, Map<Muscle, Offset>> _anchors = {
  BodyView.front: {
    Muscle.ombros: Offset(34, 62),
    Muscle.peito: Offset(14, 66),
    Muscle.biceps: Offset(35, 90),
    Muscle.antebraco: Offset(37, 118),
    Muscle.core: Offset(12, 108),
    Muscle.quadriceps: Offset(18, 165),
    Muscle.adutores: Offset(7, 158),
  },
  BodyView.back: {
    Muscle.trapezio: Offset(10, 50),
    Muscle.ombros: Offset(34, 62),
    Muscle.costas: Offset(16, 90),
    Muscle.triceps: Offset(35, 90),
    Muscle.gluteos: Offset(14, 138),
    Muscle.posterior: Offset(16, 175),
    Muscle.panturrilhas: Offset(15, 220),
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

/// Converts axis units to pixels for a half of [size].
Offset _toPixels(BodyView view, Offset point, Size size) {
  final scale = size.height / _maxY;
  final x = (point.dx - _minX) * scale;
  return Offset(view == BodyView.front ? x : size.width - x, point.dy * scale);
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

  Path _path(_Pts points, Size size, {bool close = true}) => Path()
    ..addPolygon([for (final p in points) _toPixels(view, p, size)], close);

  Paint _line(double width, double alpha) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeJoin = StrokeJoin.round
    ..color = colors.outline.withValues(alpha: alpha);

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.height / _maxY;
    final axisX = _toPixels(view, Offset.zero, size).dx;
    final stroke = _line(1.1, 1);

    // Head: half an oval against the axis.
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(axisX, 18 * scale),
        width: 24 * scale,
        height: 34 * scale,
      ),
      stroke,
    );

    final silhouette = _path(_silhouette, size);
    canvas.drawPath(
      silhouette,
      Paint()..color = colors.outline.withValues(alpha: 0.05),
    );
    canvas.drawPath(silhouette, _line(1.4, 0.75));

    final faint = _line(0.9, 0.4);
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
        canvas.drawPath(path, Paint()..color = fill.withValues(alpha: 0.85));
      }
      canvas.drawPath(path, stroke);
    }
    final detail = _line(0.8, 0.5);
    for (final points in _details[view]!) {
      canvas.drawPath(_path(points, size, close: false), detail);
    }
    if (view == BodyView.back) {
      // Spine: one tick per vertebra along the axis.
      for (var y = 40.0; y <= 122; y += 6) {
        canvas.drawLine(
          _toPixels(view, Offset(0, y), size),
          _toPixels(view, Offset(2.2, y), size),
          _line(0.9, 0.6),
        );
      }
    }
    // Body axis.
    canvas.drawLine(
      Offset(axisX, 0),
      Offset(axisX, size.height),
      _line(1, 0.35),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(BodyHalfPainter old) =>
      old.view != view || old.colors != colors || !_sameStatus(old.status);

  bool _sameStatus(Map<Muscle, MuscleStatus> other) =>
      other.length == status.length &&
      status.entries.every((e) => other[e.key] == e.value);
}
