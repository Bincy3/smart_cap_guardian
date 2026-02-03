import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/firebase_service.dart';
import '../models/user_model.dart';

class AuthProvider extends ChangeNotifier {
  UserModel? _currentUser;
  bool _isLoading = false;
  String? _error;

  UserModel? get currentUser => _currentUser;
  set currentUser(UserModel? user) {
    _currentUser = user;
    notifyListeners();
  }
  bool get isLoading => _isLoading;
  String? get error => _error;
  bool get isLoggedIn => _currentUser != null;

  /// Initialize provider by attempting to load current user from Firebase
  /// or from local storage as a fallback.
  Future<void> init() async {
    try {
      final user = await FirebaseService.getCurrentUser();
      if (user != null) {
        _currentUser = user;
        notifyListeners();
        return;
      }

      // If FirebaseAuth.currentUser exists but Firestore fetch fails, restore from SharedPreferences
      final firebaseUser = FirebaseService.firebaseAuth.currentUser;
      final prefs = await SharedPreferences.getInstance();
      final userId = prefs.getString('user_id');
      final email = prefs.getString('user_email');
      final name = prefs.getString('user_name');
      if (firebaseUser != null && userId != null && email != null) {
        _currentUser = UserModel(
          userId: userId,
          email: email,
          name: name ?? '',
          role: 'blind_user',
          linkedDeviceId: null,
          createdAt: DateTime.now(),
        );
        notifyListeners();
        return;
      }
      // Fallback: restore from SharedPreferences if available
      if (userId != null && email != null) {
        _currentUser = UserModel(
          userId: userId,
          email: email,
          name: name ?? '',
          role: 'blind_user',
          linkedDeviceId: null,
          createdAt: DateTime.now(),
        );
        notifyListeners();
      }
    } catch (_) {
      // ignore
    }
  }

  Future<bool> signup({
    required String email,
    required String password,
    required String name,
    required String? role,
  }) async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final user = await FirebaseService.signUp(
        email: email,
        password: password,
        name: name,
        role: role ?? 'blind_user',
      );

      if (user != null) {
        _currentUser = user;
        // persist minimal info locally
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('user_id', user.userId);
          await prefs.setString('user_email', user.email);
          await prefs.setString('user_name', user.name);
          await prefs.setString('user_role', user.role);
        } catch (_) {}

        notifyListeners();
        return true;
      }
      return false;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    } finally {
      _isLoading = false;
    }
  }

  Future<bool> login({
    required String email,
    required String password,
  }) async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final user = await FirebaseService.login(
        email: email,
        password: password,
      );

      if (user != null) {
        _currentUser = user;
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('user_id', user.userId);
          await prefs.setString('user_email', user.email);
          await prefs.setString('user_name', user.name);
        } catch (_) {}

        notifyListeners();
        return true;
      }
      return false;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    } finally {
      _isLoading = false;
    }
  }

  Future<void> logout() async {
    await FirebaseService.logout();
    _currentUser = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('user_id');
      await prefs.remove('user_email');
      await prefs.remove('user_name');
    } catch (_) {}
    notifyListeners();
  }
}