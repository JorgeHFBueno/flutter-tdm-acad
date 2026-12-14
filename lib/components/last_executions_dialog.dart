import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/cardio.dart';
import '../models/machine_configuration.dart';
import '../models/workout_session.dart';

/// Last times a machine was done, newest first: date, workout, sets (equal
/// ones in a row grouped, "3× 12 reps · 40 kg") and perceived effort.
class LastExecutionsDialog extends StatelessWidget {
  const LastExecutionsDialog({
    super.key,
    required this.exerciseName,
    required this.executions,
  });

  final String exerciseName;
  final Future<List<MachineExecution>> executions;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Histórico - $exerciseName'),
      content: SizedBox(
        width: double.maxFinite,
        child: FutureBuilder<List<MachineExecution>>(
          future: executions,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Text('Erro ao carregar o histórico.');
            }
            final items = snapshot.data;
            if (items == null) {
              return const SizedBox(
                height: 64,
                child: Center(child: CircularProgressIndicator()),
              );
            }
            if (items.isEmpty) {
              return const Text('Você ainda não fez esta máquina.');
            }
            return SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (index, item) in items.indexed) ...[
                    if (index > 0) const Divider(height: 24),
                    _ExecutionSummary(item),
                  ],
                ],
              ),
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Fechar'),
        ),
      ],
    );
  }
}

class _ExecutionSummary extends StatelessWidget {
  const _ExecutionSummary(this.item);

  final MachineExecution item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final execution = item.execution;
    final date = item.session.performedAt;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          date == null ? 'Sem data' : DateFormat('dd/MM/yyyy').format(date),
          style: theme.textTheme.titleSmall,
        ),
        Text(item.session.workoutName, style: theme.textTheme.bodySmall),
        const SizedBox(height: 6),
        for (final line in executionSetLines(execution)) Text(line),
        if (execution.perceivedEffort != null)
          Text(
            PerceivedEffort.labelFor(execution.perceivedEffort),
            style: theme.textTheme.bodySmall,
          ),
      ],
    );
  }
}

/// One line per run of equal sets, in the order they were done.
List<String> executionSetLines(ExerciseExecution execution) {
  if (execution.isCardio) return execution.sets.map(formatCardioSet).toList();
  final lines = <String>[];
  var count = 0;
  for (final (index, set) in execution.sets.indexed) {
    count++;
    final next =
        index + 1 < execution.sets.length ? execution.sets[index + 1] : null;
    if (next != null &&
        next.reps == set.reps &&
        next.weightKg == set.weightKg) {
      continue;
    }
    final load = formatSetLoad(
      set.weightKg,
      perSide: execution.loadPerSide,
      bodyweight: execution.isBodyweight,
    );
    lines.add('$count× ${set.reps} reps · $load');
    count = 0;
  }
  return lines;
}
