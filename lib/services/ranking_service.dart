import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/body_profile.dart';
import '../models/ranking.dart';
import '../models/workout_session.dart';

/// Public best marks per person and machine (ranking/{uid}_{machineId}).
/// Each person writes only their own entries; everyone signed in reads all.
class RankingService {
  RankingService({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> get _entries =>
      _firestore.collection('ranking');

  Stream<List<RankingEntry>> watchEntries() => _entries.snapshots().map(
        (snapshot) => snapshot.docs
            .map((doc) => RankingEntry.fromMap(doc.data()))
            .where((e) => e.uid.isNotEmpty && e.machineId.isNotEmpty)
            .toList(growable: false),
      );

  /// People left out of the ranking (test accounts): config/ranking.ocultos,
  /// edited only in the Firebase console.
  Stream<Set<String>> watchHiddenUids() => _firestore
      .collection('config')
      .doc('ranking')
      .snapshots()
      .map((doc) => {
            for (final uid in (doc.data()?['ocultos'] as List?) ?? const [])
              uid.toString(),
          })
      .handleError((_) => <String>{});

  /// Raises this person's marks with a finished session; never lowers them.
  Future<void> recordSession({
    required String uid,
    required String displayName,
    required Iterable<ExerciseExecution> exercises,
    required DateTime at,
  }) async {
    final weighings = await _firestore
        .collection('users')
        .doc(uid)
        .collection('pesagens')
        .get();
    final bodyWeight = bodyWeightOn(at, [
      for (final doc in weighings.docs)
        if (BodyWeightEntry.fromMap(doc.data(), id: doc.id) case final w
            when w.weightKg > 0)
          (w.date, w.weightKg),
    ]);
    final fresh = sessionRankingEntries(
      uid: uid,
      displayName: displayName,
      exercises: exercises,
      at: at,
      bodyWeightKg: bodyWeight,
    );
    for (final entry in fresh) {
      final ref = _entries.doc(RankingEntry.docId(uid, entry.machineId));
      await _firestore.runTransaction((transaction) async {
        final current = await transaction.get(ref);
        final data = current.data();
        final merged =
            data == null ? entry : RankingEntry.fromMap(data).merge(entry);
        transaction.set(ref, {
          ...merged.toMap(),
          'atualizadoEm': FieldValue.serverTimestamp(),
        });
      });
    }
  }

  /// Keeps the name on this person's entries in step with the profile.
  Future<void> updateDisplayName(String uid, String name) async {
    final snapshot = await _entries.where('uid', isEqualTo: uid).get();
    if (snapshot.docs.isEmpty) return;
    final batch = _firestore.batch();
    for (final doc in snapshot.docs) {
      batch.update(doc.reference, {'displayName': name});
    }
    await batch.commit();
  }
}
