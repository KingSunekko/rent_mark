import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../theme/app_theme.dart';
import '../models/user_role.dart';
import '../state/auth_state.dart';
import '../widgets/screen_header.dart';
import '../widgets/role_selection_card.dart';
import '../widgets/primary_button.dart';
import '../navigation/destination_router.dart';

/// Public operating modes, shown after login or account creation.
class RoleSelectionScreen extends StatefulWidget {
  const RoleSelectionScreen({super.key});

  @override
  State<RoleSelectionScreen> createState() => _RoleSelectionScreenState();
}

class _RoleSelectionScreenState extends State<RoleSelectionScreen> {
  UserRole? _selected;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final mode = context.read<AuthState>().activeMode;
    if (mode != UserRole.admin) _selected = mode;
  }

  Future<void> _continue() async {
    if (_selected == null) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final auth = context.read<AuthState>();
      final user = auth.currentUser;
      if (user == null) throw StateError('Please log in to choose your mode.');
      auth.switchMode(_selected!);
      if (!mounted) return;
      final photoError = context.read<AuthState>().avatarUploadError;
      if (photoError != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(photoError)));
      }
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(
          builder: (_) => destinationForRole(user, mode: _selected),
        ),
        (route) => false,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = error.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.md,
            AppSpacing.lg,
            AppSpacing.lg,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: ListView(
                  children: [
                    const ScreenHeader(
                      title: 'Choose your mode',
                      subtitle: 'You can switch anytime from your profile.',
                      showBack: false,
                    ),
                    const SizedBox(height: AppSpacing.xl),
                    RoleSelectionCard(
                      icon: Icons.search_rounded,
                      title: 'Renter',
                      description: 'Find and rent items from your community.',
                      selected: _selected == UserRole.renter,
                      onTap: () {
                        if (!_submitting) {
                          setState(() => _selected = UserRole.renter);
                        }
                      },
                    ),
                    const SizedBox(height: AppSpacing.md),
                    RoleSelectionCard(
                      icon: Icons.storefront_rounded,
                      title: 'Owner',
                      description:
                          'List your items and rent out things you own.',
                      selected: _selected == UserRole.owner,
                      onTap: () {
                        if (!_submitting) {
                          setState(() => _selected = UserRole.owner);
                        }
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              if (_error != null)
                Text(_error!, style: const TextStyle(color: AppColors.error)),
              PrimaryButton(
                label: 'CONTINUE',
                isLoading: _submitting,
                onPressed: _selected == null || _submitting ? null : _continue,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
