import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../components/ui/app_state_message.dart';
import '../components/warmup_option.dart';

import '../models/machine_configuration.dart';
import '../models/machine_history.dart';
import '../models/machine_catalog_item.dart';
import '../models/machine_catalog_view.dart';
import '../models/muscle.dart';
import '../models/workout.dart';
import '../services/machine_history_service.dart';
import '../services/machine_catalog_service.dart';
import '../services/workout_service.dart';
import '../services/workout_machine_options_service.dart';

class WorkoutCreationScreen extends StatefulWidget {
  const WorkoutCreationScreen({
    super.key,
    this.embedInScaffold = true,
    this.firstPart,
  });

  final bool embedInScaffold;

  /// Body part whose machines are listed first (created from the Início map).
  final BodyPart? firstPart;

  @override
  State<WorkoutCreationScreen> createState() => _WorkoutCreationScreenState();
}

class _WorkoutCreationScreenState extends State<WorkoutCreationScreen> {
  final TextEditingController _nameController = TextEditingController();
  final WorkoutService _workoutService = const WorkoutService();
  final MachineService _machineService = const MachineService();
  final MachineCatalogService _catalogService = MachineCatalogService();
  final List<String> _selectedMachineIds = [];
  List<MachineProfile> _machines = const [];
  Set<String> _registeredIds = const {};
  StreamSubscription<WorkoutMachineOptions>? _machinesSub;
  bool _isLoading = true;
  bool _isSaving = false;
  bool _warmup = false;

  @override
  void initState() {
    super.initState();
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
    if (!mounted) return;
    _machinesSub = watchWorkoutMachineOptions(
      ownerUid: user.uid,
      machineService: _machineService,
      catalogService: _catalogService,
    ).listen((options) {
      if (!mounted) return;
      setState(() {
        _machines = options.machines;
        _registeredIds = options.registeredIds;
        _isLoading = false;
      });
    }, onError: (_) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      _showSnackBar('Erro ao carregar máquinas.');
    });
  }

  Future<void> _saveWorkout() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      _showSnackBar('Usuário não autenticado');
      return;
    }
    if (_nameController.text.trim().isEmpty) {
      _showSnackBar('Informe o nome do treino');
      return;
    }
    if (_selectedMachineIds.isEmpty) {
      _showSnackBar('Selecione pelo menos uma máquina');
      return;
    }

    if (_isSaving) return;
    setState(() => _isSaving = true);
    try {
      await ensureWorkoutMachineProfiles(
        ownerUid: user.uid,
        machineIds: _selectedMachineIds,
        machinesById: {
          for (final machine in _machines) machine.exerciseId: machine,
        },
        registeredIds: _registeredIds,
        machineService: _machineService,
      );
      await _workoutService.createWorkout(
        Workout(
          name: _nameController.text.trim(),
          ownerUid: user.uid,
          machineIds: _selectedMachineIds,
          warmup: _warmup,
        ),
      );
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      _nameController.clear();
      _selectedMachineIds.clear();
      Navigator.of(context).pushNamedAndRemoveUntil('/menu', (route) => false);
      messenger.showSnackBar(
        const SnackBar(content: Text('Treino salvo com sucesso!')),
      );
    } catch (_) {
      if (!mounted) return;
      _showSnackBar('Erro ao salvar treino. Tente novamente.');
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
    final content = user == null
        ? AppStateMessage.error('Usuário não autenticado.')
        : _buildContent();
    if (!widget.embedInScaffold) return content;
    return Scaffold(
      appBar: AppBar(title: const Text('Criar treino')),
      body: content,
    );
  }

  Widget _buildContent() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_machines.isEmpty) {
      return AppStateMessage.empty('Nenhuma máquina disponível no catálogo.');
    }

    final machinesById = {
      for (final machine in _machines) machine.exerciseId: machine,
    };

    final groups = groupMachinesByCategory(_machines);
    bool isFirst(String category) =>
        BodyPart.ofCategory(category) == widget.firstPart;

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
          const SizedBox(height: 12),
          Text(
            'Máquinas do treino',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ListView(
              children: [
                for (final group in [
                  ...groups.where((group) => isFirst(group.key)),
                  ...groups.where((group) => !isFirst(group.key)),
                ]) ...[
                  _CategoryHeader(
                    label: MachineCatalogCategory.display(group.key),
                  ),
                  for (final machine in group.value)
                    CheckboxListTile(
                      value: _selectedMachineIds.contains(machine.exerciseId),
                      title: Text(machine.exerciseName),
                      subtitle: _MachineSubtitle(
                        machine: machine,
                        registered: _registeredIds.contains(machine.exerciseId),
                      ),
                      onChanged: (checked) =>
                          _toggleMachine(machine.exerciseId, checked == true),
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
                      title: Text(
                        machinesById[_selectedMachineIds[index]]
                                ?.exerciseName ??
                            _selectedMachineIds[index],
                      ),
                      leading: Text('${index + 1}'),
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
                  : const Text('Salvar treino'),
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
