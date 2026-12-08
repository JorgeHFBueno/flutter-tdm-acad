import 'machine_configuration.dart';
import 'workout_session.dart';

/// Reps and load the next set starts with: the last set, else the machine's
/// configuration. Same values the "Adicionar série" dialog opens with.
({int reps, double weightKg}) nextSetValues({
  required List<ExerciseSet> sets,
  required ResolvedExerciseConfiguration config,
  required bool bodyweight,
}) {
  final last = sets.isEmpty ? null : sets.last;
  final reps = last?.reps ?? config.configuredRepetitions;
  final weightKg =
      bodyweight ? 0.0 : last?.weightKg ?? config.configuredWeightKg;
  return (reps: reps < 0 ? 0 : reps, weightKg: weightKg < 0 ? 0 : weightKg);
}

/// What the phone notification (mirrored on the watch) shows for the
/// exercise being executed. [key] ties a watch tap back to this exercise.
class WatchExerciseState {
  const WatchExerciseState({
    required this.key,
    required this.exercise,
    required this.sets,
    required this.goal,
    required this.load,
    required this.reps,
  });

  final String key;
  final String exercise;

  /// Sets already registered.
  final int sets;

  /// Configured number of sets, if any.
  final int? goal;

  /// Load and reps of the next set ("10 kg/lado", 10).
  final String load;
  final int reps;

  Map<String, Object?> toJson() => {
        'key': key,
        'exercise': exercise,
        'sets': sets,
        'goal': goal,
        'load': load,
        'reps': reps,
      };
}

WatchExerciseState watchStateFor({
  required String key,
  required String exerciseName,
  required ExerciseExecution execution,
  required ResolvedExerciseConfiguration config,
}) {
  final next = nextSetValues(
    sets: execution.sets,
    config: config,
    bodyweight: execution.isBodyweight,
  );
  return WatchExerciseState(
    key: key,
    exercise: exerciseName,
    sets: execution.sets.length,
    goal: config.configuredSets,
    load: formatSetLoad(
      next.weightKg,
      perSide: execution.loadPerSide,
      bodyweight: execution.isBodyweight,
    ),
    reps: next.reps,
  );
}

/// Efforts the watch offers on "Concluir" (the "menos carga/repetições"
/// ones stay on the phone).
const watchEfforts = [
  PerceivedEffort.light,
  PerceivedEffort.adequate,
  PerceivedEffort.highFatigue,
];

enum WatchActionType { repeat, complete }

/// A button tapped on the notification: "Repetir série", or "Concluir"
/// followed by the perceived effort.
class WatchAction {
  const WatchAction({
    required this.type,
    required this.key,
    required this.sets,
    this.effort,
  });

  final WatchActionType type;
  final String key;

  /// Sets the notification showed when it was tapped.
  final int sets;

  /// Chosen effort, for [WatchActionType.complete].
  final String? effort;

  static WatchAction? fromJson(Object? json) {
    if (json is! Map) return null;
    final key = json['key'];
    final sets = json['sets'];
    if (key is! String || sets is! num) return null;
    switch (json['action']) {
      case 'repetir':
        return WatchAction(
          type: WatchActionType.repeat,
          key: key,
          sets: sets.toInt(),
        );
      case 'concluir':
        final effort = json['effort'];
        if (!watchEfforts.contains(effort)) return null;
        return WatchAction(
          type: WatchActionType.complete,
          key: key,
          sets: sets.toInt(),
          effort: effort as String,
        );
    }
    return null;
  }
}

/// Execution after [action], or null when the tap no longer applies:
/// another exercise, a finished or cardio one, or sets changed since the tap.
/// A completed result means the exercise was finished from the watch.
ExerciseExecution? applyWatchAction(
  WatchAction action, {
  required String key,
  required ExerciseExecution execution,
  required ResolvedExerciseConfiguration config,
}) {
  final sets = execution.sets;
  if (action.key != key ||
      execution.completed ||
      execution.isCardio ||
      action.sets != sets.length) {
    return null;
  }
  switch (action.type) {
    case WatchActionType.repeat:
      final next = nextSetValues(
        sets: sets,
        config: config,
        bodyweight: execution.isBodyweight,
      );
      if (next.reps <= 0) return null;
      return execution.copyWith(sets: [
        ...sets,
        ExerciseSet(
          setNumber: sets.length + 1,
          reps: next.reps,
          weightKg: next.weightKg,
        ),
      ]);
    case WatchActionType.complete:
      // Same rule as the phone: these efforts need at least one set.
      if (sets.isEmpty) return null;
      return execution.copyWith(
        perceivedEffort: action.effort,
        completed: true,
        status: ExerciseExecutionStatus.completed,
      );
  }
}
