import 'package:flutter/material.dart';

/// "Aquecimento" of a workout, in the create and edit forms.
class WarmupOption extends StatelessWidget {
  const WarmupOption({super.key, required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return CheckboxListTile(
      contentPadding: EdgeInsets.zero,
      value: value,
      title: const Text('Aquecimento'),
      subtitle: Text(
        value
            ? 'O treino começa pelo aquecimento.'
            : 'O treino abre direto na lista de máquinas.',
      ),
      onChanged: (checked) => onChanged(checked ?? false),
    );
  }
}
