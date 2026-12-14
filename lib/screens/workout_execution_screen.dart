import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../components/ui/stat_value.dart';
import '../components/ui/status_tag.dart';
import '../components/ui/app_panel.dart';

import '../app/appearance/retro/retro_typography.dart';

import '../app/appearance/app_semantic_colors.dart';

import '../app/appearance/retro/retro_colors.dart';
import '../app/appearance/retro/retro_metrics.dart';
import '../components/last_executions_dialog.dart';
import '../components/observation_dialog.dart';
import '../models/machine_event.dart';
import '../models/machine_configuration.dart';
import '../models/machine_history.dart';
import '../models/machine_catalog_item.dart';
import '../models/machine_catalog_view.dart';
import '../models/workout.dart';
import '../models/workout_execution_flow.dart';
import '../models/cardio.dart';
import '../models/workout_machine_resolution.dart';
import '../models/workout_session.dart';
import '../models/watch_companion.dart';
import '../services/machine_history_service.dart';
import '../services/machine_catalog_service.dart';
import '../services/ranking_service.dart';
import '../services/watch_notification_service.dart';
import '../services/workout_service.dart';

class WorkoutExecutionScreen extends StatefulWidget {
  const WorkoutExecutionScreen({
    super.key,
    required this.workout,
    this.machines,
    this.initialSession,
  });

  final Workout workout;
  final List<MachineProfile>? machines;
  final WorkoutSession? initialSession;

  @override
  State<WorkoutExecutionScreen> createState() => _WorkoutExecutionScreenState();
}

class _WorkoutExecutionScreenState extends State<WorkoutExecutionScreen>
    with WidgetsBindingObserver {
  final MachineService _machineService = const MachineService();
  final MachineCatalogService _catalogService = MachineCatalogService();
  final WorkoutService _workoutService = const WorkoutService();
  final Map<String, MachineProfile> _machinesById = {};
  final Map<String, List<MachineEvent>> _eventsByExerciseId = {};
  final List<StreamSubscription<List<MachineEvent>>> _eventSubscriptions = [];
  late DateTime _startAt;
  late ExerciseExecution _warmupExecution;

  /// Off: the workout opens on the exercise list and records no warmup.
  late final bool _hasWarmup;
  List<SessionExerciseEntry> _sessionEntries = const [];
  int? _activeOriginalIndex;
  dynamic _sessionRef;
  WorkoutExecutionPhase _phase = WorkoutExecutionPhase.warmup;
  bool _isLoadingMachines = false;
  bool _isSaving = false;
  bool _isCompletingExercise = false;
  bool _isAddingExercise = false;
  bool _hasPendingAutosave = false;
  bool _isAutosaving = false;
  Object? _autosaveError;
  Timer? _autosaveDebounce;
  List<String> _missingMachineIds = const [];

  /// Last state sent to the watch notification (JSON), null = none shown.
  String? _watchStateJson;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startAt = widget.initialSession?.startAt ?? DateTime.now();
    final resumed = widget.initialSession?.exercises ?? const [];
    _hasWarmup = resumed.isEmpty
        ? widget.workout.warmup
        : resumed.any((execution) => execution.isWarmup);
    _warmupExecution = createWarmupExecution(completed: !_hasWarmup);
    if (!_hasWarmup) _phase = WorkoutExecutionPhase.choosingNextExercise;
    watchNotifications.onActionsPending = _applyWatchActions;
    if (widget.machines == null) {
      _loadMachines();
    } else {
      _applyMachines(widget.machines!);
    }
  }

  @override
  void dispose() {
    _autosaveDebounce?.cancel();
    for (final subscription in _eventSubscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(_flushAutosave());
    watchNotifications.onActionsPending = null;
    watchNotifications.clear(all: true);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      unawaited(_flushAutosave());
    }
  }

  void _applyMachines(List<MachineProfile> machines) {
    _machinesById
      ..clear()
      ..addEntries(
        machines.map((machine) => MapEntry(machine.exerciseId, machine)),
      );
    _missingMachineIds = missingMachineIds(widget.workout, _machinesById);
    _sessionEntries = _missingMachineIds.isEmpty
        ? createPendingEntriesFromMachines(
            resolveWorkoutMachines(widget.workout, _machinesById),
          )
        : const [];
    _restoreInitialSessionIfAvailable();
    _watchMachineEvents(machines);
    if (_sessionEntries.isEmpty) {
      _phase = WorkoutExecutionPhase.choosingNextExercise;
    } else if (_sessionEntries.length == 1) {
      final target = _sessionEntries.single.machine;
      _warmupExecution = _warmupExecution.copyWith(
        targetExerciseId: target.exerciseId,
        targetExerciseName: target.exerciseName,
      );
    }
    // Nothing is saved yet: the session only exists after the first action
    // (warmup, exercise, set), so opening a workout by mistake leaves no trace.
    // Taps made on the watch while this screen was closed or frozen.
    unawaited(Future.microtask(_applyWatchActions));
  }

  void _watchMachineEvents(List<MachineProfile> machines) {
    final user = _currentUserOrNull();
    if (user == null || _eventSubscriptions.isNotEmpty) return;
    for (final machine in machines) {
      _watchEventsFor(user.uid, machine);
    }
  }

  void _watchEventsFor(String ownerUid, MachineProfile machine) {
    _eventSubscriptions.add(
      _machineService
          .watchEvents(
        ownerUid: ownerUid,
        exerciseId: machine.exerciseId,
      )
          .listen(
        (events) {
          if (!mounted) return;
          setState(() => _eventsByExerciseId[machine.exerciseId] = events);
        },
        onError: (_) {},
      ),
    );
  }

  void _restoreInitialSessionIfAvailable() {
    final session = widget.initialSession;
    if (session == null || !session.isInProgress || session.exercises.isEmpty) {
      return;
    }
    if (session.id != null) {
      _sessionRef ??= _machineService.newSessionRef().parent.doc(session.id);
    }
    final restoredWarmup = session.exercises.firstWhere(
      (execution) => execution.isWarmup,
      orElse: () => createWarmupExecution(completed: !_hasWarmup),
    );
    _warmupExecution = restoredWarmup;
    final executionsById = {
      for (final execution in session.exercises)
        if (!execution.isWarmup && (execution.exerciseId ?? '').isNotEmpty)
          execution.exerciseId!: execution,
    };
    _sessionEntries = [
      for (final entry in _sessionEntries)
        entry.copyWith(
          execution:
              executionsById[entry.machine.exerciseId] ?? entry.execution,
        ),
    ];
    _phase = _phaseFromStoredValue(session.executionPhase);
    _activeOriginalIndex = session.activeOriginalIndex ??
        _originalIndexForExerciseId(session.activeExerciseId);
  }

  Future<void> _loadMachines() async {
    final user = _currentUserOrNull();
    if (user == null) return;
    setState(() => _isLoadingMachines = true);
    try {
      await _catalogService.importLocalCatalogOnce(user.uid);
      final results = await Future.wait([
        _machineService.listForUser(user.uid),
        _catalogService.listCatalog(),
      ]);
      final machines = resolveProfilesFromCatalog(
        results[0] as List<MachineProfile>,
        indexMachineCatalog(results[1] as dynamic),
        preserveIds: widget.workout.machineIds.toSet(),
      );
      if (!mounted) return;
      setState(() {
        _applyMachines(machines);
        _isLoadingMachines = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoadingMachines = false);
      _showSnackBar('Erro ao carregar máquinas.');
    }
  }

  @override
  Widget build(BuildContext context) {
    _syncWatchNotification();
    final visibleEntries = _visibleEntries();
    return PopScope(
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) unawaited(_flushAutosave());
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.workout.name),
          actions: [
            IconButton(
              tooltip: 'Adicionar exercício',
              icon: const Icon(Icons.playlist_add),
              onPressed: _missingMachineIds.isNotEmpty ||
                      _isSaving ||
                      _isAddingExercise
                  ? null
                  : _addExercise,
            ),
            IconButton(
              tooltip: 'Descartar treino',
              icon: const Icon(Icons.delete_outline),
              onPressed: _abandonWorkout,
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_isLoadingMachines)
              const Padding(
                padding: EdgeInsets.only(bottom: 16),
                child: Center(child: CircularProgressIndicator()),
              ),
            if (_autosaveError != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: MaterialBanner(
                  content: const Text('Falha ao salvar progresso.'),
                  actions: [
                    TextButton(
                      onPressed: () => _scheduleAutosave(immediate: true),
                      child: const Text('Tentar novamente'),
                    ),
                  ],
                ),
              ),
            if (_missingMachineIds.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(
                  'Uma ou mais máquinas deste treino não estao disponíveis. Edite o treino antes de iniciar.',
                  style:
                      TextStyle(color: AppSemanticColors.of(context).warning),
                ),
              ),
            if (widget.workout.machineIds.isEmpty)
              const Padding(
                padding: EdgeInsets.only(bottom: 16),
                child: Text('Este treino não possui máquinas cadastradas.'),
              ),
            if (_missingMachineIds.isEmpty &&
                _phase == WorkoutExecutionPhase.warmup)
              _buildWarmupCard()
            else if (_warmupExecution.completed && _missingMachineIds.isEmpty)
              _WorkoutProgressPanel(
                progress: workoutExerciseProgress(_sessionEntries),
              ),
            if (_missingMachineIds.isEmpty &&
                _phase != WorkoutExecutionPhase.warmup) ...[
              if (_phase == WorkoutExecutionPhase.choosingNextExercise) ...[
                const SizedBox(height: 12),
                Text(
                  'Escolha o próximo exercício',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                if (visibleEntries.isEmpty)
                  const Text('Não ha exercícios válidos neste treino.')
                else
                  for (final entry in visibleEntries) _buildExerciseCard(entry),
              ] else if (_phase == WorkoutExecutionPhase.executingExercise) ...[
                const SizedBox(height: 12),
                for (final entry in visibleEntries) ...[
                  _buildBiSetBar(entry),
                  _buildExerciseCard(entry, focusedView: true),
                ],
              ],
            ],
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: OutlinedButton.icon(
                onPressed: _isSaving ? null : _finishWorkout,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                icon: _isSaving
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.sports_score),
                label: const Text('Concluir treino'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWarmupCard() {
    final targetMachines =
        uniqueMachinesByName(_sessionEntries.map((entry) => entry.machine));
    final selectedTarget = _warmupExecution.targetExerciseName;
    final targetWeight = _defaultWeightForExerciseName(selectedTarget);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: AppPanel(
        title: 'Aquecimento',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DropdownButtonFormField<String>(
              isExpanded: true,
              value: targetMachines.any((m) => m.exerciseName == selectedTarget)
                  ? selectedTarget
                  : null,
              decoration: const InputDecoration(
                labelText: 'Máquina utilizada no aquecimento',
              ),
              items: targetMachines
                  .map(
                    (machine) => DropdownMenuItem<String>(
                      value: machine.exerciseName,
                      child: Text(
                        machine.exerciseName,
                        softWrap: true,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: targetMachines.isEmpty
                  ? null
                  : (value) {
                      setState(() {
                        final targetEntry = _findPendingTarget(value);
                        _warmupExecution = _warmupExecution.copyWith(
                          targetExerciseId: targetEntry?.machine.exerciseId,
                          targetExerciseName: value,
                          loadPerSide:
                              targetEntry?.machine.catalogLoadPerSide ?? false,
                          type: targetEntry?.machine.catalogType,
                        );
                      });
                      _scheduleAutosave();
                    },
            ),
            const SizedBox(height: 8),
            _buildSetsSummary(
              _warmupExecution.sets,
              perSide: _warmupExecution.loadPerSide,
              bodyweight: _warmupExecution.isBodyweight,
            ),
            _buildObservationText(_warmupExecution.targetExerciseId),
            if ((_warmupExecution.observationSnapshot ?? '').trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  'OBS do aquecimento: '
                  '${_warmupExecution.observationSnapshot!.trim()}',
                ),
              ),
            Text(
              'Volume: ${formatCompactNumber(_warmupExecution.volume)} kg reps',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                icon: const Icon(Icons.add),
                label: const Text('Nova série'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                onPressed: selectedTarget == null
                    ? null
                    : () => _openAddSetDialog(
                          title: 'Série - Aquecimento',
                          initialWeightKg: targetWeight,
                          perSide: _warmupExecution.loadPerSide,
                          bodyweight: _warmupExecution.isBodyweight,
                          defaultRepetitions: 10,
                          currentSets: _warmupExecution.sets,
                          onAdd: (sets) {
                            setState(() {
                              _warmupExecution = _warmupExecution.copyWith(
                                sets: sets,
                              );
                            });
                            _scheduleAutosave();
                          },
                        ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.notes),
                    label: const Text('OBS'),
                    onPressed: _editWarmupNote,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextButton(
                    onPressed: _skipWarmup,
                    style: TextButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                    ),
                    child: const Text('Pular aquecimento'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                icon: const Icon(Icons.flag),
                label: const Text('Concluir aquecimento'),
                onPressed: _completeWarmup,
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildExerciseCard(
    SessionExerciseEntry entry, {
    bool focusedView = false,
  }) {
    final execution = entry.execution;
    final completed = execution.completed;
    final canStart =
        _phase == WorkoutExecutionPhase.choosingNextExercise && !completed;
    final skipped = PerceivedEffort.isSkipped(execution.perceivedEffort);
    final config = resolveExerciseConfiguration(machine: entry.machine);
    final goalReached = execution.isGoalReached;
    final theme = Theme.of(context);
    final isRetro = _isRetroTheme(theme);
    final cardColor = completed
        ? (isRetro
            ? RetroColors.surfaceAlternative
            : theme.colorScheme.surfaceContainerHighest)
        : goalReached
            ? (isRetro
                ? RetroColors.surfaceAlternative
                : theme.colorScheme.primaryContainer)
            : null;
    final borderColor = completed || goalReached
        ? theme.colorScheme.primary
        : theme.colorScheme.outlineVariant;
    final cardRadius = isRetro ? RetroMetrics.radius : 8.0;
    final exerciseNameStyle = theme.textTheme.titleMedium?.copyWith(
          color: isRetro ? RetroColors.amberLight : theme.colorScheme.onSurface,
          fontWeight: FontWeight.w800,
          letterSpacing: 0,
        ) ??
        TextStyle(
          color: isRetro ? RetroColors.amberLight : theme.colorScheme.onSurface,
          fontWeight: FontWeight.w800,
        );
    final completedLabelStyle = theme.textTheme.labelLarge?.copyWith(
          color: isRetro ? RetroColors.amberLight : theme.colorScheme.primary,
          fontWeight: FontWeight.w800,
          letterSpacing: 0,
        ) ??
        TextStyle(
          color: isRetro ? RetroColors.amberLight : theme.colorScheme.primary,
          fontWeight: FontWeight.w800,
        );
    final completedContentStyle = theme.textTheme.bodyMedium?.copyWith(
      color: isRetro ? RetroColors.text : theme.colorScheme.onSurface,
    );

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 8),
      color: cardColor,
      shape: completed || goalReached
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(cardRadius),
              side: BorderSide(color: borderColor, width: goalReached ? 2 : 1),
            )
          : null,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: DefaultTextStyle.merge(
          style: completedContentStyle,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (completed) ...[
                Row(
                  children: [
                    Icon(
                      Icons.check_circle,
                      size: 18,
                      color: isRetro
                          ? RetroColors.amberLight
                          : theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'STATUS // CONCLUIDO',
                        style: completedLabelStyle,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
              ],
              Row(
                children: [
                  Expanded(
                    child: Text(
                      entry.machine.exerciseName,
                      style: exerciseNameStyle,
                      softWrap: true,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (skipped)
                Text(
                    'Não realizado: ${PerceivedEffort.labelFor(execution.perceivedEffort)}'),
              if (!focusedView && biSetPartner(_sessionEntries, entry) != null)
                Text(
                  'Bi-set com '
                  '${biSetPartner(_sessionEntries, entry)!.machine.exerciseName}',
                ),
              _buildObservationText(entry.machine.exerciseId),
              if (!config.cardio && !entry.machine.hasBase)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'Máquina sem base: esta execução vira a base.',
                  ),
                )
              else if (focusedView && !config.cardio)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Wrap(
                    spacing: 24,
                    runSpacing: 12,
                    children: [
                      StatValue(
                        label: 'Séries × reps',
                        value: '${config.configuredSets ?? '-'} × '
                            '${config.configuredRepetitions}',
                      ),
                      StatValue(
                        label: 'Carga meta',
                        value: config.bodyweight &&
                                config.configuredWeightKg <= 0
                            ? bodyweightLabel
                            : formatCompactNumber(config.configuredWeightKg),
                        unit:
                            config.bodyweight && config.configuredWeightKg <= 0
                                ? null
                                : (config.loadPerSide ? 'kg/lado' : 'kg'),
                      ),
                    ],
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text('Meta atual: ${config.compactLabel}'),
                ),
              _buildLatestIncreaseText(entry.machine),
              if (goalReached && !completed) ...[
                const SizedBox(height: 4),
                Row(
                  children: [
                    Icon(
                      Icons.check_circle_outline,
                      size: 18,
                      color: isRetro
                          ? RetroColors.amberLight
                          : theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'META ALCANCADA',
                        style: completedLabelStyle,
                      ),
                    ),
                  ],
                ),
              ],
              _buildSetsSummary(
                execution.sets,
                perSide: execution.loadPerSide,
                bodyweight: execution.isBodyweight,
                cardio: execution.isCardio,
              ),
              if (execution.perceivedEffort != null)
                Text(
                    'Percepção: ${PerceivedEffort.labelFor(execution.perceivedEffort)}'),
              if (execution.status == ExerciseExecutionStatus.partial)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 4),
                  child: StatusTag('Parcial', tone: StatusTone.warning),
                ),
              if (execution.status == ExerciseExecutionStatus.skipped)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 4),
                  child: StatusTag('Não feito'),
                ),
              Align(
                alignment: Alignment.centerRight,
                child: focusedView
                    ? _buildFocusedControls(entry, config)
                    : OutlinedButton.icon(
                        icon: Icon(completed ? Icons.check : Icons.play_arrow),
                        label: Text(
                          completed
                              ? 'Exercício concluído'
                              : 'Iniciar exercício',
                        ),
                        onPressed:
                            canStart ? () => _startExercise(entry) : null,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(48),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  bool _isRetroTheme(ThemeData theme) {
    return theme.colorScheme.surface == RetroColors.surface &&
        theme.colorScheme.primary == RetroColors.amber;
  }

  Widget _buildFocusedControls(
    SessionExerciseEntry entry,
    ResolvedExerciseConfiguration config,
  ) {
    final execution = entry.execution;
    final secondaryStyle = OutlinedButton.styleFrom(
      minimumSize: const Size(56, 48),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      textStyle: const TextStyle(
        fontFamily: RetroTypography.fontFamily,
        fontWeight: FontWeight.w900,
        letterSpacing: 0,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        if (execution.isCardio)
          OutlinedButton.icon(
            icon: const Icon(Icons.directions_run),
            label: Text(
              execution.sets.isEmpty ? 'Registrar cardio' : 'Editar cardio',
            ),
            onPressed: execution.completed
                ? null
                : () => _openCardioDialog(
                      title: entry.machine.exerciseName,
                      current:
                          execution.sets.isEmpty ? null : execution.sets.first,
                      onSave: (set) {
                        _updateEntryExecution(
                          entry,
                          execution.copyWith(sets: [set]),
                        );
                        _alternateBiSet(entry);
                      },
                    ),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
            ),
          )
        else
          OutlinedButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('Adicionar série'),
            onPressed: execution.completed
                ? null
                : () => _openAddSetDialog(
                      title: 'Série - ${entry.machine.exerciseName}',
                      initialWeightKg: config.configuredWeightKg,
                      perSide: execution.loadPerSide,
                      bodyweight: execution.isBodyweight,
                      defaultRepetitions: config.configuredRepetitions,
                      currentSets: execution.sets,
                      onAdd: (updatedSets) {
                        _updateEntryExecution(
                          entry,
                          execution.copyWith(sets: updatedSets),
                        );
                        _alternateBiSet(entry);
                      },
                    ),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
            ),
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              icon: const Icon(Icons.notes),
              label: const Text('OBS'),
              onPressed:
                  execution.completed ? null : () => _editObservation(entry),
              style: secondaryStyle,
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.history),
              label: const Text('Histórico'),
              onPressed: () => _showLastExecutions(entry),
              style: secondaryStyle,
            ),
            if (biSetPartner(_sessionEntries, entry) == null)
              OutlinedButton.icon(
                icon: const Icon(Icons.swap_horiz),
                label: const Text('Bi-set'),
                onPressed: () => _startBiSet(entry),
                style: secondaryStyle,
              )
            else
              OutlinedButton.icon(
                icon: const Icon(Icons.link_off),
                label: const Text('Desfazer bi-set'),
                onPressed: () => _undoBiSet(entry),
                style: secondaryStyle,
              ),
          ],
        ),
        const SizedBox(height: 16),
        ElevatedButton.icon(
          icon: const Icon(Icons.flag),
          label: const Text('Concluir exercício'),
          onPressed: execution.completed || _isCompletingExercise
              ? null
              : () => _completeExercise(entry),
          style: ElevatedButton.styleFrom(
            minimumSize: const Size.fromHeight(56),
          ),
        ),
      ],
    );
  }

  Widget _buildSetsSummary(
    List<ExerciseSet> sets, {
    bool perSide = false,
    bool bodyweight = false,
    bool cardio = false,
  }) {
    if (sets.isEmpty) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final set in sets)
          if (cardio)
            Text(formatCardioSet(set))
          else
            Text(
              'Série ${set.setNumber}: ${set.reps} reps, '
              '${formatSetLoad(set.weightKg, perSide: perSide, bodyweight: bodyweight)}',
            ),
      ],
    );
  }

  Widget _buildLatestIncreaseText(MachineProfile machine) {
    final events = _eventsByExerciseId[machine.exerciseId];
    final text = formatLatestMachineModification(
      latestMachineModification(events ?? const []),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Text(text, softWrap: true),
    );
  }

  Widget _buildObservationText(String? exerciseId) {
    final id = exerciseId?.trim();
    if (id == null || id.isEmpty) return const SizedBox.shrink();
    final observation = _machinesById[id]?.observationText.trim() ?? '';
    if (observation.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Text('OBS: $observation'),
    );
  }

  List<SessionExerciseEntry> _visibleEntries() {
    if (_phase == WorkoutExecutionPhase.executingExercise) {
      final activeIndex = _activeOriginalIndex;
      if (activeIndex == null) return const [];
      final active = _entryByOriginalIndex(activeIndex);
      return active == null ? const [] : [active];
    }
    if (_phase == WorkoutExecutionPhase.choosingNextExercise ||
        _phase == WorkoutExecutionPhase.completed) {
      // Pending first (plan order), then the finished ones in finish order.
      return [
        for (final entry in _sessionEntries)
          if (!entry.execution.completed) entry,
        ...entriesInFinishOrder(
          _sessionEntries.where((entry) => entry.execution.completed),
        ),
      ];
    }
    return const [];
  }

  /// Pending entry the warmup was done on: by id, else by name (old data).
  SessionExerciseEntry? _warmupTargetEntry() {
    final id = _warmupExecution.targetExerciseId;
    for (final entry in _sessionEntries) {
      if (!entry.execution.completed &&
          id != null &&
          entry.machine.exerciseId == id) {
        return entry;
      }
    }
    return _findPendingTarget(_warmupExecution.targetExerciseName);
  }

  SessionExerciseEntry? _findPendingTarget(String? targetName) {
    if (targetName == null) return null;
    for (final entry in _sessionEntries) {
      if (!entry.execution.completed &&
          entry.machine.exerciseName == targetName) {
        return entry;
      }
    }
    return null;
  }

  SessionExerciseEntry? _entryByOriginalIndex(int originalIndex) {
    for (final entry in _sessionEntries) {
      if (entry.originalIndex == originalIndex) return entry;
    }
    return null;
  }

  double _defaultWeightForExerciseName(String? name) {
    final target = _findPendingTarget(name);
    return target?.machine.currentWeightKg ?? 0;
  }

  /// Note about this session's warmup (done or skipped); saved with it.
  Future<void> _editWarmupNote() async {
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => ObservationDialog(
        title: 'OBS - Aquecimento',
        initialObservation: _warmupExecution.observationSnapshot ?? '',
      ),
    );
    if (result == null || !mounted) return;
    final note = result.trim();
    setState(() {
      _warmupExecution = _warmupExecution.copyWith(
        observationSnapshot: note.isEmpty ? null : note,
      );
    });
    _scheduleAutosave();
  }

  Future<void> _editObservation(SessionExerciseEntry entry) async {
    final user = _currentUserOrNull();
    if (user == null) {
      _showSnackBar('Usuário não autenticado.');
      return;
    }
    final machine = entry.machine;
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => ObservationDialog(
        title: 'OBS - ${machine.exerciseName}',
        initialObservation: machine.observationText,
      ),
    );
    if (result == null) return;
    try {
      await _machineService.updateObservation(
        ownerUid: user.uid,
        exerciseId: machine.exerciseId,
        exerciseName: machine.exerciseName,
        category: machine.category,
        observation: result.trim(),
      );
      if (!mounted) return;
      setState(() {
        _replaceMachine(machine.copyWith(observation: result.trim()));
      });
      _scheduleAutosave();
      _showSnackBar('OBS atualizada.');
    } catch (_) {
      _showSnackBar('Erro ao salvar OBS. Tente novamente.');
    }
  }

  void _replaceMachine(MachineProfile machine) {
    _machinesById[machine.exerciseId] = machine;
    _sessionEntries = [
      for (final entry in _sessionEntries)
        entry.machine.exerciseId == machine.exerciseId
            ? entry.copyWith(
                machine: machine,
                execution: entry.execution.copyWith(
                  configuredSets: machine.currentSets,
                  configuredRepetitions: machine.currentRepetitions,
                  configuredWeightKg: machine.currentWeightKg,
                  observationSnapshot: machine.observationText,
                ),
              )
            : entry,
    ];
  }

  Future<void> _addExercise() async {
    final user = _currentUserOrNull();
    if (user == null) {
      _showSnackBar('Usuário não autenticado.');
      return;
    }
    final choice = await showDialog<_AddExerciseChoice>(
      context: context,
      builder: (_) => _AddExerciseDialog(
        catalog: _catalogService.listCatalog(),
        excludedIds: {
          for (final entry in _sessionEntries) entry.machine.exerciseId,
        },
      ),
    );
    if (choice == null || !mounted) return;
    setState(() => _isAddingExercise = true);
    try {
      final catalogItem = choice.existing ??
          await _catalogService.add(
            uid: user.uid,
            popularName: choice.newName!,
            scientificName: choice.newName!,
            category: choice.newCategory!,
            type: MachineCatalogType.outro,
            origin: machineCatalogOriginQuickAdd,
            scientificNamePending: true,
          );
      var profile =
          await _machineService.getByExerciseId(user.uid, catalogItem.id);
      if (profile == null) {
        await _machineService.ensureMachine(
          ownerUid: user.uid,
          exerciseId: catalogItem.id,
          exerciseName: catalogItem.popularName,
          category: catalogItem.category,
        );
        profile =
            await _machineService.getByExerciseId(user.uid, catalogItem.id);
      }
      if (profile == null) throw StateError('Perfil não criado');
      final machine = resolveProfilesFromCatalog(
        [profile],
        {catalogItem.id: catalogItem},
        preserveIds: {catalogItem.id},
      ).single;
      if (!mounted) return;
      setState(() {
        _machinesById[machine.exerciseId] = machine;
        _sessionEntries = appendPendingEntry(_sessionEntries, machine);
        if (_phase == WorkoutExecutionPhase.completed) {
          _phase = WorkoutExecutionPhase.choosingNextExercise;
        }
      });
      _watchEventsFor(user.uid, machine);
      _scheduleAutosave(immediate: true);
      _showSnackBar('${machine.exerciseName} adicionado ao treino.');
    } on MachineCatalogDuplicateException catch (error) {
      _showSnackBar(error.message);
    } catch (_) {
      _showSnackBar('Erro ao adicionar exercício. Tente novamente.');
    } finally {
      if (mounted) setState(() => _isAddingExercise = false);
    }
  }

  /// Cardio is one entry: minutes and km (either may be left empty, not both).
  Future<void> _openCardioDialog({
    required String title,
    required ExerciseSet? current,
    required ValueChanged<ExerciseSet> onSave,
  }) async {
    String initial(double? value) =>
        value == null ? '' : value.toString().replaceAll('.', ',');
    final minutesController =
        TextEditingController(text: initial(current?.durationMinutes));
    final kmController =
        TextEditingController(text: initial(current?.distanceKm));
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final minutes = parseDecimal(minutesController.text);
          final km = parseDecimal(kmController.text);
          final valid = (minutes ?? 0) > 0 || (km ?? 0) > 0;
          final pace = formatPace(minutes, km);
          const keyboard = TextInputType.numberWithOptions(decimal: true);
          return AlertDialog(
            title: Text(title),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: minutesController,
                  keyboardType: keyboard,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Minutos',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => setDialogState(() {}),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: kmController,
                  keyboardType: keyboard,
                  decoration: const InputDecoration(
                    labelText: 'Distancia (km)',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => setDialogState(() {}),
                ),
                if (pace != null) ...[
                  const SizedBox(height: 12),
                  Text('Ritmo: $pace'),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Cancelar'),
              ),
              TextButton(
                onPressed: !valid
                    ? null
                    : () {
                        onSave(ExerciseSet(
                          setNumber: 1,
                          reps: 0,
                          weightKg: 0,
                          durationMinutes: minutes,
                          distanceKm: km,
                        ));
                        Navigator.of(ctx).pop();
                      },
                child: const Text('Salvar'),
              ),
            ],
          );
        },
      ),
    );
    minutesController.dispose();
    kmController.dispose();
  }

  Future<void> _openAddSetDialog({
    required String title,
    required double initialWeightKg,
    required int defaultRepetitions,
    required List<ExerciseSet> currentSets,
    required ValueChanged<List<ExerciseSet>> onAdd,
    bool perSide = false,
    bool bodyweight = false,
  }) async {
    final lastSet = currentSets.isNotEmpty ? currentSets.last : null;
    var reps = lastSet?.reps ?? defaultRepetitions;
    var weightKg = bodyweight ? 0.0 : lastSet?.weightKg ?? initialWeightKg;
    if (reps < 0) reps = 0;
    if (weightKg < 0) weightKg = 0;
    var isRegistering = false;
    // Null while the typed weight is not a number.
    double? typedWeight = weightKg;

    await showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            void updateReps(int delta) {
              if (!Navigator.of(dialogContext).mounted) return;
              setDialogState(() {
                reps = (reps + delta).clamp(0, 9999);
              });
            }

            return AlertDialog(
              title: Text(title),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (bodyweight)
                    const Text('Peso do corpo')
                  else
                    _WeightInput(
                      initialKg: weightKg,
                      unit: perSide ? 'kg/lado' : 'kg',
                      onChanged: (kg) => setDialogState(() => typedWeight = kg),
                    ),
                  const SizedBox(height: 16),
                  _SetStepper(
                    label: 'Repetições',
                    value: reps.toString(),
                    decrementTooltip: 'Diminuir repetições',
                    incrementTooltip: 'Aumentar repetições',
                    onDecrement: reps <= 0 ? null : () => updateReps(-1),
                    onIncrement: () => updateReps(1),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: isRegistering
                      ? null
                      : () => Navigator.of(dialogContext).pop(),
                  child: const Text('Cancelar'),
                ),
                TextButton(
                  onPressed: isRegistering || reps <= 0 || typedWeight == null
                      ? null
                      : () {
                          setDialogState(() => isRegistering = true);
                          onAdd([
                            ...currentSets,
                            ExerciseSet(
                              setNumber: currentSets.length + 1,
                              reps: reps,
                              weightKg: typedWeight!,
                            ),
                          ]);
                          Navigator.of(dialogContext).pop();
                        },
                  child: isRegistering
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Adicionar'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _completeWarmup() {
    if (_warmupExecution.targetExerciseName == null) {
      _showSnackBar('Selecione a máquina do aquecimento.');
      return;
    }
    if (_warmupExecution.sets.isEmpty) {
      _showSnackBar('Registre pelo menos uma série de aquecimento.');
      return;
    }
    final target = _warmupTargetEntry();
    if (target == null) {
      _showSnackBar('Máquina do aquecimento não encontrada no treino.');
      return;
    }
    setState(() {
      _warmupExecution = completedWarmup(_warmupExecution);
      // The workout continues on the machine used for the warmup.
      _activeOriginalIndex = target.originalIndex;
      _phase = WorkoutExecutionPhase.executingExercise;
    });
    _scheduleAutosave(immediate: true);
  }

  void _skipWarmup() {
    setState(() {
      _warmupExecution = createWarmupExecution(completed: true).copyWith(
        status: ExerciseExecutionStatus.skipped,
        observationSnapshot: _warmupExecution.observationSnapshot,
      );
      _activeOriginalIndex = null;
      _phase = WorkoutExecutionPhase.choosingNextExercise;
    });
    _scheduleAutosave(immediate: true);
  }

  Future<void> _completeExercise(SessionExerciseEntry entry) async {
    if (_isCompletingExercise || entry.execution.completed) return;
    setState(() => _isCompletingExercise = true);
    final execution = entry.execution;
    // "Não realizado" reasons are asked when the workout ends, not here.
    final options = PerceivedEffort.options
        .where((option) => !PerceivedEffort.isSkipped(option.value))
        .toList(growable: false);
    String? selectedEffort =
        options.any((option) => option.value == execution.perceivedEffort)
            ? execution.perceivedEffort
            : null;
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            return AlertDialog(
              title: const Text('Percepção de esforço'),
              content: SingleChildScrollView(
                child: Builder(builder: (context) {
                  Widget tile(PerceivedEffortOption option) =>
                      RadioListTile<String>(
                        title: Text(option.label),
                        value: option.value,
                        groupValue: selectedEffort,
                        onChanged: (value) {
                          setDialogState(() => selectedEffort = value);
                        },
                      );
                  bool reduced(PerceivedEffortOption option) =>
                      PerceivedEffort.isReduced(option.value);
                  final theme = Theme.of(context);
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final option in options)
                        if (!reduced(option)) tile(option),
                      const SizedBox(height: 12),
                      Padding(
                        padding: const EdgeInsets.only(left: 4, bottom: 6),
                        child: Text(
                          'FADIGA',
                          style: theme.textTheme.labelLarge,
                        ),
                      ),
                      // Finished with less: kept apart with a light outline.
                      DecoratedBox(
                        key: const Key('effort-fatigue-group'),
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: theme.colorScheme.outline
                                .withValues(alpha: 0.6),
                          ),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Column(
                          children: [
                            for (final option in options)
                              if (reduced(option)) tile(option),
                          ],
                        ),
                      ),
                    ],
                  );
                }),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Cancelar'),
                ),
                TextButton(
                  onPressed: selectedEffort == null
                      ? null
                      : () => Navigator.of(dialogContext).pop(selectedEffort),
                  child: const Text('Concluir máquina'),
                ),
              ],
            );
          },
        );
      },
    );
    if (!mounted) return;
    setState(() => _isCompletingExercise = false);
    if (result == null) return;
    if (execution.sets.isEmpty && !PerceivedEffort.allowsEmptySets(result)) {
      _showSnackBar('Registre pelo menos uma série para essa percepção.');
      return;
    }

    // Current entry: the watch may have added sets while the dialog was open.
    final current = _entryByOriginalIndex(entry.originalIndex);
    if (current == null || current.execution.completed) return;
    _finishExercise(
      current,
      current.execution.copyWith(
        perceivedEffort: result,
        completed: true,
        status: ExerciseExecutionStatus.completed,
      ),
    );
  }

  /// Stores the finished [done] execution and goes to the other machine of
  /// the bi-set, if still pending, or back to choosing.
  void _finishExercise(SessionExerciseEntry entry, ExerciseExecution done) {
    final partner = biSetPartner(_sessionEntries, entry);
    setState(() {
      _sessionEntries = replaceEntryExecution(
        _sessionEntries,
        entry.originalIndex,
        done.copyWith(completedAt: DateTime.now()),
      );
      if (partner != null && !partner.execution.completed) {
        _activeOriginalIndex = partner.originalIndex;
        return;
      }
      _activeOriginalIndex = null;
      _phase = firstPendingEntryIndex(_sessionEntries) < 0
          ? WorkoutExecutionPhase.completed
          : WorkoutExecutionPhase.choosingNextExercise;
    });
    _scheduleAutosave(immediate: true);
  }

  /// In a bi-set, a registered set moves on to the other machine.
  void _alternateBiSet(SessionExerciseEntry entry) {
    final partner = biSetPartner(_sessionEntries, entry);
    if (partner == null || partner.execution.completed) return;
    setState(() => _activeOriginalIndex = partner.originalIndex);
  }

  /// Picks another pending machine to alternate with [entry].
  Future<void> _startBiSet(SessionExerciseEntry entry) async {
    final options = [
      for (final other in _sessionEntries)
        if (other.originalIndex != entry.originalIndex &&
            !other.execution.completed)
          other,
    ];
    if (options.isEmpty) {
      _showSnackBar('Adicione outra máquina ao treino para fazer bi-set.');
      return;
    }
    final chosen = await showDialog<SessionExerciseEntry>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('Bi-set com qual máquina?'),
        children: [
          for (final option in options)
            SimpleDialogOption(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              onPressed: () => Navigator.of(dialogContext).pop(option),
              child: Text(option.machine.exerciseName),
            ),
        ],
      ),
    );
    if (chosen == null || !mounted) return;
    setState(() => _sessionEntries = linkBiSet(_sessionEntries, entry, chosen));
    _scheduleAutosave(immediate: true);
  }

  void _undoBiSet(SessionExerciseEntry entry) {
    setState(() => _sessionEntries = unlinkBiSet(_sessionEntries, entry));
    _scheduleAutosave(immediate: true);
  }

  /// The two machines of the bi-set; tapping one shows it.
  Widget _buildBiSetBar(SessionExerciseEntry active) {
    final partner = biSetPartner(_sessionEntries, active);
    if (partner == null) return const SizedBox.shrink();
    final pair = [active, partner]
      ..sort((a, b) => a.originalIndex.compareTo(b.originalIndex));
    return AppPanel(
      title: 'BI-SET',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final entry in pair)
            ListTile(
              key: ValueKey('bi-set-${entry.machine.exerciseId}'),
              dense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 8),
              selected: entry.originalIndex == active.originalIndex,
              leading: Icon(
                entry.execution.completed
                    ? Icons.check_circle
                    : entry.originalIndex == active.originalIndex
                        ? Icons.play_arrow
                        : Icons.pause,
              ),
              title: Text(entry.machine.exerciseName),
              trailing: Text(
                entry.execution.sets.length == 1
                    ? '1 série'
                    : '${entry.execution.sets.length} séries',
              ),
              onTap: entry.execution.completed
                  ? null
                  : () => _startExercise(entry),
            ),
        ],
      ),
    );
  }

  void _showLastExecutions(SessionExerciseEntry entry) {
    final user = _currentUserOrNull();
    if (user == null) {
      _showSnackBar('Usuário não autenticado.');
      return;
    }
    final executions = _machineService.lastExecutions(
      ownerUid: user.uid,
      exerciseId: entry.machine.exerciseId,
    );
    showDialog<void>(
      context: context,
      builder: (_) => LastExecutionsDialog(
        exerciseName: entry.machine.exerciseName,
        executions: executions,
      ),
    );
  }

  void _startExercise(SessionExerciseEntry entry) {
    if (entry.execution.completed) return;
    setState(() {
      _activeOriginalIndex = entry.originalIndex;
      _phase = WorkoutExecutionPhase.executingExercise;
    });
    _scheduleAutosave(immediate: true);
  }

  void _updateEntryExecution(
    SessionExerciseEntry entry,
    ExerciseExecution execution,
  ) {
    setState(() {
      _sessionEntries = [
        for (final current in _sessionEntries)
          current.originalIndex == entry.originalIndex
              ? current.copyWith(execution: execution)
              : current,
      ];
    });
    _scheduleAutosave();
  }

  Future<void> _finishWorkout() async {
    if (_isSaving) return;
    if (_missingMachineIds.isNotEmpty) {
      _showSnackBar('Edite o treino antes de iniciar.');
      return;
    }
    if (!_warmupExecution.completed) {
      _showSnackBar('Conclua o aquecimento antes de encerrar.');
      return;
    }
    final user = _currentUserOrNull();
    if (user == null) {
      _showSnackBar('Usuário não autenticado.');
      return;
    }
    final entriesForSave = await _entriesForWorkoutFinish();
    if (entriesForSave == null) return;

    setState(() {
      _isSaving = true;
      _phase = WorkoutExecutionPhase.finishingWorkout;
    });
    final exercisesForSession = buildSessionExerciseOrder(
      warmup: _hasWarmup ? _warmupExecution : null,
      entries: entriesForSave,
    );
    _autosaveDebounce?.cancel();
    _hasPendingAutosave = false;
    final finishedAt = DateTime.now();
    final session = _buildSessionSnapshot(
      ownerUid: user.uid,
      status: WorkoutSessionStatus.completed,
      endAt: finishedAt,
      performedAt: finishedAt,
      completedAt: finishedAt,
    );
    final sessionData = {
      ...session.toMap(),
      'exercises': exercisesForSession.map((e) => e.toMap()).toList(),
      'executionPhase': 'completed',
      'status': WorkoutSessionStatus.completed,
      'completedAt': Timestamp.fromDate(finishedAt),
      'performedAt': Timestamp.fromDate(finishedAt),
      'endAt': Timestamp.fromDate(finishedAt),
    };
    final completions = <MachineCompletion>[];
    final completionEvents = <MachineCompletionEventInput>[];
    for (final execution in exercisesForSession) {
      final id = execution.exerciseId?.trim();
      if (id == null || id.isEmpty) continue;
      final machine = _machinesById[id];
      if (shouldCreateMachineCompletionEvent(execution) && machine != null) {
        completionEvents.add(
          MachineCompletionEventInput(
            exerciseId: id,
            exerciseName: machine.exerciseName,
            category: machine.category,
            execution: execution,
          ),
        );
      }
      if (!shouldCountMachineCompletion(execution)) continue;
      completions.add(
        MachineCompletion(
          exerciseId: id,
          exerciseName: machine?.exerciseName ?? execution.exerciseName,
          category: machine?.category ?? '',
        ),
      );
    }

    try {
      await _machineService.saveSessionAndApplyMachineCounts(
        sessionRef: _sessionRef,
        sessionData: sessionData,
        ownerUid: user.uid,
        completions: completions,
        completionEvents: completionEvents,
      );
      unawaited(_recordRanking(user, exercisesForSession, finishedAt));
      if (!mounted) return;
      _phase = WorkoutExecutionPhase.completed;
      await _offerToKeepAddedExercises(user.uid, exercisesForSession);
      if (!mounted) return;
      _showSnackBar('Treino salvo no histórico!');
      Navigator.of(context).pop();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _phase = firstPendingEntryIndex(_sessionEntries) < 0
            ? WorkoutExecutionPhase.completed
            : WorkoutExecutionPhase.choosingNextExercise;
      });
      _showSnackBar('Erro ao salvar treino. Tente novamente.');
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  /// After a saved workout: if exercises were added that the stored workout
  /// does not list, asks whether to add them to it. Never fails the save.
  Future<void> _offerToKeepAddedExercises(
    String uid,
    List<ExerciseExecution> exercises,
  ) async {
    final workoutId = widget.workout.id;
    if (workoutId == null || workoutId.trim().isEmpty) return;
    try {
      final stored = await _workoutService.getWorkoutById(uid, workoutId);
      if (stored == null || !mounted) return;
      final added = machinesAddedInSession(stored.machineIds, [
        for (final execution in exercises)
          if (!execution.isWarmup &&
              execution.status != ExerciseExecutionStatus.skipped)
            execution.exerciseId ?? '',
      ]);
      if (added.isEmpty) return;
      final keep = await askToKeepAddedExercises(
        context,
        workoutName: stored.name,
        exerciseNames: [
          for (final id in added) _machinesById[id]?.exerciseName ?? id,
        ],
      );
      if (!keep) return;
      await _workoutService.updateWorkout(
        Workout(
          id: stored.id,
          name: stored.name,
          ownerUid: stored.ownerUid,
          machineIds: [...stored.machineIds, ...added],
          warmup: stored.warmup,
        ),
      );
      if (mounted) _showSnackBar('Ficha ${stored.name} atualizada.');
    } catch (_) {
      if (mounted) _showSnackBar('Não foi possível atualizar a ficha.');
    }
  }

  /// Ranking is a side effect of a saved workout: it never reports an error
  /// to the save itself.
  Future<void> _recordRanking(
    User user,
    List<ExerciseExecution> exercises,
    DateTime at,
  ) async {
    try {
      await RankingService().recordSession(
        uid: user.uid,
        displayName: _rankingName(user),
        exercises: exercises,
        at: at,
      );
    } catch (error) {
      debugPrint('Ranking não atualizado: $error');
    }
  }

  String _rankingName(User user) {
    final name = user.displayName?.trim() ?? '';
    if (name.isNotEmpty) return name;
    return (user.email ?? '').split('@').first;
  }

  Future<List<SessionExerciseEntry>?> _entriesForWorkoutFinish() async {
    final autoReasons = autoReplacedCardio([
      for (final entry in _sessionEntries)
        (originalIndex: entry.originalIndex, execution: entry.execution),
    ]);
    final incomplete = _sessionEntries.where((entry) {
      return classifyExerciseExecution(entry.execution) !=
              SessionExerciseCompletionState.completed &&
          !autoReasons.containsKey(entry.originalIndex);
    }).toList(growable: false);
    final reasons = <int, String>{...autoReasons};
    if (incomplete.isNotEmpty) {
      final chosen = await _confirmFinishIncomplete(incomplete);
      if (chosen == null) return null;
      reasons.addAll(chosen);
    }
    final entries = withoutUndoneBiSets([
      for (final entry in _sessionEntries)
        entry.copyWith(
          execution: executionForForcedFinish(
            entry.execution,
            skipReason: reasons[entry.originalIndex],
          ),
        ),
    ]);
    setState(() {
      _sessionEntries = entries;
      _activeOriginalIndex = null;
    });
    _scheduleAutosave(immediate: true);
    return entriesInFinishOrder(entries);
  }

  /// Asks why each machine was left undone. Returns originalIndex -> reason,
  /// or null to go back to the workout.
  Future<Map<int, String>?> _confirmFinishIncomplete(
    List<SessionExerciseEntry> incomplete,
  ) {
    final partial = incomplete
        .where((entry) =>
            classifyExerciseExecution(entry.execution) ==
            SessionExerciseCompletionState.partial)
        .toList(growable: false);
    final notDone = incomplete
        .where((entry) =>
            classifyExerciseExecution(entry.execution) ==
            SessionExerciseCompletionState.notDone)
        .toList(growable: false);
    final reasons = <int, String>{};
    Widget reasonChips(String? selected, ValueChanged<String> onSelected) {
      return Wrap(
        spacing: 6,
        children: [
          for (final reason in PerceivedEffort.skipReasons.entries)
            ChoiceChip(
              label: Text(reason.value),
              selected: selected == reason.key,
              onSelected: (_) => onSelected(reason.key),
            ),
        ],
      );
    }

    return showDialog<Map<int, String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final allChosen = notDone
              .every((entry) => reasons.containsKey(entry.originalIndex));
          final shared = reasons.values.toSet();
          return AlertDialog(
            title: const Text('Exercícios incompletos'),
            content: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (partial.isNotEmpty) ...[
                    Text('Parciais (${partial.length})'),
                    for (final entry in partial)
                      Text('- ${entry.machine.exerciseName}'),
                    const SizedBox(height: 12),
                  ],
                  if (notDone.isNotEmpty) ...[
                    Text('Não feitos (${notDone.length}): por que?'),
                    if (notDone.length > 1) ...[
                      const SizedBox(height: 8),
                      const Text('Marcar todos:'),
                      reasonChips(
                        allChosen && shared.length == 1 ? shared.first : null,
                        (reason) => setDialogState(() {
                          for (final entry in notDone) {
                            reasons[entry.originalIndex] = reason;
                          }
                        }),
                      ),
                    ],
                    for (final entry in notDone) ...[
                      const SizedBox(height: 8),
                      Text(
                        entry.machine.exerciseName,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      reasonChips(
                        reasons[entry.originalIndex],
                        (reason) => setDialogState(
                          () => reasons[entry.originalIndex] = reason,
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Voltar ao treino'),
              ),
              FilledButton(
                onPressed: _isSaving || !allChosen
                    ? null
                    : () => Navigator.of(ctx).pop(Map.of(reasons)),
                child: const Text('Encerrar treino'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _abandonWorkout() async {
    if (_sessionRef == null && !_hasPendingAutosave) {
      // Nothing was done or saved: there is no session to discard.
      Navigator.of(context).pop();
      return;
    }
    final user = _currentUserOrNull();
    if (user == null) {
      _showSnackBar('Usuário não autenticado.');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Descartar treino?'),
        content:
            const Text('O treino em andamento será marcado como abandonado.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Descartar'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      _autosaveDebounce?.cancel();
      _hasPendingAutosave = false;
      final ref = _sessionRef ??= _machineService.newSessionRef();
      await _machineService.saveInProgressSession(
        sessionRef: ref,
        session: _buildSessionSnapshot(ownerUid: user.uid),
      );
      await _machineService.abandonSession(
        sessionId: ref.id,
        ownerUid: user.uid,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (_) {
      _showSnackBar('Erro ao descartar treino.');
    }
  }

  WorkoutExecutionPhase _phaseFromStoredValue(String value) {
    switch (value) {
      case 'executingExercise':
        return WorkoutExecutionPhase.executingExercise;
      case 'choosingNextExercise':
        return WorkoutExecutionPhase.choosingNextExercise;
      case 'finishingWorkout':
        return WorkoutExecutionPhase.choosingNextExercise;
      case 'completed':
        return WorkoutExecutionPhase.completed;
      case 'warmup':
      default:
        return WorkoutExecutionPhase.warmup;
    }
  }

  String _phaseToStoredValue() {
    switch (_phase) {
      case WorkoutExecutionPhase.warmup:
        return 'warmup';
      case WorkoutExecutionPhase.executingExercise:
        return 'executingExercise';
      case WorkoutExecutionPhase.choosingNextExercise:
        return 'choosingNextExercise';
      case WorkoutExecutionPhase.finishingWorkout:
        return 'finishingWorkout';
      case WorkoutExecutionPhase.completed:
        return 'completed';
    }
  }

  int? _originalIndexForExerciseId(String? exerciseId) {
    if (exerciseId == null || exerciseId.trim().isEmpty) return null;
    for (final entry in _sessionEntries) {
      if (entry.machine.exerciseId == exerciseId) return entry.originalIndex;
    }
    return null;
  }

  String? _activeExerciseId() {
    final active = _activeOriginalIndex;
    if (active == null) return null;
    return _entryByOriginalIndex(active)?.machine.exerciseId;
  }

  /// Exercise being executed, if the watch can register sets for it. A tap
  /// may come from the other machine of the bi-set: [key] finds it.
  SessionExerciseEntry? _watchTargetEntry({String? key}) {
    final active = _activeOriginalIndex;
    if (_phase != WorkoutExecutionPhase.executingExercise || active == null) {
      return null;
    }
    var entry = _entryByOriginalIndex(active);
    if (entry != null && key != null && _watchKey(entry) != key) {
      entry = biSetPartner(_sessionEntries, entry);
    }
    if (entry == null ||
        entry.execution.completed ||
        entry.execution.isCardio) {
      return null;
    }
    return entry;
  }

  /// Same for this workout run across reloads (start time is restored).
  String _watchKey(SessionExerciseEntry entry) =>
      '${widget.workout.id ?? widget.workout.name}:'
      '${_startAt.millisecondsSinceEpoch}:${entry.originalIndex}';

  /// Shows the active exercise on the watch notification, or removes it.
  void _syncWatchNotification() {
    if (!watchNotifications.active) return;
    final entry = _watchTargetEntry();
    final json = entry == null
        ? null
        : jsonEncode(
            watchStateFor(
              key: _watchKey(entry),
              exerciseName: entry.machine.exerciseName,
              execution: entry.execution,
              config: resolveExerciseConfiguration(machine: entry.machine),
            ).toJson(),
          );
    if (json == _watchStateJson) return;
    _watchStateJson = json;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (json == null) {
        watchNotifications.clear();
      } else {
        watchNotifications.show(json);
      }
    });
  }

  /// Applies "Repetir série" / "Concluir" + effort tapped on the watch.
  Future<void> _applyWatchActions() async {
    // Before the machines load, taps can't be matched: keep them queued.
    if (!mounted || _sessionEntries.isEmpty) return;
    final items = await watchNotifications.drainActions();
    if (!mounted || items.isEmpty) return;
    for (final item in items) {
      final action = WatchAction.fromJson(item);
      if (action == null) continue;
      final entry = _watchTargetEntry(key: action.key);
      if (entry == null) continue;
      final updated = applyWatchAction(
        action,
        key: _watchKey(entry),
        execution: entry.execution,
        config: resolveExerciseConfiguration(machine: entry.machine),
      );
      if (updated == null) continue;
      if (updated.completed) {
        _finishExercise(entry, updated);
      } else {
        _updateEntryExecution(entry, updated);
        _alternateBiSet(entry);
      }
    }
    // The watch already shows its own guess: resend the real state.
    setState(() => _watchStateJson = null);
  }

  WorkoutSession _buildSessionSnapshot({
    required String ownerUid,
    String status = WorkoutSessionStatus.inProgress,
    DateTime? endAt,
    DateTime? performedAt,
    DateTime? completedAt,
  }) {
    return WorkoutSession(
      id: (_sessionRef ??= _machineService.newSessionRef()).id,
      workoutId: widget.workout.id ?? '',
      workoutName: widget.workout.name,
      ownerUid: ownerUid,
      startAt: _startAt,
      endAt: endAt,
      performedAt: performedAt,
      completedAt: completedAt,
      exercises: buildSessionExerciseOrder(
        warmup: _hasWarmup ? _warmupExecution : null,
        entries: _sessionEntries,
      ),
      status: status,
      executionPhase: _phaseToStoredValue(),
      activeExerciseId: _activeExerciseId(),
      activeOriginalIndex: _activeOriginalIndex,
    );
  }

  void _scheduleAutosave({bool immediate = false}) {
    if (_missingMachineIds.isNotEmpty ||
        _phase == WorkoutExecutionPhase.completed ||
        _phase == WorkoutExecutionPhase.finishingWorkout) {
      return;
    }
    final user = _currentUserOrNull();
    if (user == null) return;
    _hasPendingAutosave = true;
    _autosaveDebounce?.cancel();
    if (immediate) {
      unawaited(_flushAutosave());
      return;
    }
    _autosaveDebounce = Timer(const Duration(milliseconds: 700), () {
      unawaited(_flushAutosave());
    });
  }

  Future<void> _flushAutosave() async {
    if (!_hasPendingAutosave || _isAutosaving) return;
    final user = _currentUserOrNull();
    if (user == null) return;
    _autosaveDebounce?.cancel();
    _hasPendingAutosave = false;
    _isAutosaving = true;
    try {
      await _machineService.saveInProgressSession(
        sessionRef: _sessionRef ??= _machineService.newSessionRef(),
        session: _buildSessionSnapshot(ownerUid: user.uid),
      );
      if (!mounted) return;
      setState(() => _autosaveError = null);
    } catch (error) {
      _hasPendingAutosave = true;
      if (!mounted) return;
      setState(() => _autosaveError = error);
    } finally {
      _isAutosaving = false;
    }
  }

  User? _currentUserOrNull() {
    try {
      return FirebaseAuth.instance.currentUser;
    } catch (_) {
      return null;
    }
  }

  void _showSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}

/// Asks whether exercises added during a workout go into its workout plan.
/// True = save them in the workout; false = keep the original.
Future<bool> askToKeepAddedExercises(
  BuildContext context, {
  required String workoutName,
  required List<String> exerciseNames,
}) async {
  final keep = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Salvar na ficha?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(exerciseNames.length == 1
              ? 'Você adicionou este exercício ao treino:'
              : 'Você adicionou estes exercícios ao treino:'),
          const SizedBox(height: 8),
          for (final name in exerciseNames) Text('• $name'),
          const SizedBox(height: 12),
          Text('Incluir na ficha $workoutName para os próximos treinos?'),
        ],
      ),
      actions: [
        TextButton(
          key: const ValueKey('keep-original-workout'),
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Manter original'),
        ),
        FilledButton(
          key: const ValueKey('save-added-to-workout'),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Salvar na ficha'),
        ),
      ],
    ),
  );
  return keep ?? false;
}

class _AddExerciseChoice {
  const _AddExerciseChoice.existing(MachineCatalogItem this.existing)
      : newName = null,
        newCategory = null;

  const _AddExerciseChoice.create(String this.newName, String this.newCategory)
      : existing = null;

  final MachineCatalogItem? existing;
  final String? newName;
  final String? newCategory;
}

class _AddExerciseDialog extends StatefulWidget {
  const _AddExerciseDialog({
    required this.catalog,
    required this.excludedIds,
  });

  final Future<List<MachineCatalogItem>> catalog;
  final Set<String> excludedIds;

  @override
  State<_AddExerciseDialog> createState() => _AddExerciseDialogState();
}

class _AddExerciseDialogState extends State<_AddExerciseDialog> {
  String _query = '';
  String? _newCategory;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Adicionar exercício'),
      content: SizedBox(
        width: double.maxFinite,
        child: FutureBuilder<List<MachineCatalogItem>>(
          future: widget.catalog,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Text('Erro ao carregar catálogo.');
            }
            final catalog = snapshot.data;
            if (catalog == null) {
              return const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            return _buildContent(catalog);
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
      ],
    );
  }

  Widget _buildContent(List<MachineCatalogItem> catalog) {
    final name = _query.trim();
    final normalizedName = normalizeCatalogText(name);
    final matches = filterAndSortMachineCatalog(
      combineMachineCatalog(catalog, const []),
      query: name,
      status: MachineCatalogStatus.active,
    ).where((item) => !widget.excludedIds.contains(item.catalog.id)).take(20);
    final nameExists = catalog.any((item) =>
        normalizeCatalogText(item.popularName) == normalizedName ||
        normalizeCatalogText(item.scientificName) == normalizedName);
    final canCreate = validateCatalogName(name) == null && !nameExists;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Buscar ou digitar nome',
          ),
          onChanged: (value) => setState(() => _query = value),
        ),
        const SizedBox(height: 8),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final item in matches)
                ListTile(
                  title: Text(item.popularName),
                  subtitle: Text(MachineCatalogCategory.label(item.category)),
                  onTap: () => Navigator.of(context)
                      .pop(_AddExerciseChoice.existing(item.catalog)),
                ),
            ],
          ),
        ),
        if (canCreate) ...[
          const Divider(),
          Text('Novo exercício: "$name"'),
          DropdownButtonFormField<String>(
            value: _newCategory,
            decoration: const InputDecoration(labelText: 'Categoria'),
            items: [
              for (final category in MachineCatalogCategory.values)
                DropdownMenuItem(
                  value: category,
                  child: Text(MachineCatalogCategory.label(category)),
                ),
            ],
            onChanged: (value) => setState(() => _newCategory = value),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('Criar e adicionar'),
            onPressed: _newCategory == null
                ? null
                : () => Navigator.of(context)
                    .pop(_AddExerciseChoice.create(name, _newCategory!)),
          ),
        ],
      ],
    );
  }
}

class _SetStepper extends StatelessWidget {
  const _SetStepper({
    required this.label,
    required this.value,
    required this.decrementTooltip,
    required this.incrementTooltip,
    required this.onDecrement,
    required this.onIncrement,
  });

  final String label;
  final String value;
  final String decrementTooltip;
  final String incrementTooltip;
  final VoidCallback? onDecrement;
  final VoidCallback? onIncrement;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          style: theme.textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            _StepperButton(
              label: '<',
              tooltip: decrementTooltip,
              onPressed: onDecrement,
            ),
            Expanded(
              child: Center(
                child: Text(
                  value,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0,
                  ),
                ),
              ),
            ),
            _StepperButton(
              label: '>',
              tooltip: incrementTooltip,
              onPressed: onIncrement,
            ),
          ],
        ),
      ],
    );
  }
}

/// Weight typed by hand (25,7 / 25,5 / 25 kg) or stepped with
/// << (-10) < (-5) > (+5) >> (+10). Reports null while the text is invalid.
class _WeightInput extends StatefulWidget {
  const _WeightInput({
    required this.initialKg,
    required this.unit,
    required this.onChanged,
  });

  final double initialKg;
  final String unit;
  final ValueChanged<double?> onChanged;

  @override
  State<_WeightInput> createState() => _WeightInputState();
}

class _WeightInputState extends State<_WeightInput> {
  late final TextEditingController _controller =
      TextEditingController(text: formatCompactNumber(widget.initialKg));

  double? get _value => parseDecimal(_controller.text);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _step(double delta) {
    final next = ((_value ?? 0) + delta).clamp(0, 9999);
    final rounded = (next * 100).round() / 100;
    setState(() => _controller.text = formatCompactNumber(rounded));
    widget.onChanged(rounded);
  }

  void _selectAll() => _controller.selection =
      TextSelection(baseOffset: 0, extentOffset: _controller.text.length);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final canDecrease = (_value ?? 0) > 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Peso',
          style: theme.textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          key: const Key('set-weight-field'),
          controller: _controller,
          onTap: _selectAll,
          textAlign: TextAlign.center,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
          ],
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w900,
            letterSpacing: 0,
          ),
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            suffixText: widget.unit,
            errorText: _value == null ? 'Peso inválido' : null,
          ),
          onChanged: (_) {
            setState(() {});
            widget.onChanged(_value);
          },
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            for (final (index, step) in const [
              ('<<', 'Diminuir 10 kg', -10.0),
              ('<', 'Diminuir 5 kg', -5.0),
              ('>', 'Aumentar 5 kg', 5.0),
              ('>>', 'Aumentar 10 kg', 10.0),
            ].indexed) ...[
              if (index > 0) SizedBox(width: index == 2 ? 16 : 8),
              Expanded(
                child: _StepperButton(
                  label: step.$1,
                  tooltip: step.$2,
                  expand: true,
                  onPressed:
                      step.$3 < 0 && !canDecrease ? null : () => _step(step.$3),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class _WorkoutProgressPanel extends StatelessWidget {
  const _WorkoutProgressPanel({required this.progress});

  final double progress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final value = progress.clamp(0, 1).toDouble();
    final percentage = (value * 100).round();
    final borderColor = theme.colorScheme.outline;
    final fillColor = theme.colorScheme.primary;

    return Card(
      key: const Key('workout-progress-panel'),
      margin: const EdgeInsets.symmetric(vertical: 8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'PROGRESSO DO TREINO',
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      const segmentCount = 10;
                      return Row(
                        children: [
                          for (var index = 0;
                              index < segmentCount;
                              index++) ...[
                            if (index > 0) const SizedBox(width: 2),
                            Expanded(
                              child: Container(
                                height: 10,
                                decoration: BoxDecoration(
                                  border: Border.all(
                                    color: borderColor,
                                    width: 1,
                                  ),
                                ),
                                alignment: Alignment.centerLeft,
                                child: FractionallySizedBox(
                                  widthFactor: (value * segmentCount - index)
                                      .clamp(0, 1)
                                      .toDouble(),
                                  heightFactor: 1,
                                  child: ColoredBox(color: fillColor),
                                ),
                              ),
                            ),
                          ],
                        ],
                      );
                    },
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 42,
                  child: Text(
                    '$percentage%',
                    key: const Key('workout-progress-percentage'),
                    textAlign: TextAlign.right,
                    maxLines: 1,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: fillColor,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StepperButton extends StatelessWidget {
  const _StepperButton({
    required this.label,
    required this.tooltip,
    required this.onPressed,
    this.expand = false,
  });

  final String label;
  final String tooltip;
  final VoidCallback? onPressed;

  /// Fills the given width (52 high) instead of a 52 square.
  final bool expand;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: tooltip,
      child: Tooltip(
        message: tooltip,
        child: SizedBox(
          width: expand ? double.infinity : 52,
          height: 52,
          child: OutlinedButton(
            onPressed: onPressed,
            style: OutlinedButton.styleFrom(
              padding: EdgeInsets.zero,
              textStyle: const TextStyle(
                fontFamily: RetroTypography.fontFamily,
                fontSize: 22,
                fontWeight: FontWeight.w900,
                letterSpacing: 0,
              ),
            ),
            child: Text(label),
          ),
        ),
      ),
    );
  }
}
