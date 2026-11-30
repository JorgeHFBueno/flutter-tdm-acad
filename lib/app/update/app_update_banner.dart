import 'dart:async';

import 'package:flutter/material.dart';

import 'app_update_source.dart';

/// Shows "Nova versão disponível" over the app when the deployed web build
/// differs from the running one. Checks a few seconds after start, every
/// [interval] and whenever the app comes back to the foreground.
class AppUpdateBanner extends StatefulWidget {
  const AppUpdateBanner({
    super.key,
    required this.child,
    this.source,
    this.firstCheckDelay = const Duration(seconds: 5),
    this.interval = const Duration(minutes: 10),
  });

  final Widget child;
  final AppUpdateSource? source;
  final Duration firstCheckDelay;
  final Duration interval;

  @override
  State<AppUpdateBanner> createState() => _AppUpdateBannerState();
}

class _AppUpdateBannerState extends State<AppUpdateBanner>
    with WidgetsBindingObserver {
  late final AppUpdateSource _source =
      widget.source ?? defaultAppUpdateSource();
  Timer? _firstCheck;
  Timer? _periodic;
  String? _available;
  String? _dismissed;
  bool _checking = false;
  bool _reloading = false;

  bool get _enabled => _source.supported && _source.runningBuild() != null;

  @override
  void initState() {
    super.initState();
    if (!_enabled) return;
    WidgetsBinding.instance.addObserver(this);
    _firstCheck = Timer(widget.firstCheckDelay, _check);
    _periodic = Timer.periodic(widget.interval, (_) => _check());
  }

  @override
  void dispose() {
    if (_enabled) WidgetsBinding.instance.removeObserver(this);
    _firstCheck?.cancel();
    _periodic?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    if (_checking) return;
    _checking = true;
    try {
      final deployed = await _source.deployedBuild();
      if (!mounted || deployed == null) return;
      if (deployed != _source.runningBuild() && deployed != _available) {
        setState(() => _available = deployed);
      }
    } finally {
      _checking = false;
    }
  }

  Future<void> _update() async {
    setState(() => _reloading = true);
    await _source.reloadToLatest();
  }

  bool get _visible => _available != null && _available != _dismissed;

  @override
  Widget build(BuildContext context) {
    if (!_visible) return widget.child;
    final theme = Theme.of(context);
    // Primary/onPrimary stay readable in both the standard and Retro themes.
    final background = theme.colorScheme.primary;
    final foreground = theme.colorScheme.onPrimary;
    return Stack(
      children: [
        widget.child,
        Positioned(
          left: 16,
          right: 16,
          bottom: 24,
          child: SafeArea(
            top: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Material(
                  color: background,
                  elevation: 6,
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
                    child: Row(
                      children: [
                        Icon(Icons.info_outline, color: foreground),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Nova versão disponível.',
                            style: TextStyle(color: foreground),
                          ),
                        ),
                        TextButton(
                          onPressed: _reloading ? null : _update,
                          child: Text(
                            'Atualizar agora',
                            style: TextStyle(color: foreground),
                          ),
                        ),
                        TextButton(
                          onPressed: _reloading
                              ? null
                              : () => setState(() => _dismissed = _available),
                          child: Text(
                            'Depois',
                            style: TextStyle(color: foreground),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
