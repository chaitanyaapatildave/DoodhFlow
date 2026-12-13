import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/l10n/app_language.dart';

/// Shown to an owner or milkman whose email is not verified yet, in
/// place of their dashboard.
class VerifyEmailScreen extends StatefulWidget {
  const VerifyEmailScreen({
    super.key,
    required this.email,
    required this.onResend,
    required this.onCheck,
    required this.onLogout,
  });

  final String email;
  final Future<void> Function() onResend;

  /// Reloads the login; true once the email is verified.
  final Future<bool> Function() onCheck;
  final Future<void> Function() onLogout;

  @override
  State<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends State<VerifyEmailScreen> {
  bool _busy = false;
  String? _message;
  bool _isError = false;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await action();
    } on FirebaseAuthException catch (e) {
      _isError = true;
      _message = switch (e.code) {
        'network-request-failed' => tr('Check your internet connection.'),
        'too-many-requests' =>
          tr('Too many attempts. Please try again later.'),
        _ => tr('Something went wrong. Please try again.'),
      };
    } catch (_) {
      _isError = true;
      _message = tr('Something went wrong. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resend() => _run(() async {
        await widget.onResend();
        _isError = false;
        _message = tr('Verification email sent.');
      });

  Future<void> _check() => _run(() async {
        final verified = await widget.onCheck();
        if (!verified) {
          _isError = true;
          _message = tr('Your email is not verified yet. Open the link in '
              'the email, then try again.');
        }
      });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Verify your email')),
        actions: [
          IconButton(
            key: const Key('verifyLogout'),
            tooltip: tr('Logout'),
            onPressed: _busy ? null : widget.onLogout,
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const Icon(Icons.mark_email_unread_outlined,
                size: 72, color: AppTheme.primary),
            const SizedBox(height: 20),
            Text(
              tr('We sent a verification link to {email}. Open it to '
                  'activate your account, then tap "I have verified".',
                  {'email': widget.email}),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            if (_message != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(
                  _message!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: _isError ? AppTheme.error : AppTheme.success),
                ),
              ),
            SizedBox(
              height: 52,
              child: FilledButton(
                key: const Key('checkVerification'),
                onPressed: _busy ? null : _check,
                child: _busy
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: Colors.white,
                        ),
                      )
                    : Text(tr('I have verified')),
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              key: const Key('resendVerification'),
              onPressed: _busy ? null : _resend,
              child: Text(tr('Resend verification email')),
            ),
          ],
        ),
      ),
    );
  }
}
