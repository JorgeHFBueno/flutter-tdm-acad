import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:firebased/models/machine_catalog_item.dart';
import 'package:firebased/models/ranking.dart';
import 'package:firebased/screens/ranking_screen.dart';

MachineCatalogItem _item(String id, String category) => MachineCatalogItem(
      id: id,
      popularName: 'Nome $id',
      scientificName: id,
      category: category,
      type: MachineCatalogType.maquina,
      createdByUid: 'admin',
    );

RankingEntry _entry(String uid, String machine, double carga) => RankingEntry(
      uid: uid,
      displayName: uid.toUpperCase(),
      machineId: machine,
      marks: {
        RankingMetric.carga:
            RankingMark(value: carga, loadKg: carga, reps: 8),
      },
    );

void main() {
  final catalog = {
    for (final item in [
      _item('supino', MachineCatalogCategory.peito),
      _item('remada', MachineCatalogCategory.costas),
      _item('leg', MachineCatalogCategory.pernas),
    ])
      item.id: item,
  };
  final entries = [
    _entry('eu', 'supino', 80),
    _entry('ana', 'supino', 60),
    _entry('eu', 'remada', 50),
    _entry('ana', 'remada', 70),
    _entry('leo', 'remada', 40),
    _entry('ana', 'leg', 120),
  ];

  List<RankingSummaryLine> summary() => rankingSummary(
        buildRankingBoards(
          entries: entries,
          catalogById: catalog,
          metric: RankingMetric.carga,
          top: 1000,
        ),
        'eu',
      );

  test('one line per category I am in, with position, total and leader', () {
    final lines = summary();
    expect(lines.map((l) => l.category),
        [MachineCatalogCategory.peito, MachineCatalogCategory.costas]);
    final peito = lines.first;
    expect(peito.position, 1);
    expect(peito.total, 2);
    expect(peito.leader, isNull);
    expect(peito.machineName, 'Nome supino');
    final costas = lines.last;
    expect(costas.position, 2);
    expect(costas.total, 3);
    expect(costas.leader?.name, 'ANA');
    expect(costas.mine.value, 50);
  });

  testWidgets('panel shows positions, leader and opens the ranking',
      (tester) async {
    var opened = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: RankingSummaryView(lines: summary(), onOpen: () => opened++),
        ),
      ),
    ));
    expect(find.text('RANKING'), findsOneWidget);
    expect(find.text('PEITO · Nome supino'), findsOneWidget);
    expect(find.text('de 2 · líder'), findsOneWidget);
    expect(find.text('de 3 · líder: ANA 70 kg'), findsOneWidget);
    expect(find.text('80 kg'), findsOneWidget);
    await tester.tap(find.text('ver tudo ›'));
    await tester.tap(find.text('COSTAS · Nome remada'));
    expect(opened, 2);
  });

  testWidgets('without marks it explains how to get in', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: RankingSummaryView(lines: const [], onOpen: () {}),
      ),
    ));
    expect(find.textContaining('Conclua um treino'), findsOneWidget);
  });
}
