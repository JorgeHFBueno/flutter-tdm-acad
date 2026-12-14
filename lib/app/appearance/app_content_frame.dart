import 'dart:math' as math;

import 'package:flutter/material.dart';

/// What the logged-in app shows beside its column on wide screens.
class AppSidePanels {
  const AppSidePanels({required this.menu, required this.history});

  final WidgetBuilder menu;
  final WidgetBuilder history;
}

/// Em telas largas (Web no desktop), centraliza o app numa coluna de
/// [maxWidth] px em vez de esticar campos e cards de ponta a ponta, e usa os
/// lados para o menu (esquerda) e o histórico (direita) que o [Menu2]
/// registra em [AppContentFrameState.showPanels].
/// Em telas estreitas (celular) não muda nada.
///
/// Os painéis ficam fora do Navigator: continuam visíveis quando uma tela
/// abre na coluna, e não podem usar `Navigator.of` com o contexto deles.
class AppContentFrame extends StatefulWidget {
  const AppContentFrame({
    super.key,
    required this.child,
    this.maxWidth = 720,
  });

  static const double menuWidth = 260;
  static const double minHistoryWidth = 280;
  static const double maxPanelWidth = 360;

  final Widget child;
  final double maxWidth;

  /// Whether the menu is already on screen beside the app column.
  static bool showsMenuOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_FrameScope>()?.showsMenu ??
      false;

  static AppContentFrameState? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_FrameScope>()?.state;

  @override
  State<AppContentFrame> createState() => AppContentFrameState();
}

class AppContentFrameState extends State<AppContentFrame> {
  // Keeps the app state when the window is resized across the breakpoints.
  final GlobalKey _childKey = GlobalKey();
  Object? _owner;
  AppSidePanels? _panels;

  /// Shows [panels] until [owner] hides them. Safe to call while building.
  void showPanels(Object owner, AppSidePanels panels) {
    _owner = owner;
    _panels = panels;
    _rebuildAfterFrame();
  }

  /// No-op if another owner already replaced the panels.
  void hidePanels(Object owner) {
    if (!identical(_owner, owner)) return;
    _owner = null;
    _panels = null;
    _rebuildAfterFrame();
  }

  void _rebuildAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final width = media.size.width;
    final maxWidth = widget.maxWidth;
    final panels = _panels;
    final showsMenu =
        panels != null && width >= maxWidth + AppContentFrame.menuWidth;
    final showsHistory = panels != null &&
        width >= maxWidth + 2 * AppContentFrame.minHistoryWidth;

    final app = _FrameScope(
      state: this,
      showsMenu: showsMenu,
      child: KeyedSubtree(key: _childKey, child: widget.child),
    );
    if (width <= maxWidth) return app;

    final theme = Theme.of(context);
    final panelWidth = showsHistory
        ? math.min((width - maxWidth) / 2, AppContentFrame.maxPanelWidth)
        : AppContentFrame.menuWidth;

    Widget panel(WidgetBuilder builder) => SizedBox(
          width: panelWidth,
          child: Material(
            color: theme.colorScheme.surface,
            child: SafeArea(child: Builder(builder: builder)),
          ),
        );

    return ColoredBox(
      color: Color.alphaBlend(
        Colors.black.withValues(alpha: 0.35),
        theme.scaffoldBackgroundColor,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showsMenu) panel(panels.menu),
          DecoratedBox(
            // Keeps the column in place when the panels come and go.
            key: const ValueKey('app-column'),
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: Border.symmetric(
                vertical: BorderSide(
                  color: theme.dividerTheme.color ?? theme.dividerColor,
                ),
              ),
            ),
            child: SizedBox(
              width: maxWidth,
              child: MediaQuery(
                data: media.copyWith(size: Size(maxWidth, media.size.height)),
                child: app,
              ),
            ),
          ),
          if (showsHistory) panel(panels.history),
        ],
      ),
    );
  }
}

class _FrameScope extends InheritedWidget {
  const _FrameScope({
    required this.state,
    required this.showsMenu,
    required super.child,
  });

  final AppContentFrameState state;
  final bool showsMenu;

  @override
  bool updateShouldNotify(_FrameScope oldWidget) =>
      showsMenu != oldWidget.showsMenu;
}
