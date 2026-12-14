import 'package:firebased/app/appearance/app_appearance_controller.dart';
import 'package:firebased/app/appearance/app_appearance_mode.dart';
import 'package:firebased/app/appearance/app_appearance_overlay.dart';
import 'package:firebased/app/appearance/app_appearance_scope.dart';
import 'package:firebased/app/appearance/app_theme_factory.dart';
import 'package:firebased/app/appearance/retro/retro_colors.dart';
import 'package:firebased/app/appearance/retro/retro_crt_overlay.dart';
import 'package:firebased/app/appearance/standard_app_theme.dart';
import 'package:firebased/models/machine_history.dart';
import 'package:firebased/models/workout.dart';
import 'package:firebased/models/workout_execution_flow.dart';
import 'package:firebased/models/workout_session.dart';
import 'package:firebased/screens/workout_execution_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('execution starts with warmup only', (tester) async {
    final workout = Workout(
      id: 'workout-1',
      name: 'Treino A',
      ownerUid: 'user-1',
      machineIds: const ['supino', 'remada'],
    );

    await tester.pumpWidget(
      _executionApp(
        workout: workout,
        machines: [
          _machine('supino', 'Supino reto'),
          _machine('remada', 'Remada baixa')
        ],
      ),
    );

    expect(find.text('Aquecimento'), findsOneWidget);
    expect(find.text('Máquinas pendentes'), findsNothing);
    expect(find.text('Remada baixa'), findsNothing);
  });

  testWidgets('workout without warmup opens on the list, also when resumed',
      (tester) async {
    Workout workout({bool warmup = true}) => Workout(
          id: 'workout-1',
          name: 'Treino A',
          ownerUid: 'user-1',
          machineIds: const ['supino', 'remada'],
          warmup: warmup,
        );
    final machines = [
      _machine('supino', 'Supino reto'),
      _machine('remada', 'Remada baixa'),
    ];
    await tester.pumpWidget(
      _executionApp(workout: workout(warmup: false), machines: machines),
    );
    expect(find.text('Aquecimento'), findsNothing);
    expect(find.text('Escolha o próximo exercício'), findsOneWidget);
    expect(find.text('Supino reto'), findsOneWidget);

    // The session has no warmup: resuming it must not ask for one, even if
    // the rebuilt workout does not carry the option.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      _executionApp(
        workout: workout(),
        machines: machines,
        initialSession: WorkoutSession(
          workoutId: 'workout-1',
          workoutName: 'Treino A',
          ownerUid: 'user-1',
          status: WorkoutSessionStatus.inProgress,
          executionPhase: 'choosingNextExercise',
          exercises: [
            for (final id in ['supino', 'remada'])
              ExerciseExecution(
                exerciseId: id,
                exerciseName: id,
                sets: const [],
              ),
          ],
        ),
      ),
    );
    expect(find.text('Aquecimento'), findsNothing);
    expect(find.text('PROGRESSO DO TREINO'), findsOneWidget);
    expect(find.text('Remada baixa'), findsOneWidget);
  });

  testWidgets('discarding an untouched workout just closes it', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => WorkoutExecutionScreen(
                workout: Workout(
                  id: 'workout-1',
                  name: 'Treino A',
                  ownerUid: 'user-1',
                  machineIds: const ['supino'],
                ),
                machines: [_machine('supino', 'Supino reto')],
              ),
            ),
          ),
          child: const Text('abrir'),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Descartar treino'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(WorkoutExecutionScreen), findsNothing);
    expect(find.text('abrir'), findsOneWidget);
  });

  testWidgets('warmup can be skipped and exercises become choosable',
      (tester) async {
    final workout = Workout(
      id: 'workout-1',
      name: 'Treino A',
      ownerUid: 'user-1',
      machineIds: const ['supino', 'remada'],
    );

    await tester.pumpWidget(
      _executionApp(
        workout: workout,
        machines: [
          _machine('supino', 'Supino reto'),
          _machine('remada', 'Remada baixa'),
        ],
      ),
    );

    expect(find.byTooltip('Adicionar exercício'), findsOneWidget);
    await tester.tap(find.text('Pular aquecimento'));
    await tester.pumpAndSettle();

    expect(find.text('Concluir aquecimento'), findsNothing);
    expect(find.text('Escolha o próximo exercício'), findsOneWidget);
    expect(find.text('Supino reto'), findsOneWidget);
    expect(find.text('Remada baixa'), findsOneWidget);
  });

  testWidgets('completed warmup focuses only the first pending exercise',
      (tester) async {
    final workout = Workout(
      id: 'workout-1',
      name: 'Treino A',
      ownerUid: 'user-1',
      machineIds: const ['supino'],
    );

    await tester.pumpWidget(
      _executionApp(
        workout: workout,
        machines: [_machine('supino', 'Supino reto')],
      ),
    );

    await _completeWarmup(tester);

    expect(find.text('Aquecimento concluído'), findsNothing);
    expect(find.text('Escolha o próximo exercício'), findsNothing);
    expect(find.text('Supino reto'), findsOneWidget);
    expect(find.text('Concluir exercício'), findsOneWidget);
    expect(find.text('PROGRESSO DO TREINO'), findsOneWidget);
    expect(find.text('0%'), findsOneWidget);
    expect(find.textContaining('Configuração atual'), findsNothing);
    expect(find.text('Percepção de esforço'), findsNothing);
  });

  testWidgets('completed warmup opens the machine used in the warmup',
      (tester) async {
    final workout = Workout(
      id: 'workout-1',
      name: 'Treino A',
      ownerUid: 'user-1',
      machineIds: const ['supino', 'remada'],
    );

    await tester.pumpWidget(
      _executionApp(
        workout: workout,
        machines: [
          _machine('supino', 'Supino reto'),
          _machine('remada', 'Remada baixa'),
        ],
      ),
    );

    await _completeWarmup(tester, target: 'Remada baixa');

    expect(find.text('Concluir exercício'), findsOneWidget);
    expect(find.text('Remada baixa'), findsOneWidget);
    expect(find.text('Supino reto'), findsNothing);
  });

  testWidgets('after completing focused exercise user chooses remaining one',
      (tester) async {
    final workout = Workout(
      id: 'workout-1',
      name: 'Treino A',
      ownerUid: 'user-1',
      machineIds: const ['supino', 'remada'],
    );

    await tester.pumpWidget(
      _executionApp(
        workout: workout,
        machines: [
          _machine('supino', 'Supino reto'),
          _machine('remada', 'Remada baixa')
        ],
      ),
    );

    await _completeWarmup(tester, target: 'Supino reto');
    await _completeFocusedExercise(tester);

    expect(find.text('Escolha o próximo exercício'), findsOneWidget);
    expect(find.text('PROGRESSO DO TREINO'), findsOneWidget);
    expect(find.text('Exercício concluído'), findsOneWidget);
    expect(find.text('Iniciar exercício'), findsOneWidget);
  });

  testWidgets('retro current exercise name uses high contrast style',
      (tester) async {
    const exerciseName = 'Puxada alta com a barra em pegada aberta controlada';
    final workout = Workout(
      id: 'workout-1',
      name: 'Treino A',
      ownerUid: 'user-1',
      machineIds: const ['puxada'],
    );

    await tester.pumpWidget(
      _executionApp(
        workout: workout,
        machines: [_machine('puxada', exerciseName)],
        theme: AppThemeFactory.build(AppAppearanceMode.retro),
      ),
    );

    await _completeWarmup(tester);

    final text = tester.widget<Text>(find.text(exerciseName));
    expect(text.style?.color, RetroColors.amberLight);
    expect(text.style?.fontWeight, FontWeight.w800);
    expect(text.softWrap, isTrue);
  });

  testWidgets('retro completed exercise card keeps dark completed surface',
      (tester) async {
    final workout = Workout(
      id: 'workout-1',
      name: 'Treino A',
      ownerUid: 'user-1',
      machineIds: const ['supino', 'remada'],
    );

    await tester.pumpWidget(
      _executionApp(
        workout: workout,
        machines: [
          _machine('supino', 'Supino reto'),
          _machine('remada', 'Remada baixa'),
        ],
        theme: AppThemeFactory.build(AppAppearanceMode.retro),
      ),
    );

    await _completeWarmup(tester, target: 'Supino reto');
    await _completeFocusedExercise(tester);

    final statusFinder = find.text('STATUS // CONCLUIDO');
    expect(statusFinder, findsOneWidget);

    final card = tester.widget<Card>(
      find.ancestor(of: statusFinder, matching: find.byType(Card)).first,
    );
    expect(card.color, RetroColors.surfaceAlternative);

    final shape = card.shape;
    expect(shape, isA<RoundedRectangleBorder>());
    expect((shape! as RoundedRectangleBorder).side.color, RetroColors.amber);
  });

  testWidgets('warmup summary hides while a normal exercise is selected',
      (tester) async {
    final workout = Workout(
      id: 'workout-1',
      name: 'Treino A',
      ownerUid: 'user-1',
      machineIds: const ['supino', 'remada'],
    );

    await tester.pumpWidget(
      _executionApp(
        workout: workout,
        machines: [
          _machine('supino', 'Supino reto'),
          _machine('remada', 'Remada baixa'),
        ],
      ),
    );

    expect(find.text('Aquecimento'), findsOneWidget);

    await _completeWarmup(tester, target: 'Supino reto');
    expect(find.text('Aquecimento concluído'), findsNothing);
    expect(find.text('Concluir exercício'), findsOneWidget);

    await _completeFocusedExercise(tester);
    expect(find.text('PROGRESSO DO TREINO'), findsOneWidget);
    expect(find.text('50%'), findsOneWidget);

    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Iniciar exercício'));
    await tester.pumpAndSettle();

    expect(find.text('Aquecimento concluído'), findsNothing);
    expect(find.text('Remada baixa'), findsOneWidget);
    expect(find.text('Concluir exercício'), findsOneWidget);
  });

  testWidgets('standard execution remains functional after HUD styling',
      (tester) async {
    final workout = Workout(
      id: 'workout-1',
      name: 'Treino A',
      ownerUid: 'user-1',
      machineIds: const ['supino'],
    );

    await tester.pumpWidget(
      _executionApp(
        workout: workout,
        machines: [_machine('supino', 'Supino reto')],
        theme: StandardAppTheme.data(),
      ),
    );

    await _completeWarmup(tester);

    final text = tester.widget<Text>(find.text('Supino reto'));
    expect(text.style?.color, StandardAppTheme.data().colorScheme.onSurface);
    expect(find.text('Concluir exercício'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('exercise card shows accessible goal reached indicator',
      (tester) async {
    final workout = Workout(
      id: 'workout-1',
      name: 'Treino A',
      ownerUid: 'user-1',
      machineIds: const ['supino'],
    );

    await tester.pumpWidget(
      _executionApp(
        workout: workout,
        machines: [_machine('supino', 'Supino reto')],
      ),
    );

    await _completeWarmup(tester);
    expect(find.text('META ALCANCADA'), findsNothing);

    await _addFocusedSet(tester);
    await _addFocusedSet(tester);
    await _addFocusedSet(tester);

    expect(find.text('META ALCANCADA'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
  });

  testWidgets('focused exercise card hides noisy actions and shows OBS',
      (tester) async {
    final workout = Workout(
      id: 'workout-1',
      name: 'Treino A',
      ownerUid: 'user-1',
      machineIds: const ['supino'],
    );

    await tester.pumpWidget(
      _executionApp(
        workout: workout,
        machines: [_machine('supino', 'Supino reto')],
      ),
    );

    await _completeWarmup(tester);

    expect(find.text('Editar configuração'), findsNothing);
    expect(find.textContaining('Nenhuma série registrada'), findsNothing);
    expect(find.textContaining('Volume:'), findsNothing);
    expect(find.textContaining('Séries registradas:'), findsNothing);
    expect(find.text('OBS'), findsOneWidget);
    expect(find.text('Concluir exercício'), findsOneWidget);
  });

  testWidgets('focused exercise card does not invent a modification',
      (tester) async {
    final workout = Workout(
      id: 'workout-1',
      name: 'Treino A',
      ownerUid: 'user-1',
      machineIds: const ['supino'],
    );

    await tester.pumpWidget(
      _executionApp(
        workout: workout,
        machines: [
          _machine(
            'supino',
            'Supino reto',
            lastIncrease: MachineIncrease(
              type: MachineIncreaseType.weight,
              value: 45.5,
              date: DateTime(2026, 7, 28),
            ),
            previousIncrease: MachineIncrease(
              type: MachineIncreaseType.repetitions,
              value: 10,
              date: DateTime(2026, 7, 20),
            ),
          ),
        ],
      ),
    );

    await _completeWarmup(tester);

    expect(find.text('Ul_Mod: --'), findsOneWidget);
  });

  testWidgets('restored session keeps canonical progress on a narrow screen',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final machines = [
      _machine('a', 'A'),
      _machine('b', 'B'),
      _machine('c', 'C'),
      _machine('d', 'D'),
    ];
    final workout = Workout(
      id: 'workout-1',
      name: 'Treino A',
      ownerUid: 'user-1',
      machineIds: const ['a', 'b', 'c', 'd'],
    );
    final session = WorkoutSession(
      workoutId: workout.id!,
      workoutName: workout.name,
      ownerUid: workout.ownerUid,
      status: WorkoutSessionStatus.inProgress,
      executionPhase: 'choosingNextExercise',
      exercises: [
        createWarmupExecution(completed: true),
        for (var index = 0; index < machines.length; index++)
          ExerciseExecution(
            exerciseId: machines[index].exerciseId,
            exerciseName: machines[index].exerciseName,
            sets: const [],
            completed: index < 3,
            status: index < 3 ? ExerciseExecutionStatus.completed : null,
          ),
      ],
    );

    await tester.pumpWidget(
      _executionApp(
        workout: workout,
        machines: machines,
        initialSession: session,
      ),
    );
    await tester.pump();

    expect(find.text('75%'), findsOneWidget);
    expect(find.text('Aquecimento concluído'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('set dialog steps weight by 5/10 and records visible values',
      (tester) async {
    final workout = Workout(
      id: 'workout-1',
      name: 'Treino A',
      ownerUid: 'user-1',
      machineIds: const ['supino'],
    );

    await tester.pumpWidget(
      _executionApp(
        workout: workout,
        machines: [_machine('supino', 'Supino reto', weightKg: 40.5)],
      ),
    );

    await _completeWarmup(tester);
    await tester.tap(find.text('Adicionar série'));
    await tester.pumpAndSettle();

    final weightField = find.byKey(const Key('set-weight-field'));
    expect(tester.widget<TextField>(weightField).controller!.text, '40,5');
    expect(_inDialog('12'), findsOneWidget);

    await tester.tap(find.byTooltip('Aumentar 5 kg'));
    await tester.pump();
    expect(tester.widget<TextField>(weightField).controller!.text, '45,5');
    await tester.tap(find.byTooltip('Diminuir 10 kg'));
    await tester.pump();
    expect(tester.widget<TextField>(weightField).controller!.text, '35,5');
    expect(find.textContaining('Série 1:'), findsNothing);

    await tester.tap(find.byTooltip('Diminuir repetições'));
    await tester.pump();
    expect(_inDialog('11'), findsOneWidget);

    await tester.tap(find.text('Adicionar'));
    await tester.pumpAndSettle();

    expect(find.text('Série 1: 11 reps, 35,5 kg'), findsOneWidget);
  });

  testWidgets('set dialog fits a narrow phone', (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final workout = Workout(
      id: 'workout-1',
      name: 'Treino A',
      ownerUid: 'user-1',
      machineIds: const ['supino'],
    );

    await tester.pumpWidget(
      _executionApp(
        workout: workout,
        machines: [_machine('supino', 'Supino reto', weightKg: 40)],
      ),
    );
    await _completeWarmup(tester);

    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    await tester.pumpAndSettle();
    await tester.tap(find.text('Adicionar série'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Aumentar 10 kg'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('set weight can be typed with a comma', (tester) async {
    final workout = Workout(
      id: 'workout-1',
      name: 'Treino A',
      ownerUid: 'user-1',
      machineIds: const ['supino'],
    );

    await tester.pumpWidget(
      _executionApp(
        workout: workout,
        machines: [_machine('supino', 'Supino reto', weightKg: 40)],
      ),
    );

    await _completeWarmup(tester);
    await tester.tap(find.text('Adicionar série'));
    await tester.pumpAndSettle();

    final weightField = find.byKey(const Key('set-weight-field'));
    await tester.enterText(weightField, '25,7');
    await tester.pump();
    await tester.tap(find.text('Adicionar'));
    await tester.pumpAndSettle();

    expect(find.text('Série 1: 12 reps, 25,7 kg'), findsOneWidget);
  });

  testWidgets('invalid typed weight blocks Adicionar', (tester) async {
    final workout = Workout(
      id: 'workout-1',
      name: 'Treino A',
      ownerUid: 'user-1',
      machineIds: const ['supino'],
    );

    await tester.pumpWidget(
      _executionApp(
        workout: workout,
        machines: [_machine('supino', 'Supino reto', weightKg: 40)],
      ),
    );

    await _completeWarmup(tester);
    await tester.tap(find.text('Adicionar série'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('set-weight-field')), '');
    await tester.pump();
    final add = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'Adicionar'),
    );
    expect(add.onPressed, isNull);
  });

  testWidgets('set steppers do not allow negative values', (tester) async {
    final workout = Workout(
      id: 'workout-1',
      name: 'Treino A',
      ownerUid: 'user-1',
      machineIds: const ['supino'],
    );

    await tester.pumpWidget(
      _executionApp(
        workout: workout,
        machines: [_machine('supino', 'Supino reto', reps: 0, weightKg: 0)],
      ),
    );

    await _completeWarmup(tester);
    await tester.tap(find.text('Adicionar série'));
    await tester.pumpAndSettle();

    final weightField = find.byKey(const Key('set-weight-field'));
    expect(tester.widget<TextField>(weightField).controller!.text, '0');
    for (final symbol in ['<<', '<']) {
      final decrease = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, symbol).first,
      );
      expect(decrease.onPressed, isNull);
    }
    expect(find.text('-1'), findsNothing);
  });

  testWidgets('effort dialog leaves "not done" reasons to the end',
      (tester) async {
    final workout = Workout(
      id: 'workout-1',
      name: 'Treino A',
      ownerUid: 'user-1',
      machineIds: const ['supino'],
    );

    await tester.pumpWidget(
      _executionApp(
        workout: workout,
        machines: [_machine('supino', 'Supino reto', weightKg: 40)],
      ),
    );

    await _completeWarmup(tester);
    await _addFocusedSet(tester);
    await tester.tap(find.text('Concluir exercício'));
    await tester.pumpAndSettle();

    expect(find.text('Percepção de esforço'), findsOneWidget);
    expect(find.text('Adequado'), findsOneWidget);
    expect(find.textContaining('Não realizado'), findsNothing);
    // "Concluído com menos..." sit inside the outlined FADIGA group.
    expect(find.text('FADIGA'), findsOneWidget);
    final group = find.byKey(const Key('effort-fatigue-group'));
    expect(
      find.descendant(
          of: group, matching: find.text('Concluído com menos carga')),
      findsOneWidget,
    );
    expect(find.descendant(of: group, matching: find.text('Adequado')),
        findsNothing);
  });

  testWidgets('maximum CRT overlay does not block workout interaction',
      (tester) async {
    final workout = Workout(
      id: 'workout-1',
      name: 'Treino A',
      ownerUid: 'user-1',
      machineIds: const ['supino'],
    );
    final appearance = AppAppearanceController(defaultCrtIntensity: 1);

    await tester.pumpWidget(
      AppAppearanceScope(
        controller: appearance,
        child: MaterialApp(
          theme: AppThemeFactory.build(AppAppearanceMode.retro),
          builder: (context, child) {
            return MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: AppAppearanceOverlay(
                child: child ?? const SizedBox.shrink(),
              ),
            );
          },
          home: WorkoutExecutionScreen(
            workout: workout,
            machines: [_machine('supino', 'Supino reto')],
          ),
        ),
      ),
    );

    expect(find.byType(RetroCrtOverlay), findsOneWidget);

    await _completeWarmup(tester);

    expect(find.text('Concluir exercício'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

/// Text inside the open set dialog (the focused card shows the target load too).
Finder _inDialog(String text) => find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text(text),
    );

Widget _executionApp({
  required Workout workout,
  required List<MachineProfile> machines,
  ThemeData? theme,
  WorkoutSession? initialSession,
}) {
  return MaterialApp(
    theme: theme,
    home: WorkoutExecutionScreen(
      workout: workout,
      machines: machines,
      initialSession: initialSession,
    ),
  );
}

Future<void> _completeWarmup(WidgetTester tester, {String? target}) async {
  if (target != null) {
    await tester.tap(find.byIcon(Icons.arrow_drop_down));
    await tester.pumpAndSettle();
    await tester.tap(find.text(target).last);
    await tester.pumpAndSettle();
  }
  await tester.tap(find.byIcon(Icons.add));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Adicionar'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Concluir aquecimento'));
  await tester.pumpAndSettle();
}

Future<void> _completeFocusedExercise(WidgetTester tester) async {
  await _addFocusedSet(tester);
  await tester.tap(find.text('Concluir exercício'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Adequado'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Concluir máquina'));
  await tester.pumpAndSettle();
}

Future<void> _addFocusedSet(WidgetTester tester) async {
  await tester.tap(find.text('Adicionar série'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Adicionar'));
  await tester.pumpAndSettle();
}

MachineProfile _machine(
  String id,
  String name, {
  int reps = 12,
  double weightKg = 40,
  MachineIncrease? lastIncrease,
  MachineIncrease? previousIncrease,
}) {
  return MachineProfile(
    exerciseId: id,
    exerciseName: name,
    category: 'Peito',
    ownerUid: 'user-1',
    currentSets: 3,
    currentRepetitions: reps,
    currentWeightKg: weightKg,
    lastIncrease: lastIncrease,
    previousIncrease: previousIncrease,
  );
}
