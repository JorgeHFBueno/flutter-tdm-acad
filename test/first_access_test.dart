import 'package:firebased/screens/home_screen.dart';
import 'package:firebased/screens/register.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('first steps explain the app and lead to the first workout',
      (tester) async {
    var created = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: FirstStepsPanel(onCreate: () => created++)),
    ));
    for (final step in ['Monte um treino', 'Treine e registre', 'Conclua']) {
      expect(find.text(step), findsOneWidget);
    }
    await tester.tap(find.text('Criar meu primeiro treino'));
    expect(created, 1);
  });

  test('sign-up fields', () {
    expect(validateSignUpName('Ana Souza'), isNull);
    expect(validateSignUpName('   '), isNotNull);
    expect(validateSignUpName('a' * 41), isNotNull);
    expect(validateSignUpEmail(' ana@exemplo.com '), isNull);
    expect(validateSignUpEmail('ana@exemplo'), isNotNull);
    expect(validateSignUpPassword('123456'), isNull);
    expect(validateSignUpPassword('12345'), isNotNull);
  });
}
