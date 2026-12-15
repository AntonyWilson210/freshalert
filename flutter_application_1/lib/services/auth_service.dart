import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_application_1/models/user_profile.dart';

class AuthService {
  final FirebaseAuth _firebaseAuth;
  final FirebaseFirestore _firestore;

  AuthService({FirebaseAuth? firebaseAuth, FirebaseFirestore? firestore})
    : _firebaseAuth = firebaseAuth ?? FirebaseAuth.instance,
      _firestore = firestore ?? FirebaseFirestore.instance;

  User? get currentUser => _firebaseAuth.currentUser;

  Stream<User?> get authStateChanges => _firebaseAuth.authStateChanges();

  Future<UserCredential> signIn({
    required String email,
    required String password,
  }) async {
    final credential = await _firebaseAuth.signInWithEmailAndPassword(
      email: email,
      password: password,
    );
    // Ensure profile exists in Firestore (Fixing legacy profile bug)
    if (credential.user != null) {
      await ensureUserProfileExists(credential.user!);
    }
    return credential;
  }

  Future<UserCredential> signUp({
    required String email,
    required String password,
    required String name,
    required String shopName,
  }) async {
    final credential = await _firebaseAuth.createUserWithEmailAndPassword(
      email: email,
      password: password,
    );

    if (credential.user != null) {
      final userProfile = UserProfile(
        uid: credential.user!.uid,
        email: email,
        name: name.isNotEmpty ? name : (email.split('@').first),
        shopName: shopName.isNotEmpty ? shopName : 'My Shop',
        createdAt: DateTime.now(),
      );

      await _firestore
          .collection('users')
          .doc(credential.user!.uid)
          .set(userProfile.toMap(), SetOptions(merge: true));
    }

    return credential;
  }

  Future<void> ensureUserProfileExists(
    User user, {
    String name = '',
    String shopName = '',
  }) async {
    final docRef = _firestore.collection('users').doc(user.uid);
    final docSnap = await docRef.get();

    if (!docSnap.exists) {
      final displayName = name.isNotEmpty
          ? name
          : (user.displayName ?? user.email?.split('@').first ?? 'User');
      final userProfile = UserProfile(
        uid: user.uid,
        email: user.email ?? '',
        name: displayName,
        shopName: shopName.isNotEmpty ? shopName : 'My Shop',
        createdAt: user.metadata.creationTime ?? DateTime.now(),
      );
      await docRef.set(userProfile.toMap(), SetOptions(merge: true));
    }
  }

  Future<void> sendPasswordResetEmail({required String email}) async {
    await _firebaseAuth.sendPasswordResetEmail(email: email);
  }

  Future<void> signOut() async {
    await _firebaseAuth.signOut();
  }

  Future<UserProfile?> getUserProfile(String uid) async {
    final docSnap = await _firestore.collection('users').doc(uid).get();
    if (docSnap.exists && docSnap.data() != null) {
      return UserProfile.fromMap(docSnap.data()!, docId: docSnap.id);
    }
    return null;
  }
}
