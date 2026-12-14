import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebased/components/last_executions_dialog.dart';
import 'package:firebased/models/machine_configuration.dart';
import 'package:firebased/models/machine_history.dart';
import 'package:firebased/models/workout.dart';
import 'package:firebased/models/workout_execution_flow.dart';
import 'package:firebased/models/workout_session.dart';
import 'package:firebased/screens/workout_execution_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

MachineProfile _machine(String id, {bool hasBase = true}) => MachineProfile(
      exerciseId: id,
      exerciseName: 'Máquina $id',
      category: 'peito',
      ownerUid: 'u',
      currentSets: hasBase ? 3 : null,
      currentRepetitions: hasBase ? 12 : null,
      currentWeightKg: hasBase ? 40 : null,
    );

ExerciseExecution _done(
  List<(int, double)> sets, {
  String id = 'a',
  String? category,
  String status = ExerciseExecutionStatus.completed,
  DateTime? completedAt,
}) =>
    ExerciseExecution(
      exerciseId: id,
      exerciseName: 'Máquina $id',
      category: category,
      completed: true,
      status: status,
      completedAt: completedAt,
      perceivedEffort: PerceivedEffort.adequate,
      sets: [
        for (final (index, (reps, kg)) in sets.indexed)
          ExerciseSet(setNumber: index + 1, reps: reps, weightKg: kg),
      ],
    );

void main() {
  group('finish order', () {
    test('done by time, then partial, then undone', () {
      final entries = createPendingEntriesFromMachines(
        ['a', 'b', 'c', 'd'].map(_machine),
      );
      SessionExerciseEntry withExecution(int i, ExerciseExecution e) =>
          entries[i].copyWith(execution: e);
      final ordered = entriesInFinishOrder([
        withExecution(
            0, _done([(10, 10)], completedAt: DateTime(2026, 12, 14, 20))),
        withExecution(
          1,
          _done(const [], status: ExerciseExecutionStatus.skipped),
        ),
        withExecution(
          2,
          _done([(8, 10)], status: ExerciseExecutionStatus.partial),
        ),
        withExecution(
            3, _done([(10, 10)], completedAt: DateTime(2026, 12, 14, 19))),
      ]);
      expect(ordered.map((e) => e.originalIndex), [3, 0, 2, 1]);
    });

    test('finish time and bi-set survive saving', () {
      final at = DateTime(2026, 12, 14, 19, 30);
      final restored = ExerciseExecution.fromMap(
        _done([(10, 10)], completedAt: at).copyWith(biSetWith: 'b').toMap(),
      );
      expect(restored.completedAt, at);
      expect(restored.biSetWith, 'b');
      expect(_done([(1, 1)]).toMap().containsKey('completedAt'), isFalse);
      expect(Timestamp.fromDate(at).toDate(), at);
    });
  });

  group('base of a new machine', () {
    test('most used load, heavier and higher reps on a tie', () {
      expect(
        baseFromExecution(_done([(17, 50), (15, 75), (15, 75), (15, 75)])),
        (sets: 4, repetitions: 15, weightKg: 75.0),
      );
      expect(
        baseFromExecution(_done([(10, 20), (10, 20), (9, 25), (8, 25)])),
        (sets: 4, repetitions: 9, weightKg: 25.0),
      );
    });

    test('bodyweight has no load; cardio and unfinished give no base', () {
      expect(
        baseFromExecution(_done([(12, 0), (10, 0), (10, 0)])),
        (sets: 3, repetitions: 10, weightKg: null),
      );
      expect(baseFromExecution(_done([(1, 1)], category: 'cardio')), isNull);
      expect(
        baseFromExecution(
          _done([(10, 20)], status: ExerciseExecutionStatus.partial),
        ),
        isNull,
      );
      expect(baseFromExecution(_done(const [])), isNull);
    });

    test('only a machine without configuration needs a base', () {
      expect(_machine('a', hasBase: false).hasBase, isFalse);
      expect(_machine('a').hasBase, isTrue);
    });
  });

  group('bi-set links', () {
    test('drops the link when one machine has no sets', () {
      var entries = createPendingEntriesFromMachines(['a', 'b'].map(_machine));
      entries = linkBiSet(entries, entries[0], entries[1]);
      expect(biSetPartner(entries, entries[0]), entries[1]);
      expect(biSetPartner(entries, entries[1]), entries[0]);

      entries = replaceEntryExecution(
        entries,
        0,
        entries[0].execution.copyWith(sets: _done([(10, 10)]).sets),
      );
      expect(
        withoutUndoneBiSets(entries).map((e) => e.execution.biSetWith),
        [null, null],
      );
      entries = replaceEntryExecution(
        entries,
        1,
        entries[1].execution.copyWith(sets: _done([(10, 10)]).sets),
      );
      expect(
        withoutUndoneBiSets(entries).map((e) => e.execution.biSetWith),
        ['b', 'a'],
      );
    });
  });

  testWidgets('bi-set alternates after each set and ends machine by machine',
      (tester) async {
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: WorkoutExecutionScreen(
        workout: Workout(
          id: 'w',
          name: 'Treino',
          ownerUid: 'u',
          machineIds: const ['a', 'b', 'c'],
        ),
        machines: ['a', 'b', 'c'].map(_machine).toList(),
      ),
    ));
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Finder bar(String id) => find.byKey(ValueKey('bi-set-$id'));
    bool active(String id) => tester.widget<ListTile>(bar(id)).selected;
    Future<void> addSet() async {
      await tap(find.text('Adicionar série'));
      await tap(find.text('Adicionar'));
    }

    Future<void> finish() async {
      await tap(find.text('Concluir exercício'));
      await tap(find.text('Adequado'));
      await tap(find.text('Concluir máquina'));
    }

    await tap(find.text('Pular aquecimento'));
    await tap(find.text('Iniciar exercício').first);
    expect(find.text('Histórico'), findsOneWidget);
    expect(bar('a'), findsNothing);

    await tap(find.text('Bi-set'));
    await tap(find.text('Máquina c'));
    expect(active('a'), isTrue);

    await addSet();
    expect(active('c'), isTrue);
    await addSet();
    expect(active('a'), isTrue);
    expect(find.text('1 série'), findsNWidgets(2));

    // Tapping the other machine switches by hand.
    await tap(bar('c'));
    expect(active('c'), isTrue);

    // Finishing c goes to a, not to the list; then sets stay on a.
    await finish();
    expect(active('a'), isTrue);
    await addSet();
    expect(active('a'), isTrue);
    await finish();

    expect(find.text('Escolha o próximo exercício'), findsOneWidget);
    expect(find.text('Bi-set com Máquina a'), findsOneWidget);
    // Finished ones after the pending one, in finish order.
    double top(String id) => tester.getTopLeft(find.text('Máquina $id')).dy;
    expect(top('b') < top('c'), isTrue);
    expect(top('c') < top('a'), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('bi-set can be undone and keeps the sets', (tester) async {
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: WorkoutExecutionScreen(
        workout: Workout(
          id: 'w',
          name: 'Treino',
          ownerUid: 'u',
          machineIds: const ['a', 'b'],
        ),
        machines: [_machine('a'), _machine('b', hasBase: false)],
      ),
    ));
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(find.text('Pular aquecimento'));
    await tap(find.text('Iniciar exercício').first);
    await tap(find.text('Bi-set'));
    await tap(find.text('Máquina b'));
    await tap(find.text('Adicionar série'));
    await tap(find.text('Adicionar'));
    // Now on b, a machine without base.
    expect(find.text('Máquina sem base: esta execução vira a base.'),
        findsOneWidget);
    await tap(find.byKey(const ValueKey('bi-set-a')));
    await tap(find.text('Desfazer bi-set'));
    expect(find.byKey(const ValueKey('bi-set-a')), findsNothing);
    expect(find.text('Série 1: 12 reps, 40 kg'), findsOneWidget);
  });

  group('last executions', () {
    WorkoutSession session(
      int day,
      List<ExerciseExecution> exercises, {
      String status = WorkoutSessionStatus.completed,
    }) =>
        WorkoutSession(
          workoutId: 'w',
          workoutName: 'Costas NE',
          ownerUid: 'u',
          performedAt: DateTime(2026, 12, day),
          status: status,
          exercises: exercises,
        );

    test('only finished sessions with sets of that machine', () {
      final found = machineExecutionsIn([
        session(
            12,
            [
              _done([(10, 10)])
            ],
            status: WorkoutSessionStatus.abandoned),
        session(11, [
          _done([(1, 1)], id: 'b'),
          _done([(10, 20)]),
        ]),
        session(10, [_done(const [])]),
        session(9, [
          _done([(8, 20)])
        ]),
      ], 'a');
      expect(found.map((e) => e.session.performedAt!.day), [11, 9]);
    });

    testWidgets('dialog shows date, grouped sets and effort', (tester) async {
      Future<void> pump(Future<List<MachineExecution>> executions) async {
        await tester.pumpWidget(MaterialApp(
          home: LastExecutionsDialog(
            key: UniqueKey(),
            exerciseName: 'Pull Down',
            executions: executions,
          ),
        ));
        await tester.pump();
      }

      final execution = _done([(12, 42.5), (12, 42.5), (10, 50)]);
      await pump(Future.value([
        (session: session(11, [execution]), execution: execution),
      ]));
      expect(find.text('11/12/2026'), findsOneWidget);
      expect(find.text('2× 12 reps · 42,5 kg'), findsOneWidget);
      expect(find.text('1× 10 reps · 50 kg'), findsOneWidget);
      expect(find.text('Adequado'), findsOneWidget);

      await pump(Future.value(const []));
      expect(find.text('Você ainda não fez esta máquina.'), findsOneWidget);
    });
  });
}
