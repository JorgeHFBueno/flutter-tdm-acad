import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'app/appearance/app_content_frame.dart';
import 'models/workout_session.dart';
import 'screens/history_screen.dart';
import 'screens/home_screen.dart';
import 'screens/machine_history_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/ranking_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/workout_creation_screen.dart';
import 'screens/workout_analysis_history_screen.dart';
import 'screens/workout_list_screen.dart';
import 'screens/workout_session_detail_screen.dart';
import 'services/auth_service.dart';
import 'services/notification_service.dart';

class Menu2 extends StatefulWidget {
  const Menu2({super.key});

  @override
  State<Menu2> createState() => _Menu2State();
}

class _Menu2State extends State<Menu2> {
  int _currentIndex = 0;
  DateTime? _lastBackPressedAt;
  late final List<_MenuPage> _pages;
  AppContentFrameState? _frame;

  @override
  void initState() {
    super.initState();
    _pages = [
      _MenuPage(
        title: 'Início',
        builder: () => HomeScreen(embedInScaffold: false),
        icon: Icons.home,
      ),
      _MenuPage(
        title: 'Criar treino',
        builder: () => const WorkoutCreationScreen(embedInScaffold: false),
        icon: Icons.add,
      ),
      _MenuPage(
        title: 'Lista de treinos',
        builder: () => const WorkoutListScreen(embedInScaffold: false),
        icon: Icons.list_alt,
      ),
      _MenuPage(
        title: 'Máquinas',
        builder: () => const MachinesScreen(embedInScaffold: false),
        icon: Icons.fitness_center,
      ),
      _MenuPage(
        title: 'Ranking',
        builder: () => const RankingScreen(),
        icon: Icons.emoji_events_outlined,
      ),
      _MenuPage(
        title: 'Configurações',
        builder: () => const SettingsScreen(),
        icon: Icons.settings,
      ),
      _MenuPage(
        title: 'Histórico de Treino',
        builder: () => const HistoryScreen(),
        icon: Icons.history,
        group: 'Histórico',
      ),
      _MenuPage(
        title: 'Análises',
        builder: () => WorkoutAnalysisHistoryScreen(embedInScaffold: false),
        icon: Icons.analytics_outlined,
        group: 'Histórico',
      ),
    ];
    _setUpPush();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_frame != null) return;
    _frame = AppContentFrame.maybeOf(context);
    _publishPanels();
  }

  @override
  void dispose() {
    _frame?.hidePanels(this);
    super.dispose();
  }

  /// Registers this phone for report pushes and opens "Análises" when a
  /// report notification is tapped. Fire-and-forget: never blocks the menu.
  void _setUpPush() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (kIsWeb || uid == null) return;
    unawaited(NotificationService().registerDevice(uid));
    FirebaseMessaging.onMessageOpenedApp.listen(_openFromPush);
    unawaited(
      FirebaseMessaging.instance.getInitialMessage().then((message) {
        if (message != null) _openFromPush(message);
      }).catchError((_) {}),
    );
  }

  void _openFromPush(RemoteMessage message) {
    if (!mounted || message.data['route'] != 'analises') return;
    final index = _pages.indexWhere((page) => page.title == 'Análises');
    if (index >= 0) _selectPage(index);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _handleSystemBack();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_pages[_currentIndex].title),
        ),
        // On wide screens the menu is always open beside the app column.
        drawer: AppContentFrame.showsMenuOf(context)
            ? null
            : Drawer(child: _buildMenu(Navigator.of(context).pop)),
        body: IndexedStack(
          index: _currentIndex,
          children: _pages.map((page) => page.builder()).toList(),
        ),
      ),
    );
  }

  /// Menu entries, in the drawer or in the side panel. [close] runs before
  /// each action: it closes the drawer, or whatever is open over the menu.
  Widget _buildMenu(VoidCallback close) {
    ListTile pageTile(int i) => ListTile(
          leading: Icon(_pages[i].icon),
          title: Text(_pages[i].title),
          selected: _currentIndex == i,
          onTap: () {
            close();
            _selectPage(i);
          },
        );
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        const _DrawerBrand(),
        for (int i = 0; i < _pages.length; i++)
          if (_pages[i].group == null) pageTile(i),
        ExpansionTile(
          leading: const Icon(Icons.history),
          title: const Text('Histórico'),
          initiallyExpanded: _pages[_currentIndex].group == 'Histórico',
          children: [
            for (int i = 0; i < _pages.length; i++)
              if (_pages[i].group == 'Histórico') pageTile(i),
          ],
        ),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.person_outline),
          title: const Text('Perfil'),
          onTap: () {
            close();
            _openProfile();
          },
        ),
        ListTile(
          leading: const Icon(Icons.logout),
          title: const Text('Sair'),
          onTap: () {
            close();
            _confirmSignOut();
          },
        ),
      ],
    );
  }

  /// Registers the menu and the history beside the app column (wide screens).
  void _publishPanels() {
    _frame?.showPanels(
      this,
      AppSidePanels(
        menu: (_) => _buildMenu(_closeOverMenu),
        history: (_) => _HistoryPanel(onOpenSession: _openSession),
      ),
    );
  }

  void _closeOverMenu() {
    final menuRoute = ModalRoute.of(context);
    Navigator.of(context).popUntil((route) => route == menuRoute);
  }

  /// Opens a session from the side panel over whatever is on the column (a
  /// running workout stays below), replacing a session opened before.
  void _openSession(WorkoutSession session) {
    // Not a route name: names end up in the web URL.
    const marker = 'session-detail';
    final navigator = Navigator.of(context);
    navigator.popUntil((route) => route.settings.arguments != marker);
    navigator.push(
      MaterialPageRoute(
        settings: const RouteSettings(arguments: marker),
        builder: (_) => WorkoutSessionDetailScreen(session: session),
      ),
    );
  }

  void _selectPage(int index) {
    setState(() => _currentIndex = index);
    _publishPanels();
  }

  void _openProfile() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => ProfileScreen(uid: uid)),
    );
  }

  Future<void> _confirmSignOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Sair da conta?'),
        content: Text(
          FirebaseAuth.instance.currentUser?.email ?? 'Conta atual',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Sair'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await AuthService().signOut();
    if (!mounted) return;
    // The menu may sit on '/menu' (after saving a workout), outside the
    // AuthScreen that swaps to login on its own.
    Navigator.of(context).pushNamedAndRemoveUntil('/', (_) => false);
  }

  void _handleSystemBack() {
    final now = DateTime.now();
    final previous = _lastBackPressedAt;
    if (previous != null && now.difference(previous).inMilliseconds <= 2000) {
      SystemNavigator.pop();
      return;
    }
    _lastBackPressedAt = now;
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text('Clique novamente para sair do app')),
      );
  }
}

class _MenuPage {
  _MenuPage({
    required this.title,
    required this.builder,
    required this.icon,
    this.group,
  });

  final String title;
  final Widget Function() builder;
  final IconData icon;
  final String? group;
}

/// Histórico de treino ao lado do app em telas largas.
class _HistoryPanel extends StatelessWidget {
  const _HistoryPanel({required this.onOpenSession});

  final ValueChanged<WorkoutSession> onOpenSession;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: kToolbarHeight,
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            'Histórico de Treino',
            style:
                theme.appBarTheme.titleTextStyle ?? theme.textTheme.titleLarge,
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: HistoryScreen(
            embedInScaffold: false,
            onOpenSession: onOpenSession,
          ),
        ),
      ],
    );
  }
}

/// Cabeçalho do menu: patch do lobo + VANGUARD + conta logada.
class _DrawerBrand extends StatelessWidget {
  const _DrawerBrand();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final email = FirebaseAuth.instance.currentUser?.email;
    return DrawerHeader(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          bottom: BorderSide(
            color: theme.dividerTheme.color ?? theme.dividerColor,
          ),
        ),
      ),
      child: Row(
        children: [
          Image.asset(
            'assets/logos/patch_vanguard.png',
            width: 76,
            height: 76,
            fit: BoxFit.contain,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('VANGUARD', style: theme.textTheme.headlineSmall),
                if (email != null)
                  Text(
                    email,
                    style: theme.textTheme.bodySmall,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
