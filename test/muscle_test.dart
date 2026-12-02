import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:firebased/components/body/body_workout_map.dart';
import 'package:firebased/models/machine_catalog_item.dart';
import 'package:firebased/models/muscle.dart';
import 'package:firebased/models/workout.dart';
import 'package:firebased/models/workout_session.dart';

MachineCatalogItem _item(String id, String category,
        {String? primary, List<String> secondary = const []}) =>
    MachineCatalogItem(
      id: id,
      popularName: id,
      scientificName: id,
      category: category,
      type: MachineCatalogType.maquina,
      createdByUid: 'admin',
      primaryMuscle: primary,
      secondaryMuscles: secondary,
    );

final _catalog = {
  for (final item in [
    _item('remada', 'costas', primary: 'costas', secondary: ['biceps']),
    _item('supino', 'peito', primary: 'peito', secondary: ['triceps', 'peito']),
    _item('extensora', 'pernas', primary: 'quadriceps'),
    _item('flexora', 'pernas', primary: 'posterior'),
    _item('legacy', 'pernas'),
    _item('esteira', 'cardio', primary: noMuscleKey),
    _item('rosca', 'biceps', primary: 'biceps'),
  ])
    item.id: item,
};

ExerciseExecution _done(String id,
        {bool warmup = false, String? status, bool completed = true}) =>
    ExerciseExecution(
      exerciseId: id,
      exerciseName: id,
      sets: const [],
      isWarmup: warmup,
      completed: completed,
      status: status,
    );

WorkoutSession _session(DateTime at, List<ExerciseExecution> exercises,
        {String status = WorkoutSessionStatus.completed}) =>
    WorkoutSession(
      workoutId: 'w',
      workoutName: 'W',
      ownerUid: 'u',
      status: status,
      performedAt: at,
      exercises: exercises,
    );

Workout _workout(String name, List<String> ids) =>
    Workout(id: name, name: name, ownerUid: 'u', machineIds: ids);

void main() {
  group('machine muscles', () {
    test('stored muscles win, category is the fallback', () {
      final remada = musclesOf(_catalog['remada']!);
      expect(remada.primary, Muscle.costas);
      expect(remada.secondary, {Muscle.biceps});
      expect(musclesOf(_catalog['legacy']!).primary, Muscle.quadriceps);
      expect(musclesOf(_catalog['esteira']!).primary, isNull);
    });

    test('a secondary equal to the primary is dropped', () {
      expect(musclesOf(_catalog['supino']!).secondary, {Muscle.triceps});
    });

    test('catalog round-trips the muscle fields', () {
      final item = MachineCatalogItem.fromMap(
        _catalog['remada']!.toMap(),
        id: 'remada',
      );
      expect(item.primaryMuscle, 'costas');
      expect(item.secondaryMuscles, ['biceps']);
    });
  });

  group('week', () {
    test('starts on Monday 00:00', () {
      expect(weekStart(DateTime(2026, 12, 2, 18)), DateTime(2026, 11, 30));
      expect(weekStart(DateTime(2026, 11, 30, 0, 1)), DateTime(2026, 11, 30));
      expect(weekStart(DateTime(2026, 12, 6, 23)), DateTime(2026, 11, 30));
    });

    test('primary beats secondary; old, unfinished and skipped do not count',
        () {
      final monday = DateTime(2026, 11, 30);
      final status = weeklyMuscleStatus(
        [
          _session(DateTime(2026, 12, 1), [
            _done('remada'),
            _done('rosca', status: ExerciseExecutionStatus.skipped),
            _done('extensora', warmup: true),
            _done('flexora', completed: false),
          ]),
          _session(DateTime(2026, 12, 1), [_done('supino')],
              status: WorkoutSessionStatus.abandoned),
          _session(DateTime(2026, 11, 29), [_done('supino')]),
        ],
        _catalog,
        monday,
      );
      expect(status, {
        Muscle.costas: MuscleStatus.primary,
        Muscle.biceps: MuscleStatus.secondary,
      });
    });

    test('biceps done as primary later still shows primary', () {
      final status = weeklyMuscleStatus(
        [
          _session(DateTime(2026, 12, 1), [_done('remada')]),
          _session(DateTime(2026, 12, 2), [_done('rosca')]),
        ],
        _catalog,
        DateTime(2026, 11, 30),
      );
      expect(status[Muscle.biceps], MuscleStatus.primary);
    });
  });

  group('workouts', () {
    test('muscle is the most common primary, ties go to the first', () {
      expect(
        workoutMuscle(
            _workout('Perna', ['flexora', 'extensora', 'legacy']), _catalog),
        Muscle.quadriceps,
      );
      expect(
        workoutMuscle(_workout('Misto', ['flexora', 'extensora']), _catalog),
        Muscle.posterior,
      );
      expect(workoutMuscle(_workout('Cardio', ['esteira']), _catalog), isNull);
    });

    test('APOSENTADO workouts are retired', () {
      expect(isRetiredWorkout(_workout('APOSENTADO_Peito', [])), isTrue);
      expect(isRetiredWorkout(_workout('aposentado treino', [])), isTrue);
      expect(isRetiredWorkout(_workout('Peito NE', [])), isFalse);
    });
  });

  group('body map', () {
    testWidgets('one button per workout, no overlap, cardio last; tap starts',
        (tester) async {
      tester.view.physicalSize = const Size(360, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Workout? started;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: BodyWorkoutMap(
            workouts: [
              BodyMapWorkout(_workout('Cardio', []), null),
              BodyMapWorkout(_workout('Perna', []), Muscle.quadriceps),
              BodyMapWorkout(_workout('Peito', []), Muscle.peito),
              BodyMapWorkout(_workout('Costas', []), Muscle.costas),
              BodyMapWorkout(_workout('Ombro', []), Muscle.ombros),
            ],
            status: const {Muscle.peito: MuscleStatus.primary},
            onStart: (w) => started = w,
          ),
        ),
      ));
      double top(String name) => tester.getTopLeft(find.text(name)).dy;
      expect(top('Ombro') < top('Peito'), isTrue);
      expect(top('Peito') < top('Costas'), isTrue);
      expect(top('Costas') < top('Perna'), isTrue);
      expect(top('Perna') < top('Cardio'), isTrue);
      final rects = [
        for (final name in ['Ombro', 'Peito', 'Costas', 'Perna', 'Cardio'])
          tester.getRect(find.byKey(ValueKey('body-map-$name'))),
      ];
      for (var i = 1; i < rects.length; i++) {
        expect(rects[i].top >= rects[i - 1].bottom, isTrue);
      }
      await tester.tap(find.text('Costas'));
      expect(started?.name, 'Costas');
      expect(tester.takeException(), isNull);
    });
  });
}
