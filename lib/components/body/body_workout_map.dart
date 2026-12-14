import 'package:flutter/material.dart';

import '../../models/muscle.dart';
import 'body_half.dart';

/// Front half (left) and back half (right) of the body, colored by this
/// week's [status], with one button per body part in between. Arrows come
/// from the muscles its workouts mainly train; parts with no body region
/// (cardio) go last, without arrow. Tapping a button calls [onOpen].
class BodyWorkoutMap extends StatelessWidget {
  const BodyWorkoutMap({
    super.key,
    required this.parts,
    required this.status,
    required this.onOpen,
    this.bodyHeight = 380,
  });

  final List<BodyPartWorkouts> parts;
  final Map<Muscle, MuscleStatus> status;
  final ValueChanged<BodyPartWorkouts> onOpen;
  final double bodyHeight;

  static const double _buttonHeight = 40;
  static const double _gap = 8;
  static const double _sideGap = 10;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = BodyColors(outline: theme.colorScheme.primary);
    return LayoutBuilder(builder: (context, constraints) {
      final halfWidth = bodyHeight * bodyHalfAspect;
      final halfSize = Size(halfWidth, bodyHeight);
      final width = constraints.maxWidth;
      final left = halfWidth + _sideGap;
      final right = width - halfWidth - _sideGap;
      final placed = _place(halfSize);
      final height = placed.isEmpty
          ? bodyHeight
          : [bodyHeight, placed.last.top + _buttonHeight]
              .reduce((a, b) => a > b ? a : b);
      final arrows = [
        for (final p in placed)
          for (final (view, anchor) in p.anchors)
            _Arrow(
              from: view == BodyView.front
                  ? anchor
                  : Offset(width - halfWidth + anchor.dx, anchor.dy),
              to: Offset(view == BodyView.front ? left : right,
                  p.top + _buttonHeight / 2),
            ),
      ];
      return SizedBox(
        height: height,
        child: Stack(
          children: [
            Positioned(
              left: 0,
              top: 0,
              child: CustomPaint(
                size: halfSize,
                painter: BodyHalfPainter(
                    view: BodyView.front, status: status, colors: colors),
              ),
            ),
            Positioned(
              right: 0,
              top: 0,
              child: CustomPaint(
                size: halfSize,
                painter: BodyHalfPainter(
                    view: BodyView.back, status: status, colors: colors),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _ArrowPainter(
                    arrows,
                    theme.colorScheme.primary.withValues(alpha: 0.85),
                  ),
                ),
              ),
            ),
            for (final p in placed)
              Positioned(
                left: left,
                width: right - left,
                top: p.top,
                height: _buttonHeight,
                child: OutlinedButton.icon(
                  key: ValueKey('body-map-${p.group.part.name}'),
                  onPressed: () => onOpen(p.group),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    alignment: Alignment.centerLeft,
                  ),
                  icon: Icon(
                    p.group.part == BodyPart.cardio
                        ? Icons.directions_run
                        : Icons.chevron_right,
                    size: 18,
                  ),
                  label: Text(
                    p.group.workouts.length > 1
                        ? '${p.group.part.label} (${p.group.workouts.length})'
                        : p.group.part.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
          ],
        ),
      );
    });
  }

  /// Buttons sorted by the height of their muscles, pushed down so they never
  /// overlap; parts without a muscle go last.
  List<_Placed> _place(Size halfSize) {
    final withMuscle = <_Placed>[];
    final without = <BodyPartWorkouts>[];
    for (final group in parts) {
      if (group.muscles.isEmpty) {
        without.add(group);
        continue;
      }
      final anchors = [
        for (final muscle in group.muscles)
          (muscle.arrowView, bodyAnchor(muscle.arrowView, muscle, halfSize)!),
      ];
      final height =
          anchors.fold(0.0, (sum, a) => sum + a.$2.dy) / anchors.length;
      withMuscle.add(_Placed(group, anchors, height));
    }
    withMuscle.sort((a, b) => a.top.compareTo(b.top));
    final placed = <_Placed>[];
    var next = 0.0;
    for (final p in withMuscle) {
      final top = (p.top - _buttonHeight / 2).clamp(next, double.infinity);
      placed.add(_Placed(p.group, p.anchors, top));
      next = top + _buttonHeight + _gap;
    }
    for (final group in without) {
      final top =
          next > bodyHeight - _buttonHeight ? next : bodyHeight - _buttonHeight;
      placed.add(_Placed(group, const [], top));
      next = top + _buttonHeight + _gap;
    }
    return placed;
  }
}

class _Placed {
  const _Placed(this.group, this.anchors, this.top);
  final BodyPartWorkouts group;
  final List<(BodyView, Offset)> anchors;
  final double top;
}

class _Arrow {
  const _Arrow({required this.from, required this.to});
  final Offset from;
  final Offset to;
}

class _ArrowPainter extends CustomPainter {
  _ArrowPainter(this.arrows, this.color);

  final List<_Arrow> arrows;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = color
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke;
    final fill = Paint()..color = color;
    for (final arrow in arrows) {
      canvas.drawCircle(arrow.from, 2.5, fill);
      canvas.drawLine(arrow.from, arrow.to, line);
      final direction = (arrow.to - arrow.from);
      final unit = direction / direction.distance;
      final normal = Offset(-unit.dy, unit.dx);
      final tip = arrow.to;
      final base = tip - unit * 7;
      canvas.drawPath(
        Path()
          ..moveTo(tip.dx, tip.dy)
          ..lineTo(base.dx + normal.dx * 4, base.dy + normal.dy * 4)
          ..lineTo(base.dx - normal.dx * 4, base.dy - normal.dy * 4)
          ..close(),
        fill,
      );
    }
  }

  @override
  bool shouldRepaint(_ArrowPainter old) =>
      old.color != color ||
      old.arrows.length != arrows.length ||
      Iterable.generate(arrows.length).any((i) =>
          old.arrows[i].from != arrows[i].from ||
          old.arrows[i].to != arrows[i].to);
}
