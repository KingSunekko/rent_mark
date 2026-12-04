import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:rent_mark/models/user_role.dart';
import 'package:rent_mark/services/auth_api_service.dart';
import 'package:rent_mark/state/auth_state.dart';

class _FakeAuthApi extends AuthApiService {
  int loginCalls = 0;
  int updateCalls = 0;
  int uploadCalls = 0;
  int deleteCalls = 0;
  int registerCalls = 0;
  bool failUpload = false;

  @override
  Future<MockUser> register({
    required String email,
    required String password,
    required String name,
    required String community,
    required UserRole role,
  }) async {
    registerCalls++;
    accessToken = 'server-token';
    return MockUser(
      id: 'server-user',
      name: name,
      email: email,
      role: role,
      community: community,
    );
  }

  @override
  Future<MockUser> login(String email, String password) async {
    loginCalls++;
    accessToken = 'server-token';
    return MockUser(
      id: 'server-user',
      name: 'Server User',
      email: email,
      role: UserRole.renter,
      community: 'Davao',
    );
  }

  @override
  Future<MockUser> updateProfile({
    required String name,
    required String community,
    required String phone,
    required String bio,
  }) async {
    updateCalls++;
    return MockUser(
      id: 'server-user',
      name: name,
      email: 'renter@example.com',
      role: UserRole.renter,
      community: community,
      phone: phone,
      bio: bio,
    );
  }

  @override
  Future<MockUser> uploadAvatar(Uint8List bytes) async {
    uploadCalls++;
    if (failUpload) throw const ApiException('Storage unavailable.');
    return MockUser(
      id: 'server-user',
      name: 'Server User',
      email: 'renter@example.com',
      role: UserRole.renter,
      community: 'Davao',
      avatarUrl: 'https://example.com/avatar.png',
    );
  }

  @override
  Future<MockUser> deleteAvatar() async {
    deleteCalls++;
    return const MockUser(
      id: 'server-user',
      name: 'Server User',
      email: 'renter@example.com',
      role: UserRole.renter,
      community: 'Davao',
    );
  }
}

void main() {
  test('login always uses the backend authentication service', () async {
    final api = _FakeAuthApi();
    final state = AuthState(api: api);

    final user = await state.login('renter@example.com', 'real-password');

    expect(api.loginCalls, 1);
    expect(state.accessToken, 'server-token');
    expect(user.id, 'server-user');
  });

  test(
    'profile edits use and retain the authoritative backend response',
    () async {
      final api = _FakeAuthApi();
      final state = AuthState(api: api);
      await state.login('renter@example.com', 'real-password');

      await state.updateProfile(
        name: 'Updated Name',
        community: 'Digos',
        phone: '09123456789',
        bio: 'Updated remotely',
      );

      expect(api.updateCalls, 1);
      expect(state.currentUser?.name, 'Updated Name');
      expect(state.currentUser?.community, 'Digos');
    },
  );

  test('avatar upload and removal retain the backend profile URL', () async {
    final api = _FakeAuthApi();
    final state = AuthState(api: api);
    await state.login('renter@example.com', 'real-password');
    await state.saveProfileImage(Uint8List.fromList([1, 2, 3]));
    expect(api.uploadCalls, 1);
    expect(state.currentUser?.avatarUrl, 'https://example.com/avatar.png');
    await state.saveProfileImage(null);
    expect(api.deleteCalls, 1);
    expect(state.currentUser?.avatarUrl, isNull);
  });

  test('registration photo failure keeps the new account usable', () async {
    final api = _FakeAuthApi()..failUpload = true;
    final state = AuthState(api: api);
    state.startRegistration(
      name: 'New Renter',
      email: 'renter@example.com',
      community: 'Davao',
      password: 'real-password',
      profileImageBytes: Uint8List.fromList([1, 2, 3]),
    );
    final user = await state.completeRegistration(UserRole.renter);
    expect(api.registerCalls, 1);
    expect(api.uploadCalls, 1);
    expect(user.id, 'server-user');
    expect(state.currentUser?.id, 'server-user');
    expect(state.avatarUploadError, contains('Account created'));
  });
}
