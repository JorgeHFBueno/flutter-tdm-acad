import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../app/appearance/app_appearance_mode.dart';
import '../app/appearance/app_appearance_scope.dart';
import '../app/appearance/retro/retro_colors.dart';
import '../app/appearance/retro/retro_crt_overlay.dart';
import '../app/appearance/retro/retro_terminal_adapter.dart';
import '../app/appearance/retro/widgets/retro_panel.dart';
import '../models/body_profile.dart';
import '../services/body_profile_service.dart';
import '../services/watch_notification_service.dart';
import 'profile_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late double _draftIntensity;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _draftIntensity = AppAppearanceScope.of(context).crtIntensity;
  }

  @override
  Widget build(BuildContext context) {
    final appearance = AppAppearanceScope.of(context);
    final isRetro = appearance.isRetro;

    // No Firebase app (widget tests): no profile section.
    final uid =
        Firebase.apps.isEmpty ? null : FirebaseAuth.instance.currentUser?.uid;
    final body = ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (uid != null) ...[
          _Section(
            title: 'PERFIL',
            retro: isRetro,
            child: _ProfileSummary(uid: uid),
          ),
          const SizedBox(height: 16),
        ],
        _Section(
          title: 'INTERFACE',
          retro: isRetro,
          child: Column(
            children: [
              _ModeOption(
                mode: AppAppearanceMode.retro,
                groupValue: appearance.mode,
                onChanged: appearance.setMode,
              ),
              const SizedBox(height: 8),
              _ModeOption(
                mode: AppAppearanceMode.standard,
                groupValue: appearance.mode,
                onChanged: appearance.setMode,
              ),
            ],
          ),
        ),
        if (watchNotifications.supported) ...[
          const SizedBox(height: 16),
          _Section(
            title: 'RELÓGIO',
            retro: isRetro,
            child: const _WatchSettings(),
          ),
        ],
        const SizedBox(height: 16),
        _Section(
          title: 'EFEITO CRT',
          retro: isRetro,
          child: _CrtSettings(
            enabled: isRetro,
            intensity: _draftIntensity,
            onChanged: (value) {
              setState(() => _draftIntensity = value);
              appearance.previewCrtIntensity(value);
            },
            onChangeEnd: appearance.setCrtIntensity,
          ),
        ),
        const SizedBox(height: 16),
        _Section(
          title: 'CRT PREVIEW',
          retro: isRetro,
          child: _CrtPreview(
            enabled: isRetro && _draftIntensity > 0,
            intensity: _draftIntensity,
          ),
        ),
      ],
    );

    return Scaffold(
      body: SafeArea(child: body),
    );
  }
}

class _ProfileSummary extends StatefulWidget {
  const _ProfileSummary({required this.uid});

  final String uid;

  @override
  State<_ProfileSummary> createState() => _ProfileSummaryState();
}

class _ProfileSummaryState extends State<_ProfileSummary> {
  final BodyProfileService _service = BodyProfileService();
  late final Stream<BodyProfile> _profile = _service.watchProfile(widget.uid);
  late final Stream<List<BodyWeightEntry>> _weights =
      _service.watchWeights(widget.uid);

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<BodyProfile>(
      stream: _profile,
      builder: (context, profileSnapshot) {
        return StreamBuilder<List<BodyWeightEntry>>(
          stream: _weights,
          builder: (context, weightSnapshot) {
            final weights = weightSnapshot.data ?? const [];
            final text = profileSummaryText(
              profileSnapshot.data ?? const BodyProfile(),
              weights.isEmpty ? null : weights.first,
              DateTime.now(),
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(text),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  icon: const Icon(Icons.person_outline),
                  label: const Text('Editar perfil'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => ProfileScreen(uid: widget.uid),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.child,
    required this.retro,
  });

  final String title;
  final Widget child;
  final bool retro;

  @override
  Widget build(BuildContext context) {
    if (retro) {
      return RetroPanel(title: title, child: child);
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

class _ModeOption extends StatelessWidget {
  const _ModeOption({
    required this.mode,
    required this.groupValue,
    required this.onChanged,
  });

  final AppAppearanceMode mode;
  final AppAppearanceMode groupValue;
  final ValueChanged<AppAppearanceMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final selected = mode == groupValue;
    return Semantics(
      button: true,
      selected: selected,
      label: mode.label,
      child: RadioListTile<AppAppearanceMode>(
        key: Key('settings-appearance-${mode.storageValue}'),
        value: mode,
        groupValue: groupValue,
        onChanged: (_) => onChanged(mode),
        selected: selected,
        title: Text(mode.label),
        controlAffinity: ListTileControlAffinity.trailing,
      ),
    );
  }
}

/// Opt-in for the exercise notification mirrored on the watch (this device).
class _WatchSettings extends StatefulWidget {
  const _WatchSettings();

  @override
  State<_WatchSettings> createState() => _WatchSettingsState();
}

class _WatchSettingsState extends State<_WatchSettings> {
  bool _busy = false;

  /// Last request didn't end in 'granted' (blocked, dismissed or no answer).
  bool _notGranted = false;

  Future<void> _toggle(bool value) async {
    if (!value) {
      setState(() => watchNotifications.enabled = false);
      return;
    }
    setState(() => _busy = true);
    var permission = watchNotifications.permission;
    if (permission != 'granted') {
      try {
        // Installed app without Android's notification permission: the
        // request may never answer. Don't leave the switch stuck.
        permission = await watchNotifications
            .requestPermission()
            .timeout(const Duration(seconds: 20));
      } catch (_) {
        permission = watchNotifications.permission;
      }
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _notGranted = permission != 'granted';
      watchNotifications.enabled = permission == 'granted';
    });
  }

  @override
  Widget build(BuildContext context) {
    final denied = _notGranted || watchNotifications.permission == 'denied';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          key: const Key('settings-watch-notification'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Exercício atual no relógio'),
          value: watchNotifications.active,
          onChanged: _busy ? null : _toggle,
        ),
        Text(
          denied
              ? 'Notificações não liberadas. No Android: Configurações → '
                  'Aplicativos → VANGUARD → Notificações → permitir. '
                  'Depois ligue a chave de novo.'
              : 'Durante o treino, uma notificação mostra a máquina atual com '
                  '"Repetir série" e "Concluir". No Galaxy Wearable, deixe as '
                  'notificações do navegador ativadas para chegar no relógio.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

class _CrtSettings extends StatelessWidget {
  const _CrtSettings({
    required this.enabled,
    required this.intensity,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final bool enabled;
  final double intensity;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final percent = (intensity * 100).round();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Intensidade: $percent%'),
        const SizedBox(height: 8),
        Semantics(
          label: 'Intensidade do efeito CRT',
          value: '$percent%',
          enabled: enabled,
          child: Slider(
            key: const Key('settings-crt-intensity-slider'),
            value: intensity,
            min: 0,
            max: 1,
            divisions: 20,
            label: '$percent%',
            onChanged: enabled ? onChanged : null,
            onChangeEnd: enabled ? onChangeEnd : null,
          ),
        ),
        const Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('0%'),
            Text('25%'),
            Text('50%'),
            Text('75%'),
            Text('100%'),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          enabled
              ? '0% desliga o CRT. 100% mantem o efeito forte e legivel.'
              : 'Disponivel na Interface Retro.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

class _CrtPreview extends StatelessWidget {
  const _CrtPreview({
    required this.enabled,
    required this.intensity,
  });

  final bool enabled;
  final double intensity;

  @override
  Widget build(BuildContext context) {
    final isRetro = AppAppearanceScope.of(context).isRetro;
    final previewText = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isRetro) ...[
          const RetroTerminalText(
            text: 'VANGUARD // DISPLAY TEST',
            bold: true,
            color: RetroColors.amber,
          ),
          const SizedBox(height: 6),
          const RetroTerminalText(text: 'SCANLINE 01'),
          const RetroTerminalText(text: 'SYSTEM READY'),
        ] else ...[
          Text(
            'VANGUARD // DISPLAY TEST',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          const Text('SCANLINE 01'),
          const Text('SYSTEM READY'),
        ],
      ],
    );

    return ClipRect(
      child: SizedBox(
        height: 112,
        width: double.infinity,
        child: Stack(
          fit: StackFit.expand,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color:
                    isRetro ? RetroColors.surfaceAlternative : Colors.black12,
                border: Border.all(
                  color: isRetro
                      ? RetroColors.border
                      : Theme.of(context).dividerColor,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: previewText,
              ),
            ),
            if (enabled) RetroCrtOverlay(intensity: intensity),
          ],
        ),
      ),
    );
  }
}
