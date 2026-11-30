import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:firebased/app/update/app_update_banner.dart';
import 'package:firebased/app/update/app_update_source.dart';

class _FakeSource implements AppUpdateSource {
  _FakeSource({this.running = 'a', this.deployed = 'a'});

  final String? running;
  String? deployed;
  int reloads = 0;

  @override
  bool get supported => true;

  @override
  String? runningBuild() => running;

  @override
  Future<String?> deployedBuild() async => deployed;

  @override
  Future<void> reloadToLatest() async => reloads++;
}

Widget _app(AppUpdateSource source) => MaterialApp(
      builder: (context, child) => AppUpdateBanner(
        source: source,
        firstCheckDelay: const Duration(milliseconds: 10),
        child: child!,
      ),
      home: const Scaffold(body: Text('home')),
    );

void main() {
  test('reads the build id written by flutter_bootstrap.js', () {
    expect(parseVanguardBuild('x;\nwindow.vanguardBuild = "3308982150";\n'),
        '3308982150');
    expect(parseVanguardBuild('window.vanguardBuild = null;'), isNull);
  });

  testWidgets('no banner while the deployed build is the running one',
      (tester) async {
    await tester.pumpWidget(_app(_FakeSource()));
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('Nova versão disponível.'), findsNothing);
  });

  testWidgets('new deploy shows the banner; Atualizar agora reloads',
      (tester) async {
    final source = _FakeSource(deployed: 'b');
    await tester.pumpWidget(_app(source));
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('Nova versão disponível.'), findsOneWidget);
    await tester.tap(find.text('Atualizar agora'));
    await tester.pump();
    expect(source.reloads, 1);
  });

  testWidgets('Depois hides the banner for that build', (tester) async {
    await tester.pumpWidget(_app(_FakeSource(deployed: 'b')));
    await tester.pump(const Duration(milliseconds: 20));
    await tester.tap(find.text('Depois'));
    await tester.pump();
    expect(find.text('Nova versão disponível.'), findsNothing);
  });

  testWidgets('debug runs (no build id) never check', (tester) async {
    await tester.pumpWidget(_app(_FakeSource(running: null, deployed: 'b')));
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('Nova versão disponível.'), findsNothing);
  });
}
