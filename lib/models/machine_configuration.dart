import 'machine_catalog_item.dart';
import 'machine_history.dart';
import 'workout_session.dart';

class ResolvedExerciseConfiguration {
  final int? configuredSets;
  final int configuredRepetitions;
  final double configuredWeightKg;
  final String observation;
  final bool hasMachine;
  final bool isComplete;
  final bool loadPerSide;
  final bool bodyweight;
  final bool cardio;

  const ResolvedExerciseConfiguration({
    required this.configuredSets,
    required this.configuredRepetitions,
    required this.configuredWeightKg,
    required this.observation,
    required this.hasMachine,
    required this.isComplete,
    this.loadPerSide = false,
    this.bodyweight = false,
    this.cardio = false,
  });

  String get compactLabel {
    if (cardio) return cardioLabel;
    final setsText = configuredSets == null ? 'Sem meta' : '$configuredSets';
    return '$setsText x $configuredRepetitions - '
        '${bodyweight ? bodyweightLabel : formatKg(configuredWeightKg, perSide: loadPerSide)}';
  }
}

ResolvedExerciseConfiguration resolveExerciseConfiguration({
  MachineProfile? machine,
  double safeDefaultWeightKg = 10,
  int safeDefaultRepetitions = 10,
}) {
  final bodyweight = isBodyweightType(machine?.catalogType);
  final rawWeight = machine?.currentWeightKg;
  final resolvedWeight = rawWeight == null || rawWeight < 0
      ? (bodyweight ? 0.0 : safeDefaultWeightKg)
      : rawWeight;
  final resolvedRepetitions =
      machine?.currentRepetitions ?? safeDefaultRepetitions;

  return ResolvedExerciseConfiguration(
    configuredSets: machine?.currentSets,
    configuredRepetitions: resolvedRepetitions,
    configuredWeightKg: resolvedWeight,
    observation: machine?.observationText ?? '',
    hasMachine: machine != null,
    isComplete: machine?.currentSets != null &&
        machine?.currentRepetitions != null &&
        machine?.currentWeightKg != null,
    loadPerSide: machine?.catalogLoadPerSide ?? false,
    bodyweight: bodyweight,
    cardio: machine?.category == MachineCatalogCategory.cardio,
  );
}

/// Sets, reps and load a machine starts with.
typedef MachineBase = ({int sets, int repetitions, double? weightKg});

/// Base taken from the first execution of a machine: the most used load (the
/// heavier one on a tie) and the most common reps with it (the higher ones on
/// a tie). Null when it was not concluded, or for warmup and cardio. The load
/// is null for sets without weight (bodyweight).
MachineBase? baseFromExecution(ExerciseExecution execution) {
  if (execution.isWarmup ||
      execution.isCardio ||
      execution.status != ExerciseExecutionStatus.completed) {
    return null;
  }
  final sets = execution.sets.where((set) => set.reps > 0).toList();
  if (sets.isEmpty) return null;
  final weightKg = _mostUsed(sets.map((set) => set.weightKg));
  final repetitions = _mostUsed(
    sets.where((set) => set.weightKg == weightKg).map((set) => set.reps),
  );
  return (
    sets: sets.length,
    repetitions: repetitions,
    weightKg: weightKg > 0 ? weightKg : null,
  );
}

/// Most frequent value; the highest one on a tie. [values] is not empty.
T _mostUsed<T extends num>(Iterable<T> values) {
  final counts = <T, int>{};
  for (final value in values) {
    counts[value] = (counts[value] ?? 0) + 1;
  }
  return counts.keys.reduce((a, b) {
    if (counts[a] != counts[b]) return counts[a]! > counts[b]! ? a : b;
    return a > b ? a : b;
  });
}

const cardioLabel = 'cardio - minutos e km';

const bodyweightLabel = 'peso do corpo';

/// Bodyweight exercises (catalog type peso_corporal) record reps only.
bool isBodyweightType(String? type) => type == MachineCatalogType.pesoCorporal;

/// "peso do corpo" for bodyweight sets without extra load, else [formatKg].
String formatSetLoad(num value,
        {bool perSide = false, bool bodyweight = false}) =>
    bodyweight && value <= 0
        ? bodyweightLabel
        : formatKg(value, perSide: perSide);

/// "15 kg", or "15 kg/lado" when the load is entered per side.
String formatKg(num value, {bool perSide = false}) =>
    '${formatCompactNumber(value)} kg${perSide ? '/lado' : ''}';

String formatCompactNumber(num value) {
  final asDouble = value.toDouble();
  if (asDouble == asDouble.roundToDouble()) {
    return asDouble.round().toString();
  }
  var text = asDouble.toStringAsFixed(2);
  while (text.endsWith('0')) {
    text = text.substring(0, text.length - 1);
  }
  return text.replaceAll('.', ',');
}

double? parsePositiveDecimal(String value) {
  final parsed = double.tryParse(value.trim().replaceAll(',', '.'));
  if (parsed == null || parsed <= 0) return null;
  return parsed;
}

int? parsePositiveInt(String value) {
  final trimmed = value.trim();
  if (trimmed.contains(',') || trimmed.contains('.')) return null;
  final parsed = int.tryParse(trimmed);
  if (parsed == null || parsed <= 0) return null;
  return parsed;
}
