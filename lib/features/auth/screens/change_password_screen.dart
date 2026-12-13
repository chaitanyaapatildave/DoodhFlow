import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/l10n/app_language.dart';
import '../services/auth_rules.dart';

/// Owner / milkman changes their own password. The current password is
/// checked by Firebase (re-authentication) before the new one is set.
class ChangePasswordScreen extends StatefulWidget {
  const ChangePasswordScreen({super.key, required this.changePassword});

  final Future<void> Function(String current, String next) changePassword;

  @override
  State<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<ChangePasswordScreen> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();

  bool _saving = false;
  bool _hide = true;
  String? _error;

  Future<void> _save() async {
    if (_saving) return;

    final problem =
        AuthRules.newPasswordError(_current.text, _next.text, _confirm.text);

    if (problem != null) {
      setState(() => _error = tr(problem));
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      await widget.changePassword(_current.text, _next.text);

      if (!mounted) return;

      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop(true);
      messenger.showSnackBar(SnackBar(content: Text(tr('Password changed.'))));
      return;
    } on FirebaseAuthException catch (e) {
      _error = switch (e.code) {
        'wrong-password' ||
        'invalid-credential' =>
          tr('Your current password is incorrect.'),
        'weak-password' =>
          tr('Use at least 8 characters, with a letter and a number.'),
        'requires-recent-login' =>
          tr('For your security, log out and sign in again, then retry.'),
        'network-request-failed' => tr('Check your internet connection.'),
        'too-many-requests' =>
          tr('Too many attempts. Please try again later.'),
        _ => tr('Unable to change the password. Please try again.'),
      };
    } catch (_) {
      _error = tr('Unable to change the password. Please try again.');
    }

    if (mounted) setState(() => _saving = false);
  }

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Widget _field(Key key, TextEditingController c, String label) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: TextField(
        key: key,
        controller: c,
        enabled: !_saving,
        obscureText: _hide,
        autocorrect: false,
        enableSuggestions: false,
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: const Icon(Icons.lock_outline),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Change password'))),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            _field(const Key('currentPassword'), _current,
                tr('Current password')),
            _field(const Key('newPassword'), _next, tr('New password')),
            _field(const Key('confirmPassword'), _confirm,
                tr('Confirm new password')),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(() => _hide = !_hide),
                icon: Icon(_hide ? Icons.visibility : Icons.visibility_off),
                label: Text(_hide ? tr('Show password') : tr('Hide password')),
              ),
            ),
            const SizedBox(height: 16),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(_error!,
                    style: const TextStyle(color: AppTheme.error)),
              ),
            SizedBox(
              height: 52,
              child: FilledButton(
                key: const Key('savePassword'),
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: Colors.white,
                        ),
                      )
                    : Text(tr('Change password')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
