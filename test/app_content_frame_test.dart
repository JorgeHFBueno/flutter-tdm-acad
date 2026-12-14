import 'package:firebased/app/appearance/app_content_frame.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Stands for Menu2: registers the panels while it is mounted.
class _Owner extends StatefulWidget {
  const _Owner();

  @override
  State<_Owner> createState() => _OwnerState();
}

class _OwnerState extends State<_Owner> {
  AppContentFrameState? _frame;
  int taps = 0;
  int dependencyChanges = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    dependencyChanges++;
    if (_frame != null) return;
    _frame = AppContentFrame.maybeOf(context)
      ?..showPanels(
        this,
        AppSidePanels(
          menu: (_) => const ListTile(title: Text('menu')),
          history: (_) => const Text('historico'),
        ),
      );
  }

  @override
  void dispose() {
    _frame?.hidePanels(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(),
        drawer: AppContentFrame.showsMenuOf(context) ? null : const Drawer(),
        body: TextButton(
          onPressed: () => setState(() => taps++),
          child: Text('toques $taps'),
        ),
      );
}

void main() {
  Future<void> setWidth(WidgetTester tester, double width) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    await tester.pumpAndSettle();
  }

  Widget app(Widget home) => MaterialApp(
        builder: (context, child) => AppContentFrame(child: child!),
        home: home,
      );

  testWidgets('side panels follow the width and keep the app state',
      (tester) async {
    addTearDown(tester.view.reset);
    await setWidth(tester, 390);
    await tester.pumpWidget(app(const _Owner()));
    await tester.pumpAndSettle();
    expect(find.text('menu'), findsNothing);
    expect(find.byIcon(Icons.menu), findsOneWidget);
    await tester.tap(find.text('toques 0'));

    await setWidth(tester, 1000);
    expect(find.text('menu'), findsOneWidget);
    expect(find.text('historico'), findsNothing);
    expect(find.byIcon(Icons.menu), findsNothing);

    await setWidth(tester, 1327);
    expect(find.text('menu'), findsOneWidget);
    expect(find.text('historico'), findsOneWidget);
    expect(tester.getSize(find.byType(Scaffold)).width, 720);
    expect(tester.getTopLeft(find.byType(Scaffold)).dx, 303.5);
    expect(find.text('toques 1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('panels stay over pushed screens and leave with their owner',
      (tester) async {
    addTearDown(tester.view.reset);
    await setWidth(tester, 1327);
    await tester.pumpWidget(app(const _Owner()));
    await tester.pumpAndSettle();
    // First build + the menu showing up: the column itself was not moved.
    expect(
      tester.state<_OwnerState>(find.byType(_Owner)).dependencyChanges,
      2,
    );
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));

    navigator.push(MaterialPageRoute<void>(
      builder: (_) => const Scaffold(body: Text('treino')),
    ));
    await tester.pumpAndSettle();
    expect(find.text('treino'), findsOneWidget);
    expect(find.text('menu'), findsOneWidget);

    navigator.pushAndRemoveUntil(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('login')),
      ),
      (_) => false,
    );
    await tester.pumpAndSettle();
    expect(find.text('login'), findsOneWidget);
    expect(find.text('menu'), findsNothing);
    expect(find.text('historico'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
