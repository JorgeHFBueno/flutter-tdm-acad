import 'package:flutter/material.dart';

import '../models/workout.dart';
import '../models/workout_session.dart';
import '../services/machine_history_service.dart';
import 'workout_execution_screen.dart';

/// Opens [workout] for execution. If another workout is in progress, asks
/// whether to continue it or discard it first.
Future<void> startWorkoutFlow(
  BuildContext context,
  String uid,
  Workout workout, {
  MachineService machineService = const MachineService(),
}) async {
  final active = await machineService.getActiveSession(uid);
  if (!context.mounted) return;
  if (active != null && active.isInProgress) {
    final action = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Treino em andamento'),
        content: Text('Já existe um treino ativo: ${active.workoutName}.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop('cancel'),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop('continue'),
            child: const Text('Continuar atual'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop('discard'),
            child: const Text('Descartar atual'),
          ),
        ],
      ),
    );
    if (!context.mounted || action == null || action == 'cancel') return;
    if (action == 'continue') {
      openActiveSession(context, active);
      return;
    }
    final confirmDiscard = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Descartar treino atual?'),
        content: const Text('O treino ativo será marcado como abandonado.'),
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
    if (confirmDiscard != true || active.id == null) return;
    await machineService.abandonSession(sessionId: active.id!, ownerUid: uid);
    if (!context.mounted) return;
  }
  Navigator.of(context).push(
    MaterialPageRoute(
      // No machines passed: the screen loads them with the catalog data
      // (type, per-side load, scientific name) the session snapshot needs.
      builder: (_) => WorkoutExecutionScreen(workout: workout),
    ),
  );
}

/// Reopens an in-progress session.
void openActiveSession(BuildContext context, WorkoutSession session) {
  final ids = [
    for (final exercise in session.exercises)
      if (!exercise.isWarmup && (exercise.exerciseId ?? '').trim().isNotEmpty)
        exercise.exerciseId!.trim(),
  ];
  if (ids.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
          content: Text('Sessão em andamento sem exercícios válidos.')),
    );
    return;
  }
  Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => WorkoutExecutionScreen(
        workout: Workout(
          id: session.workoutId,
          name: session.workoutName,
          ownerUid: session.ownerUid,
          machineIds: ids,
        ),
        initialSession: session,
      ),
    ),
  );
}
