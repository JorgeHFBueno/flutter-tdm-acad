import 'package:flutter/material.dart';

import '../../models/muscle.dart';
import '../../models/workout.dart';

/// Workouts of one body part: tap one to start it, or create another.
Future<void> showBodyPartSheet(
  BuildContext context,
  BodyPartWorkouts group, {
  required ValueChanged<Workout> onStart,
  required VoidCallback onCreate,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) {
      final theme = Theme.of(sheetContext);
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.7,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Text(
                  'Treinos · ${group.part.label}',
                  style: theme.textTheme.titleMedium,
                ),
              ),
              for (final workout in group.workouts)
                ListTile(
                  leading: const Icon(Icons.play_arrow),
                  title: Text(workout.name),
                  subtitle: Text(
                    '${workout.machineIds.length} máquina(s) · toque para começar',
                    style: theme.textTheme.bodySmall,
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    onStart(workout);
                  },
                ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.add),
                title: const Text('Criar novo treino'),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  onCreate();
                },
              ),
            ],
          ),
        ),
      );
    },
  );
}
