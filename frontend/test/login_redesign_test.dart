import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:rent_mark/models/user_role.dart';
import 'package:rent_mark/screens/login_screen.dart';
import 'package:rent_mark/services/auth_api_service.dart';
import 'package:rent_mark/state/auth_state.dart';
import 'package:rent_mark/theme/app_theme.dart';

class _FailingApi extends AuthApiService {
  _FailingApi(this.error);
  final Object error;
  @override
  Future<MockUser> login(String email, String password) async => throw error;
}

void main() {
  testWidgets('Login form starts near the top on a small phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light(), home: const LoginScreen()),
    );
    await tester.pumpAndSettle();

    expect(tester.getTopLeft(find.text('Welcome back')).dy, lessThan(135));
    expect(tester.getTopLeft(find.byType(TextField).first).dy, lessThan(245));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Login fades in and skips motion when requested', (tester) async {
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light(), home: const LoginScreen()),
    );
    final opacity = find
        .descendant(
          of: find.byType(TweenAnimationBuilder<double>),
          matching: find.byType(Opacity),
        )
        .first;
    expect(tester.widget<Opacity>(opacity).opacity, 0);
    await tester.pump(const Duration(milliseconds: 110));
    expect(tester.widget<Opacity>(opacity).opacity, inExclusiveRange(0, 1));
    await tester.pumpAndSettle();
    expect(tester.widget<Opacity>(opacity).opacity, 1);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: const LoginScreen(),
        ),
      ),
    );
    expect(tester.widget<Opacity>(opacity).opacity, 1);
  });
  for (final error in [
    const HandshakeException('WRONG_VERSION_NUMBER'),
    const ApiException('Invalid email or password.', 401),
  ]) {
    testWidgets('Login presents a readable failure for ${error.runtimeType}', (
      tester,
    ) async {
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => AuthState(api: _FailingApi(error)),
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const LoginScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'user@example.com');
      await tester.enterText(find.byType(TextField).last, 'password');
      await tester.ensureVisible(find.text('Log in'));
      await tester.tap(find.text('Log in'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          error is ApiException
              ? error.message
              : 'We couldn’t connect. Please try again.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('WRONG_VERSION_NUMBER'), findsNothing);
      expect(
        tester.widget<TextField>(find.byType(TextField).first).controller!.text,
        'user@example.com',
      );
      expect(
        tester.widget<TextField>(find.byType(TextField).last).controller!.text,
        'password',
      );
      expect(tester.takeException(), isNull);
    });
  }
}
