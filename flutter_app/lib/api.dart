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
  static const _routineCacheKey = 'pacus.today.cache.v1';
  final http.Client _client;
  final _inflightGets = <String, Future<http.Response>>{};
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
    _inflightGets.clear();
    final prefs = await SharedPreferences.getInstance();
    for (final key in [_tokenKey, _roleKey, _userIdKey, _nameKey, _routineCacheKey]) { await prefs.remove(key); }
  }

  static String _localDate() => DateTime.now().toIso8601String().split('T').first;

  // Only the latest confirmed routine, for the current session and local day.
  // No credentials, chat, history, ledger or pending writes in this cache.
  Future<DailyRoutine?> readCachedToday(AuthSession session) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (session.userId.isEmpty || prefs.getString(_tokenKey) != session.token ||
          prefs.getString(_userIdKey) != session.userId) return null;
      final encoded = prefs.getString(_routineCacheKey);
      if (encoded == null) return null;
      final entry = jsonDecode(encoded) as Map<String, dynamic>;
      if (entry['userId'] != session.userId || entry['role'] != session.role ||
          entry['day'] != _localDate()) {
        await prefs.remove(_routineCacheKey);
        return null;
      }
      final routine = DailyRoutine.fromJson(entry['routine'] as Map<String, dynamic>);
      if (routine.id.isEmpty || routine.date != _localDate()) return null;
      return routine;
    } catch (_) {
      // Browser storage may be blocked or corrupted. Network remains usable.
      return null;
    }
  }

  Future<void> _cacheConfirmed(dynamic raw, String expectedToken) async {
    try {
      if (raw is! Map<String, dynamic> || raw['date'] != _localDate() ||
          raw['id'] == null || raw['tasks'] is! List) return;
      final prefs = await SharedPreferences.getInstance();
      final userId = prefs.getString(_userIdKey);
      final role = prefs.getString(_roleKey);
      if (prefs.getString(_tokenKey) != expectedToken ||
          userId == null || userId.isEmpty || role == null) return;

      // A read-only projection: do not persist skip notes, audit fields,
      // rewards, timer sessions or unrelated personal information.
      const taskFields = {
        'id', 'title', 'period', 'type', 'status', 'points', 'order',
        'description', 'minimumGoalLabel', 'deletedAt', 'options',
        'selectedOption', 'createdByMember', 'planCue',
      };
      final tasks = (raw['tasks'] as List).whereType<Map<String, dynamic>>()
          .where((task) => task['deletedAt'] == null)
          .map((task) => Map<String, dynamic>.fromEntries(
              task.entries.where((entry) => taskFields.contains(entry.key))))
          .toList();
      await prefs.setString(_routineCacheKey, jsonEncode({
        'userId': userId, 'role': role, 'day': _localDate(),
        'routine': {
          'id': raw['id'], 'familyId': raw['familyId'], 'date': raw['date'],
          'tomorrowPlanConfirmedAt': raw['tomorrowPlanConfirmedAt'],
          'tasks': tasks,
        },
      }));
    } catch (_) {
      // A cache write failure must not turn a successful API write into a failure.
    }
  }

  Future<dynamic> _readToday({String? expectedToken}) async {
    try { return await request('/daily-routines/today', expectedToken: expectedToken); }
    on ApiException catch (e) {
      if (e.statusCode != 409) rethrow;
      return request('/daily-routines/today', expectedToken: expectedToken);
    }
  }

  Future<DailyRoutine> getToday() async => DailyRoutine.fromJson(await _readToday());

  // Called only by the serialized HomeScreen flow. Badge polling does not
  // write the cache, so its older responses cannot overwrite a saved routine.
  Future<DailyRoutine> getTodayForHome({required String expectedToken}) async {
    final raw = await _readToday(expectedToken: expectedToken)
        .timeout(const Duration(seconds: 45));
    final routine = DailyRoutine.fromJson(raw);
    await _cacheConfirmed(raw, expectedToken);
    return routine;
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
        final raw = await request(path, method: method,
            body: body, expectedToken: expectedToken);
        final routine = DailyRoutine.fromJson(raw);
        if (expectedToken != null) await _cacheConfirmed(raw, expectedToken);
        return routine;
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
    final headers = <String, String>{
      if (method != 'GET' || body != null) 'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
    final uri = Uri.parse('$baseUrl$path');
    final encoded = body == null ? null : jsonEncode(body);
    if (method != 'GET') _inflightGets.clear();
    late http.Response response;
    switch (method) {
      case 'POST': response = await _client.post(uri, headers: headers, body: encoded); break;
      case 'PUT': response = await _client.put(uri, headers: headers, body: encoded); break;
      case 'DELETE': response = await _client.delete(uri, headers: headers, body: encoded); break;
      default: response = await _getResponse(uri, headers, token, path);
    }
    if (response.statusCode == 401 && authenticated && prefs.getString(_tokenKey) == token) {
      await logout();
    }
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

  // Share concurrent read-only requests, not writes or routine reads (which
  // can close a day). No response is retained after the request completes.
  Future<http.Response> _getResponse(Uri uri, Map<String, String> headers,
      String? token, String path) async {
    final safe = path == '/chat/unread-count' || path == '/store/redemptions/pending' ||
        path == '/points' || path == '/store/items' || path == '/store/items/all' ||
        path == '/chat/messages';
    if (!safe) return _client.get(uri, headers: headers).timeout(const Duration(seconds: 45));
    final key = '${token ?? ''}|$path';
    final existing = _inflightGets[key];
    if (existing != null) return existing;
    final pending = _client.get(uri, headers: headers).timeout(const Duration(seconds: 45));
    _inflightGets[key] = pending;
    try {
      return await pending;
    } finally {
      if (identical(_inflightGets[key], pending)) _inflightGets.remove(key);
    }
  }

  Future<void> _persistSession(AuthSession session) async {
    _inflightGets.clear();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_routineCacheKey);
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
