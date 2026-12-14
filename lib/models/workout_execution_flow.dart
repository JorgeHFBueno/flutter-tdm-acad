import 'machine_history.dart';
import 'workout_session.dart';

enum WorkoutExecutionPhase {
  warmup,
  executingExercise,
  choosingNextExercise,
  finishingWorkout,
  completed,
}

enum SessionExerciseCompletionState {
  completed,
  partial,
  notDone,
}

class SessionExerciseEntry {
  final int originalIndex;
  final MachineProfile machine;
  final ExerciseExecution execution;

  const SessionExerciseEntry({
    required this.originalIndex,
    required this.machine,
    required this.execution,
  });

  SessionExerciseEntry copyWith({
    MachineProfile? machine,
    ExerciseExecution? execution,
  }) {
    return SessionExerciseEntry(
      originalIndex: originalIndex,
      machine: machine ?? this.machine,
      execution: execution ?? this.execution,
    );
  }
}

double workoutExerciseProgress(Iterable<SessionExerciseEntry> entries) {
  final canonicalEntries = entries.toList();
  if (canonicalEntries.isEmpty) return 0;
  final completed =
      canonicalEntries.where((entry) => entry.execution.completed).length;
  return (completed / canonicalEntries.length).clamp(0, 1).toDouble();
}

ExerciseExecution createWarmupExecution({
  String? targetExerciseId,
  String? targetExerciseName,
  List<ExerciseSet> sets = const [],
  bool completed = false,
}) {
  return ExerciseExecution(
    exerciseName: 'Aquecimento',
    sets: sets,
    completed: completed,
    isWarmup: true,
    targetExerciseId: targetExerciseId,
    targetExerciseName: targetExerciseName,
  );
}

List<SessionExerciseEntry> createPendingEntriesFromMachines(
  Iterable<MachineProfile> machines,
) {
  final orderedMachines = machines.toList();
  return [
    for (var index = 0; index < orderedMachines.length; index++)
      _pendingEntry(index, orderedMachines[index]),
  ];
}

/// Adds [machine] as a new pending exercise at the end of the session.
List<SessionExerciseEntry> appendPendingEntry(
  List<SessionExerciseEntry> entries,
  MachineProfile machine,
) {
  var nextIndex = 0;
  for (final entry in entries) {
    if (entry.originalIndex >= nextIndex) nextIndex = entry.originalIndex + 1;
  }
  return [...entries, _pendingEntry(nextIndex, machine)];
}

SessionExerciseEntry _pendingEntry(int originalIndex, MachineProfile machine) {
  return SessionExerciseEntry(
    originalIndex: originalIndex,
    machine: machine,
    execution: ExerciseExecution(
      exerciseId: machine.exerciseId,
      exerciseName: machine.exerciseName,
      scientificName: machine.catalogScientificName,
      category: machine.category,
      type: machine.catalogType,
      loadPerSide: machine.catalogLoadPerSide,
      sets: const [],
      configuredSets: machine.currentSets,
      configuredRepetitions: machine.currentRepetitions,
      configuredWeightKg: machine.currentWeightKg,
      observationSnapshot: machine.observationText,
    ),
  );
}

bool shouldCountMachineCompletion(ExerciseExecution execution) {
  if (execution.isWarmup || !execution.completed) return false;
  if (execution.status != ExerciseExecutionStatus.completed) return false;
  if ((execution.exerciseId ?? '').trim().isEmpty) return false;
  final normalizedEffort = PerceivedEffort.normalize(execution.perceivedEffort);
  return normalizedEffort == PerceivedEffort.light ||
      normalizedEffort == PerceivedEffort.adequate ||
      normalizedEffort == PerceivedEffort.highFatigue;
}

Set<String> eligibleMachineCompletionExerciseIds(
  Iterable<ExerciseExecution> executions,
) {
  final ids = <String>{};
  for (final execution in executions) {
    if (shouldCountMachineCompletion(execution)) {
      ids.add(execution.exerciseId!.trim());
    }
  }
  return ids;
}

List<MachineProfile> uniqueMachinesByName(Iterable<MachineProfile> machines) {
  final unique = <MachineProfile>[];
  final seen = <String>{};
  for (final machine in machines) {
    final name = machine.exerciseName.trim();
    if (name.isEmpty || seen.contains(name)) continue;
    seen.add(name);
    unique.add(machine);
  }
  return unique;
}

List<SessionExerciseEntry> movePendingUp(
  List<SessionExerciseEntry> pending,
  int index,
) {
  if (index <= 0 || index >= pending.length) return List.of(pending);
  if (pending[index].execution.completed) return List.of(pending);
  final updated = List<SessionExerciseEntry>.of(pending);
  final item = updated.removeAt(index);
  updated.insert(index - 1, item);
  return updated;
}

List<SessionExerciseEntry> movePendingDown(
  List<SessionExerciseEntry> pending,
  int index,
) {
  if (index < 0 || index >= pending.length - 1) return List.of(pending);
  if (pending[index].execution.completed) return List.of(pending);
  final updated = List<SessionExerciseEntry>.of(pending);
  final item = updated.removeAt(index);
  updated.insert(index + 1, item);
  return updated;
}

/// Concluded warmup: status must change too, or the snapshot keeps "pending".
ExerciseExecution completedWarmup(ExerciseExecution warmup) => warmup.copyWith(
      completed: true,
      status: ExerciseExecutionStatus.completed,
    );

/// How an entry is saved when the workout is finished early: done entries stay
/// as they are, entries with work become partial and entries without work
/// become skipped with [skipReason] (a [PerceivedEffort] skip value).
ExerciseExecution executionForForcedFinish(
  ExerciseExecution execution, {
  String? skipReason,
}) {
  final state = classifyExerciseExecution(execution);
  if (state == SessionExerciseCompletionState.completed) return execution;
  if (state == SessionExerciseCompletionState.notDone) {
    return execution.copyWith(
      completed: true,
      status: ExerciseExecutionStatus.skipped,
      perceivedEffort: skipReason ?? execution.perceivedEffort,
    );
  }
  return execution.copyWith(
    completed: true,
    status: ExerciseExecutionStatus.partial,
  );
}

/// Order in which the machines were finished: done ones by the time they were
/// concluded, then the partial ones, then the ones left undone.
List<SessionExerciseEntry> entriesInFinishOrder(
  Iterable<SessionExerciseEntry> entries,
) {
  int compare(SessionExerciseEntry a, SessionExerciseEntry b) {
    final stateA = classifyExerciseExecution(a.execution);
    final stateB = classifyExerciseExecution(b.execution);
    if (stateA != stateB) return stateA.index.compareTo(stateB.index);
    final timeA = a.execution.completedAt?.millisecondsSinceEpoch ?? 0;
    final timeB = b.execution.completedAt?.millisecondsSinceEpoch ?? 0;
    if (timeA != timeB) return timeA.compareTo(timeB);
    return a.originalIndex.compareTo(b.originalIndex);
  }

  return entries.toList()..sort(compare);
}

/// The machine alternated with [entry] in a bi-set, if any.
SessionExerciseEntry? biSetPartner(
  List<SessionExerciseEntry> entries,
  SessionExerciseEntry entry,
) {
  final partnerId = entry.execution.biSetWith;
  if (partnerId == null) return null;
  for (final other in entries) {
    if (other.machine.exerciseId == partnerId) return other;
  }
  return null;
}

/// Links two machines of the session as a bi-set.
List<SessionExerciseEntry> linkBiSet(
  List<SessionExerciseEntry> entries,
  SessionExerciseEntry a,
  SessionExerciseEntry b,
) {
  final partnerOf = {
    a.originalIndex: b.machine.exerciseId,
    b.originalIndex: a.machine.exerciseId,
  };
  return [
    for (final entry in entries)
      partnerOf.containsKey(entry.originalIndex)
          ? entry.copyWith(
              execution: entry.execution
                  .copyWith(biSetWith: partnerOf[entry.originalIndex]),
            )
          : entry,
  ];
}

/// Undoes the bi-set [entry] is part of; registered sets are kept.
List<SessionExerciseEntry> unlinkBiSet(
  List<SessionExerciseEntry> entries,
  SessionExerciseEntry entry,
) {
  final ids = {entry.machine.exerciseId, entry.execution.biSetWith};
  return [
    for (final current in entries)
      ids.contains(current.machine.exerciseId)
          ? current.copyWith(
              execution: current.execution.copyWith(biSetWith: null),
            )
          : current,
  ];
}

/// Drops bi-sets where one of the machines ended up without any set.
List<SessionExerciseEntry> withoutUndoneBiSets(
  List<SessionExerciseEntry> entries,
) {
  var result = entries;
  for (final entry in entries) {
    if (entry.execution.biSetWith != null &&
        !entry.execution.hasRegisteredWork) {
      result = unlinkBiSet(result, entry);
    }
  }
  return result;
}

int firstPendingEntryIndex(List<SessionExerciseEntry> entries) {
  return entries.indexWhere((entry) => !entry.execution.completed);
}

SessionExerciseCompletionState classifyExerciseExecution(
  ExerciseExecution execution,
) {
  if (execution.completed &&
      execution.status == ExerciseExecutionStatus.completed) {
    return SessionExerciseCompletionState.completed;
  }
  if (execution.hasRegisteredWork) {
    return SessionExerciseCompletionState.partial;
  }
  if (execution.completed &&
      execution.status == ExerciseExecutionStatus.partial) {
    return SessionExerciseCompletionState.partial;
  }
  return SessionExerciseCompletionState.notDone;
}

List<SessionExerciseEntry> replaceEntryExecution(
  List<SessionExerciseEntry> entries,
  int originalIndex,
  ExerciseExecution execution,
) {
  return [
    for (final entry in entries)
      entry.originalIndex == originalIndex
          ? entry.copyWith(execution: execution)
          : entry,
  ];
}

class CompletedExerciseLists {
  final List<SessionExerciseEntry> pending;
  final List<SessionExerciseEntry> completed;

  const CompletedExerciseLists({
    required this.pending,
    required this.completed,
  });
}

CompletedExerciseLists moveEntryToCompleted(
  List<SessionExerciseEntry> pending,
  List<SessionExerciseEntry> completed,
  int index,
  ExerciseExecution execution,
) {
  if (index < 0 || index >= pending.length) {
    return CompletedExerciseLists(
      pending: List.of(pending),
      completed: List.of(completed),
    );
  }
  final updatedPending = List<SessionExerciseEntry>.of(pending);
  final entry = updatedPending.removeAt(index).copyWith(execution: execution);
  return CompletedExerciseLists(
    pending: updatedPending,
    completed: [...completed, entry],
  );
}

bool completionAllowsCurrentSets(ExerciseExecution execution) {
  if (execution.isWarmup) return execution.sets.isNotEmpty;
  if (PerceivedEffort.allowsEmptySets(execution.perceivedEffort)) return true;
  return execution.sets.isNotEmpty;
}

/// [warmup] is null for a workout without warmup: nothing is recorded.
List<ExerciseExecution> buildSessionExerciseOrder({
  required ExerciseExecution? warmup,
  List<SessionExerciseEntry> completed = const [],
  List<SessionExerciseEntry> pending = const [],
  List<SessionExerciseEntry>? entries,
}) {
  return [
    if (warmup != null) warmup,
    ...(entries ?? [...completed, ...pending]).map((entry) => entry.execution),
  ];
}
