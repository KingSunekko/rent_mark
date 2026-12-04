import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rent_mark/services/auth_api_service.dart';

Map<String, dynamic> success() => {
  'access_token': 'new-access',
  'refresh_token': 'new-refresh',
  'expires_in': 3600,
  'token_type': 'bearer',
  'user': {
    'id': 'account-id',
    'name': 'Account',
    'email': 'a@example.com',
    'role': 'owner',
    'community': 'Davao',
    'phone': '',
    'bio': '',
    'is_suspended': false,
    'created_at': '2026-10-02T00:00:00Z',
  },
};

void main() {
  late HttpServer server;
  late AuthApiService api;
  var status = 200;
  var body = '';
  var type = 'application/json';
  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      await request.drain<void>();
      request.response.statusCode = status;
      request.response.headers.set('content-type', type);
      request.response.write(body);
      await request.response.close();
    });
    api = AuthApiService(baseUrl: 'http://127.0.0.1:${server.port}')
      ..accessToken = 'previous-access'
      ..refreshToken = 'previous-refresh';
    status = 200;
    type = 'application/json';
    body = jsonEncode(success());
  });
  tearDown(() async {
    await server.close(force: true);
  });
  test('valid success assigns both tokens after user parsing', () async {
    final user = await api.login('a@example.com', 'password');
    expect(user.id, 'account-id');
    expect(api.accessToken, 'new-access');
    expect(api.refreshToken, 'new-refresh');
  });
  test('JSON credential error preserves API detail and status', () async {
    status = 401;
    body = '{"detail":"Invalid email or password"}';
    await expectLater(
      api.login('a@example.com', 'password'),
      throwsA(
        isA<ApiException>()
            .having((e) => e.statusCode, 'status', 401)
            .having((e) => e.message, 'message', 'Invalid email or password'),
      ),
    );
    expect(api.accessToken, 'previous-access');
  });
  test(
    'structured JSON validation errors preserve messages without echoed input',
    () async {
      status = 422;
      body = jsonEncode({
        'detail': [
          {'msg': 'Invalid email address', 'input': 'private-input'},
        ],
      });
      await expectLater(
        api.login('a@example.com', 'password'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.message, 'message', 'Invalid email address')
              .having((e) => e.statusCode, 'status', 422),
        ),
      );
    },
  );
  test('suspended success does not establish a session', () async {
    body = jsonEncode({
      ...success(),
      'user': {...success()['user'], 'is_suspended': true},
    });
    await expectLater(
      api.login('a@example.com', 'password'),
      throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 403)),
    );
    expect(api.accessToken, 'previous-access');
  });
  for (final response in ['<html>private server details</html>', '']) {
    test(
      'non-JSON 503 uses HTTP failure instead of malformed success',
      () async {
        status = 503;
        type = 'text/html';
        body = response;
        await expectLater(
          api.login('a@example.com', 'password'),
          throwsA(
            isA<ApiException>()
                .having((e) => e.statusCode, 'status', 503)
                .having((e) => e.message, 'message', contains('server')),
          ),
        );
        expect(api.accessToken, 'previous-access');
      },
    );
  }
  for (final invalid in [
    '<html>success?</html>',
    '[]',
    '{}',
    jsonEncode({
      ...success(),
      'user': {...success()['user'], 'role': 'unknown'},
    }),
    jsonEncode({
      ...success(),
      'user': {...success()['user'], 'phone': 123},
    }),
    jsonEncode({
      ...success(),
      'user': {...success()['user'], 'created_at': 'bad'},
    }),
    jsonEncode({...success(), 'access_token': ''}),
  ]) {
    test(
      'malformed success becomes ApiException and retains tokens: $invalid',
      () async {
        body = invalid;
        await expectLater(
          api.login('a@example.com', 'password'),
          throwsA(
            isA<ApiException>().having(
              (e) => e.message,
              'message',
              contains('invalid'),
            ),
          ),
        );
        expect(api.accessToken, 'previous-access');
        expect(api.refreshToken, 'previous-refresh');
      },
    );
  }
}
