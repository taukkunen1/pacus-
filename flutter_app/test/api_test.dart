import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pacus_flutter/api.dart';
import 'package:pacus_flutter/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('request envia Bearer token quando autenticado', () async {
    SharedPreferences.setMockInitialValues({
      'pacus.auth.token': 'jwt-teste',
      'pacus.auth.role': 'Adult',
      'pacus.auth.userId': 'u1',
      'pacus.auth.name': 'Responsável Exemplo',
    });

    late http.Request captured;
    final api = PacusApi(
      client: MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({'ok': true}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );

    final result = await api.getMap('/health');

    expect(result['ok'], isTrue);
    expect(captured.headers['Authorization'], 'Bearer jwt-teste');
    api.dispose();
  });

  test('request publico nao envia Authorization', () async {
    late http.Request captured;
    final api = PacusApi(
      client: MockClient((request) async {
        captured = request;
        return http.Response('{}', 200);
      }),
    );

    await api.request('/publico', authenticated: false);

    expect(captured.headers.containsKey('Authorization'), isFalse);
    api.dispose();
  });

  test('erro da API usa mensagem do campo error', () async {
    final api = PacusApi(
      client: MockClient((request) async => http.Response(
            jsonEncode({'error': 'Mensagem de teste'}),
            400,
            headers: {'content-type': 'application/json'},
          )),
    );

    await expectLater(
      api.request('/falha'),
      throwsA(
        isA<ApiException>()
            .having((e) => e.message, 'message', 'Mensagem de teste')
            .having((e) => e.statusCode, 'statusCode', 400),
      ),
    );
    api.dispose();
  });

  test('401 limpa sessao persistida', () async {
    SharedPreferences.setMockInitialValues({
      'pacus.auth.token': 'token-expirado',
      'pacus.auth.role': 'Child',
      'pacus.auth.userId': 'u2',
      'pacus.auth.name': 'Membro Exemplo',
    });

    final api = PacusApi(
      client: MockClient((request) async => http.Response(
            jsonEncode({'error': 'Nao autorizado'}),
            401,
            headers: {'content-type': 'application/json'},
          )),
    );

    try {
      await api.request('/privado');
    } on ApiException {
      // esperado
    }

    expect(await api.restoreSession(), isNull);
    api.dispose();
  });

  test('conclusao usa resposta sem GET adicional', () async {
    final methods = <String>[];
    final api = PacusApi(client: MockClient((request) async {
      methods.add(request.method);
      return http.Response(jsonEncode({'id': 'r1',
        'tasks': [{'id': 't1', 'status': 'done'}]}), 200);
    }));
    final result = await api.completeTask('t1');
    expect(result.doneTasks, 1);
    expect(methods, ['POST']);
    api.dispose();
  });

  test('conflito 409 e repetido, falha 503 nao e repetida', () async {
    var calls = 0;
    final api = PacusApi(client: MockClient((request) async {
      calls++;
      return http.Response('{}', calls == 1 ? 409 : 503);
    }));
    await expectLater(api.completeTask('t1'),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 503)));
    expect(calls, 2);
    api.dispose();
  });

  test('opcao usa resposta e respeita sessao original', () async {
    SharedPreferences.setMockInitialValues({'pacus.auth.token': 'current'});
    var calls = 0;
    final api = PacusApi(client: MockClient((request) async {
      calls++;
      expect(request.method, 'PUT');
      expect(jsonDecode(request.body), {'selectedOption': 'A'});
      return http.Response(jsonEncode({'id': 'r1',
        'tasks': [{'id': 't1', 'selectedOption': 'A'}]}), 200);
    }));
    await expectLater(api.selectTaskOption('t1', 'A', expectedToken: 'old'),
        throwsA(isA<ApiException>()));
    expect(calls, 0);
    final result = await api.selectTaskOption('t1', 'A', expectedToken: 'current');
    expect(result.tasks.single.selectedOption, 'A');
    expect(calls, 1);
    api.dispose();
  });

  test('fila serializa acoes e continua apos falha', () async {
    final api = PacusApi();
    final gate = Completer<void>();
    final events = <String>[];
    final first = api.runRoutineAction(() async {
      events.add('first');
      await gate.future;
      throw StateError('test');
    });
    final second = api.runRoutineAction(() async {
      events.add('second');
      return 2;
    });
    final failed = expectLater(first, throwsStateError);
    await Future<void>.delayed(Duration.zero);
    expect(events, ['first']);
    gate.complete();
    await failed;
    expect(await second, 2);
    expect(events, ['first', 'second']);
    api.dispose();
  });

  test('projecao local conserva rotina e campos da tarefa', () async {
    final api = PacusApi(client: MockClient((_) async => http.Response(jsonEncode({
      'id': 'r1', 'gameTimerMinutes': 45,
      'tasks': [{'id': 't1', 'status': 'pending', 'points': 3,
        'options': ['A', 'B'], 'selectedOption': 'A', 'supportSteps': ['passo']}],
    }), 200)));
    final original = await api.getToday();
    final task = original.tasks.single.withLocalSelection(done: true, option: 'B');
    final projected = original.withTasks([task]);
    expect(original.doneTasks, 0);
    expect(original.tasks.single.selectedOption, 'A');
    expect(projected.doneTasks, 1);
    expect(task.selectedOption, 'B');
    expect(task.points, 3);
    expect(task.supportSteps, ['passo']);
    expect(projected.gameTimerMinutes, 45);
    api.dispose();
  });

  test('cache persiste rotina confirmada e atualiza apos marcacao', () async {
    final day = DateTime.now().toIso8601String().split('T').first;
    SharedPreferences.setMockInitialValues({
      'pacus.auth.token': 'token-cache',
      'pacus.auth.userId': 'u1',
      'pacus.auth.role': 'Child',
    });
    var calls = 0;
    final api = PacusApi(client: MockClient((request) async {
      calls++;
      return http.Response(jsonEncode({
        'id': 'r1', 'familyId': 'f1', 'date': day,
        'tasks': [{'id': 't1', 'title': 'Banho',
          'status': request.method == 'POST' ? 'done' : 'pending',
          'skipReasonNote': 'private note'}],
      }), 200);
    }));
    final session = (await api.restoreSession())!;
    expect(await api.readCachedToday(session), isNull);
    await api.getTodayForHome(expectedToken: session.token);
    final otherApi = PacusApi(client: MockClient((_) async {
      fail('Cache nao deve acessar rede');
    }));
    expect((await otherApi.readCachedToday(session))!.doneTasks, 0);
    await api.completeTask('t1', expectedToken: session.token);
    expect((await otherApi.readCachedToday(session))!.doneTasks, 1);
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('pacus.today.cache.v1')!;
    expect(raw, isNot(contains('private note')));
    expect(raw, isNot(contains('token-cache')));
    expect(calls, 2);
    await api.logout();
    expect(await otherApi.readCachedToday(session), isNull);
    expect(prefs.containsKey('pacus.today.cache.v1'), isFalse);
    api.dispose();
    otherApi.dispose();
  });

  test('cache rejeita outra conta, dia anterior e JSON invalido', () async {
    final day = DateTime.now().toIso8601String().split('T').first;
    SharedPreferences.setMockInitialValues({
      'pacus.auth.token': 'token',
      'pacus.auth.userId': 'u1',
      'pacus.auth.role': 'Adult',
      'pacus.today.cache.v1': jsonEncode({
        'userId': 'u2', 'role': 'Adult', 'day': day,
        'routine': {'id': 'r1', 'date': day, 'tasks': []},
      }),
    });
    final api = PacusApi();
    final session = (await api.restoreSession())!;
    expect(await api.readCachedToday(session), isNull);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('pacus.today.cache.v1', jsonEncode({
      'userId': 'u1', 'role': 'Adult', 'day': '2000-01-01',
      'routine': {'id': 'r1', 'date': '2000-01-01', 'tasks': []},
    }));
    expect(await api.readCachedToday(session), isNull);
    await prefs.setString('pacus.today.cache.v1', 'invalid');
    expect(await api.readCachedToday(session), isNull);
    api.dispose();
  });

  test('leituras simultaneas seguras compartilham uma requisicao', () async {
    final started = Completer<void>();
    final response = Completer<http.Response>();
    var calls = 0;
    final api = PacusApi(client: MockClient((request) async {
      calls++;
      if (!started.isCompleted) started.complete();
      return response.future;
    }));
    final first = api.getMap('/chat/unread-count');
    await started.future;
    final second = api.getMap('/chat/unread-count');
    await Future<void>.delayed(Duration.zero);
    expect(calls, 1);
    response.complete(http.Response('{"unreadCount":2}', 200));
    expect((await first)['unreadCount'], 2);
    expect((await second)['unreadCount'], 2);
    await api.getMap('/chat/unread-count');
    expect(calls, 2);
    api.dispose();
  });

  test('leituras de rotina nao sao deduplicadas', () async {
    final response = Completer<http.Response>();
    var calls = 0;
    final api = PacusApi(client: MockClient((_) async {
      calls++;
      return response.future;
    }));
    final first = api.getToday();
    final second = api.getToday();
    await Future<void>.delayed(Duration.zero);
    expect(calls, 2);
    response.complete(http.Response('{"id":"r1","tasks":[]}', 200));
    await Future.wait([first, second]);
    api.dispose();
  });
  test('read previews are copied, session isolated and invalidated by writes', () async {
    SharedPreferences.setMockInitialValues({
      'pacus.auth.token': 'a', 'pacus.auth.userId': 'u1', 'pacus.auth.role': 'Child',
    });
    final api = PacusApi(client: MockClient((request) async {
      return http.Response(request.url.path.endsWith('/points')
          ? '{"balance":10}' : '{"name":"Pacus"}', 200);
    }));
    await api.getMap('/pacus/me');
    final snapshot = await api.readSnapshot('/pacus/me') as Map;
    expect(snapshot['name'], 'Pacus');
    snapshot['name'] = 'alterado';
    expect((await api.readSnapshot('/pacus/me') as Map)['name'], 'Pacus');
    await api.getMap('/points');
    expect(await api.readSnapshot('/points'), isNull);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('pacus.auth.token', 'b');
    expect(await api.readSnapshot('/pacus/me'), isNull);
    await prefs.setString('pacus.auth.token', 'a');
    await api.postMap('/example', {});
    expect(await api.readSnapshot('/pacus/me'), isNull);
    await api.getMap('/pacus/me');
    await api.logout();
    expect(await api.readSnapshot('/pacus/me'), isNull);
    api.dispose();
  });

  test('a read started before a write cannot repopulate the preview cache', () async {
    SharedPreferences.setMockInitialValues({'pacus.auth.token':'a'});
    final started = Completer<void>();
    final delayed = Completer<http.Response>();
    final api = PacusApi(client: MockClient((request) async {
      if (request.method == 'GET') {
        started.complete();
        return delayed.future;
      }
      return http.Response('{}', 200);
    }));
    final read = api.getMap('/pacus/me');
    await started.future;
    await api.putMap('/pacus/me/state', {});
    delayed.complete(http.Response('{"name":"old"}', 200));
    await read;
    expect(await api.readSnapshot('/pacus/me'), isNull);
    api.dispose();
  });

  test('offline drafts persist without network and are limited to account and day', () async {
    SharedPreferences.setMockInitialValues({
      'pacus.auth.token':'a', 'pacus.auth.userId':'u1', 'pacus.auth.role':'Child',
    });
    final api = PacusApi(client: MockClient((_) async {
      fail('Drafts must not access the server');
    }));
    final session = (await api.restoreSession())!;
    final routine = DailyRoutine.fromJson({
      'id':'r1', 'date':DateTime.now().toIso8601String().split('T').first,
      'tasks':[],
    });
    final drafts = <Map<String, dynamic>>[
      {'taskId':'t1','done':true,'baseStatus':'pending','basePoints':5},
    ];
    expect(await api.saveTaskDrafts(session, routine, drafts), isTrue);
    final second = PacusApi();
    expect(await second.readTaskDrafts(session, routine), drafts);
    final old = DailyRoutine.fromJson({'id':'r1','date':'2000-01-01','tasks':[]});
    expect(await second.readTaskDrafts(session, old), isEmpty);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('pacus.today.drafts.v1'), isNot(contains('"token"')));
    await api.logout();
    expect(await second.readTaskDrafts(session, routine), isEmpty);
    expect(prefs.containsKey('pacus.today.drafts.v1'), isFalse);
    api.dispose();
    second.dispose();
  });

  test('revoked session clears local state and notifies the app', () async {
    SharedPreferences.setMockInitialValues({'pacus.auth.token':'old'});
    var notified = 0;
    final api = PacusApi(client: MockClient((_) async => http.Response('{}', 401)));
    await api.restoreSession();
    api.onSessionInvalidated = () => notified++;
    await expectLater(api.getMap('/points'), throwsA(isA<ApiException>()));
    expect(notified, 1);
    expect(await api.restoreSession(), isNull);
    api.dispose();
  });

  test('another tab changing account cannot expose its data in the old app', () async {
    SharedPreferences.setMockInitialValues({'pacus.auth.token':'old'});
    var calls = 0;
    var notified = 0;
    final api = PacusApi(client: MockClient((_) async {
      calls++;
      return http.Response('{}', 200);
    }));
    await api.restoreSession();
    api.onSessionInvalidated = () => notified++;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('pacus.auth.token', 'new');
    await expectLater(api.getMap('/points'), throwsA(isA<ApiException>()));
    expect(calls, 0);
    expect(notified, 1);
    await api.logout();
    expect(prefs.getString('pacus.auth.token'), 'new');
    api.dispose();
  });

}
