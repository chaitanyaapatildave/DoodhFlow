import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/l10n/app_language.dart';
import '../../auth/services/auth_service.dart';

/// Sign-up for a new dairy. The new login becomes its owner. Milkman and
/// customer logins are still linked with demo-database/link-users.cjs.
class CreateBusinessScreen extends StatefulWidget {
  const CreateBusinessScreen({super.key});

  @override
  State<CreateBusinessScreen> createState() => _CreateBusinessScreenState();
}

class _CreateBusinessScreenState extends State<CreateBusinessScreen> {
  final _business = TextEditingController();
  final _owner = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();

  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_business, _owner, _phone, _email, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> create() async {
    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      if (!_email.text.contains('@')) {
        throw StateError('Please enter a valid email address.');
      }
      if (_password.text.length < 8) {
        throw StateError('Password must be at least 8 characters.');
      }

      await AuthService().createBusiness(
        email: _email.text,
        password: _password.text,
        businessName: _business.text,
        ownerName: _owner.text,
        phone: _phone.text,
      );

      if (!mounted) return;
      // Back to the login screen, which now finds the signed-in owner.
      Navigator.pop(context, true);
    } on StateError catch (e) {
      setState(() => _error = tr(e.message));
    } on FirebaseAuthException catch (e) {
      setState(() => _error = switch (e.code) {
        'email-already-in-use' => tr('This email already has an account. Sign in instead.'),
        'weak-password' => tr('Password must be at least 8 characters.'),
        'invalid-email' => tr('Please enter a valid email address.'),
        'network-request-failed' => tr('Check your internet connection.'),
        'operation-not-allowed' => tr('Email sign-up is turned off in Firebase. Enable Email/Password in Firebase Authentication.'),
        _ => '${tr('Unable to create the dairy. Please try again.')} (${e.code})',
      });
    } on FirebaseException catch (e) {
      debugPrint('Create business error: $e');
      setState(() => _error = e.code == 'permission-denied'
          ? tr('Sign-up is not enabled on the server yet. Publish the latest Firestore rules, then try again.')
          : '${tr('Unable to create the dairy. Please try again.')} (${e.code})');
    } catch (e) {
      debugPrint('Create business error: $e');
      setState(() => _error = tr('Unable to create the dairy. Please try again.'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: Text(tr('Start a new dairy')),
        actions: const [LanguageButton()],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            tr('Create your dairy account. You will be its owner and can add milk types, delivery staff and customers.'),
            style: const TextStyle(color: AppTheme.secondaryText),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _business,
            decoration: InputDecoration(labelText: tr('Business name')),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _owner,
            decoration: InputDecoration(labelText: tr('Your name')),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            maxLength: 10,
            decoration: InputDecoration(labelText: tr('Phone')),
          ),
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            decoration: InputDecoration(labelText: tr('Email address')),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _password,
            obscureText: true,
            decoration: InputDecoration(labelText: tr('Password')),
          ),
          const SizedBox(height: 16),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(_error!, style: const TextStyle(color: AppTheme.error)),
            ),
          FilledButton(
            onPressed: _saving ? null : create,
            child: Text(_saving ? tr('Creating...') : tr('Create Dairy')),
          ),
        ],
      ),
    );
  }
}
