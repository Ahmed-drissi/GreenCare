import 'dart:convert';

import 'package:http/http.dart' as http;

class ApiException implements Exception {
  const ApiException(this.statusCode, this.message);
  final int statusCode;
  final String message;

  @override
  String toString() => 'ApiException($statusCode): $message';
}

class AuthSessionResult {
  const AuthSessionResult({
    required this.uid,
    required this.fullName,
    required this.email,
    required this.role,
    required this.token,
  });

  final String uid;
  final String fullName;
  final String email;
  final String role;
  final String token;
}

/// HTTP client talking to the GreenCare FastAPI backend and Firebase Auth REST API.
class BackendApiClient {
  BackendApiClient({
    http.Client? httpClient,
    this.baseUrl = const String.fromEnvironment(
      'API_BASE_URL',
      defaultValue: 'http://192.168.100.190:8000/api/v1',
    ),
    this.firebaseApiKey = const String.fromEnvironment(
      'FIREBASE_API_KEY',
      defaultValue: 'AIzaSyDJ0-JkI88EX9wI6mAzJ9ujdFbPrPg12cY',
    ),
  }) : _client = httpClient ?? http.Client();

  final http.Client _client;
  final String baseUrl;
  final String firebaseApiKey;

  String? _token;
  String? get token => _token;
  bool get hasToken => _token != null && _token!.isNotEmpty;

  void setToken(String token) => _token = token;
  void clearToken() => _token = null;

  Map<String, String> _headers({bool auth = true}) => {
        'Content-Type': 'application/json; charset=UTF-8',
        'Accept': 'application/json',
        if (auth && hasToken) 'Authorization': 'Bearer $_token',
      };

  Future<Map<String, dynamic>> _decodeJson(http.Response res) async {
    final body = utf8.decode(res.bodyBytes);
    final decoded = body.isEmpty ? <String, dynamic>{} : jsonDecode(body);
    final map = decoded is Map<String, dynamic>
        ? decoded
        : <String, dynamic>{'data': decoded};
    if (res.statusCode < 200 || res.statusCode >= 300) {
      final detail = map['detail']?.toString() ??
          (map['error'] is Map ? map['error']['message']?.toString() : null) ??
          'HTTP ${res.statusCode}';
      throw ApiException(res.statusCode, detail);
    }
    return map;
  }

  /// Authenticates via Firebase Identity Toolkit REST (or backend `/admin/demo-login`
  /// when running in local simulator mode) and verifies `/admin/me`.
  Future<AuthSessionResult> signIn(String email, String password) async {
    final cleanEmail = email.trim();
    if (firebaseApiKey.isNotEmpty) {
      try {
        final fbResp = await _client.post(
          Uri.parse(
            'https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=$firebaseApiKey',
          ),
          headers: _headers(auth: false),
          body: jsonEncode({
            'email': cleanEmail,
            'password': password,
            'returnSecureToken': true,
          }),
        );
        if (fbResp.statusCode == 200) {
          final fbData = await _decodeJson(fbResp);
          final idToken = fbData['idToken'] as String;
          _token = idToken;
          try {
            final me = await getMe();
            return AuthSessionResult(
              uid: (me['uid'] ?? fbData['localId'] ?? '').toString(),
              fullName: (me['name'] ?? fbData['displayName'] ?? cleanEmail)
                  .toString(),
              email: (me['email'] ?? cleanEmail).toString(),
              role: (me['role'] ?? 'user').toString(),
              token: idToken,
            );
          } on ApiException catch (e) {
            if (e.statusCode == 401 || e.statusCode == 403) {
              // Keep token cleared if backend rejected Firebase token (e.g. demo mode active)
              _token = null;
              if (e.statusCode == 403) rethrow;
            } else {
              rethrow;
            }
          } catch (e) {
            // Network/connection failure reaching the backend (e.g. uvicorn not bound to 0.0.0.0)
            _token = null;
            throw ApiException(0, 'Cannot reach backend at $baseUrl ($e)');
          }
        } else {
          final errData = jsonDecode(utf8.decode(fbResp.bodyBytes));
          final fbMsg = errData['error']?['message']?.toString() ?? '';
          if (fbMsg == 'INVALID_LOGIN_CREDENTIALS' ||
              fbMsg == 'INVALID_PASSWORD' ||
              fbMsg == 'EMAIL_NOT_FOUND' ||
              fbMsg == 'USER_DISABLED') {
            throw ApiException(401, fbMsg);
          }
        }
      } on ApiException {
        rethrow;
      } catch (_) {
        // Fall through to demo-login if offline or Firebase REST unreachable.
      }
    }

    final demoResp = await _client.post(
      Uri.parse('$baseUrl/admin/demo-login'),
      headers: _headers(auth: false),
      body: jsonEncode({'email': cleanEmail, 'password': password}),
    );
    final demoData = await _decodeJson(demoResp);
    final accessToken = demoData['access_token'] as String;
    final user = demoData['user'] as Map<String, dynamic>;
    _token = accessToken;
    return AuthSessionResult(
      uid: (user['uid'] ?? '').toString(),
      fullName: (user['name'] ?? cleanEmail).toString(),
      email: (user['email'] ?? cleanEmail).toString(),
      role: (user['role'] ?? 'user').toString(),
      token: accessToken,
    );
  }

  Future<Map<String, dynamic>> getMe() async {
    final res = await _client.get(
      Uri.parse('$baseUrl/admin/me'),
      headers: _headers(),
    );
    return _decodeJson(res);
  }

  Future<Map<String, dynamic>> getLiveTelemetry() async {
    final res = await _client.get(
      Uri.parse('$baseUrl/telemetry/live'),
      headers: _headers(),
    );
    return _decodeJson(res);
  }

  Future<Map<String, dynamic>> getPlantProfiles() async {
    final res = await _client.get(
      Uri.parse('$baseUrl/telemetry/plants'),
      headers: _headers(),
    );
    return _decodeJson(res);
  }

  Future<Map<String, dynamic>> updateZoneStage(
    String zoneId,
    String growthStage,
  ) async {
    final res = await _client.patch(
      Uri.parse('$baseUrl/telemetry/zones/$zoneId/stage'),
      headers: _headers(),
      body: jsonEncode({'growth_stage': growthStage}),
    );
    return _decodeJson(res);
  }

  Future<Map<String, dynamic>> getTelemetryHistory({
    String? zoneId,
    int limit = 120,
  }) async {
    final params = <String, String>{'limit': '$limit'};
    if (zoneId != null && zoneId.isNotEmpty) {
      params['zone_id'] = zoneId;
    }
    final uri = Uri.parse('$baseUrl/telemetry/history')
        .replace(queryParameters: params);
    final res = await _client.get(uri, headers: _headers());
    return _decodeJson(res);
  }

  Future<Map<String, dynamic>> updateActuator(
    String zoneId,
    String actuator, {
    required bool state,
    int? autoCutoffSec,
    String? mode,
    bool? isAuto,
  }) async {
    final body = <String, dynamic>{'state': state};
    if (autoCutoffSec != null) body['auto_cutoff_sec'] = autoCutoffSec;
    if (mode != null) body['mode'] = mode;
    if (isAuto != null) body['is_auto'] = isAuto;

    final res = await _client.post(
      Uri.parse('$baseUrl/telemetry/actuators/$zoneId/$actuator'),
      headers: _headers(),
      body: jsonEncode(body),
    );
    return _decodeJson(res);
  }

  Future<Map<String, dynamic>> simulateEvent(
    String event, {
    String? zoneId,
  }) async {
    final body = <String, dynamic>{'event': event};
    if (zoneId != null && zoneId.isNotEmpty) body['zone_id'] = zoneId;
    final res = await _client.post(
      Uri.parse('$baseUrl/telemetry/simulate-event'),
      headers: _headers(),
      body: jsonEncode(body),
    );
    return _decodeJson(res);
  }

  Future<Map<String, dynamic>> getAnomalies({String? zoneId}) async {
    final uri = Uri.parse('$baseUrl/telemetry/anomalies').replace(
      queryParameters:
          zoneId != null && zoneId.isNotEmpty ? {'zone_id': zoneId} : null,
    );
    final res = await _client.get(uri, headers: _headers());
    return _decodeJson(res);
  }

  Future<Map<String, dynamic>> postAnomaly({
    required String zoneId,
    required String plantId,
    required String anomalyType,
    required double confidence,
  }) async {
    final res = await _client.post(
      Uri.parse('$baseUrl/telemetry/anomalies'),
      headers: _headers(),
      body: jsonEncode({
        'zone_id': zoneId,
        'plant_id': plantId,
        'anomaly_type': anomalyType,
        'confidence': confidence,
      }),
    );
    return _decodeJson(res);
  }

  Future<Map<String, dynamic>> acknowledgeAnomaly(
    String alertId, {
    String userActionTaken = 'ACKNOWLEDGED_FROM_MOBILE',
  }) async {
    final res = await _client.patch(
      Uri.parse('$baseUrl/telemetry/anomalies/$alertId/acknowledge'),
      headers: _headers(),
      body: jsonEncode({'user_action_taken': userActionTaken}),
    );
    return _decodeJson(res);
  }

  Future<Map<String, dynamic>> sendChat({
    required String message,
    required String zoneId,
    String? conversationId,
  }) async {
    final body = <String, dynamic>{
      'message': message,
      'zone_id': zoneId,
    };
    if (conversationId != null) body['conversation_id'] = conversationId;
    final res = await _client.post(
      Uri.parse('$baseUrl/assistant/chat'),
      headers: _headers(),
      body: jsonEncode(body),
    );
    return _decodeJson(res);
  }

  Stream<Map<String, dynamic>> streamChat({
    required String message,
    required String zoneId,
    String? conversationId,
    List<String> previousSuggestions = const [],
  }) async* {
    final body = <String, dynamic>{
      'message': message,
      'zone_id': zoneId,
    };
    if (conversationId != null) body['conversation_id'] = conversationId;
    if (previousSuggestions.isNotEmpty) {
      body['previous_suggestions'] = previousSuggestions;
    }

    final request = http.Request(
      'POST',
      Uri.parse('$baseUrl/assistant/chat/stream'),
    );
    request.headers.addAll({
      ..._headers(),
      'Accept': 'text/event-stream',
    });
    request.body = jsonEncode(body);

    final streamed = await _client.send(request);
    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      final errBody = await streamed.stream.bytesToString();
      throw ApiException(streamed.statusCode, errBody);
    }

    await for (final rawLine in streamed.stream
        .transform(utf8.decoder)
        .transform(const LineSplitter())) {
      final line = rawLine.trim();
      if (!line.startsWith('data:')) continue;
      final payload = line.substring(5).trim();
      if (payload.isEmpty || payload == '[DONE]') continue;
      final decoded = jsonDecode(payload);
      if (decoded is Map<String, dynamic>) {
        yield decoded;
      }
    }
  }

  Future<List<Map<String, dynamic>>> fetchConversations() async {
    final res = await _client.get(
      Uri.parse('$baseUrl/assistant/conversations'),
      headers: _headers(),
    );
    final decoded = await _decodeJson(res);
    final items = decoded['items'];
    if (items is! List) return const [];
    return items.whereType<Map<String, dynamic>>().toList();
  }

  Future<bool> deleteConversation(String conversationId) async {
    final encodedId = Uri.encodeComponent(conversationId);
    final res = await _client.delete(
      Uri.parse('$baseUrl/assistant/conversations/$encodedId'),
      headers: _headers(),
    );
    if (res.statusCode == 404) {
      return false;
    }
    final decoded = await _decodeJson(res);
    return decoded['deleted'] == true || res.statusCode == 200;
  }

  Future<Map<String, dynamic>> fetchTreatmentPlan({
    required String diseaseLabel,
    required double confidence,
    required bool isHealthy,
    required String zoneId,
    List<Map<String, dynamic>> detections = const [],
    String language = 'fr',
  }) async {
    final res = await _client.post(
      Uri.parse('$baseUrl/assistant/treatment-plan'),
      headers: _headers(),
      body: jsonEncode({
        'disease_label': diseaseLabel,
        'confidence': confidence,
        'is_healthy': isHealthy,
        'zone_id': zoneId,
        'detections': detections,
        'language': language,
      }),
    );
    return _decodeJson(res);
  }

  Future<List<String>> fetchSuggestions({
    String? conversationId,
    String language = 'fr',
    List<Map<String, String>> messages = const [],
    List<String> previousSuggestions = const [],
  }) async {
    final res = await _client.post(
      Uri.parse('$baseUrl/assistant/suggestions'),
      headers: _headers(),
      body: jsonEncode({
        'conversation_id': ?conversationId,
        'language': language,
        'messages': messages,
        'previous_suggestions': previousSuggestions,
      }),
    );
    final decoded = await _decodeJson(res);
    final raw = decoded['suggestions'];
    if (raw is! List) return const [];
    return raw
        .map((e) => e.toString().trim())
        .where((s) => s.isNotEmpty)
        .toList();
  }
}
