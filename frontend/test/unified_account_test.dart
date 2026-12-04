import 'package:flutter_test/flutter_test.dart';
import 'package:rent_mark/models/user_role.dart';
import 'package:rent_mark/services/auth_api_service.dart';
import 'package:rent_mark/state/auth_state.dart';

class AccountApi extends AuthApiService {
  int registrations = 0;
  @override
  Future<MockUser> register({
    required String email,
    required String password,
    required String name,
    required String community,
    required UserRole role,
  }) async {
    registrations++;
    accessToken = 'same-session';
    return MockUser(
      id: 'identity',
      name: name,
      email: email,
      community: community,
      role: role,
    );
  }
}

void main() {
  for (final role in [UserRole.renter, UserRole.owner]) {
    test('$role switches mode preserving identity and profile role', () {
      final api = AccountApi()..accessToken = 'same-session';
      final auth = AuthState(api: api);
      final user = MockUser(
        id: 'identity',
        name: 'Test User',
        email: 'test@example.com',
        community: 'Davao',
        role: role,
      );
      auth.loginAs(user);
      expect(auth.activeMode, role);
      final other = role == UserRole.owner ? UserRole.renter : UserRole.owner;
      auth.switchMode(other);
      expect(auth.activeMode, other);
      expect(auth.currentUser, same(user));
      expect(auth.currentUser!.role, role);
      expect(auth.accessToken, 'same-session');
      auth.logout();
      expect(auth.activeMode, isNull);
    });
  }
  test(
    'admins cannot enter public modes and public users cannot become admins',
    () {
      final auth = AuthState();
      auth.loginAs(
        MockAccounts.all.firstWhere((u) => u.role == UserRole.admin),
      );
      expect(() => auth.switchMode(UserRole.renter), throwsStateError);
      auth.loginAs(
        MockAccounts.all.firstWhere((u) => u.role == UserRole.renter),
      );
      expect(() => auth.switchMode(UserRole.admin), throwsArgumentError);
    },
  );
  test(
    'registration creates one account before initial mode selection',
    () async {
      final api = AccountApi();
      final auth = AuthState(api: api);
      auth.startRegistration(
        name: 'New User',
        email: 'new@example.com',
        community: 'Davao',
        password: 'password123',
      );
      final user = await auth.completeRegistration(UserRole.renter);
      auth.switchMode(UserRole.owner);
      expect(api.registrations, 1);
      expect(auth.currentUser!.id, user.id);
      expect(auth.currentUser!.role, UserRole.renter);
      expect(auth.activeMode, UserRole.owner);
    },
  );
}
