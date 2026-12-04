import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:rent_mark/models/user_role.dart';
import 'package:rent_mark/screens/login_screen.dart';
import 'package:rent_mark/screens/role_selection_screen.dart';
import 'package:rent_mark/screens/owner_shell.dart';
import 'package:rent_mark/screens/renter_shell.dart';
import 'package:rent_mark/screens/user_profile_screen.dart';
import 'package:rent_mark/screens/admin_dashboard_screen.dart';
import 'package:rent_mark/services/auth_api_service.dart';
import 'package:rent_mark/state/auth_state.dart';
import 'package:rent_mark/state/rental_requests_state.dart';
import 'package:rent_mark/state/notifications_state.dart';
import 'package:rent_mark/state/reviews_state.dart';
import 'package:rent_mark/state/favorites_state.dart';
import 'package:rent_mark/state/admin_state.dart';
import 'package:rent_mark/theme/app_theme.dart';

class LoginApi extends AuthApiService {
  final UserRole role;
  int logins = 0;
  LoginApi(this.role);
  @override
  Future<MockUser> login(String email, String password) async {
    logins++;
    accessToken = 'same-session';
    return MockUser(
      id: 'identity',
      name: 'Account',
      email: email,
      role: role,
      community: 'Davao',
    );
  }
}

Widget app(AuthState auth, Widget home, {double scale = 1}) => MultiProvider(
  providers: [
    ChangeNotifierProvider.value(value: auth),
    ChangeNotifierProvider(create: (_) => RentalRequestsState()),
    ChangeNotifierProvider(create: (_) => NotificationsState()),
    ChangeNotifierProvider(create: (_) => ReviewsState()),
    ChangeNotifierProvider(create: (_) => FavoritesState()),
    ChangeNotifierProvider(create: (_) => AdminState()),
  ],
  child: MaterialApp(
    theme: AppTheme.light(),
    home: home,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(scale), disableAnimations: true),
      child: child!,
    ),
  ),
);
void main() {
  for (final size in [const Size(375, 667), const Size(667, 375)]) {
    testWidgets('mode chooser scrolls at $size with large text', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final auth = AuthState()..loginAs(MockAccounts.all.first);
      await tester.pumpWidget(app(auth, const RoleSelectionScreen(), scale: 2));
      expect(find.text('Choose your mode'), findsOneWidget);
      expect(
        find.text('You can switch anytime from your profile.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(find.text('Owner'), 150);
      await Scrollable.ensureVisible(
        tester.element(find.text('Owner')),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Owner'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
  testWidgets(
    'public login chooses mode then profile switch replaces shell without login',
    (tester) async {
      final api = LoginApi(UserRole.renter);
      final auth = AuthState(api: api);
      await tester.pumpWidget(app(auth, const LoginScreen()));
      await tester.enterText(
        find.byType(TextField).at(0),
        'account@example.com',
      );
      await tester.enterText(find.byType(TextField).at(1), 'password123');
      await tester.ensureVisible(find.text('Log in'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Log in'));
      await tester.pumpAndSettle();
      expect(find.byType(RoleSelectionScreen), findsOneWidget);
      await tester.tap(find.text('Owner'));
      await tester.tap(find.text('CONTINUE'));
      await tester.pumpAndSettle();
      expect(find.byType(OwnerShell), findsOneWidget);
      await tester.tap(find.text('Profile').last);
      await tester.pumpAndSettle();
      final switchButton = find.text('Switch to Renter mode');
      await tester.scrollUntilVisible(
        switchButton,
        150,
        scrollable: find.descendant(
          of: find.byType(UserProfileScreen),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(switchButton);
      await tester.pumpAndSettle();
      expect(find.byType(RenterShell), findsOneWidget);
      expect(find.byType(OwnerShell), findsNothing);
      expect(find.byType(LoginScreen), findsNothing);
      expect(auth.currentUser!.role, UserRole.renter);
      expect(auth.currentUser!.id, 'identity');
      expect(auth.accessToken, 'same-session');
      expect(api.logins, 1);
      expect(
        Navigator.of(tester.element(find.byType(RenterShell))).canPop(),
        false,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('admin login bypasses public mode selection', (tester) async {
    final auth = AuthState(api: LoginApi(UserRole.admin));
    await tester.pumpWidget(app(auth, const LoginScreen()));
    await tester.enterText(find.byType(TextField).at(0), 'admin@example.com');
    await tester.enterText(find.byType(TextField).at(1), 'password123');
    await tester.ensureVisible(find.text('Log in'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Log in'));
    await tester.pumpAndSettle();
    expect(find.byType(AdminDashboardScreen), findsOneWidget);
    expect(find.byType(RoleSelectionScreen), findsNothing);
    expect(find.byType(UserProfileScreen), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
