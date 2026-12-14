import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../components/ui/app_panel.dart';
import '../components/ui/app_state_message.dart';
import '../components/ui/stat_value.dart';
import '../components/ui/status_tag.dart';
import '../components/body/body_half.dart';
import '../components/body/body_part_sheet.dart';
import '../components/body/body_workout_map.dart';
import '../models/machine_catalog_item.dart';
import '../models/machine_catalog_view.dart';
import '../models/muscle.dart';
import '../models/workout.dart';
import '../models/workout_session.dart';
import '../services/machine_catalog_service.dart';
import '../services/machine_history_service.dart';
import '../services/workout_service.dart';
import 'workout_creation_screen.dart';
import 'ranking_screen.dart';
import 'workout_start.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.embedInScaffold = true});

  final bool embedInScaffold;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final WorkoutService _workoutService = WorkoutService();
  final MachineService _machineService = const MachineService();
  final MachineCatalogService _catalogService = MachineCatalogService();
  final User? _user = FirebaseAuth.instance.currentUser;
  final DateTime _weekStart = weekStart(DateTime.now());
  late final Stream<WorkoutSession?> _active;
  late final Stream<List<Workout>> _workouts;
  late final Stream<List<MachineCatalogItem>> _catalog;
  late final Stream<List<WorkoutSession>> _weekSessions;

  bool get embedInScaffold => widget.embedInScaffold;

  @override
  void initState() {
    super.initState();
    final uid = _user?.uid ?? '';
    _active = _machineService.watchActiveSession(uid);
    _workouts = _workoutService.getWorkoutsForUser(uid);
    _catalog = _catalogService.watchCatalog();
    _weekSessions = _machineService.watchSessionsSince(uid, _weekStart);
  }

  @override
  Widget build(BuildContext context) {
    final user = _user;

    if (user == null) {
      return _wrapContent(
        AppStateMessage.error('Usuário não autenticado.'),
      );
    }

    final theme = Theme.of(context);
    final content = ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // userChanges also fires when the name is edited in Perfil.
        StreamBuilder<User?>(
          stream: FirebaseAuth.instance.userChanges(),
          initialData: user,
          builder: (context, snapshot) {
            final current = snapshot.data ?? user;
            final name = current.displayName?.trim();
            return Text(
              name == null || name.isEmpty ? 'Bem-vindo!' : 'Bem-vindo, $name',
              style: theme.textTheme.headlineSmall,
            );
          },
        ),
        const SizedBox(height: 4),
        Text(_todayLabel(), style: theme.textTheme.bodySmall),
        const SizedBox(height: 16),
        StreamBuilder<WorkoutSession?>(
          stream: _active,
          builder: (context, snapshot) {
            final session = snapshot.data;
            if (session == null || !session.isInProgress) {
              return const SizedBox.shrink();
            }
            return Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: _buildContinueWorkout(context, session),
            );
          },
        ),
        StreamBuilder<List<Workout>>(
          stream: _workouts,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              );
            }

            if (snapshot.hasError) {
              debugPrint('Erro ao carregar treinos: ${snapshot.error}');
              return AppStateMessage.error('Erro ao carregar treinos.');
            }

            final workouts = (snapshot.data ?? [])
                .where((workout) => !isRetiredWorkout(workout))
                .toList();
            if (workouts.isEmpty) {
              return _buildEmptyState(context);
            }
            return _buildWeek(context, user.uid, workouts);
          },
        ),
        const SizedBox(height: 16),
        RankingSummaryPanel(uid: user.uid),
      ],
    );

    if (!embedInScaffold) {
      return content;
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Início'),
      ),
      body: content,
    );
  }

  /// This week's body map: regions done as primary (green) or secondary
  /// (orange), and a button per body part that opens its workouts.
  Widget _buildWeek(BuildContext context, String uid, List<Workout> workouts) {
    final theme = Theme.of(context);
    return StreamBuilder<List<MachineCatalogItem>>(
      stream: _catalog,
      builder: (context, catalogSnap) {
        return StreamBuilder<List<WorkoutSession>>(
          stream: _weekSessions,
          builder: (context, sessionsSnap) {
            if (sessionsSnap.hasError) {
              debugPrint('Erro ao carregar a semana: ${sessionsSnap.error}');
            }
            // Without the catalog every workout would show up as "Outros".
            if (!catalogSnap.hasData && !catalogSnap.hasError) {
              return const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            final catalog = indexMachineCatalog(catalogSnap.data ?? const []);
            final status = weeklyMuscleStatus(
              sessionsSnap.data ?? const [],
              catalog,
              _weekStart,
            );
            return AppPanel(
              title: 'SEMANA',
              trailing: Text(
                'desde ${_two(_weekStart.day)}/${_two(_weekStart.month)}',
                style: theme.textTheme.bodySmall,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  BodyWorkoutMap(
                    parts: groupWorkoutsByBodyPart(workouts, catalog),
                    status: status,
                    onOpen: (group) => showBodyPartSheet(
                      context,
                      group,
                      onStart: (workout) =>
                          startWorkoutFlow(context, uid, workout),
                      onCreate: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) =>
                              WorkoutCreationScreen(firstPart: group.part),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const _WeekLegend(),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _wrapContent(Widget child) {
    if (embedInScaffold) {
      return Scaffold(body: child);
    }
    return child;
  }

  String _todayLabel() {
    final now = DateTime.now();
    return '${_two(now.day)}/${_two(now.month)}/${now.year}';
  }

  static String _two(int value) => value.toString().padLeft(2, '0');

  Widget _buildEmptyState(BuildContext context) {
    return FirstStepsPanel(
      onCreate: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const WorkoutCreationScreen()),
      ),
    );
  }

  Widget _buildContinueWorkout(BuildContext context, WorkoutSession session) {
    final theme = Theme.of(context);
    final completed = session.exercises
        .where((exercise) => !exercise.isWarmup && exercise.completed)
        .length;
    final total =
        session.exercises.where((exercise) => !exercise.isWarmup).length;
    final started = session.startAt;

    return AppPanel(
      title: 'SESSÃO ATIVA',
      trailing: const StatusTag('Em andamento', tone: StatusTone.active),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(session.workoutName, style: theme.textTheme.titleLarge),
          const SizedBox(height: 12),
          Wrap(
            spacing: 24,
            runSpacing: 12,
            children: [
              StatValue(label: 'Exercícios', value: '$completed/$total'),
              if (started != null)
                StatValue(
                  label: 'Início',
                  value: '${_two(started.hour)}:${_two(started.minute)}',
                  unit: '${_two(started.day)}/${_two(started.month)}',
                ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              icon: const Icon(Icons.play_arrow),
              label: const Text('Continuar treino'),
              onPressed: () => openActiveSession(context, session),
            ),
          ),
        ],
      ),
    );
  }
}

class _WeekLegend extends StatelessWidget {
  const _WeekLegend();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = BodyColors(outline: theme.colorScheme.primary);
    Widget item(Color? fill, String label) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                color: fill,
                border: Border.all(color: colors.outline),
              ),
            ),
            const SizedBox(width: 6),
            Text(label, style: theme.textTheme.bodySmall),
          ],
        );
    return Wrap(
      spacing: 16,
      runSpacing: 6,
      alignment: WrapAlignment.center,
      children: [
        item(colors.primary, 'Principal'),
        item(colors.secondary, 'Secundário'),
        item(null, 'Não feito'),
      ],
    );
  }
}

/// First access: how the app works, in three steps, and the first action.
class FirstStepsPanel extends StatelessWidget {
  const FirstStepsPanel({super.key, required this.onCreate});

  final VoidCallback onCreate;

  static const _steps = [
    ('Monte um treino', 'Escolha as máquinas que você usa.'),
    ('Treine e registre', 'Marque a carga e as repetições de cada série.'),
    ('Conclua', 'O treino vai para o seu histórico e para o ranking.'),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppPanel(
      title: 'COMO FUNCIONA',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, step) in _steps.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 32,
                    child: Text(
                      '${index + 1}',
                      style: theme.textTheme.headlineSmall,
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(step.$1, style: theme.textTheme.titleSmall),
                        Text(step.$2, style: theme.textTheme.bodySmall),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ElevatedButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('Criar meu primeiro treino'),
            onPressed: onCreate,
          ),
        ],
      ),
    );
  }
}
