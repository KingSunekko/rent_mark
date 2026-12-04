import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'theme/app_theme.dart';
import 'state/auth_state.dart';
import 'state/rental_requests_state.dart';
import 'state/reviews_state.dart';
import 'state/notifications_state.dart';
import 'state/admin_state.dart';
import 'state/favorites_state.dart';
import 'screens/splash_screen.dart';
import 'screens/login_screen.dart';
import 'services/session_access.dart';

final _navigatorKey = GlobalKey<NavigatorState>();

void main() {
  runApp(const RentMarkApp());
}

class RentMarkApp extends StatelessWidget {
  const RentMarkApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) {
            final auth = AuthState();
            SessionAccess.resolve = auth.resolveAccessToken;
            return auth;
          },
        ),
        ChangeNotifierProxyProvider<AuthState, RentalRequestsState>(
          create: (_) => RentalRequestsState(),
          update: (_, auth, requests) {
            final state = requests ?? RentalRequestsState();
            state.configureSession(
              auth.sessionToken,
              auth.currentUser?.id,
              auth.activeMode,
            );
            return state;
          },
        ),
        ChangeNotifierProxyProvider<AuthState, ReviewsState>(
          create: (_) => ReviewsState(),
          update: (_, auth, reviews) {
            final state = reviews ?? ReviewsState();
            state.configureSession(auth.sessionToken, auth.currentUser?.id);
            return state;
          },
        ),
        ChangeNotifierProxyProvider<AuthState, NotificationsState>(
          create: (_) => NotificationsState(),
          update: (_, auth, notifications) {
            final state = notifications ?? NotificationsState();
            state.configureSession(
              auth.sessionToken,
              auth.currentUser?.id,
              auth.activeMode,
            );
            return state;
          },
        ),
        ChangeNotifierProxyProvider<AuthState, AdminState>(
          create: (_) => AdminState(),
          update: (_, auth, admin) {
            final state = admin ?? AdminState();
            state.configureSession(auth.sessionToken, auth.currentUser?.role);
            return state;
          },
        ),
        ChangeNotifierProxyProvider<AuthState, FavoritesState>(
          create: (_) => FavoritesState(),
          update: (_, auth, previous) {
            final state = previous ?? FavoritesState();
            state.configureAccount(auth.currentUser?.id);
            return state;
          },
        ),
      ],
      child: MaterialApp(
        navigatorKey: _navigatorKey,
        builder: (_, child) => _SessionGuard(child: child!),
        title: 'RentMark',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        home: const SplashScreen(),
      ),
    );
  }
}

class _SessionGuard extends StatefulWidget {
  final Widget child;
  const _SessionGuard({required this.child});
  @override
  State<_SessionGuard> createState() => _SessionGuardState();
}

class _SessionGuardState extends State<_SessionGuard> {
  bool _handled = false;
  @override
  Widget build(BuildContext context) {
    final expired = context.watch<AuthState>().sessionExpired;
    if (expired && !_handled) {
      _handled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !context.read<AuthState>().sessionExpired) return;
        _navigatorKey.currentState?.pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const LoginScreen()),
          (_) => false,
        );
      });
    } else if (!expired) {
      _handled = false;
    }
    return widget.child;
  }
}
