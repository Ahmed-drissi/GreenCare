import '../services/backend_api_client.dart';

class InvalidCredentialsException implements Exception {
  const InvalidCredentialsException();
}

class BackendUnreachableException implements Exception {
  const BackendUnreachableException(this.message);
  final String message;
}

class UserProfile {
  const UserProfile({
    required this.fullName,
    required this.email,
    this.uid = '',
    this.role = 'user',
  });

  final String uid;
  final String fullName;
  final String email;
  final String role;

  String get firstName => fullName.split(' ').first;

  String get initials {
    final parts = fullName.split(' ').where((p) => p.isNotEmpty).toList();
    return parts.take(2).map((p) => p[0].toUpperCase()).join();
  }
}

/// Authentication repository backed by Firebase Auth / FastAPI when [apiClient]
/// is provided, or an in-memory mock for isolated widget tests.
class AuthRepository {
  AuthRepository({
    this.delay = const Duration(milliseconds: 900),
    BackendApiClient? apiClient,
  }) : _api = apiClient;

  final Duration delay;
  final BackendApiClient? _api;
  UserProfile? _user;
  UserProfile? get currentUser => _user;
  bool get isSignedIn => _user != null;

  Future<UserProfile> signIn(String email, String password) async {
    final api = _api;
    if (api != null) {
      try {
        final session = await api.signIn(email, password);
        _user = UserProfile(
          uid: session.uid,
          fullName: session.fullName,
          email: session.email,
          role: session.role,
        );
        return _user!;
      } on ApiException catch (e) {
        if (e.statusCode == 0) {
          throw BackendUnreachableException(e.message);
        }
        throw const InvalidCredentialsException();
      } catch (e) {
        throw BackendUnreachableException(e.toString());
      }
    }

    await Future<void>.delayed(delay);
    // Reserved demo value to preview the server-side error state.
    if (password == '000000') throw const InvalidCredentialsException();
    _user = UserProfile(fullName: 'Yasmine Haddadi', email: email.trim());
    return _user!;
  }

  void signOut() {
    _api?.clearToken();
    _user = null;
  }
}
