import 'package:flutter/material.dart';

import '../../models/muscle.dart';
import '../../models/workout.dart';
import 'body_half.dart';

/// A workout on the map and the muscle its arrow comes from (null: no
/// body region, e.g. cardio — listed last, without arrow).
class BodyMapWorkout {
  const BodyMapWorkout(this.workout, this.muscle);
  final Workout workout;
  final Muscle? muscle;
}

/// Front half (left) and back half (right) of the body, colored by this
/// week's [status], with the workouts in between. Each workout has an arrow
/// from the muscle it mainly trains; tapping it starts the workout.
class BodyWorkoutMap extends StatelessWidget {
  const BodyWorkoutMap({
    super.key,
    required this.workouts,
    required this.status,
    required this.onStart,
    this.bodyHeight = 380,
  });

  final List<BodyMapWorkout> workouts;
  final Map<Muscle, MuscleStatus> status;
  final ValueChanged<Workout> onStart;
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
          if (p.anchor != null)
            _Arrow(
              from: p.view == BodyView.front
                  ? p.anchor!
                  : Offset(width - halfWidth + p.anchor!.dx, p.anchor!.dy),
              to: Offset(p.view == BodyView.front ? left : right,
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
                  key: ValueKey('body-map-${p.item.workout.id}'),
                  onPressed: () => onStart(p.item.workout),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    alignment: Alignment.centerLeft,
                  ),
                  icon: Icon(
                    p.item.muscle == null
                        ? Icons.directions_run
                        : Icons.play_arrow,
                    size: 18,
                  ),
                  label: Text(
                    p.item.workout.name,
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

  /// Buttons sorted by the height of their muscle, pushed down so they never
  /// overlap; workouts without a muscle go last.
  List<_Placed> _place(Size halfSize) {
    final withMuscle = <_Placed>[];
    final without = <BodyMapWorkout>[];
    for (final item in workouts) {
      final muscle = item.muscle;
      if (muscle == null) {
        without.add(item);
        continue;
      }
      final view = muscle.arrowView;
      final anchor = bodyAnchor(view, muscle, halfSize)!;
      withMuscle.add(_Placed(item, view, anchor, anchor.dy));
    }
    withMuscle.sort((a, b) => a.top.compareTo(b.top));
    final placed = <_Placed>[];
    var next = 0.0;
    for (final p in withMuscle) {
      final top = (p.top - _buttonHeight / 2).clamp(next, double.infinity);
      placed.add(_Placed(p.item, p.view, p.anchor, top));
      next = top + _buttonHeight + _gap;
    }
    for (final item in without) {
      final top =
          next > bodyHeight - _buttonHeight ? next : bodyHeight - _buttonHeight;
      placed.add(_Placed(item, BodyView.front, null, top));
      next = top + _buttonHeight + _gap;
    }
    return placed;
  }
}

class _Placed {
  const _Placed(this.item, this.view, this.anchor, this.top);
  final BodyMapWorkout item;
  final BodyView view;
  final Offset? anchor;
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
