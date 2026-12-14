import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../components/ui/app_state_message.dart';
import '../components/warmup_option.dart';

import '../app/appearance/app_semantic_colors.dart';

import '../models/machine_configuration.dart';
import '../models/machine_history.dart';
import '../models/machine_catalog_item.dart';
import '../models/machine_catalog_view.dart';
import '../models/workout.dart';
import '../models/workout_session.dart';
import '../services/machine_history_service.dart';
import '../services/machine_catalog_service.dart';
import '../services/workout_service.dart';
import '../services/workout_machine_options_service.dart';

class WorkoutEditScreen extends StatefulWidget {
  const WorkoutEditScreen({super.key, required this.workout});

  final Workout workout;

  @override
  State<WorkoutEditScreen> createState() => _WorkoutEditScreenState();
}

class _WorkoutEditScreenState extends State<WorkoutEditScreen> {
  late final TextEditingController _nameController;
  final WorkoutService _workoutService = const WorkoutService();
  final MachineService _machineService = const MachineService();
  final MachineCatalogService _catalogService = MachineCatalogService();
  late List<String> _selectedMachineIds;
  List<MachineProfile> _machines = const [];
  Set<String> _registeredIds = const {};
  Set<String> _addedFromSessions = const {};
  StreamSubscription<WorkoutMachineOptions>? _machinesSub;
  bool _isLoading = true;
  bool _isSaving = false;
  late bool _warmup = widget.workout.warmup;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.workout.name);
    _selectedMachineIds = List.of(widget.workout.machineIds);
    _watchMachines();
  }

  @override
  void dispose() {
    _machinesSub?.cancel();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _watchMachines() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      setState(() => _isLoading = false);
      return;
    }
    try {
      await _catalogService.importLocalCatalogOnce(user.uid);
    } catch (_) {
      // The catalog may already exist; the watch below reports real errors.
    }
    final sessions = await _loadSessions(user.uid);
    if (!mounted) return;
    var first = true;
    _machinesSub = watchWorkoutMachineOptions(
      ownerUid: user.uid,
      machineService: _machineService,
      catalogService: _catalogService,
      preserveIds: widget.workout.machineIds.toSet(),
    ).listen((options) {
      if (!mounted) return;
      setState(() {
        _machines = options.machines;
        _registeredIds = options.registeredIds;
        _isLoading = false;
        // Machines done outside the plan are pre-selected only once.
        if (!first) return;
        first = false;
        final available = {for (final m in options.machines) m.exerciseId};
        final added = machinesAddedDuringSessions(
          sessions,
          workoutMachineIds: widget.workout.machineIds,
          since: widget.workout.updatedAt,
        ).where(available.contains).toList();
        _addedFromSessions = added.toSet();
        for (final id in added) {
          if (!_selectedMachineIds.contains(id)) _selectedMachineIds.add(id);
        }
      });
    }, onError: (_) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      _showSnackBar('Erro ao carregar máquinas.');
    });
  }

  /// Sessions of this workout; a failure here must not block editing.
  Future<List<WorkoutSession>> _loadSessions(String uid) async {
    final id = widget.workout.id;
    if (id == null) return const [];
    try {
      return await _machineService.listSessionsForWorkout(uid, id);
    } catch (_) {
      return const [];
    }
  }

  Future<void> _saveWorkout() async {
    if (_nameController.text.trim().isEmpty) {
      _showSnackBar('Informe o nome do treino');
      return;
    }
    if (_selectedMachineIds.isEmpty) {
      _showSnackBar('Selecione pelo menos uma máquina');
      return;
    }

    setState(() => _isSaving = true);
    try {
      await ensureWorkoutMachineProfiles(
        ownerUid: widget.workout.ownerUid,
        machineIds: _selectedMachineIds,
        machinesById: {
          for (final machine in _machines) machine.exerciseId: machine,
        },
        registeredIds: _registeredIds,
        machineService: _machineService,
      );
      await _workoutService.updateWorkout(
        Workout(
          id: widget.workout.id,
          name: _nameController.text.trim(),
          ownerUid: widget.workout.ownerUid,
          machineIds: _selectedMachineIds,
          warmup: _warmup,
          createdAt: widget.workout.createdAt,
          updatedAt: widget.workout.updatedAt,
        ),
      );
      if (!mounted) return;
      _showSnackBar('Treino atualizado com sucesso!');
      Navigator.of(context).pop();
    } catch (_) {
      if (!mounted) return;
      _showSnackBar('Erro ao atualizar treino. Tente novamente.');
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _toggleMachine(String id, bool selected) {
    setState(() {
      _selectedMachineIds.remove(id);
      if (selected) {
        _selectedMachineIds.add(id);
      }
    });
  }

  void _removeMissing(String id) {
    setState(() => _selectedMachineIds.remove(id));
  }

  void _moveSelected(int index, int delta) {
    final target = index + delta;
    if (index < 0 || target < 0 || target >= _selectedMachineIds.length) {
      return;
    }
    setState(() {
      final id = _selectedMachineIds.removeAt(index);
      _selectedMachineIds.insert(target, id);
    });
  }

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    return Scaffold(
      appBar: AppBar(title: const Text('Editar treino')),
      body: user == null
          ? AppStateMessage.error('Usuário não autenticado.')
          : _buildContent(),
    );
  }

  Widget _buildContent() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    final machinesById = {
      for (final machine in _machines) machine.exerciseId: machine,
    };
    final missingIds = _selectedMachineIds
        .where((id) => !machinesById.containsKey(id))
        .toList(growable: false);

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _nameController,
            decoration: const InputDecoration(
              labelText: 'Nome do treino',
              border: OutlineInputBorder(),
            ),
          ),
          WarmupOption(
            value: _warmup,
            onChanged: (value) => setState(() => _warmup = value),
          ),
          const SizedBox(height: 8),
          Text(
            'A configuração pertence a Máquina e e compartilhada por todos os treinos.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (_addedFromSessions.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              '${_addedFromSessions.length} máquina(s) feitas no treino fora da ficha já vem marcadas (nova). Desmarque se não quiser mantê-las.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                  ),
            ),
          ],
          const SizedBox(height: 12),
          Expanded(
            child: ListView(
              children: [
                if (_machines.isEmpty)
                  const ListTile(
                    title: Text('Nenhuma máquina disponível no catálogo.'),
                  ),
                for (final group in groupMachinesByCategory(_machines)) ...[
                  _CategoryHeader(
                    label: MachineCatalogCategory.display(group.key),
                  ),
                  for (final machine in group.value)
                    CheckboxListTile(
                      value: _selectedMachineIds.contains(machine.exerciseId),
                      title: Text(
                        _addedFromSessions.contains(machine.exerciseId)
                            ? '${machine.exerciseName} (nova)'
                            : machine.exerciseName,
                      ),
                      subtitle: _MachineSubtitle(
                        machine: machine,
                        registered: _registeredIds.contains(machine.exerciseId),
                      ),
                      onChanged: (checked) =>
                          _toggleMachine(machine.exerciseId, checked == true),
                    ),
                ],
                if (missingIds.isNotEmpty) ...[
                  const Divider(),
                  Text(
                    'Uma ou mais máquinas deste treino não estao disponíveis. Remova ou substitua antes de iniciar.',
                    style:
                        TextStyle(color: AppSemanticColors.of(context).warning),
                  ),
                  for (final id in missingIds)
                    ListTile(
                      leading: const Icon(Icons.error_outline),
                      title: Text('Referência ausente: $id'),
                      trailing: IconButton(
                        tooltip: 'Remover referência',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => _removeMissing(id),
                      ),
                    ),
                ],
                if (_selectedMachineIds.isNotEmpty) ...[
                  const Divider(),
                  const Text(
                    'Ordem da ficha',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  for (var index = 0;
                      index < _selectedMachineIds.length;
                      index++)
                    ListTile(
                      leading: Text('${index + 1}'),
                      title: Text(
                        machinesById[_selectedMachineIds[index]]
                                ?.exerciseName ??
                            'Referência ausente: ${_selectedMachineIds[index]}',
                      ),
                      trailing: Wrap(
                        children: [
                          IconButton(
                            tooltip: 'Mover para cima',
                            icon: const Icon(Icons.keyboard_arrow_up),
                            onPressed: index == 0
                                ? null
                                : () => _moveSelected(index, -1),
                          ),
                          IconButton(
                            tooltip: 'Mover para baixo',
                            icon: const Icon(Icons.keyboard_arrow_down),
                            onPressed: index == _selectedMachineIds.length - 1
                                ? null
                                : () => _moveSelected(index, 1),
                          ),
                        ],
                      ),
                    ),
                ],
              ],
            ),
          ),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _isSaving ? null : _saveWorkout,
              child: _isSaving
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Salvar alterações'),
            ),
          ),
        ],
      ),
    );
  }
}

class _MachineSubtitle extends StatelessWidget {
  const _MachineSubtitle({required this.machine, required this.registered});

  final MachineProfile machine;
  final bool registered;

  @override
  Widget build(BuildContext context) {
    if (!registered) return const Text('Sem meta: defina no primeiro treino');
    final config = resolveExerciseConfiguration(machine: machine);
    final observation = machine.observationText.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(config.compactLabel),
        if (observation.isNotEmpty) Text('OBS: $observation'),
      ],
    );
  }
}

class _CategoryHeader extends StatelessWidget {
  const _CategoryHeader({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(
        label.toUpperCase(),
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.bold,
          letterSpacing: 1.2,
        ),
      ),
    );
  }
}
