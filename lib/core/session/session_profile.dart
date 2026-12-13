import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';
import '../l10n/app_language.dart';

/// Who is signed in, for the profile card. Set by the login screen from
/// the trusted profile it loaded, and cleared on logout.
class SessionProfile {
  final String name;
  final String role; // owner, milkman or customer
  final String email;
  final String phone;
  final String businessName;

  /// Every role this login holds in its dairy (from trusted data).
  final List<String> roles;

  const SessionProfile({
    required this.name,
    required this.role,
    this.email = '',
    this.phone = '',
    this.businessName = '',
    this.roles = const [],
  });

  static final ValueNotifier<SessionProfile?> current = ValueNotifier(null);

  /// Opens the workspace chooser; set by the login screen.
  static VoidCallback? switchRole;

  /// Fingerprint / screen-lock unlock for this login on this phone; the
  /// login screen sets the toggle and keeps [quickUnlockOn] current.
  static final ValueNotifier<bool> quickUnlockOn = ValueNotifier(false);
  static Future<void> Function(bool on)? setQuickUnlock;

  bool get canSwitchRole => roles.length > 1;

  String get initials {
    final parts = name.trim().split(RegExp(r'\s+'))
      ..removeWhere((p) => p.isEmpty);
    if (parts.isEmpty) return '?';
    final first = parts.first.characters.first;
    final last = parts.length > 1 ? parts.last.characters.first : '';
    return (first + last).toUpperCase();
  }

  String get roleLabel => switch (role) {
    'owner' => 'Owner',
    'milkman' => 'Milkman',
    _ => 'Customer',
  };
}

/// Round profile icon for the top bar; tapping it shows the profile card.
class ProfileButton extends StatelessWidget {
  /// Account actions shown in the card (moved out of the top bar).
  final VoidCallback? onChangePassword;
  final VoidCallback? onLogout;

  const ProfileButton({super.key, this.onChangePassword, this.onLogout});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<SessionProfile?>(
      valueListenable: SessionProfile.current,
      builder: (context, profile, _) {
        if (profile == null) return const SizedBox.shrink();
        return IconButton(
          key: const Key('profileButton'),
          tooltip: tr('Profile'),
          onPressed: () => showDialog<void>(
            context: context,
            builder: (_) => ProfileCard(
              profile: profile,
              onChangePassword: onChangePassword,
              onLogout: onLogout,
            ),
          ),
          icon: CircleAvatar(
            radius: 15,
            backgroundColor: Colors.white,
            child: Text(
              profile.initials,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: AppTheme.primary,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The profile pop-up card.
class ProfileCard extends StatelessWidget {
  final SessionProfile profile;
  final VoidCallback? onChangePassword;
  final VoidCallback? onLogout;

  const ProfileCard({
    super.key,
    required this.profile,
    this.onChangePassword,
    this.onLogout,
  });

  @override
  Widget build(BuildContext context) {
    Widget row(IconData icon, String label, String value) {
      if (value.isEmpty) return const SizedBox.shrink();
      return ListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        leading: Icon(icon, color: AppTheme.secondaryText),
        title: Text(
          label,
          style: const TextStyle(color: AppTheme.secondaryText, fontSize: 12),
        ),
        subtitle: Text(
          value,
          style: const TextStyle(
            color: AppTheme.navy,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
    }

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 24),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [AppTheme.primary, Color(0xFF0B3FB8)],
              ),
            ),
            child: Column(
              children: [
                CircleAvatar(
                  radius: 34,
                  backgroundColor: Colors.white,
                  child: Text(
                    profile.initials,
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.primary,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  profile.name,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    tr(profile.roleLabel),
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: Column(
              children: [
                row(Icons.store_outlined, tr('Dairy'), profile.businessName),
                row(Icons.email_outlined, tr('Email'), profile.email),
                row(Icons.phone_outlined, tr('Mobile'), profile.phone),
              ],
            ),
          ),
          if (SessionProfile.setQuickUnlock != null)
            ValueListenableBuilder<bool>(
              valueListenable: SessionProfile.quickUnlockOn,
              builder: (context, on, _) => SwitchListTile(
                key: const Key('quickUnlock'),
                contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                secondary: const Icon(Icons.fingerprint),
                title: Text(tr('Quick unlock')),
                subtitle: Text(tr('Fingerprint, face or phone screen lock')),
                value: on,
                onChanged: (v) => SessionProfile.setQuickUnlock?.call(v),
              ),
            ),
          if (onChangePassword != null || onLogout != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
              child: Row(
                children: [
                  if (onChangePassword != null)
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const Key('profileChangePassword'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(44),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: const Icon(Icons.lock_reset_rounded, size: 20),
                        label: Text(tr('Change password')),
                        onPressed: () {
                          Navigator.pop(context);
                          onChangePassword!();
                        },
                      ),
                    ),
                  if (onChangePassword != null && onLogout != null)
                    const SizedBox(width: 12),
                  if (onLogout != null)
                    Expanded(
                      child: FilledButton.icon(
                        key: const Key('profileLogout'),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppTheme.error,
                          foregroundColor: Colors.white,
                          minimumSize: const Size.fromHeight(44),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: const Icon(Icons.logout_rounded, size: 20),
                        label: Text(tr('Logout')),
                        onPressed: () {
                          Navigator.pop(context);
                          onLogout!();
                        },
                      ),
                    ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
            child: Row(
              children: [
                if (profile.canSwitchRole &&
                    SessionProfile.switchRole != null)
                  TextButton.icon(
                    key: const Key('switchRole'),
                    icon: const Icon(Icons.swap_horiz),
                    label: Text(tr('Switch role')),
                    onPressed: () {
                      Navigator.pop(context);
                      SessionProfile.switchRole?.call();
                    },
                  ),
                const Spacer(),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(tr('Close')),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
