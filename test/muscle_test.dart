import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:firebased/components/body/body_part_sheet.dart';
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

  group('body parts', () {
    test('every muscle belongs to exactly one part', () {
      for (final muscle in Muscle.values) {
        expect(
          BodyPart.values.where((part) => part.muscles.contains(muscle)),
          hasLength(1),
          reason: muscle.name,
        );
      }
    });

    test('workouts are grouped by part, cardio and unknown last', () {
      final groups = groupWorkoutsByBodyPart([
        _workout('Cardio NE', ['esteira']),
        _workout('Sem catálogo', ['sumiu']),
        _workout('Perna A', ['extensora']),
        _workout('Peito A', ['supino']),
        _workout('Perna B', ['flexora']),
        _workout('Bíceps e tríceps', ['rosca']),
      ], _catalog);
      expect(
        {
          for (final g in groups) g.part: [for (final w in g.workouts) w.name]
        },
        {
          BodyPart.peito: ['Peito A'],
          BodyPart.bracos: ['Bíceps e tríceps'],
          BodyPart.pernas: ['Perna A', 'Perna B'],
          BodyPart.cardio: ['Cardio NE'],
          BodyPart.outros: ['Sem catálogo'],
        },
      );
      expect(groups.last.part, BodyPart.outros);
      expect(
        groups.firstWhere((g) => g.part == BodyPart.pernas).muscles,
        {Muscle.quadriceps, Muscle.posterior},
      );
    });

    test('catalog categories map to parts', () {
      expect(BodyPart.ofCategory('gluteos'), BodyPart.pernas);
      expect(BodyPart.ofCategory('peito'), BodyPart.peito);
      expect(BodyPart.ofCategory('cardio'), BodyPart.cardio);
      expect(BodyPart.ofCategory('outros'), BodyPart.outros);
    });
  });

  group('body map', () {
    BodyPartWorkouts group(BodyPart part, List<String> names,
            [Set<Muscle> muscles = const {}]) =>
        BodyPartWorkouts(
            part, [for (final n in names) _workout(n, [])], muscles);

    testWidgets('one button per part, no overlap, cardio last; tap opens it',
        (tester) async {
      tester.view.physicalSize = const Size(360, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      BodyPartWorkouts? opened;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: BodyWorkoutMap(
            parts: [
              group(BodyPart.cardio, ['C']),
              group(BodyPart.pernas, ['A', 'B'],
                  {Muscle.quadriceps, Muscle.posterior}),
              group(BodyPart.peito, ['P'], {Muscle.peito}),
              group(BodyPart.costas, ['K'], {Muscle.costas}),
              group(BodyPart.ombros, ['O'], {Muscle.ombros}),
            ],
            status: const {Muscle.peito: MuscleStatus.primary},
            onOpen: (g) => opened = g,
          ),
        ),
      ));
      final rects = [
        for (final part in [
          BodyPart.ombros,
          BodyPart.peito,
          BodyPart.costas,
          BodyPart.pernas,
          BodyPart.cardio,
        ])
          tester.getRect(find.byKey(ValueKey('body-map-${part.name}'))),
      ];
      for (var i = 1; i < rects.length; i++) {
        expect(rects[i].top >= rects[i - 1].bottom, isTrue);
      }
      await tester.tap(find.text('Pernas (2)'));
      expect(opened?.part, BodyPart.pernas);
      expect(tester.takeException(), isNull);
    });

    testWidgets('sheet lists the workouts and offers a new one',
        (tester) async {
      final calls = <String>[];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showBodyPartSheet(
                context,
                group(BodyPart.peito, ['Peito A', 'Peito B']),
                onStart: (w) => calls.add(w.name),
                onCreate: () => calls.add('novo'),
              ),
              child: const Text('abrir'),
            ),
          ),
        ),
      ));
      for (final option in ['Peito B', 'Criar novo treino']) {
        await tester.tap(find.text('abrir'));
        await tester.pumpAndSettle();
        expect(find.text('Peito A'), findsOneWidget);
        await tester.tap(find.text(option));
        await tester.pumpAndSettle();
        expect(find.text('Peito A'), findsNothing);
      }
      expect(calls, ['Peito B', 'novo']);
    });
  });
}
