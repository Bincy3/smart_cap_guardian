import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/user_model.dart';

class FirebaseService {
  static FirebaseAuth get firebaseAuth => _auth;
    // Update profile image URL in Firestore
    static Future<void> updateProfileImage(String userId, String url) async {
      await _firestore.collection('users').doc(userId).update({'profileImageUrl': url});
    }
  static final FirebaseAuth _auth = FirebaseAuth.instance;
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  // Sign Up
  static Future<UserModel?> signUp({
    required String email,
    required String password,
    required String name,
    required String role,
  }) async {
    try {
      final credential = await _auth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
      
      // Save user data to Firestore
      final userModel = UserModel(
        userId: credential.user!.uid,
        email: email,
        name: name,
        role: role,
        linkedDeviceId: null,
        createdAt: DateTime.now(),
      );
      
      await _firestore.collection('users').doc(credential.user!.uid).set({
        'userId': userModel.userId,
        'email': userModel.email,
        'name': userModel.name,
        'role': userModel.role,
        'linkedDeviceId': userModel.linkedDeviceId,
        'createdAt': userModel.createdAt,
      });
      
      return userModel;
    } on FirebaseAuthException catch (e) {
      print('SignUp Error: ${e.message}');
      rethrow;
    }
  }

  // Login
  static Future<UserModel?> login({
    required String email,
    required String password,
  }) async {
    try {
      final credential = await _auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      
      // Fetch user data from Firestore
      final doc = await _firestore
          .collection('users')
          .doc(credential.user!.uid)
          .get();
      
      if (doc.exists) {
        return UserModel.fromJson(doc.data() as Map<String, dynamic>);
      }
      return null;
    } on FirebaseAuthException catch (e) {
      print('Login Error: ${e.message}');
      rethrow;
    }
  }

  // Get Current User
  static Future<UserModel?> getCurrentUser() async {
    final user = _auth.currentUser;
    if (user == null) return null;
    
    final doc = await _firestore.collection('users').doc(user.uid).get();
    if (doc.exists) {
      return UserModel.fromJson(doc.data() as Map<String, dynamic>);
    }
    return null;
  }

  // Logout
  static Future<void> logout() async {
    await _auth.signOut();
  }

  // Save Location Update
  static Future<void> saveLocationUpdate({
    required String userId,
    required double latitude,
    required double longitude,
  }) async {
    try {
      await _firestore
          .collection('users')
          .doc(userId)
          .collection('locations')
          .add({
        'latitude': latitude,
        'longitude': longitude,
        'timestamp': DateTime.now(),
      });
    } catch (e) {
      print('Location Save Error: $e');
    }
  }

  // Get Location History
  static Stream<QuerySnapshot> getLocationHistory(String userId) {
    return _firestore
        .collection('users')
        .doc(userId)
        .collection('locations')
        .orderBy('timestamp', descending: true)
        .limit(288) // 24 hours at 5-second intervals
        .snapshots();
  }

  // Send Emergency Alert
  static Future<void> sendEmergencyAlert({
    required String userId,
    required String alertType,
    required double latitude,
    required double longitude,
  }) async {
    try {
      await _firestore.collection('alerts').add({
        'userId': userId,
        'type': alertType,
        'latitude': latitude,
        'longitude': longitude,
        'timestamp': DateTime.now(),
        'severity': 'high',
        'read': false,
      });
    } catch (e) {
      print('Alert Send Error: $e');
    }
  }
}