import 'machine_catalog_item.dart';
import 'workout.dart';
import 'workout_session.dart';

/// Which half of the body drawing shows a muscle.
enum BodyView { front, back }

/// Body regions of the Início drawing. [key] is what the catalog stores in
/// musculo_principal / musculos_secundarios.
enum Muscle {
  ombros('ombros', 'Ombros', {BodyView.front, BodyView.back}),
  peito('peito', 'Peito', {BodyView.front}),
  biceps('biceps', 'Bíceps', {BodyView.front}),
  antebraco('antebraco', 'Antebraço', {BodyView.front}),
  core('core', 'Abdômen', {BodyView.front}),
  quadriceps('quadriceps', 'Quadríceps', {BodyView.front}),
  adutores('adutores', 'Adutores', {BodyView.front}),
  trapezio('trapezio', 'Trapézio', {BodyView.back}),
  costas('costas', 'Costas', {BodyView.back}),
  triceps('triceps', 'Tríceps', {BodyView.back}),
  gluteos('gluteos', 'Glúteos', {BodyView.back}),
  posterior('posterior', 'Posterior de coxa', {BodyView.back}),
  panturrilhas('panturrilhas', 'Panturrilhas', {BodyView.back});

  const Muscle(this.key, this.label, this.views);
  final String key;
  final String label;
  final Set<BodyView> views;

  /// Side the arrow to a workout of this muscle comes from.
  BodyView get arrowView =>
      views.contains(BodyView.front) ? BodyView.front : BodyView.back;

  static Muscle? fromKey(String? key) {
    for (final muscle in values) {
      if (muscle.key == key) return muscle;
    }
    return null;
  }
}

/// Muscle a catalog category stands for when a machine has none set.
/// "pernas" falls back to quadríceps; cardio and outros have none.
const _categoryMuscle = <String, Muscle>{
  MachineCatalogCategory.peito: Muscle.peito,
  MachineCatalogCategory.costas: Muscle.costas,
  MachineCatalogCategory.ombros: Muscle.ombros,
  MachineCatalogCategory.biceps: Muscle.biceps,
  MachineCatalogCategory.triceps: Muscle.triceps,
  MachineCatalogCategory.pernas: Muscle.quadriceps,
  MachineCatalogCategory.gluteos: Muscle.gluteos,
  MachineCatalogCategory.panturrilhas: Muscle.panturrilhas,
  MachineCatalogCategory.core: Muscle.core,
};

/// Body part a workout is filed under in the Início map. Muscles trained
/// together share one part, so "Bíceps e tríceps" is found under Braços.
enum BodyPart {
  ombros('Ombros', {Muscle.ombros}),
  peito('Peito', {Muscle.peito}),
  bracos('Braços', {Muscle.biceps, Muscle.triceps, Muscle.antebraco}),
  costas('Costas', {Muscle.costas, Muscle.trapezio}),
  core('Abdômen', {Muscle.core}),
  pernas('Pernas', {
    Muscle.quadriceps,
    Muscle.adutores,
    Muscle.posterior,
    Muscle.gluteos,
    Muscle.panturrilhas,
  }),
  cardio('Cardio', {}),
  outros('Outros', {});

  const BodyPart(this.label, this.muscles);
  final String label;
  final Set<Muscle> muscles;

  static BodyPart ofMuscle(Muscle muscle) =>
      values.firstWhere((part) => part.muscles.contains(muscle));

  /// Part of a catalog category ("gluteos" -> Pernas).
  static BodyPart ofCategory(String category) {
    final muscle = _categoryMuscle[category];
    if (muscle != null) return ofMuscle(muscle);
    return category == MachineCatalogCategory.cardio ? cardio : outros;
  }
}

/// Stored value that means "this machine works no body region" (cardio,
/// treadmill warmup).
const noMuscleKey = 'nenhum';

class MachineMuscles {
  const MachineMuscles(this.primary, this.secondary);
  final Muscle? primary;
  final Set<Muscle> secondary;
}

MachineMuscles musclesOf(MachineCatalogItem item) {
  final stored = item.primaryMuscle;
  final primary = stored == noMuscleKey
      ? null
      : Muscle.fromKey(stored) ?? _categoryMuscle[item.category];
  return MachineMuscles(primary, {
    for (final key in item.secondaryMuscles)
      if (Muscle.fromKey(key) case final muscle? when muscle != primary) muscle,
  });
}

enum MuscleStatus { none, secondary, primary }

/// Monday 00:00 of [now]'s week.
DateTime weekStart(DateTime now) =>
    DateTime(now.year, now.month, now.day - (now.weekday - 1));

/// What each muscle got in finished sessions since [since]: primary wins
/// over secondary. Warmup and skipped exercises do not count.
Map<Muscle, MuscleStatus> weeklyMuscleStatus(
  Iterable<WorkoutSession> sessions,
  Map<String, MachineCatalogItem> catalogById,
  DateTime since,
) {
  final status = <Muscle, MuscleStatus>{};
  for (final session in sessions) {
    if (session.status != WorkoutSessionStatus.completed) continue;
    final date = session.performedAt ?? session.completedAt ?? session.endAt;
    if (date == null || date.isBefore(since)) continue;
    for (final exercise in session.exercises) {
      if (exercise.isWarmup ||
          !exercise.completed ||
          exercise.status == ExerciseExecutionStatus.skipped) {
        continue;
      }
      final item = catalogById[exercise.exerciseId?.trim() ?? ''];
      if (item == null) continue;
      final muscles = musclesOf(item);
      if (muscles.primary case final primary?) {
        status[primary] = MuscleStatus.primary;
      }
      for (final muscle in muscles.secondary) {
        status.putIfAbsent(muscle, () => MuscleStatus.secondary);
      }
    }
  }
  return status;
}

/// Workouts named "APOSENTADO..." are kept only as history.
bool isRetiredWorkout(Workout workout) =>
    workout.name.trim().toUpperCase().startsWith('APOSENTADO');

/// The primary muscle most machines of [workout] work (ties: the first one
/// in the plan), or null for a workout with no body region (cardio).
Muscle? workoutMuscle(
  Workout workout,
  Map<String, MachineCatalogItem> catalogById,
) {
  final counts = <Muscle, int>{};
  final order = <Muscle>[];
  for (final id in workout.machineIds) {
    final item = catalogById[id];
    final primary = item == null ? null : musclesOf(item).primary;
    if (primary == null) continue;
    if (!counts.containsKey(primary)) order.add(primary);
    counts[primary] = (counts[primary] ?? 0) + 1;
  }
  Muscle? best;
  for (final muscle in order) {
    if (best == null || counts[muscle]! > counts[best]!) best = muscle;
  }
  return best;
}

/// The workouts of one body part and the muscles they mainly train.
class BodyPartWorkouts {
  const BodyPartWorkouts(this.part, this.workouts, this.muscles);
  final BodyPart part;
  final List<Workout> workouts;
  final Set<Muscle> muscles;
}

/// [workouts] grouped by body part, only parts that have some.
List<BodyPartWorkouts> groupWorkoutsByBodyPart(
  Iterable<Workout> workouts,
  Map<String, MachineCatalogItem> catalogById,
) {
  final groups = <BodyPart, BodyPartWorkouts>{};
  for (final workout in workouts) {
    final muscle = workoutMuscle(workout, catalogById);
    final isCardio = workout.machineIds.any(
      (id) => catalogById[id]?.category == MachineCatalogCategory.cardio,
    );
    final part = muscle != null
        ? BodyPart.ofMuscle(muscle)
        : (isCardio ? BodyPart.cardio : BodyPart.outros);
    final group =
        groups.putIfAbsent(part, () => BodyPartWorkouts(part, [], {}));
    group.workouts.add(workout);
    if (muscle != null) group.muscles.add(muscle);
  }
  return [
    for (final part in BodyPart.values)
      if (groups[part] case final group?) group,
  ];
}
