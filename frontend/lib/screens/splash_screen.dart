import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../theme/app_theme.dart';
import '../widgets/rentmark_brand_artwork.dart';
import 'welcome_screen.dart';
import '../state/auth_state.dart';
import '../navigation/destination_router.dart';

/// RentMark's entry point. Establishes the brand, then fades/scales into
/// the Welcome screen after a short delay.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fade;
  late final Animation<double> _scale;
  Timer? _navigationTimer;
  String? _restoreError;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _fade = CurvedAnimation(parent: _controller, curve: Curves.easeOut);
    _scale = Tween<double>(
      begin: 0.94,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));
    _controller.forward();

    _navigationTimer = Timer(const Duration(milliseconds: 1900), _restore);
  }

  Future<void> _restore() async {
    if (!mounted) return;
    setState(() => _restoreError = null);
    final auth = context.read<AuthState>();
    await auth.restoreSession();
    if (!mounted || auth.sessionExpired) return;
    if (auth.restoreError != null) {
      setState(() => _restoreError = auth.restoreError);
      return;
    }
    final user = auth.currentUser;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 450),
        pageBuilder: (_, animation, _) => user == null
            ? const WelcomeScreen()
            : destinationForRole(user, mode: auth.activeMode),
        transitionsBuilder: (_, animation, _, child) {
          return FadeTransition(opacity: animation, child: child);
        },
      ),
    );
  }

  @override
  void dispose() {
    _navigationTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: FadeTransition(
            opacity: _fade,
            child: ScaleTransition(
              scale: _scale,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const RentMarkBrandArtwork(height: 240),
                    const SizedBox(height: AppSpacing.xl),
                    const Text(
                      'RentMark',
                      style: TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.6,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Rent from your community.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Why buy it when you can rent it?',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    if (_restoreError != null) ...[
                      const SizedBox(height: AppSpacing.md),
                      Text(_restoreError!, textAlign: TextAlign.center),
                      TextButton(
                        onPressed: _restore,
                        child: const Text('RETRY'),
                      ),
                      TextButton(
                        onPressed: () => Navigator.of(context).pushReplacement(
                          MaterialPageRoute(
                            builder: (_) => const WelcomeScreen(),
                          ),
                        ),
                        child: const Text('GO TO LOG IN'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
