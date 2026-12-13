import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/l10n/app_language.dart';
import '../services/auth_rules.dart';

/// Sends a Firebase password-reset email. The reply never says whether
/// an account exists for the address, so nobody can use it to find out
/// who has a login.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({
    super.key,
    required this.sendReset,
    this.initialEmail = '',
  });

  final Future<void> Function(String email) sendReset;
  final String initialEmail;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  late final TextEditingController _email =
      TextEditingController(text: widget.initialEmail.trim());

  bool _sending = false;
  String? _error;
  String? _sentTo;

  Future<void> _send() async {
    if (_sending) return;

    final email = _email.text.trim();

    if (!AuthRules.validEmail(email)) {
      setState(() => _error = tr('Please enter a valid email address.'));
      return;
    }

    setState(() {
      _sending = true;
      _error = null;
      _sentTo = null;
    });

    try {
      await widget.sendReset(email);
      _sentTo = email;
    } on FirebaseAuthException catch (e) {
      switch (e.code) {
        case 'user-not-found':
        case 'user-disabled':
          // Same reply as success: do not reveal which emails exist.
          _sentTo = email;
        case 'invalid-email':
          _error = tr('Please enter a valid email address.');
        case 'network-request-failed':
          _error = tr('Check your internet connection.');
        case 'too-many-requests':
          _error = tr('Too many attempts. Please try again later.');
        default:
          _error = tr('Unable to send the email. Please try again.');
      }
    } catch (_) {
      _error = tr('Unable to send the email. Please try again.');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Forgot password'))),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Text(
              tr('Enter the email you sign in with. We will send you a link '
                  'to set a new password.'),
              style: const TextStyle(color: AppTheme.secondaryText),
            ),
            const SizedBox(height: 20),
            TextField(
              controller: _email,
              enabled: !_sending,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _send(),
              decoration: InputDecoration(
                labelText: tr('Email'),
                prefixIcon: const Icon(Icons.email_outlined),
              ),
            ),
            const SizedBox(height: 16),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(_error!,
                    style: const TextStyle(color: AppTheme.error)),
              ),
            if (_sentTo != null && _error == null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  tr('If an account exists for {email}, we have sent a link '
                      'to reset the password. Check your inbox and spam '
                      'folder.', {'email': _sentTo!}),
                  style: const TextStyle(color: AppTheme.success),
                ),
              ),
            SizedBox(
              height: 52,
              child: FilledButton(
                key: const Key('sendReset'),
                onPressed: _sending ? null : _send,
                child: _sending
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: Colors.white,
                        ),
                      )
                    : Text(tr('Send reset link')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
