import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'models.dart';
import 'api_client_stub.dart' if (dart.library.js_interop) 'api_client_web.dart';

class ApiException implements Exception {
  const ApiException(this.message, [this.statusCode]);
  final String message;
  final int? statusCode;
  @override String toString() => message;
}

class _ReadSnapshot {
  const _ReadSnapshot(this.json, this.savedAt);
  final String json;
  final DateTime savedAt;
}

class PacusApi {
  PacusApi({http.Client? client}) : _client = client ?? createPacusClient(cookieMode);
  static const cookieMode = bool.fromEnvironment('PACUS_COOKIE_SESSIONS');
  static const baseUrl = String.fromEnvironment('PACUS_API_BASE_URL', defaultValue: 'https://pacus-pacus-api.fly.dev/api/v1');
  static const _tokenKey = 'pacus.auth.token', _roleKey = 'pacus.auth.role', _userIdKey = 'pacus.auth.userId', _nameKey = 'pacus.auth.name';
  static const _routineCacheKey = 'pacus.today.cache.v1';
  static const _draftKey = 'pacus.today.drafts.v1';
  Future<void> _draftTail = Future<void>.value();
  int _draftGeneration = 0;
  final http.Client _client;
  String? _boundToken;
  bool _sessionClosed = false;
  void Function()? onSessionInvalidated;
  final _inflightGets = <String, Future<http.Response>>{};
  final _snapshots = <String, _ReadSnapshot>{};
  int _cacheGeneration = 0;
  static const _snapshotTtl = Duration(seconds: 45);
  static const _maxSnapshotEntries = 16;
  static const _maxSnapshotBytes = 128 * 1024;

  bool _snapshotAllowed(String path) =>
      path == '/pacus/me' || path == '/store/items' ||
      path == '/store/items/all' || path == '/history?page=1&pageSize=20';

  void _invalidateReads() {
    _cacheGeneration++;
    _snapshots.clear();
    _inflightGets.clear();
  }

  // Read-only previews: no disk storage, no cached balances, chat, tokens,
  // pending redemptions or mutation responses. Always revalidate on screen entry.
  Future<dynamic> readSnapshot(String path) async {
    if (!_snapshotAllowed(path)) return null;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final token = prefs.getString(_tokenKey);
      if (_sessionClosed || token == null || token.isEmpty || (_boundToken != null && token != _boundToken)) return null;
      final key = '$token|$path';
      final entry = _snapshots[key];
      if (entry == null) return null;
      if (DateTime.now().difference(entry.savedAt) >= _snapshotTtl) {
        _snapshots.remove(key);
        return null;
      }
      return jsonDecode(entry.json);
    } catch (_) {
      return null;
    }
  }

  void _saveSnapshot(String path, String token, String json) {
    if (!_snapshotAllowed(path) || json.length > _maxSnapshotBytes) return;
    final key = '$token|$path';
    _snapshots.remove(key);
    if (_snapshots.length >= _maxSnapshotEntries) {
      _snapshots.remove(_snapshots.keys.first);
    }
    _snapshots[key] = _ReadSnapshot(json, DateTime.now());
  }
  Future<void> _routineTail = Future<void>.value();

  // Serialize routine work across HomeScreen instances (including tab changes).
  Future<T> runRoutineAction<T>(Future<T> Function() action) {
    final result = _routineTail.then((_) => action());
    _routineTail = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }

  Future<AuthSession?> restoreSession() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final token = prefs.getString(_tokenKey);
    if (token == null || token.isEmpty) return null;
    if (token.startsWith('cookie:') != cookieMode) {
      _boundToken = token;
      _sessionClosed = false;
      await logout();
      return null;
    }
    _boundToken = token;
    _sessionClosed = false;
    return AuthSession(token: token, userId: prefs.getString(_userIdKey) ?? '', role: prefs.getString(_roleKey) ?? '', name: prefs.getString(_nameKey) ?? '');
  }

  Future<AuthSession> loginAdult(String email, String password) async {
    final session = AuthSession.fromJson(await request('/auth/adult/login', method: 'POST', body: {'email': email.trim(), 'password': password}, authenticated: false));
    await _establishSession(session); return session;
  }

  Future<AuthSession> loginChild(String userId, String pin) async {
    final session = AuthSession.fromJson(await request('/auth/child/login', method: 'POST', body: {'userId': userId.trim(), 'pin': pin.trim()}, authenticated: false));
    await _establishSession(session); return session;
  }

  Future<void> _establishSession(AuthSession session) async {
    if (session.token.isEmpty || session.token.startsWith('cookie:') != cookieMode) {
      throw const ApiException('Modo de autenticação incompatível. Atualize o aplicativo.');
    }
    await _persistSession(session);
    if (cookieMode) {
      try {
        await request('/auth/session');
      } catch (_) {
        await logout();
        throw const ApiException('Não foi possível confirmar a sessão segura do navegador. Tente entrar novamente.');
      }
    }
  }

  Future<bool> signOut() async {
    var confirmed = true;
    if (cookieMode && !_sessionClosed && _boundToken != null) {
      try {
        await request('/auth/logout', method: 'POST').timeout(const Duration(seconds: 12));
      } on ApiException catch (e) {
        confirmed = e.statusCode == 401;
      } catch (_) {
        confirmed = false;
      }
    }
    await logout();
    return confirmed;
  }

  Future<void> revokeAllSessions() async {
    await request('/auth/revoke-sessions', method: 'POST');
  }

  Future<void> logout() async {
    _invalidateReads();
    _draftGeneration++;
    await _draftTail;
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final bound = _boundToken;
    final wasClosed = _sessionClosed;
    _boundToken = null;
    _sessionClosed = true;
    if (!wasClosed && (bound == null || prefs.getString(_tokenKey) == bound)) {
      for (final key in [_tokenKey, _roleKey, _userIdKey, _nameKey, _routineCacheKey, _draftKey]) {
        await prefs.remove(key);
      }
    }
  }

  void _invalidateBoundSession() {
    _invalidateReads();
    _draftGeneration++;
    _boundToken = null;
    _sessionClosed = true;
    onSessionInvalidated?.call();
  }

  static String _localDate() => DateTime.now().toIso8601String().split('T').first;

  bool _sameDraftSession(SharedPreferences prefs, AuthSession session) =>
      session.userId.isNotEmpty && prefs.getString(_tokenKey) == session.token &&
      prefs.getString(_userIdKey) == session.userId &&
      prefs.getString(_roleKey) == session.role;

  // Drafts are suggestions awaiting explicit confirmation, not server writes.
  // They contain only task identifiers and desired/base values, never points
  // ledger entries, notes, credentials or authorization to replay a request.
  Future<List<Map<String, dynamic>>> readTaskDrafts(
      AuthSession session, DailyRoutine routine) async {
    try {
      await _draftTail;
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      if (!_sameDraftSession(prefs, session) ||
          routine.date != _localDate() || routine.id.isEmpty) return [];
      final raw = prefs.getString(_draftKey);
      if (raw == null) return [];
      final data = jsonDecode(raw);
      if (data is! Map || data['userId'] != session.userId ||
          data['role'] != session.role || data['day'] != routine.date ||
          data['routineId'] != routine.id || data['drafts'] is! List) return [];
      return (data['drafts'] as List).take(64).whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .where((e) => e['taskId'] is String && e['baseStatus'] is String &&
              e['basePoints'] is int &&
              (e['baseOption'] == null || e['baseOption'] is String) &&
              ((e['done'] is bool && e['option'] == null) ||
               (e['done'] == null && e['option'] is String)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<bool> saveTaskDrafts(AuthSession session, DailyRoutine routine,
      List<Map<String, dynamic>> drafts) {
    final generation = _draftGeneration;
    final result = _draftTail.then((_) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.reload();
        if (generation != _draftGeneration || !_sameDraftSession(prefs, session) ||
            routine.date != _localDate() || routine.id.isEmpty ||
            drafts.length > 64) return false;
        if (drafts.isEmpty) return await prefs.remove(_draftKey);
        final encoded = jsonEncode({
          'userId': session.userId, 'role': session.role,
          'day': routine.date, 'routineId': routine.id,
          'drafts': drafts,
        });
        if (encoded.length > 32 * 1024) return false;
        return await prefs.setString(_draftKey, encoded);
      } catch (_) {
        return false;
      }
    });
    _draftTail = result.then<void>((_) {});
    return result;
  }

  // Only the latest confirmed routine, for the current session and local day.
  // No credentials, chat, history, ledger or pending writes in this cache.
  Future<DailyRoutine?> readCachedToday(AuthSession session) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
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
      await prefs.reload();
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

  // Explicit offline reconciliation: never retry a conflict without a fresh
  // comparison of the server state and another user confirmation.
  Future<DailyRoutine> applyTaskDraft(String taskId, {required String expectedToken,
      bool? done, String? option}) {
    if ((done == null) == (option == null)) {
      throw const ApiException('Rascunho inválido.');
    }
    if (done != null) {
      return _taskMutation('/daily-tasks/$taskId/${done ? 'complete' : 'reopen'}',
          method: 'POST', expectedToken: expectedToken, maxConflictRetries: 0);
    }
    return _taskMutation('/daily-tasks/$taskId/option', method: 'PUT',
        body: {'selectedOption': option}, expectedToken: expectedToken,
        maxConflictRetries: 0);
  }

  // Retry only explicit version conflicts. Do not replay ambiguous network
  // failures: the server may already have committed the task and its points.
  Future<DailyRoutine> _taskMutation(String path, {
    required String method, Object? body, String? expectedToken,
    int maxConflictRetries = 2,
  }) async {
    for (var attempt = 0; ; attempt++) {
      try {
        final raw = await request(path, method: method,
            body: body, expectedToken: expectedToken);
        final routine = DailyRoutine.fromJson(raw);
        if (expectedToken != null) await _cacheConfirmed(raw, expectedToken);
        return routine;
      } on ApiException catch (e) {
        if (e.statusCode != 409 || attempt >= maxConflictRetries) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 150 * (attempt + 1)));
      }
    }
  }

  Future<dynamic> request(String path, {String method = 'GET', Object? body, bool authenticated = true, String? expectedToken}) async {
    final prefs = await SharedPreferences.getInstance();
    if (authenticated) await prefs.reload();
    final token = authenticated ? prefs.getString(_tokenKey) : null;
    if (authenticated && (_sessionClosed || (_boundToken != null && token != _boundToken))) {
      if (!_sessionClosed) _invalidateBoundSession();
      throw const ApiException('A sessão mudou. Entre novamente.', 401);
    }
    if (expectedToken != null && token != expectedToken) {
      throw const ApiException('A sessão mudou. Entre novamente.');
    }
    final headers = <String, String>{
      if (method != 'GET' || body != null) 'Content-Type': 'application/json',
      if (cookieMode) 'X-Pacus-Client': 'web-cookie-v1',
      if (cookieMode && token != null && token.isNotEmpty) 'X-Pacus-Session': token,
      if (!cookieMode && token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
    final uri = Uri.parse('$baseUrl$path');
    final encoded = body == null ? null : jsonEncode(body);
    final writing = method != 'GET';
    if (writing) _invalidateReads();
    final generation = _cacheGeneration;
    late http.Response response;
    try {
    switch (method) {
      case 'POST': response = await _client.post(uri, headers: headers, body: encoded); break;
      case 'PUT': response = await _client.put(uri, headers: headers, body: encoded); break;
      case 'DELETE': response = await _client.delete(uri, headers: headers, body: encoded); break;
      default: response = await _getResponse(uri, headers, token, path);
    }
    } finally {
      if (writing) _invalidateReads();
    }
    if (authenticated) await prefs.reload();
    if (authenticated && (_sessionClosed || prefs.getString(_tokenKey) != token)) {
      if (!_sessionClosed && _boundToken == token) _invalidateBoundSession();
      throw const ApiException('A sessão mudou. Entre novamente.', 401);
    }
    if (response.statusCode == 401 && authenticated && prefs.getString(_tokenKey) == token) {
      await logout();
      onSessionInvalidated?.call();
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
    final json = utf8.decode(response.bodyBytes);
    final decoded = jsonDecode(json);
    if (!writing && authenticated && token != null && token.isNotEmpty &&
        generation == _cacheGeneration && prefs.getString(_tokenKey) == token) {
      _saveSnapshot(path, token, json);
    }
    return decoded;
  }

  // Share concurrent read-only requests, not writes or routine reads (which
  // can close a day). No response is retained after the request completes.
  Future<http.Response> _getResponse(Uri uri, Map<String, String> headers,
      String? token, String path) async {
    final safe = path == '/chat/unread-count' || path == '/store/redemptions/pending' ||
        path == '/points' || path == '/store/items' || path == '/store/items/all' ||
        path == '/chat/messages' || _snapshotAllowed(path);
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
    _invalidateReads();
    _draftGeneration++;
    await _draftTail;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_routineCacheKey);
    await prefs.remove(_draftKey);
    await prefs.setString(_tokenKey, session.token); await prefs.setString(_roleKey, session.role);
    await prefs.setString(_userIdKey, session.userId); await prefs.setString(_nameKey, session.name);
    _boundToken = session.token;
    _sessionClosed = false;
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

  void dispose() {
    _invalidateReads();
    _draftGeneration++;
    _client.close();
  }
}
