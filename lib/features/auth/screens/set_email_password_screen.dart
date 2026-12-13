import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/l10n/app_language.dart';
import '../services/auth_rules.dart';

typedef LinkEmail = Future<void> Function({
  required String email,
  required String password,
});

/// One-time step for customers who signed in with a retired login code:
/// they choose an email and password for the same account, so their
/// records stay linked. Afterwards they log in like everyone else.
class SetEmailPasswordScreen extends StatefulWidget {
  final LinkEmail link;
  final VoidCallback onDone;
  final VoidCallback onLogout;

  const SetEmailPasswordScreen({
    super.key,
    required this.link,
    required this.onDone,
    required this.onLogout,
  });

  @override
  State<SetEmailPasswordScreen> createState() =>
      _SetEmailPasswordScreenState();
}

class _SetEmailPasswordScreenState extends State<SetEmailPasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  bool _hide = true;
  String? _error;

  static final _letter = RegExp(r'[A-Za-z]');
  static final _digit = RegExp(r'[0-9]');

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.link(
        email: _email.text.trim().toLowerCase(),
        password: _password.text,
      );
      if (mounted) widget.onDone();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is StateError
            ? tr(e.message.toString())
            : tr('Something went wrong. Please try again.');
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Set your email and password')),
        actions: [
          IconButton(
            tooltip: tr('Logout'),
            icon: const Icon(Icons.logout),
            onPressed: _busy ? null : widget.onLogout,
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  tr('DoodhFlow now uses email and password for everyone. Choose them once; your account, deliveries and bills stay the same.'),
                  style: const TextStyle(color: AppTheme.secondaryText),
                ),
                const SizedBox(height: 20),
                TextFormField(
                  key: const Key('newEmail'),
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  decoration: InputDecoration(
                    labelText: tr('Email'),
                    prefixIcon: const Icon(Icons.email_outlined),
                  ),
                  validator: (v) => AuthRules.validEmail(v ?? '')
                      ? null
                      : tr('Please enter a valid email address.'),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  key: const Key('newPassword'),
                  controller: _password,
                  obscureText: _hide,
                  decoration: InputDecoration(
                    labelText: tr('Password'),
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: IconButton(
                      icon: Icon(
                        _hide ? Icons.visibility : Icons.visibility_off,
                      ),
                      onPressed: () => setState(() => _hide = !_hide),
                    ),
                  ),
                  validator: (v) {
                    final p = v ?? '';
                    return p.length >= 8 &&
                            _letter.hasMatch(p) &&
                            _digit.hasMatch(p)
                        ? null
                        : tr(
                            'Use at least 8 characters, with a letter and a number.',
                          );
                  },
                ),
                const SizedBox(height: 14),
                TextFormField(
                  key: const Key('confirmPassword'),
                  controller: _confirm,
                  obscureText: _hide,
                  decoration: InputDecoration(
                    labelText: tr('Confirm password'),
                    prefixIcon: const Icon(Icons.lock_outline),
                  ),
                  validator: (v) => v == _password.text
                      ? null
                      : tr('The passwords do not match.'),
                ),
                const SizedBox(height: 16),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      _error!,
                      style: const TextStyle(color: AppTheme.error),
                    ),
                  ),
                FilledButton(
                  key: const Key('saveEmailLogin'),
                  onPressed: _busy ? null : _save,
                  child: _busy
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(tr('Save and verify email')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
