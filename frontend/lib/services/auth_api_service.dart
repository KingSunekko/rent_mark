import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models/user_role.dart';
import 'api_config.dart';
import 'session_store.dart';

class ApiException implements Exception {
  final String message;
  final int? statusCode;
  const ApiException(this.message, [this.statusCode]);
  @override
  String toString() => message;
}

class AuthApiService {
  static const _requestTimeout = Duration(seconds: 20);
  final String baseUrl;
  final SessionStore? sessionStore;
  AuthApiService({String? baseUrl, this.sessionStore})
    : baseUrl = baseUrl ?? ApiConfig.baseUrl;

  DateTime? _expiresAt;
  Future<MockUser>? _refreshing;
  int _generation = 0;
  final Set<String> _issuedTokens = {};
  void Function(MockUser? user)? onSessionChanged;
  String? persistenceWarning;

  String? accessToken;
  String? refreshToken;

  Future<MockUser> login(String email, String password) {
    _requireConfigured();
    _generation++;
    return _authenticate('/api/v1/auth/login', {
      'email': email,
      'password': password,
    });
  }

  Future<MockUser> register({
    required String email,
    required String password,
    required String name,
    required String community,
    required UserRole role,
  }) {
    _requireConfigured();
    _generation++;
    return _authenticate('/api/v1/auth/register', {
      'email': email,
      'password': password,
      'name': name,
      'community': community,
      'role': role.name,
    });
  }

  void _requireConfigured() {
    if (baseUrl.trim().isEmpty) {
      throw const ApiException(
        'RentMark is not configured. Start with --dart-define=API_BASE_URL=http://YOUR_PC_IP:8000.',
      );
    }
  }

  Future<MockUser?> restoreSession() async {
    _requireConfigured();
    final generation = _generation;
    final token = await sessionStore?.read();
    if (generation != _generation || token == null) return null;
    refreshToken = token;
    return refreshSession();
  }

  Future<MockUser> refreshSession() {
    final pending = _refreshing;
    if (pending != null) return pending;
    final token = refreshToken;
    if (token == null) {
      return Future.error(const ApiException('Please log in again.', 401));
    }
    final generation = _generation;
    late final Future<MockUser> future;
    future = _authenticate('/api/v1/auth/refresh', {'refresh_token': token})
        .then(
          (user) => user,
          onError: (Object error, StackTrace stack) {
            if (generation == _generation &&
                error is ApiException &&
                (error.statusCode == 401 || error.statusCode == 403)) {
              clearSession();
              onSessionChanged?.call(null);
            }
            Error.throwWithStackTrace(error, stack);
          },
        )
        .whenComplete(() {
          if (identical(_refreshing, future)) _refreshing = null;
        });
    _refreshing = future;
    return future;
  }

  Future<String> resolveAccessToken(
    String token, {
    bool forceRefresh = false,
  }) async {
    if (!_issuedTokens.contains(token) || accessToken == null) {
      throw const ApiException('Your session ended. Please log in again.', 401);
    }
    // Another concurrent request may already have refreshed this token.
    if ((forceRefresh && token == accessToken) ||
        (_expiresAt != null &&
            DateTime.now()
                .add(const Duration(seconds: 60))
                .isAfter(_expiresAt!))) {
      await refreshSession();
    }
    if (!_issuedTokens.contains(token) || accessToken == null) {
      throw const ApiException('Your session ended. Please log in again.', 401);
    }
    return accessToken!;
  }

  Future<String> _profileToken() async {
    final token = accessToken;
    if (token == null) {
      throw const ApiException('Authentication required.', 401);
    }
    return resolveAccessToken(token);
  }

  Future<MockUser> updateProfile({
    required String name,
    required String community,
    required String phone,
    required String bio,
  }) async {
    final token = await _profileToken();
    final client = HttpClient()..connectionTimeout = _requestTimeout;
    try {
      final request = await client
          .patchUrl(Uri.parse('$baseUrl/api/v1/auth/me'))
          .timeout(_requestTimeout);
      request.headers.contentType = ContentType.json;
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      request.write(
        jsonEncode({
          'name': name,
          'community': community,
          'phone': phone,
          'bio': bio,
        }),
      );
      final response = await request.close().timeout(_requestTimeout);
      final responseBody = await utf8.decoder
          .bind(response)
          .join()
          .timeout(_requestTimeout);
      final decoded = jsonDecode(responseBody);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ApiException(
          decoded is Map
              ? decoded['detail']?.toString() ?? 'Request failed.'
              : 'Request failed.',
          response.statusCode,
        );
      }
      return _userFromJson(decoded as Map<String, dynamic>);
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw const ApiException(
        'The RentMark server took too long to respond. Please try again.',
      );
    } on SocketException {
      throw const ApiException('Cannot reach the RentMark server.');
    } finally {
      client.close(force: true);
    }
  }

  Future<MockUser> uploadAvatar(Uint8List bytes) async {
    final token = await _profileToken();
    final String contentType;
    final String extension;
    if (bytes.length >= 3 &&
        bytes[0] == 0xff &&
        bytes[1] == 0xd8 &&
        bytes[2] == 0xff) {
      contentType = 'image/jpeg';
      extension = 'jpg';
    } else if (bytes.length >= 8 &&
        bytes.sublist(0, 8).join(',') == '137,80,78,71,13,10,26,10') {
      contentType = 'image/png';
      extension = 'png';
    } else if (bytes.length >= 12 &&
        String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
        String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP') {
      contentType = 'image/webp';
      extension = 'webp';
    } else {
      throw const ApiException('Choose a JPEG, PNG, or WebP photo.');
    }
    if (bytes.length > 2 * 1024 * 1024) {
      throw const ApiException('Photo must be 2 MB or smaller.');
    }

    final boundary = 'rentmark-${DateTime.now().microsecondsSinceEpoch}';
    final client = HttpClient()..connectionTimeout = _requestTimeout;
    try {
      final request = await client
          .putUrl(Uri.parse('$baseUrl/api/v1/auth/me/avatar'))
          .timeout(_requestTimeout);
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      request.headers.set(
        HttpHeaders.contentTypeHeader,
        'multipart/form-data; boundary=$boundary',
      );
      request.add(
        utf8.encode(
          '--$boundary\r\nContent-Disposition: form-data; name="image"; filename="avatar.$extension"\r\nContent-Type: $contentType\r\n\r\n',
        ),
      );
      request.add(bytes);
      request.add(utf8.encode('\r\n--$boundary--\r\n'));
      final response = await request.close().timeout(_requestTimeout);
      final body = await utf8.decoder
          .bind(response)
          .join()
          .timeout(_requestTimeout);
      final data = jsonDecode(body);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ApiException(
          data is Map
              ? data['detail']?.toString() ?? 'Photo could not be uploaded.'
              : 'Photo could not be uploaded.',
          response.statusCode,
        );
      }
      return _userFromJson(data as Map<String, dynamic>);
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw const ApiException('Photo upload took too long. Please try again.');
    } on SocketException {
      throw const ApiException('Cannot reach the RentMark server.');
    } finally {
      client.close(force: true);
    }
  }

  Future<MockUser> deleteAvatar() async {
    final token = await _profileToken();
    final client = HttpClient()..connectionTimeout = _requestTimeout;
    try {
      final request = await client
          .deleteUrl(Uri.parse('$baseUrl/api/v1/auth/me/avatar'))
          .timeout(_requestTimeout);
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      final response = await request.close().timeout(_requestTimeout);
      final body = await utf8.decoder
          .bind(response)
          .join()
          .timeout(_requestTimeout);
      final data = jsonDecode(body);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ApiException(
          data is Map
              ? data['detail']?.toString() ?? 'Photo could not be removed.'
              : 'Photo could not be removed.',
          response.statusCode,
        );
      }
      return _userFromJson(data as Map<String, dynamic>);
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw const ApiException(
        'Photo removal took too long. Please try again.',
      );
    } on SocketException {
      throw const ApiException('Cannot reach the RentMark server.');
    } finally {
      client.close(force: true);
    }
  }

  Future<MockUser> _authenticate(String path, Map<String, Object> body) async {
    final generation = _generation;
    final client = HttpClient()..connectionTimeout = _requestTimeout;
    try {
      final request = await client
          .postUrl(Uri.parse('$baseUrl$path'))
          .timeout(_requestTimeout);
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(body));
      final response = await request.close().timeout(_requestTimeout);
      final responseBody = await utf8.decoder
          .bind(response)
          .join()
          .timeout(_requestTimeout);
      dynamic decoded;
      try {
        decoded = jsonDecode(responseBody);
      } on FormatException {
        /* HTTP status still matters. */
      }
      final status = response.statusCode;
      final mime = response.headers.contentType?.mimeType;
      final shape = responseBody.isEmpty
          ? 'empty'
          : decoded is Map
          ? 'object'
          : decoded is List
          ? 'array'
          : decoded == null
          ? 'non-json'
          : 'scalar';
      final endpoint = Uri.parse(baseUrl);
      // Never include credentials, query values, tokens, or response contents.
      if (kDebugMode) {
        debugPrint(
          'Auth HTTP ${endpoint.scheme}://${endpoint.host}:${endpoint.port}$path '
          'status=$status contentType=${mime == 'application/json'
              ? 'json'
              : mime == 'text/html'
              ? 'html'
              : 'other'} '
          'shape=$shape bytes=${responseBody.length}',
        );
      }
      if (status < 200 || status >= 300) {
        final detail = decoded is Map ? decoded['detail'] : null;
        final messages = detail is List
            ? detail
                  .whereType<Map>()
                  .map((error) => error['msg'])
                  .whereType<String>()
                  .where((message) => message.trim().isNotEmpty)
                  .toList()
            : <String>[];
        final fallback = status == 401 || status == 403
            ? 'Login was rejected. Check your email and password.'
            : status >= 500
            ? 'The RentMark server could not complete login. Please try again.'
            : 'Login failed (HTTP $status). Please try again.';
        throw ApiException(
          detail is String && detail.trim().isNotEmpty
              ? detail
              : messages.isNotEmpty
              ? messages.join('\n')
              : fallback,
          status,
        );
      }
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException();
      }
      final data = decoded;
      for (final key in ['access_token', 'refresh_token']) {
        if (data[key] is! String || (data[key] as String).trim().isEmpty) {
          throw const FormatException();
        }
      }
      if (data['expires_in'] is! int ||
          data['expires_in'] <= 0 ||
          (data['token_type'] != null && data['token_type'] != 'bearer') ||
          data['user'] is! Map<String, dynamic>) {
        throw const FormatException();
      }
      final values = data['user'] as Map<String, dynamic>;
      for (final key in ['id', 'name', 'email', 'community', 'role']) {
        if (values[key] is! String || (values[key] as String).trim().isEmpty) {
          throw const FormatException();
        }
      }
      if (!['renter', 'owner', 'admin'].contains(values['role']) ||
          !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
              .hasMatch(values['email'] as String)) {
        throw const FormatException();
      }
      for (final key in ['avatar_url', 'phone', 'bio', 'created_at']) {
        if (values[key] != null && values[key] is! String) {
          throw const FormatException();
        }
      }
      if (values['is_suspended'] != null && values['is_suspended'] is! bool) {
        throw const FormatException();
      }
      if (values['created_at'] != null &&
          DateTime.tryParse(values['created_at'] as String) == null) {
        throw const FormatException();
      }
      if (values['is_suspended'] == true) {
        throw const ApiException('Account is suspended.', 403);
      }
      final user = _userFromJson(values);
      if (generation != _generation) {
        throw const ApiException(
          'Your session ended. Please log in again.',
          401,
        );
      }
      accessToken = data['access_token'] as String;
      refreshToken = data['refresh_token'] as String;
      if (!path.endsWith('/refresh')) _issuedTokens.clear();
      _issuedTokens.add(accessToken!);
      _expiresAt = DateTime.now().add(
        Duration(seconds: data['expires_in'] as int),
      );
      try {
        await sessionStore?.write(refreshToken!);
        persistenceWarning = null;
      } catch (_) {
        persistenceWarning =
            'You are signed in, but this device could not save your session.';
      }
      if (generation != _generation) {
        throw const ApiException(
          'Your session ended. Please log in again.',
          401,
        );
      }
      onSessionChanged?.call(user);
      return user;
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw const ApiException(
        'The RentMark server took too long to respond. Please try again.',
      );
    } on SocketException {
      throw const ApiException('Cannot reach the RentMark server.');
    } on HttpException {
      throw const ApiException('The RentMark server closed the connection.');
    } on FormatException {
      throw const ApiException(
        'The RentMark server returned an invalid response.',
      );
    } finally {
      client.close(force: true);
    }
  }

  MockUser _userFromJson(Map<String, dynamic> user) => MockUser(
    id: user['id'] as String,
    name: user['name'] as String,
    email: user['email'] as String,
    role: UserRole.values.byName(user['role'] as String),
    community: user['community'] as String,
    avatarUrl: user['avatar_url'] as String?,
    phone: user['phone'] as String? ?? '',
    bio: user['bio'] as String? ?? '',
    joinedAt: DateTime.tryParse(user['created_at'] as String? ?? ''),
  );

  void clearSession() {
    _generation++;
    _refreshing = null;
    _issuedTokens.clear();
    _expiresAt = null;
    accessToken = null;
    refreshToken = null;
    unawaited(
      sessionStore?.clear().catchError((Object _) {
        persistenceWarning =
            'The saved session could not be removed from this device.';
      }),
    );
  }
}
