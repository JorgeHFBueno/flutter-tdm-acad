import 'package:firebased/models/machine_configuration.dart';
import 'package:firebased/models/watch_companion.dart';
import 'package:firebased/models/workout_session.dart';
import 'package:flutter_test/flutter_test.dart';

const _config = ResolvedExerciseConfiguration(
  configuredSets: 4,
  configuredRepetitions: 12,
  configuredWeightKg: 20,
  observation: '',
  hasMachine: true,
  isComplete: true,
);

ExerciseExecution _execution(
  List<ExerciseSet> sets, {
  bool completed = false,
  String? category,
  String? type,
  bool loadPerSide = false,
}) =>
    ExerciseExecution(
      exerciseName: 'Cross Alto',
      sets: sets,
      completed: completed,
      category: category,
      type: type,
      loadPerSide: loadPerSide,
    );

ExerciseSet _set(int n, int reps, double kg) =>
    ExerciseSet(setNumber: n, reps: reps, weightKg: kg);

WatchAction _tap(WatchActionType type,
        {int sets = 0, String key = 'k', String? effort}) =>
    WatchAction(type: type, key: key, sets: sets, effort: effort);

void main() {
  group('nextSetValues', () {
    test('uses the configuration before the first set', () {
      final next =
          nextSetValues(sets: const [], config: _config, bodyweight: false);
      expect(next.reps, 12);
      expect(next.weightKg, 20);
    });

    test('repeats the last set', () {
      final next = nextSetValues(
        sets: [_set(1, 12, 20), _set(2, 10, 22.5)],
        config: _config,
        bodyweight: false,
      );
      expect(next.reps, 10);
      expect(next.weightKg, 22.5);
    });

    test('bodyweight has no load', () {
      final next =
          nextSetValues(sets: const [], config: _config, bodyweight: true);
      expect(next.weightKg, 0);
    });
  });

  test('watchStateFor shows done sets, goal and next load', () {
    final state = watchStateFor(
      key: 'k',
      exerciseName: 'Cross Alto',
      execution: _execution([_set(1, 10, 10)], loadPerSide: true),
      config: _config,
    );
    expect(state.toJson(), {
      'key': 'k',
      'exercise': 'Cross Alto',
      'sets': 1,
      'goal': 4,
      'load': '10 kg/lado',
      'reps': 10,
    });
  });

  group('WatchAction.fromJson', () {
    test('reads the queued tap', () {
      final action = WatchAction.fromJson(
          {'action': 'repetir', 'key': 'k', 'sets': 2, 'at': 1});
      expect(action?.type, WatchActionType.repeat);
      expect(action?.key, 'k');
      expect(action?.sets, 2);
      final done = WatchAction.fromJson(
          {'action': 'concluir', 'key': 'k', 'sets': 1, 'effort': 'adequate'});
      expect(done?.type, WatchActionType.complete);
      expect(done?.effort, PerceivedEffort.adequate);
    });

    test('ignores malformed items', () {
      expect(WatchAction.fromJson(null), isNull);
      expect(WatchAction.fromJson({'action': 'x', 'key': 'k', 'sets': 1}),
          isNull);
      expect(WatchAction.fromJson({'action': 'repetir', 'sets': 1}), isNull);
      // "Concluir" needs one of the watch efforts.
      expect(WatchAction.fromJson({'action': 'concluir', 'key': 'k', 'sets': 1}),
          isNull);
      expect(
          WatchAction.fromJson({
            'action': 'concluir',
            'key': 'k',
            'sets': 1,
            'effort': PerceivedEffort.reducedReps,
          }),
          isNull);
    });
  });

  test('watch efforts leave out the reduced ones', () {
    expect(watchEfforts, [
      PerceivedEffort.light,
      PerceivedEffort.adequate,
      PerceivedEffort.highFatigue,
    ]);
    expect(watchEfforts.where(PerceivedEffort.isReduced), isEmpty);
  });

  group('applyWatchAction', () {
    test('repeat adds the next set', () {
      final sets = applyWatchAction(
        _tap(WatchActionType.repeat, sets: 1),
        key: 'k',
        execution: _execution([_set(1, 10, 15)]),
        config: _config,
      )!
          .sets;
      expect(sets, hasLength(2));
      expect(sets.last.setNumber, 2);
      expect(sets.last.reps, 10);
      expect(sets.last.weightKg, 15);
    });

    test('first repeat uses the configuration', () {
      final sets = applyWatchAction(
        _tap(WatchActionType.repeat),
        key: 'k',
        execution: _execution(const []),
        config: _config,
      )!
          .sets;
      expect(sets.single.reps, 12);
      expect(sets.single.weightKg, 20);
    });

    test('complete finishes the exercise with the effort', () {
      final done = applyWatchAction(
        _tap(WatchActionType.complete,
            sets: 2, effort: PerceivedEffort.highFatigue),
        key: 'k',
        execution: _execution([_set(1, 10, 15), _set(2, 10, 15)]),
        config: _config,
      )!;
      expect(done.completed, isTrue);
      expect(done.status, ExerciseExecutionStatus.completed);
      expect(done.perceivedEffort, PerceivedEffort.highFatigue);
      expect(done.sets, hasLength(2));
    });

    test('complete needs at least one set', () {
      expect(
          applyWatchAction(
              _tap(WatchActionType.complete, effort: PerceivedEffort.adequate),
              key: 'k',
              execution: _execution(const []),
              config: _config),
          isNull);
    });

    test('ignores taps that no longer apply', () {
      final execution = _execution([_set(1, 10, 15)]);
      // Another exercise.
      expect(
          applyWatchAction(_tap(WatchActionType.repeat, sets: 1, key: 'x'),
              key: 'k', execution: execution, config: _config),
          isNull);
      // Sets changed since the tap (stale or already applied).
      expect(
          applyWatchAction(_tap(WatchActionType.repeat, sets: 0),
              key: 'k', execution: execution, config: _config),
          isNull);
      // Finished exercise.
      expect(
          applyWatchAction(_tap(WatchActionType.repeat, sets: 1),
              key: 'k',
              execution: _execution([_set(1, 10, 15)], completed: true),
              config: _config),
          isNull);
      // Cardio.
      expect(
          applyWatchAction(_tap(WatchActionType.repeat),
              key: 'k',
              execution: _execution(const [], category: 'cardio'),
              config: _config),
          isNull);
    });

    test('taps apply in order: two repeats then complete', () {
      var execution = _execution([_set(1, 10, 15)]);
      final taps = [
        _tap(WatchActionType.repeat, sets: 1),
        _tap(WatchActionType.repeat, sets: 2),
        _tap(WatchActionType.complete,
            sets: 3, effort: PerceivedEffort.adequate),
        // Late tap after finishing: ignored.
        _tap(WatchActionType.repeat, sets: 3),
      ];
      for (final tap in taps) {
        execution = applyWatchAction(tap,
                key: 'k', execution: execution, config: _config) ??
            execution;
      }
      expect(execution.sets.map((s) => s.setNumber), [1, 2, 3]);
      expect(execution.completed, isTrue);
    });
  });
}
