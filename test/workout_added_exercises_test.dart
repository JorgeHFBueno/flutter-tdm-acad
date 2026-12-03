import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:firebased/models/workout.dart';
import 'package:firebased/screens/workout_execution_screen.dart';

void main() {
  test('added machines are the session ones the workout lacks, in order', () {
    expect(
      machinesAddedInSession(
        ['voador', 'supino_simples', 'cross_baixa'],
        ['supino_simples', 'cross_alto', 'voador', 'elevacao', 'cross_alto'],
      ),
      ['cross_alto', 'elevacao'],
    );
    expect(machinesAddedInSession(['a', 'b'], ['b', 'a']), isEmpty);
    expect(machinesAddedInSession(['a'], ['', ' ', 'a']), isEmpty);
  });

  Future<bool?> ask(WidgetTester tester, Key button) async {
    bool? answer;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            answer = await askToKeepAddedExercises(
              context,
              workoutName: 'Peito NE',
              exerciseNames: const ['Cross Alto', 'Elevação de pernas'],
            );
          },
          child: const Text('fim'),
        ),
      ),
    ));
    await tester.tap(find.text('fim'));
    await tester.pumpAndSettle();
    expect(find.text('Salvar na ficha?'), findsOneWidget);
    expect(find.text('• Cross Alto'), findsOneWidget);
    expect(find.text('• Elevação de pernas'), findsOneWidget);
    expect(find.textContaining('Peito NE'), findsOneWidget);
    await tester.tap(find.byKey(button));
    await tester.pumpAndSettle();
    return answer;
  }

  testWidgets('Salvar na ficha answers true', (tester) async {
    expect(await ask(tester, const ValueKey('save-added-to-workout')), isTrue);
  });

  testWidgets('Manter original answers false', (tester) async {
    expect(await ask(tester, const ValueKey('keep-original-workout')), isFalse);
  });
}
