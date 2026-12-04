import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rent_mark/services/auth_api_service.dart';
import 'package:rent_mark/services/session_store.dart';
import 'package:rent_mark/state/auth_state.dart';

class _Store implements SessionStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String token) async => value = token;
  @override
  Future<void> clear() async => value = null;
}

Map<String, Object> _session(String token, {int expiresIn = 3600}) => {
  'access_token': token,
  'refresh_token': 'refresh-$token',
  'expires_in': expiresIn,
  'user': {
    'id': 'user-1',
    'name': 'Member',
    'email': 'member@example.com',
    'community': 'Digos',
    'role': 'renter',
    'avatar_url': 'https://example.com/photo.png',
  },
};

Future<void> _reply(
  HttpRequest request,
  Object body, {
  int status = 200,
}) async {
  request.response.statusCode = status;
  request.response.headers.contentType = ContentType.json;
  request.response.write(jsonEncode(body));
  await request.response.close();
}

void main() {
  late HttpServer server;
  late _Store store;
  late AuthApiService api;
  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    store = _Store();
    api = AuthApiService(
      baseUrl: 'http://127.0.0.1:${server.port}',
      sessionStore: store,
    );
  });
  tearDown(() async {
    await server.close(force: true);
  });

  test(
    'saved refresh token restores a server-validated profile after restart',
    () async {
      server.listen((request) async {
        final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
        if (request.uri.path.endsWith('/refresh')) {
          expect(body, {'refresh_token': 'refresh-first'});
          await _reply(request, _session('restored'));
        } else {
          await _reply(request, _session('first'));
        }
      });
      await api.login('member@example.com', 'password');
      expect(store.value, 'refresh-first');
      final restarted = AuthApiService(
        baseUrl: api.baseUrl,
        sessionStore: store,
      );
      final user = await restarted.restoreSession();
      expect(user!.id, 'user-1');
      expect(user.avatarUrl, 'https://example.com/photo.png');
      expect(restarted.accessToken, 'restored');
      expect(store.value, 'refresh-restored');
    },
  );

  test('concurrent requests refresh an expiring token once', () async {
    var refreshes = 0;
    server.listen((request) async {
      await request.drain<void>();
      if (request.uri.path.endsWith('/refresh')) {
        refreshes++;
        await _reply(request, _session('renewed'));
      } else {
        await _reply(request, _session('old', expiresIn: 1));
      }
    });
    await api.login('member@example.com', 'password');
    final tokens = await Future.wait([
      api.resolveAccessToken('old'),
      api.resolveAccessToken('old'),
    ]);
    expect(tokens, ['renewed', 'renewed']);
    expect(refreshes, 1);
  });

  test('refresh keeps provider session identity stable during a rental action', () async {
    server.listen((request) => _reply(request,
      _session(request.uri.path.endsWith('/refresh') ? 'renewed' : 'initial')));
    final state = AuthState(api: api);
    await state.login('member@example.com', 'password');
    expect(state.sessionToken, 'initial');
    await api.refreshSession();
    expect(state.accessToken, 'renewed');
    expect(state.sessionToken, 'initial');
    expect(await state.resolveAccessToken(state.sessionToken!), 'renewed');
    state.dispose();
  });

  for (final status in [401, 403, 503]) {
    test(
      'restore handles HTTP $status without losing retriable sessions',
      () async {
        store.value = 'saved-token';
        server.listen(
          (request) =>
              _reply(request, {'detail': 'Unavailable'}, status: status),
        );
        await expectLater(api.restoreSession(), throwsA(isA<ApiException>()));
        expect(store.value, status == 503 ? 'saved-token' : isNull);
        expect(api.accessToken, isNull);
      },
    );
  }

  test(
    'logout during refresh prevents late identity and token restoration',
    () async {
      final waiting = Completer<HttpRequest>();
      server.listen((request) async {
        if (request.uri.path.endsWith('/refresh')) {
          waiting.complete(request);
        } else {
          await _reply(request, _session('first'));
        }
      });
      final state = AuthState(api: api);
      await state.login('member@example.com', 'password');
      final refresh = api.refreshSession();
      final failure = expectLater(refresh, throwsA(isA<ApiException>()));
      final request = await waiting.future;
      state.logout();
      await _reply(request, _session('late'));
      await failure;
      expect(api.accessToken, isNull);
      expect(store.value, isNull);
      expect(state.currentUser, isNull);
      state.dispose();
    },
  );

  test('previous account request cannot use the next login session', () async {
    var logins = 0;
    server.listen((request) => _reply(request, _session('login-${++logins}')));
    await api.login('member@example.com', 'password');
    api.clearSession();
    await api.login('member@example.com', 'password');
    await expectLater(
      api.resolveAccessToken('login-1'),
      throwsA(isA<ApiException>()),
    );
    expect(await api.resolveAccessToken('login-2'), 'login-2');
  });

  test(
    'missing API configuration never authenticates a demo account',
    () async {
      final state = AuthState(api: AuthApiService(baseUrl: ''));
      await expectLater(
        state.login('renter@example.com', 'anything'),
        throwsA(isA<ApiException>()),
      );
      expect(state.currentUser, isNull);
      state.dispose();
    },
  );
}
