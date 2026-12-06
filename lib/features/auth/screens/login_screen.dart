import '../../../core/business/current_business.dart';
import '../../onboarding/screens/create_business_screen.dart';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../owner_dashboard/screens/owner_dashboard_screen.dart';
import '../../milkman/screens/milkman_home_screen.dart';
import '../../customer_portal/screens/customer_home_screen.dart';
import '../../../app/theme/app_theme.dart';
import '../../../core/widgets/doodhflow_logo.dart';
import '../services/auth_service.dart';
import '../../../core/l10n/app_language.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final AuthService _authService = AuthService();

  final emailController = TextEditingController();
  final passwordController = TextEditingController();

  bool loading = false;
  bool restoring = true;
  bool hidePassword = true;
  bool testing = false;

  String? role;
  String? userName;
  String? userId;
  String? businessName;
  String? error;

  // ==========================================
  // INITIAL SESSION CHECK
  // ==========================================

  @override
  void initState() {
    super.initState();
    restoreSession();
  }

  // ==========================================
  // AUTOMATIC LOGIN
  // ==========================================

  Future<void> restoreSession() async {
    try {
      final user = await FirebaseAuth.instance.authStateChanges().first;

      if (user == null) return;

      final profile = await _authService.getUserProfile();

      if (profile == null) {
        await _authService.logout();

        throw StateError('User access not configured');
      }

      if (!mounted) return;

      setState(() {
        role = profile['role'] as String;
        userName = profile['name']?.toString();
        userId = profile['userId']?.toString();
        businessName = profile['businessName']?.toString();
        error = null;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        error = tr('Unable to restore session. Please sign in again.');
      });
    } finally {
      if (mounted) {
        setState(() {
          restoring = false;
        });
      }
    }
  }

  // ==========================================
  // LOGIN
  // ==========================================

  Future<void> login() async {
    if (loading || restoring) return;

    final email = emailController.text.trim();
    final password = passwordController.text;

    if (email.isEmpty || password.isEmpty) {
      setState(() {
        error = tr('Please enter your email and password.');
      });
      return;
    }

    if (!email.contains('@')) {
      setState(() {
        error = tr('Please enter a valid email address.');
      });
      return;
    }

    FocusScope.of(context).unfocus();

    setState(() {
      loading = true;
      error = null;
    });

    try {
      await _authService.login(email: email, password: password);

      final profile = await _authService.getUserProfile();

      if (profile == null) {
        throw StateError('User access not configured');
      }

      if (!mounted) return;

      setState(() {
        role = profile['role'] as String;
        userName = profile['name']?.toString();
        userId = profile['userId']?.toString();
        businessName = profile['businessName']?.toString();
      });

      passwordController.clear();
    } catch (e) {
      try {
        await _authService.logout();
      } catch (_) {
        // Preserve the original login error.
      }

      if (mounted) {
        setState(() {
          error = getErrorMessage(e);
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          loading = false;
        });
      }
    }
  }

  // ==========================================
  // FRIENDLY ERROR MESSAGES
  // ==========================================

  String getErrorMessage(Object exception) {
    if (exception is FirebaseAuthException) {
      switch (exception.code) {
        case 'invalid-email':
          return tr('Please enter a valid email address.');

        case 'user-not-found':
        case 'wrong-password':
        case 'invalid-credential':
          return tr('Incorrect email or password.');

        case 'user-disabled':
          return tr('Your account has been disabled.');

        case 'network-request-failed':
          return tr('Check your internet connection.');

        case 'too-many-requests':
          return tr('Too many attempts. Please try again later.');

        default:
          return tr('Unable to sign in. Please try again.');
      }
    }

    if (exception is FirebaseException) {
      if (exception.code == 'permission-denied') {
        return tr('You do not have permission to access this account.');
      }

      if (exception.code == 'unavailable') {
        return tr('Database unavailable. Check your connection.');
      }
    }

    if (exception is StateError) {
      return tr('Your account access is not configured.');
    }

    return tr('Something went wrong. Please try again.');
  }

  // ==========================================
  // SECURITY TESTING
  // ==========================================

  Future<void> testSecurity() async {
    if (testing || role == null) return;

    setState(() {
      testing = true;
    });

    final business = FirebaseFirestore.instance
        .collection('businesses')
        .doc(CurrentBusiness.id);

    final tests = <String, bool>{
      'customers/customer_001': true,

      'invoices/customer_001_2026-11': role != 'milkman',

      'customers/customer_002': role == 'owner',

      'invoices/customer_002_2026-11': role == 'owner',
    };

    if (role == 'milkman') {
      tests.remove('customers/customer_002');
    }

    final results = <String>[];

    try {
      for (final entry in tests.entries) {
        try {
          final parts = entry.key.split('/');

          final doc = await business
              .collection(parts[0])
              .doc(parts[1])
              .get(const GetOptions(source: Source.server));

          final passed = entry.value && doc.exists;

          results.add('${passed ? "PASS" : "FAIL"}: ${entry.key}');
        } on FirebaseException catch (e) {
          final passed = !entry.value && e.code == 'permission-denied';

          results.add(
            '${passed ? "PASS" : "FAIL"}: '
            '${entry.key} (${e.code})',
          );
        }
      }

      if (!mounted) return;

      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr('Security Test Results')),
          content: SingleChildScrollView(child: Text(results.join('\n\n'))),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('Close')),
            ),
          ],
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          testing = false;
        });
      }
    }
  }

  // ==========================================
  // LOGOUT
  // ==========================================

  Future<void> logout() async {
    if (loading || testing) return;

    setState(() {
      loading = true;
    });

    try {
      await _authService.logout();

      if (!mounted) return;

      emailController.clear();
      passwordController.clear();

      setState(() {
        role = null;
        userName = null;
        userId = null;
        businessName = null;
        error = null;
        hidePassword = true;
      });
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Unable to logout. Try again.'))),
      );
    } finally {
      if (mounted) {
        setState(() {
          loading = false;
        });
      }
    }
  }

  // ==========================================
  // DISPOSE
  // ==========================================

  @override
  void dispose() {
    emailController.dispose();
    passwordController.dispose();
    super.dispose();
  }

  // ==========================================
  // MAIN SCREEN
  // ==========================================

  @override
  Widget build(BuildContext context) {
    if (restoring) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DoodhFlowLogo(size: 90),

              SizedBox(height: 28),

              CircularProgressIndicator(),

              SizedBox(height: 20),

              Text(tr('Verifying your session...'),
                style: TextStyle(color: AppTheme.secondaryText),
              ),
            ],
          ),
        ),
      );
    }

    if (role == 'owner') {
      return OwnerDashboardScreen(
        userName: userName ?? tr('Owner'),
        onLogout: logout,
      );
    }

    if (role == 'milkman' && userId != null) {
      return MilkmanHomeScreen(
        milkmanId: userId!,
        userName: userName ?? tr('Milkman'),
        onLogout: logout,
      );
    }

    if (role == 'customer' && userId != null) {
      return CustomerHomeScreen(
        customerId: userId!,
        userName: userName ?? tr('Customer'),
        onLogout: logout,
      );
    }

    // Fallback only if a profile is missing its user id.
    if (role != null) {
      return buildDashboard();
    }

    return buildLoginScreen();
  }

  // ==========================================
  // TEMPORARY ROLE DASHBOARD
  // ==========================================

  Widget buildDashboard() {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('DoodhFlow')),
        actions: [
          IconButton(
            tooltip: tr('Logout'),
            onPressed: loading || testing ? null : logout,
            icon: const Icon(Icons.logout),
          ),
        ],
      ),

      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),

            child: Column(
              mainAxisSize: MainAxisSize.min,

              children: [
                const Icon(
                  Icons.check_circle,
                  color: AppTheme.success,
                  size: 80,
                ),

                const SizedBox(height: 24),

                Text(
                  '${role!.toUpperCase()} DASHBOARD',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.navy,
                  ),
                ),

                const SizedBox(height: 16),

                Text(
                  'Welcome, $userName',
                  style: const TextStyle(fontSize: 18),
                ),

                const SizedBox(height: 8),

                Text(businessName ?? ''),

                const SizedBox(height: 24),

                Text(tr('Firebase Login Successful'),
                  style: TextStyle(color: AppTheme.success),
                ),

                const SizedBox(height: 8),

                Text(tr('Firestore Connection Successful'),
                  style: TextStyle(color: AppTheme.success),
                ),

                const SizedBox(height: 28),

                FilledButton(
                  onPressed: testing || loading ? null : testSecurity,
                  child: Text(testing ? tr('Testing...') : tr('Run Security Test')),
                ),

                const SizedBox(height: 14),

                OutlinedButton(
                  onPressed: loading || testing ? null : logout,
                  child: Text(loading ? tr('Logging out...') : tr('Logout')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ==========================================
  // PREMIUM LOGIN SCREEN
  // ==========================================

  Widget buildLoginScreen() {
    return Scaffold(
      backgroundColor: AppTheme.background,

      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: const [LanguageButton()],
      ),

      body: SafeArea(
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,

          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,

            children: [
              // BRAND HEADER
              Container(
                padding: const EdgeInsets.fromLTRB(24, 40, 24, 42),

                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Color(0xFF102A43),
                      Color(0xFF1246C4),
                      Color(0xFF155EEF),
                    ],

                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),

                  borderRadius: BorderRadius.only(
                    bottomLeft: Radius.circular(36),
                    bottomRight: Radius.circular(36),
                  ),
                ),

                child: Column(
                  children: [
                    DoodhFlowLogo(size: 95),

                    SizedBox(height: 22),

                    Text(tr('DoodhFlow'),
                      style: TextStyle(
                        fontSize: 36,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        letterSpacing: -1,
                      ),
                    ),

                    SizedBox(height: 8),

                    Text(tr('Smart Milk. Simple Management.'),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 14, color: Color(0xFFDBEAFE)),
                    ),
                  ],
                ),
              ),

              // LOGIN FORM
              Padding(
                padding: const EdgeInsets.all(26),

                child: AutofillGroup(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,

                    children: [
                      const SizedBox(height: 8),

                      Text(tr('Welcome back!'),
                        style: TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.navy,
                          letterSpacing: -0.8,
                        ),
                      ),

                      const SizedBox(height: 8),

                      Text(tr('Sign in to your DoodhFlow account.'),
                        style: TextStyle(
                          fontSize: 15,
                          color: AppTheme.secondaryText,
                        ),
                      ),

                      const SizedBox(height: 32),

                      // EMAIL
                      Text(tr('Email address'),
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: AppTheme.navy,
                        ),
                      ),

                      const SizedBox(height: 10),

                      TextField(
                        controller: emailController,
                        enabled: !loading,

                        keyboardType: TextInputType.emailAddress,

                        textInputAction: TextInputAction.next,

                        autofillHints: const [AutofillHints.email],

                        autocorrect: false,

                        decoration: InputDecoration(
                          hintText: tr('Enter your email'),

                          prefixIcon: Icon(Icons.email_outlined),
                        ),
                      ),

                      const SizedBox(height: 22),

                      // PASSWORD
                      Text(tr('Password'),
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: AppTheme.navy,
                        ),
                      ),

                      const SizedBox(height: 10),

                      TextField(
                        controller: passwordController,
                        enabled: !loading,
                        obscureText: hidePassword,

                        autocorrect: false,
                        enableSuggestions: false,

                        textInputAction: TextInputAction.done,

                        autofillHints: const [AutofillHints.password],

                        onSubmitted: (_) {
                          if (!loading) login();
                        },

                        decoration: InputDecoration(
                          hintText: tr('Enter your password'),

                          prefixIcon: const Icon(Icons.lock_outline_rounded),

                          suffixIcon: IconButton(
                            tooltip: hidePassword
                                ? tr('Show password')
                                : tr('Hide password'),

                            icon: Icon(
                              hidePassword
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                            ),

                            onPressed: () {
                              setState(() {
                                hidePassword = !hidePassword;
                              });
                            },
                          ),
                        ),
                      ),

                      const SizedBox(height: 20),

                      // ERROR MESSAGE
                      if (error != null)
                        Container(
                          width: double.infinity,

                          margin: const EdgeInsets.only(bottom: 18),

                          padding: const EdgeInsets.all(14),

                          decoration: BoxDecoration(
                            color: const Color(0xFFFEF2F2),

                            borderRadius: BorderRadius.circular(12),
                          ),

                          child: Row(
                            children: [
                              const Icon(
                                Icons.error_outline,
                                color: AppTheme.error,
                              ),

                              const SizedBox(width: 10),

                              Expanded(
                                child: Text(
                                  error!,

                                  style: const TextStyle(
                                    color: AppTheme.error,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),

                      // SIGN IN BUTTON
                      SizedBox(
                        width: double.infinity,
                        height: 56,

                        child: FilledButton(
                          onPressed: loading ? null : login,

                          child: loading
                              ? const SizedBox(
                                  width: 24,
                                  height: 24,

                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                    color: Colors.white,
                                  ),
                                )
                              : Row(
                                  mainAxisAlignment: MainAxisAlignment.center,

                                  children: [
                                    Text(tr('Sign In')),

                                    SizedBox(width: 12),

                                    Icon(Icons.arrow_forward_rounded),
                                  ],
                                ),
                        ),
                      ),

                      const SizedBox(height: 12),

                      TextButton(
                        onPressed: loading
                            ? null
                            : () async {
                                final created = await Navigator.push<bool>(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        const CreateBusinessScreen(),
                                  ),
                                );
                                if (created == true) restoreSession();
                              },
                        child: Text(tr('New dairy? Create an account')),
                      ),

                      const SizedBox(height: 14),

                      // SECURITY LABEL
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,

                        children: [
                          Icon(
                            Icons.verified_user_outlined,
                            color: AppTheme.success,
                            size: 18,
                          ),

                          SizedBox(width: 8),

                          Flexible(
                            child: Text(tr('Protected by Firebase Authentication'),

                              style: TextStyle(
                                color: AppTheme.secondaryText,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 26),

                      const Divider(),

                      const SizedBox(height: 20),

                      // COMPANY BRANDING
                      Center(
                        child: Column(
                          children: [
                            Text(tr('POWERED BY'),

                              style: TextStyle(
                                fontSize: 10,
                                letterSpacing: 2,
                                color: AppTheme.secondaryText,
                              ),
                            ),

                            SizedBox(height: 6),

                            Text(tr('TechMitraCraft'),

                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: AppTheme.navy,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
