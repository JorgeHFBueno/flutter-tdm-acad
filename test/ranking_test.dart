import 'package:flutter_test/flutter_test.dart';

import 'package:firebased/models/machine_catalog_item.dart';
import 'package:firebased/models/ranking.dart';
import 'package:firebased/models/workout_session.dart';

final _day = DateTime(2026, 11, 30, 10);

ExerciseExecution _exercise(
  String id,
  List<(int, double)> sets, {
  bool perSide = false,
  bool warmup = false,
  String? type,
  String category = 'peito',
  String? status,
}) =>
    ExerciseExecution(
      exerciseId: id,
      exerciseName: id,
      category: category,
      type: type,
      loadPerSide: perSide,
      isWarmup: warmup,
      completed: true,
      status: status,
      sets: [
        for (var i = 0; i < sets.length; i++)
          ExerciseSet(setNumber: i + 1, reps: sets[i].$1, weightKg: sets[i].$2),
      ],
    );

MachineCatalogItem _item(String id, String category,
        {bool retired = false, bool pending = false}) =>
    MachineCatalogItem(
      id: id,
      popularName: 'Nome $id',
      scientificName: 'Cient $id',
      category: category,
      type: MachineCatalogType.maquina,
      createdByUid: 'admin',
      isRetired: retired,
      origin: pending ? machineCatalogOriginQuickAdd : machineCatalogOriginManual,
      scientificNamePending: pending,
    );

RankingEntry _entry(String uid, String machine, double carga) => RankingEntry(
      uid: uid,
      displayName: uid.toUpperCase(),
      machineId: machine,
      marks: {
        RankingMetric.carga:
            RankingMark(value: carga, loadKg: carga, reps: 8, at: _day),
      },
    );

void main() {
  group('session marks', () {
    test('best load, Epley 1RM and relative per machine', () {
      final entries = sessionRankingEntries(
        uid: 'u1',
        displayName: 'Jorge',
        exercises: [
          _exercise('supino', [(10, 60), (6, 70), (12, 50)]),
        ],
        at: _day,
        bodyWeightKg: 80,
      );
      expect(entries, hasLength(1));
      final marks = entries.single.marks;
      expect(marks[RankingMetric.carga]!.value, 70);
      expect(marks[RankingMetric.carga]!.reps, 6);
      // 70 x (1 + 6/30) = 84 beats 60 x (1 + 10/30) = 80 and 50 x 1.4 = 70.
      expect(marks[RankingMetric.rm1]!.value, closeTo(84, 0.001));
      expect(marks[RankingMetric.relativa]!.value, closeTo(70 / 80, 0.001));
    });

    test('per-side load counts both sides', () {
      final entry = sessionRankingEntries(
        uid: 'u1',
        displayName: 'Jorge',
        exercises: [
          _exercise('cross', [(10, 15)], perSide: true),
        ],
        at: _day,
      ).single;
      expect(entry.marks[RankingMetric.carga]!.value, 30);
      expect(entry.marks.containsKey(RankingMetric.relativa), isFalse);
    });

    test('warmup, skipped, bodyweight and cardio do not count', () {
      final entries = sessionRankingEntries(
        uid: 'u1',
        displayName: 'Jorge',
        exercises: [
          _exercise('a', [(10, 50)], warmup: true),
          _exercise('b', [(10, 50)],
              status: ExerciseExecutionStatus.skipped),
          _exercise('c', [(10, 0)], type: 'peso_corporal'),
          _exercise('d', [(1, 5)], category: 'cardio'),
          _exercise('e', [(0, 50)]),
        ],
        at: _day,
      );
      expect(entries, isEmpty);
    });

    test('merge keeps the best of each metric', () {
      final old = _entry('u1', 'm', 80);
      final fresh = _entry('u1', 'm', 75);
      expect(old.merge(fresh).mark(RankingMetric.carga)!.value, 80);
      expect(fresh.merge(old).mark(RankingMetric.carga)!.value, 80);
    });

    test('body weight is the last weighing up to the day, else the first', () {
      final weighings = [
        (DateTime(2026, 11, 1), 82.0),
        (DateTime(2026, 11, 20), 80.0),
      ];
      expect(bodyWeightOn(DateTime(2026, 11, 25), weighings), 80);
      expect(bodyWeightOn(DateTime(2026, 11, 20, 18), weighings), 80);
      expect(bodyWeightOn(DateTime(2026, 10, 1), weighings), 82);
      expect(bodyWeightOn(DateTime(2026, 10, 1), const []), isNull);
    });

    test('entry round-trips through the stored map', () {
      final entry = _entry('u1', 'm', 80);
      final back = RankingEntry.fromMap(entry.toMap());
      expect(back.uid, 'u1');
      expect(back.machineId, 'm');
      expect(back.mark(RankingMetric.carga)!.value, 80);
      expect(back.mark(RankingMetric.carga)!.at, _day);
      expect(RankingEntry.docId('u1', 'm'), 'u1_m');
    });
  });

  group('boards', () {
    final catalog = {
      for (final item in [
        _item('supino', MachineCatalogCategory.peito),
        _item('voador', MachineCatalogCategory.peito),
        _item('remada', MachineCatalogCategory.costas),
        _item('velha', MachineCatalogCategory.peito, retired: true),
        _item('nova', MachineCatalogCategory.peito, pending: true),
      ])
        item.id: item,
    };

    test('shows the machine most people did, one row per person, top 4', () {
      final entries = [
        _entry('a', 'supino', 80),
        _entry('b', 'supino', 60),
        _entry('c', 'supino', 90),
        _entry('d', 'supino', 50),
        _entry('e', 'supino', 70),
        _entry('a', 'voador', 200),
      ];
      final board = buildRankingBoards(
        entries: entries,
        catalogById: catalog,
        metric: RankingMetric.carga,
      ).single;
      expect(board.category, MachineCatalogCategory.peito);
      expect(board.machineId, 'supino');
      expect(board.machines.map((m) => m.machineId), ['supino', 'voador']);
      expect(board.machines.first.people, 5);
      expect(board.rows.map((r) => r.uid), ['c', 'a', 'e', 'b']);
      expect(board.rows.map((r) => r.position), [1, 2, 3, 4]);
    });

    test('a chosen machine replaces the featured one', () {
      final board = buildRankingBoards(
        entries: [_entry('a', 'supino', 80), _entry('a', 'voador', 50)],
        catalogById: catalog,
        metric: RankingMetric.carga,
        chosen: {MachineCatalogCategory.peito: 'voador'},
      ).single;
      expect(board.machineId, 'voador');
      expect(board.rows.single.mark.value, 50);
    });

    test('hidden people, retired and pending machines are left out', () {
      final boards = buildRankingBoards(
        entries: [
          _entry('teste', 'supino', 999),
          _entry('a', 'velha', 80),
          _entry('a', 'nova', 80),
          _entry('a', 'remada', 70),
        ],
        catalogById: catalog,
        metric: RankingMetric.carga,
        hiddenUids: {'teste'},
      );
      expect(boards.map((b) => b.category), [MachineCatalogCategory.costas]);
    });

    test('categories follow the catalog order', () {
      final boards = buildRankingBoards(
        entries: [_entry('a', 'remada', 70), _entry('a', 'supino', 80)],
        catalogById: catalog,
        metric: RankingMetric.carga,
      );
      expect(boards.map((b) => b.category),
          [MachineCatalogCategory.peito, MachineCatalogCategory.costas]);
    });

    test('a metric without marks yields no boards', () {
      expect(
        buildRankingBoards(
          entries: [_entry('a', 'supino', 80)],
          catalogById: catalog,
          metric: RankingMetric.relativa,
        ),
        isEmpty,
      );
    });
  });
}
