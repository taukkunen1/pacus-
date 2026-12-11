import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'models.dart';

class ApiException implements Exception {
  const ApiException(this.message, [this.statusCode]);
  final String message;
  final int? statusCode;
  @override String toString() => message;
}

class PacusApi {
  PacusApi({http.Client? client}) : _client = client ?? http.Client();
  static const baseUrl = String.fromEnvironment('PACUS_API_BASE_URL', defaultValue: 'https://pacus-pacus-api.fly.dev/api/v1');
  static const _tokenKey = 'pacus.auth.token', _roleKey = 'pacus.auth.role', _userIdKey = 'pacus.auth.userId', _nameKey = 'pacus.auth.name';
  final http.Client _client;
  Future<void> _routineTail = Future<void>.value();

  // Serialize routine work across HomeScreen instances (including tab changes).
  Future<T> runRoutineAction<T>(Future<T> Function() action) {
    final result = _routineTail.then((_) => action());
    _routineTail = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }

  Future<AuthSession?> restoreSession() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString(_tokenKey);
    if (token == null || token.isEmpty) return null;
    return AuthSession(token: token, userId: prefs.getString(_userIdKey) ?? '', role: prefs.getString(_roleKey) ?? '', name: prefs.getString(_nameKey) ?? '');
  }

  Future<AuthSession> loginAdult(String email, String password) async {
    final session = AuthSession.fromJson(await request('/auth/adult/login', method: 'POST', body: {'email': email.trim(), 'password': password}, authenticated: false));
    await _persistSession(session); return session;
  }

  Future<AuthSession> loginChild(String userId, String pin) async {
    final session = AuthSession.fromJson(await request('/auth/child/login', method: 'POST', body: {'userId': userId.trim(), 'pin': pin.trim()}, authenticated: false));
    await _persistSession(session); return session;
  }

  Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    for (final key in [_tokenKey, _roleKey, _userIdKey, _nameKey]) { await prefs.remove(key); }
  }

  Future<DailyRoutine> getToday() async {
    try { return DailyRoutine.fromJson(await request('/daily-routines/today')); }
    on ApiException catch (e) {
      if (e.statusCode != 409) rethrow;
      return DailyRoutine.fromJson(await request('/daily-routines/today'));
    }
  }

  Future<DailyRoutine> completeTask(String taskId, {String? expectedToken}) =>
      _taskMutation('/daily-tasks/$taskId/complete', method: 'POST', expectedToken: expectedToken);
  Future<DailyRoutine> reopenTask(String taskId, {String? expectedToken}) =>
      _taskMutation('/daily-tasks/$taskId/reopen', method: 'POST', expectedToken: expectedToken);
  Future<DailyRoutine> selectTaskOption(String taskId, String option, {String? expectedToken}) =>
      _taskMutation('/daily-tasks/$taskId/option', method: 'PUT',
          body: {'selectedOption': option}, expectedToken: expectedToken);

  // Retry only explicit version conflicts. Do not replay ambiguous network
  // failures: the server may already have committed the task and its points.
  Future<DailyRoutine> _taskMutation(String path, {
    required String method, Object? body, String? expectedToken,
  }) async {
    for (var attempt = 0; ; attempt++) {
      try {
        return DailyRoutine.fromJson(await request(path, method: method,
            body: body, expectedToken: expectedToken));
      } on ApiException catch (e) {
        if (e.statusCode != 409 || attempt >= 2) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 150 * (attempt + 1)));
      }
    }
  }

  Future<dynamic> request(String path, {String method = 'GET', Object? body, bool authenticated = true, String? expectedToken}) async {
    final prefs = await SharedPreferences.getInstance();
    final token = authenticated ? prefs.getString(_tokenKey) : null;
    if (expectedToken != null && token != expectedToken) {
      throw const ApiException('A sessão mudou. Entre novamente.');
    }
    final headers = <String, String>{'Content-Type': 'application/json', if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token'};
    final uri = Uri.parse('$baseUrl$path');
    final encoded = body == null ? null : jsonEncode(body);
    late http.Response response;
    switch (method) {
      case 'POST': response = await _client.post(uri, headers: headers, body: encoded); break;
      case 'PUT': response = await _client.put(uri, headers: headers, body: encoded); break;
      case 'DELETE': response = await _client.delete(uri, headers: headers, body: encoded); break;
      default: response = await _client.get(uri, headers: headers);
    }
    if (response.statusCode == 401 && authenticated) await logout();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      var message = 'Erro na API (${response.statusCode})';
      try {
        final parsed = jsonDecode(utf8.decode(response.bodyBytes));
        if (parsed is Map && parsed['error'] != null) message = parsed['error'].toString();
      } catch (_) {}
      throw ApiException(message, response.statusCode);
    }
    if (response.statusCode == 204 || response.bodyBytes.isEmpty) return <String, dynamic>{};
    return jsonDecode(utf8.decode(response.bodyBytes));
  }

  Future<void> _persistSession(AuthSession session) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_tokenKey, session.token); await prefs.setString(_roleKey, session.role);
    await prefs.setString(_userIdKey, session.userId); await prefs.setString(_nameKey, session.name);
  }

  Future<Map<String, dynamic>> getMap(String path) async =>
      Map<String, dynamic>.from(await request(path) as Map);

  Future<List<dynamic>> getList(String path) async =>
      List<dynamic>.from(await request(path) as List);

  Future<Map<String, dynamic>> postMap(String path, Map<String, dynamic> body) async =>
      Map<String, dynamic>.from(await request(path, method: 'POST', body: body) as Map);

  Future<Map<String, dynamic>> putMap(String path, Map<String, dynamic> body) async =>
      Map<String, dynamic>.from(await request(path, method: 'PUT', body: body) as Map);

  Future<void> delete(String path) async {
    await request(path, method: 'DELETE');
  }

  void dispose() => _client.close();
}
