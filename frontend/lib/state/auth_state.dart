import 'package:flutter/foundation.dart';

import '../models/user_role.dart';
import '../services/api_config.dart';
import '../services/auth_api_service.dart';
import '../data/owner_listings_store.dart';
import '../services/session_store.dart';

/// Server-authoritative identity, restored from an encrypted refresh token.
class AuthState extends ChangeNotifier {
  final AuthApiService _api;
  AuthState({AuthApiService? api})
    : _api =
          api ??
          AuthApiService(sessionStore: SecureSessionStore(ApiConfig.baseUrl)) {
    _api.onSessionChanged = _sessionChanged;
  }
  MockUser? _currentUser;
  String? _sessionToken;
  UserRole? _activeMode;
  final List<MockUser> _users = [];
  String? restoreError;
  bool sessionExpired = false;
  int _sessionVersion = 0;

  void _sessionChanged(MockUser? user) {
    if (user == null) {
      logout();
      sessionExpired = true;
      notifyListeners();
      return;
    }
    if (_currentUser?.id != user.id) _sessionToken = null;
    _sessionToken ??= _api.accessToken;
    _currentUser = user;
    _activeMode = user.role == UserRole.admin
        ? UserRole.admin
        : _activeMode ?? user.role;
    _upsert(user);
    notifyListeners();
  }

  Future<void> restoreSession() async {
    restoreError = null;
    if (!ApiConfig.enabled) return;
    try {
      final user = await _api.restoreSession();
      if (user != null) _sessionChanged(user);
    } on ApiException catch (error) {
      if (error.statusCode != 401 && error.statusCode != 403) {
        restoreError = error.message;
      }
    } catch (_) {
      restoreError =
          'Your saved session could not be loaded. Please try again.';
    }
    notifyListeners();
  }

  Future<String> resolveAccessToken(
    String token, {
    bool forceRefresh = false,
  }) => _api.resolveAccessToken(token, forceRefresh: forceRefresh);

  // Fields captured during the Register flow, carried into Role Selection.
  String? _pendingName;
  String? _pendingEmail;
  String? _pendingCommunity;
  Uint8List? _pendingProfileImageBytes;
  String? _pendingPassword;

  MockUser? get currentUser => _currentUser;
  UserRole? get activeMode => _activeMode;

  void switchMode(UserRole mode) {
    if (_currentUser == null || _currentUser!.role == UserRole.admin) {
      throw StateError('A public account is required to switch modes.');
    }
    if (mode == UserRole.admin) {
      throw ArgumentError('Administrator access is not a public mode.');
    }
    if (_activeMode == mode) return;
    _activeMode = mode;
    OwnerListingsStore.instance.invalidateMode();
    notifyListeners();
  }

  List<MockUser> get users => List.unmodifiable(_users);
  String? get accessToken => _api.accessToken;
  // Stable across refreshes so providers don't discard in-flight mutations.
  // SessionAccess resolves this credential to the current token at request time.
  String? get sessionToken => _sessionToken ?? _api.accessToken;
  String? avatarUploadError;

  MockUser? findByEmail(String email) {
    final normalized = email.trim().toLowerCase();
    for (final user in _users) {
      if (user.email.toLowerCase() == normalized) return user;
    }
    return null;
  }

  void loginAs(MockUser user) {
    _currentUser = user;
    _activeMode = user.role;
    notifyListeners();
  }

  Future<MockUser> login(String email, String password) async {
    avatarUploadError = null;
    _sessionToken = null;
    sessionExpired = false;
    final version = ++_sessionVersion;
    final user = await _api.login(email.trim(), password);
    if (version != _sessionVersion) {
      throw const ApiException('Your session ended.', 401);
    }
    _upsert(user);
    _currentUser = user;
    _activeMode = user.role;
    notifyListeners();
    return user;
  }

  void startRegistration({
    required String name,
    required String email,
    required String community,
    Uint8List? profileImageBytes,
    required String password,
  }) {
    _pendingName = name;
    _pendingEmail = email;
    _pendingCommunity = community;
    _pendingProfileImageBytes = profileImageBytes;
    _pendingPassword = password;
  }

  Future<MockUser> completeRegistration(UserRole role) async {
    if (role == UserRole.admin) throw ArgumentError('Choose a public mode.');
    sessionExpired = false;
    final version = ++_sessionVersion;
    var user = MockUser(
      id: 'user-local-${DateTime.now().millisecondsSinceEpoch}',
      name: _pendingName ?? 'New User',
      email: (_pendingEmail ?? '').trim().toLowerCase(),
      role: role,
      community: _pendingCommunity ?? '',
      profileImageBytes: _pendingProfileImageBytes,
      joinedAt: DateTime.now(),
    );
    {
      user = await _api.register(
        email: user.email,
        password: _pendingPassword ?? '',
        name: user.name,
        community: user.community,
        role: role,
      );
      if (version != _sessionVersion) {
        throw const ApiException('Your session ended.', 401);
      }
      _currentUser = user;
      _upsert(user);
      notifyListeners();
      if (_pendingProfileImageBytes != null) {
        try {
          final saved = await _api.uploadAvatar(_pendingProfileImageBytes!);
          user = _withPhoto(saved, _pendingProfileImageBytes);
          avatarUploadError = null;
        } catch (error) {
          avatarUploadError = error is ApiException
              ? 'Account created, but photo upload failed: ${error.message}'
              : 'Account created, but photo upload failed. Try again from My Profile.';
        }
      }
    }
    if (version != _sessionVersion) {
      throw const ApiException('Your session ended.', 401);
    }
    _upsert(user);
    _currentUser = user;
    _activeMode = role;
    _pendingName = null;
    _pendingEmail = null;
    _pendingCommunity = null;
    _pendingProfileImageBytes = null;
    _pendingPassword = null;
    notifyListeners();
    return user;
  }

  void _upsert(MockUser user) {
    final index = _users.indexWhere(
      (item) => item.id == user.id || item.email == user.email,
    );
    if (index == -1) {
      _users.add(user);
    } else {
      _users[index] = user;
    }
  }

  void updateProfileImage(Uint8List? profileImageBytes) {
    final user = _currentUser;
    if (user == null) return;

    _currentUser = MockUser(
      id: user.id,
      name: user.name,
      email: user.email,
      role: user.role,
      community: user.community,
      profileImageBytes: profileImageBytes,
      avatarUrl: profileImageBytes == null ? null : user.avatarUrl,
      phone: user.phone,
      bio: user.bio,
      joinedAt: user.joinedAt,
      identityVerified: user.identityVerified,
    );
    final index = _users.indexWhere((item) => item.id == user.id);
    if (index != -1) _users[index] = _currentUser!;
    notifyListeners();
  }

  MockUser _withPhoto(MockUser user, Uint8List? bytes) => MockUser(
    id: user.id,
    name: user.name,
    email: user.email,
    role: user.role,
    community: user.community,
    profileImageBytes: bytes,
    avatarUrl: user.avatarUrl,
    phone: user.phone,
    bio: user.bio,
    joinedAt: user.joinedAt,
    identityVerified: user.identityVerified,
  );

  Future<void> saveProfileImage(Uint8List? bytes) async {
    final accountId = _currentUser?.id;
    if (accountId == null) throw const ApiException('Authentication required.');
    final saved = bytes == null
        ? await _api.deleteAvatar()
        : await _api.uploadAvatar(bytes);
    if (_currentUser?.id != accountId) return;
    _currentUser = _withPhoto(saved, bytes);
    _upsert(_currentUser!);
    avatarUploadError = null;
    notifyListeners();
  }

  Future<void> updateProfile({
    required String name,
    required String community,
    required String phone,
    required String bio,
  }) async {
    final user = _currentUser;
    if (user == null) return;

    {
      final accountId = user.id;
      final saved = await _api.updateProfile(
        name: name.trim(),
        community: community.trim(),
        phone: phone.trim(),
        bio: bio.trim(),
      );
      if (_currentUser?.id != accountId) return;
      _currentUser = MockUser(
        id: saved.id,
        name: saved.name,
        email: saved.email,
        role: saved.role,
        community: saved.community,
        profileImageBytes: user.profileImageBytes,
        avatarUrl: saved.avatarUrl,
        phone: saved.phone,
        bio: saved.bio,
        joinedAt: saved.joinedAt,
        identityVerified: saved.identityVerified,
      );
      _upsert(_currentUser!);
      notifyListeners();
    }
  }

  void logout() {
    _sessionVersion++;
    _api.clearSession();
    OwnerListingsStore.instance.resetSession();
    _currentUser = null;
    _sessionToken = null;
    _activeMode = null;
    avatarUploadError = null;
    _users.clear();
    _pendingPassword = null;
    _pendingProfileImageBytes = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _api.onSessionChanged = null;
    super.dispose();
  }
}
