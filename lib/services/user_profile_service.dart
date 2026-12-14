import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class UserProfileService {
  UserProfileService({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  Future<void> upsertUserProfile(
    User? user, {
    required String provider,
    String? displayName,
  }) async {
    if (user == null) {
      return;
    }

    await _firestore.collection('users').doc(user.uid).set(
      {
        'uid': user.uid,
        'displayName': displayName ?? user.displayName,
        'email': user.email,
        'photoURL': user.photoURL,
        'provider': provider,
        'lastLoginAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
  }
}
