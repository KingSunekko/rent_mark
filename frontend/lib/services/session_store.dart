import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract interface class SessionStore {
  Future<String?> read();
  Future<void> write(String token);
  Future<void> clear();
}

/// Only the refresh token is persisted, encrypted by the platform keystore.
/// Scope it to the API so switching environments never reuses credentials.
class SecureSessionStore implements SessionStore {
  final FlutterSecureStorage _storage = const FlutterSecureStorage();
  final String _key;
  Future<void> _pending = Future<void>.value();

  SecureSessionStore(String apiUrl) : _key = 'rentmark.refresh.$apiUrl';

  @override
  Future<String?> read() async {
    await _pending;
    return _storage.read(key: _key);
  }

  Future<void> _queue(Future<void> Function() operation) {
    final result = _pending.then((_) => operation());
    _pending = result.catchError((Object _) {});
    return result;
  }

  @override
  Future<void> write(String token) =>
      _queue(() => _storage.write(key: _key, value: token));

  @override
  Future<void> clear() => _queue(() => _storage.delete(key: _key));
}
