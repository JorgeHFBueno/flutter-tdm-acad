// ignore: depend_on_referenced_packages
import 'package:cloud_firestore/cloud_firestore.dart';

import 'machine_catalog_item.dart';
import 'machine_catalog_view.dart';
import 'workout_session.dart';

/// What a ranking tab compares. Loads are totals: per-side loads count x2.
enum RankingMetric {
  carga('Carga', 'carga'),
  rm1('1RM', 'rm1'),
  relativa('Relativa', 'relativa');

  const RankingMetric(this.label, this.field);
  final String label;

  /// Field of the mark in ranking/{uid}_{machineId}.
  final String field;
}

/// Estimated one-rep max (Epley); a single rep is the load itself.
double epley1rm(double loadKg, int reps) =>
    reps <= 1 ? loadKg : loadKg * (1 + reps / 30);

/// One best mark: [value] is kg (carga, rm1) or load / body weight (relativa).
class RankingMark {
  const RankingMark({
    required this.value,
    required this.loadKg,
    required this.reps,
    this.at,
  });

  final double value;

  /// Total load of the set that made the mark.
  final double loadKg;
  final int reps;
  final DateTime? at;

  Map<String, dynamic> toMap() => {
        'valor': value,
        'cargaKg': loadKg,
        'reps': reps,
        if (at != null) 'em': Timestamp.fromDate(at!),
      };

  static RankingMark? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final value = raw['valor'];
    if (value is! num || value <= 0) return null;
    final load = raw['cargaKg'];
    final reps = raw['reps'];
    final at = raw['em'];
    return RankingMark(
      value: value.toDouble(),
      loadKg: load is num ? load.toDouble() : 0,
      reps: reps is num ? reps.toInt() : 0,
      at: at is Timestamp ? at.toDate() : null,
    );
  }

  /// Higher value wins; on a tie the earlier mark stays.
  static RankingMark? best(RankingMark? a, RankingMark? b) {
    if (a == null) return b;
    if (b == null) return a;
    return b.value > a.value ? b : a;
  }
}

/// A person's best marks on one machine (ranking/{uid}_{machineId}).
class RankingEntry {
  const RankingEntry({
    required this.uid,
    required this.displayName,
    required this.machineId,
    this.marks = const {},
  });

  final String uid;
  final String displayName;
  final String machineId;
  final Map<RankingMetric, RankingMark> marks;

  static String docId(String uid, String machineId) => '${uid}_$machineId';

  RankingMark? mark(RankingMetric metric) => marks[metric];

  /// Keeps the best of both, per metric; name and ids come from [other].
  RankingEntry merge(RankingEntry other) => RankingEntry(
        uid: other.uid,
        displayName: other.displayName,
        machineId: other.machineId,
        marks: {
          for (final metric in RankingMetric.values)
            if (RankingMark.best(marks[metric], other.marks[metric])
                case final mark?)
              metric: mark,
        },
      );

  Map<String, dynamic> toMap() => {
        'uid': uid,
        'displayName': displayName,
        'machineId': machineId,
        for (final entry in marks.entries) entry.key.field: entry.value.toMap(),
      };

  factory RankingEntry.fromMap(Map<String, dynamic> map) => RankingEntry(
        uid: map['uid']?.toString() ?? '',
        displayName: map['displayName']?.toString() ?? '',
        machineId: map['machineId']?.toString() ?? '',
        marks: {
          for (final metric in RankingMetric.values)
            if (RankingMark.fromMap(map[metric.field]) case final mark?)
              metric: mark,
        },
      );
}

/// Best marks per machine in one finished session. Warmup, skipped,
/// bodyweight and cardio exercises do not count. Relative needs
/// [bodyWeightKg].
List<RankingEntry> sessionRankingEntries({
  required String uid,
  required String displayName,
  required Iterable<ExerciseExecution> exercises,
  required DateTime at,
  double? bodyWeightKg,
}) {
  final byMachine = <String, RankingEntry>{};
  for (final exercise in exercises) {
    final id = exercise.exerciseId?.trim() ?? '';
    if (id.isEmpty ||
        exercise.isWarmup ||
        exercise.isCardio ||
        exercise.isBodyweight ||
        exercise.status == ExerciseExecutionStatus.skipped) {
      continue;
    }
    final factor = exercise.loadPerSide ? 2 : 1;
    final marks = <RankingMetric, RankingMark>{};
    for (final set in exercise.sets) {
      if (set.reps <= 0 || set.weightKg <= 0) continue;
      final load = set.weightKg * factor;
      RankingMark mark(double value) =>
          RankingMark(value: value, loadKg: load, reps: set.reps, at: at);
      marks[RankingMetric.carga] =
          RankingMark.best(marks[RankingMetric.carga], mark(load))!;
      marks[RankingMetric.rm1] = RankingMark.best(
          marks[RankingMetric.rm1], mark(epley1rm(load, set.reps)))!;
      if (bodyWeightKg != null && bodyWeightKg > 0) {
        marks[RankingMetric.relativa] = RankingMark.best(
            marks[RankingMetric.relativa], mark(load / bodyWeightKg))!;
      }
    }
    if (marks.isEmpty) continue;
    final entry = RankingEntry(
      uid: uid,
      displayName: displayName,
      machineId: id,
      marks: marks,
    );
    byMachine[id] = byMachine[id]?.merge(entry) ?? entry;
  }
  return byMachine.values.toList(growable: false);
}

/// Body weight for a session on [date]: the last weighing up to that day,
/// else the first one after it.
double? bodyWeightOn(DateTime date, Iterable<(DateTime, double)> weighings) {
  final sorted = weighings.toList()..sort((a, b) => a.$1.compareTo(b.$1));
  if (sorted.isEmpty) return null;
  final day = DateTime(date.year, date.month, date.day, 23, 59, 59);
  double? found;
  for (final (weighedAt, kg) in sorted) {
    if (weighedAt.isAfter(day)) break;
    found = kg;
  }
  return found ?? sorted.first.$2;
}

class RankingRow {
  const RankingRow({
    required this.position,
    required this.uid,
    required this.name,
    required this.mark,
  });

  final int position;
  final String uid;
  final String name;
  final RankingMark mark;
}

class RankingMachineOption {
  const RankingMachineOption({
    required this.machineId,
    required this.name,
    required this.people,
  });

  final String machineId;
  final String name;
  final int people;
}

/// One category: its machines (most people first) and the top rows of the
/// machine on display.
class RankingBoard {
  const RankingBoard({
    required this.category,
    required this.machines,
    required this.machineId,
    required this.rows,
  });

  final String category;
  final List<RankingMachineOption> machines;
  final String machineId;
  final List<RankingRow> rows;
}

/// Boards per category for [metric]. Each category shows the machine most
/// people have a mark on (or [chosen] machine for it), one row per person,
/// best first, at most [top]. Hidden people and machines that are retired or
/// waiting for review are left out.
List<RankingBoard> buildRankingBoards({
  required Iterable<RankingEntry> entries,
  required Map<String, MachineCatalogItem> catalogById,
  required RankingMetric metric,
  Set<String> hiddenUids = const {},
  Map<String, String> chosen = const {},
  int top = 4,
}) {
  final byCategory = <String, Map<String, List<RankingEntry>>>{};
  for (final entry in entries) {
    final item = catalogById[entry.machineId];
    if (item == null || item.isRetired || item.isPendingReview) continue;
    if (hiddenUids.contains(entry.uid) || entry.mark(metric) == null) continue;
    byCategory
        .putIfAbsent(item.category, () => {})
        .putIfAbsent(entry.machineId, () => [])
        .add(entry);
  }
  int categoryOrder(String key) {
    final index = MachineCatalogCategory.values.indexOf(key);
    return index < 0 ? MachineCatalogCategory.values.length : index;
  }

  final categories = byCategory.keys.toList()
    ..sort((a, b) => categoryOrder(a).compareTo(categoryOrder(b)));
  return [
    for (final category in categories)
      _board(category, byCategory[category]!, catalogById, metric,
          chosen[category], top),
  ];
}

RankingBoard _board(
  String category,
  Map<String, List<RankingEntry>> machines,
  Map<String, MachineCatalogItem> catalogById,
  RankingMetric metric,
  String? chosen,
  int top,
) {
  double bestOf(List<RankingEntry> list) =>
      list.map((e) => e.mark(metric)!.value).fold(0, (a, b) => a > b ? a : b);
  final options = machines.entries.map((e) {
    final people = e.value.map((entry) => entry.uid).toSet().length;
    return (e.key, people, bestOf(e.value));
  }).toList()
    ..sort((a, b) {
      var compared = b.$2.compareTo(a.$2);
      if (compared != 0) return compared;
      compared = b.$3.compareTo(a.$3);
      if (compared != 0) return compared;
      return normalizeCatalogText(catalogById[a.$1]!.popularName)
          .compareTo(normalizeCatalogText(catalogById[b.$1]!.popularName));
    });
  final machineId = chosen != null && machines.containsKey(chosen)
      ? chosen
      : options.first.$1;
  final rows = [...machines[machineId]!]..sort((a, b) {
      final compared = b.mark(metric)!.value.compareTo(a.mark(metric)!.value);
      return compared != 0 ? compared : a.displayName.compareTo(b.displayName);
    });
  return RankingBoard(
    category: category,
    machines: [
      for (final (id, people, _) in options)
        RankingMachineOption(
          machineId: id,
          name: catalogById[id]!.popularName,
          people: people,
        ),
    ],
    machineId: machineId,
    rows: [
      for (var i = 0; i < rows.length && i < top; i++)
        RankingRow(
          position: i + 1,
          uid: rows[i].uid,
          name: rows[i].displayName.trim().isEmpty
              ? 'Atleta'
              : rows[i].displayName.trim(),
          mark: rows[i].mark(metric)!,
        ),
    ],
  );
}

/// One category of the Início summary: where [uid] stands on the machine
/// shown for it. [leader] is null when [uid] is first.
class RankingSummaryLine {
  const RankingSummaryLine({
    required this.category,
    required this.machineName,
    required this.position,
    required this.total,
    required this.mine,
    this.leader,
  });

  final String category;
  final String machineName;
  final int position;
  final int total;
  final RankingMark mine;
  final RankingRow? leader;
}

/// Lines for the categories where [uid] has a mark on the machine shown.
/// [boards] must list every person (build them with a large `top`).
List<RankingSummaryLine> rankingSummary(
  List<RankingBoard> boards,
  String uid,
) {
  final lines = <RankingSummaryLine>[];
  for (final board in boards) {
    final index = board.rows.indexWhere((row) => row.uid == uid);
    if (index < 0) continue;
    final machine = board.machines.firstWhere(
      (option) => option.machineId == board.machineId,
    );
    lines.add(RankingSummaryLine(
      category: board.category,
      machineName: machine.name,
      position: board.rows[index].position,
      total: board.rows.length,
      mine: board.rows[index].mark,
      leader: index == 0 ? null : board.rows.first,
    ));
  }
  return lines;
}
