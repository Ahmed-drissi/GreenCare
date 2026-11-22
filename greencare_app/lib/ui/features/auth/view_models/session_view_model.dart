import 'package:flutter/foundation.dart';

import '../../../../data/repositories/auth_repository.dart';

enum SignInError { invalidCredentials }

/// Session state; also drives the router redirect.
class SessionViewModel extends ChangeNotifier {
  SessionViewModel({required AuthRepository authRepository})
      : _auth = authRepository;

  final AuthRepository _auth;

  bool _busy = false;
  bool get busy => _busy;

  SignInError? _error;
  SignInError? get error => _error;

  UserProfile? get user => _auth.currentUser;
  bool get isSignedIn => _auth.isSignedIn;

  Future<bool> signIn(String email, String password) async {
    _busy = true;
    _error = null;
    notifyListeners();
    try {
      await _auth.signIn(email, password);
      return true;
    } on InvalidCredentialsException {
      _error = SignInError.invalidCredentials;
      return false;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  void clearError() {
    if (_error == null) return;
    _error = null;
    notifyListeners();
  }

  void signOut() {
    _auth.signOut();
    notifyListeners();
  }
}
