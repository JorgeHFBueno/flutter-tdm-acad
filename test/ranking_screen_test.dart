import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:firebased/models/machine_catalog_item.dart';
import 'package:firebased/models/ranking.dart';
import 'package:firebased/screens/ranking_screen.dart';

void main() {
  RankingBoard board() => RankingBoard(
        category: MachineCatalogCategory.peito,
        machines: const [
          RankingMachineOption(machineId: 'supino', name: 'Supino', people: 2),
          RankingMachineOption(machineId: 'voador', name: 'Voador', people: 1),
        ],
        machineId: 'supino',
        rows: [
          RankingRow(
            position: 1,
            uid: 'a',
            name: 'Ana',
            mark: RankingMark(
                value: 93.3, loadKg: 70, reps: 10, at: DateTime(2026, 11, 30)),
          ),
          const RankingRow(
            position: 2,
            uid: 'b',
            name: 'Leo',
            mark: RankingMark(value: 60, loadKg: 60, reps: 1),
          ),
        ],
      );

  Widget app(Widget child) => MaterialApp(home: Scaffold(body: child));

  testWidgets('board shows category, machine, positions and values',
      (tester) async {
    await tester.pumpWidget(app(RankingMetricView(
      boards: [board()],
      metric: RankingMetric.rm1,
      onChoose: (_, __) {},
    )));
    expect(find.text('PEITO'), findsOneWidget);
    expect(find.text('Supino (2 pessoas)'), findsOneWidget);
    expect(find.text('1º'), findsOneWidget);
    expect(find.text('Ana'), findsOneWidget);
    expect(find.text('93,3 kg'), findsOneWidget);
    expect(find.text('70 kg × 10 reps · 30/11/26'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('picking another machine reports the category', (tester) async {
    String? picked;
    await tester.pumpWidget(app(RankingMetricView(
      boards: [board()],
      metric: RankingMetric.carga,
      onChoose: (category, id) => picked = '$category/$id',
    )));
    await tester.tap(find.text('Supino (2 pessoas)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Voador (1 pessoa)').last);
    await tester.pumpAndSettle();
    expect(picked, 'peito/voador');
  });

  testWidgets('empty relative tab explains the weighing', (tester) async {
    await tester.pumpWidget(app(RankingMetricView(
      boards: const [],
      metric: RankingMetric.relativa,
      onChoose: (_, __) {},
    )));
    expect(find.textContaining('pesagem no Perfil'), findsOneWidget);
  });

  test('relative values read as multiples of body weight', () {
    expect(rankingValueLabel(RankingMetric.relativa, 1.254), '1,25× peso');
    expect(rankingValueLabel(RankingMetric.carga, 80), '80 kg');
  });
}
