import 'dart:async';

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
import '../services/auth_rules.dart';
import '../services/role_invite_service.dart';
import '../services/quick_lock.dart';
import 'forgot_password_screen.dart';
import 'verify_email_screen.dart';
import 'set_email_password_screen.dart';
import 'choose_role_screen.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import '../../../core/l10n/app_language.dart';
import '../../../core/session/session_profile.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen>
    with WidgetsBindingObserver {
  /// The account is hidden until the phone's own lock confirms the user.
  bool locked = false;
  bool _autoTried = false;
  bool unlocking = false;
  DateTime? _pausedAt;

  String get _unlockReason => tr('Unlock DoodhFlow');

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (role == null) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      // Not while the phone's own unlock prompt is showing.
      if (!unlocking) _pausedAt ??= DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final lock = !locked && QuickLockRules.lockOnResume(
        enabled: SessionProfile.quickUnlockOn.value,
        pausedAt: _pausedAt,
        now: DateTime.now(),
      );
      if (!unlocking) _pausedAt = null;
      if (lock) {
        setState(() => locked = true);
        _unlock();
      }
    }
  }

  Future<void> _unlock() async {
    if (unlocking) return;
    setState(() => unlocking = true);
    final ok = await QuickLock.unlock(_unlockReason);
    if (!mounted) return;
    setState(() {
      unlocking = false;
      if (ok) locked = false;
    });
    _pausedAt = null;
  }

  Future<void> _setQuickUnlock(bool on) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    if (on) {
      if (!await QuickLock.available()) {
        _snack(tr('This phone has no fingerprint, face or screen lock set up.'));
        return;
      }
      unlocking = true;
      final done = await QuickLock.enable(uid, _unlockReason);
      unlocking = false;
      _pausedAt = null;
      SessionProfile.quickUnlockOn.value = done;
      if (done) _snack(tr('Quick unlock is on for this phone.'));
    } else {
      await QuickLock.disable();
      SessionProfile.quickUnlockOn.value = false;
    }
  }

  /// After an email login: offer quick unlock once, if the phone has a lock.
  Future<void> _offerQuickUnlock() async {
    if (SessionProfile.quickUnlockOn.value || !await QuickLock.available()) {
      return;
    }
    if (!mounted) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Quick unlock')),
        content: Text(tr('Open DoodhFlow next time with your fingerprint, '
            'face or phone screen lock instead of typing your password? You '
            'can turn it off in your profile.')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Not now')),
          ),
          FilledButton(
            key: const Key('enableQuickUnlock'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Turn on')),
          ),
        ],
      ),
    );
    if (yes == true) await _setQuickUnlock(true);
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(text)));
  }

  Widget _buildLocked() {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DoodhFlowLogo(size: 90),
                const SizedBox(height: 24),
                Text(tr('DoodhFlow is locked'),
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                Text(tr('Use your fingerprint, face or phone screen lock.'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppTheme.secondaryText)),
                const SizedBox(height: 24),
                FilledButton.icon(
                  key: const Key('unlockButton'),
                  icon: const Icon(Icons.fingerprint),
                  label: Text(tr('Unlock')),
                  onPressed: unlocking ? null : _unlock,
                ),
                const SizedBox(height: 8),
                TextButton(
                  key: const Key('lockedLogout'),
                  onPressed: unlocking || loading ? null : logout,
                  child: Text(tr('Log out and use email')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  final AuthService _authService = AuthService();

  final emailController = TextEditingController();
  final passwordController = TextEditingController();

  bool loading = false;
  bool restoring = true;
  bool hidePassword = true;
  bool testing = false;

  /// Signed-in step: null while signed out.
  SessionStage? stage;

  /// Roles this login holds; [choosingRole] shows the workspace chooser.
  List<String> roles = const [];
  bool choosingRole = false;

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
    WidgetsBinding.instance.addObserver(this);
    SessionProfile.setQuickUnlock = _setQuickUnlock;
    restoreSession();
  }

  // ==========================================
  // AUTOMATIC LOGIN
  // ==========================================

  Future<void> restoreSession() async {
    try {
      final user = await FirebaseAuth.instance.authStateChanges().first;

      if (user == null) return;

      // Lock before the account is shown (only for the login that turned
      // quick unlock on; any other login's link is removed).
      final enabled = await QuickLock.enabledUid();
      if (enabled != null && enabled != user.uid) await QuickLock.disable();
      final lock = QuickLockRules.lockOnStart(
          enabledUid: enabled, currentUid: user.uid);
      SessionProfile.quickUnlockOn.value = lock;
      if (lock && mounted) setState(() => locked = true);

      if (!await _openSession()) {
        await _authService.logout(force: true);

        throw StateError('User access not configured');
      }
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
  // SESSION STEPS
  // ==========================================

  /// Moves a signed-in login on: email setup (old code-login customers),
  /// email verification, then the profile of [chosen] role (or the main
  /// role). False when the login has no access configured.
  Future<bool> _openSession({String? chosen}) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return false;

    final next = AuthRules.sessionStage(
      isAnonymous: user.isAnonymous,
      emailVerified: user.emailVerified,
    );
    if (next != SessionStage.loadProfile) {
      if (mounted) setState(() => stage = next);
      return true;
    }

    final profile = await _authService.getUserProfile(role: chosen);
    if (profile == null) return false;
    if (!mounted) return true;

    final held = (profile['roles'] as List?)?.cast<String>() ??
        [profile['role'] as String];

    setState(() {
      stage = SessionStage.loadProfile;
      roles = held;
      choosingRole = chosen == null && held.length > 1;
      role = profile['role'] as String;
      userName = profile['name']?.toString();
      userId = profile['userId']?.toString();
      businessName = profile['businessName']?.toString();
      error = null;
    });
    _setSession(profile);
    if (chosen == null) unawaited(_offerInvites());
    return true;
  }

  /// Offers the owner's pending role invites for this login's verified
  /// email. Accepting adds the role to this same login; it then appears
  /// in Switch role.
  /// Invites already shown in this app session ("Not now" waits for the
  /// next login instead of asking again and again).
  final Set<String> _offeredInvites = {};

  Future<void> _offerInvites() async {
    final service = RoleInviteService();
    List<RoleInvite> invites;
    try {
      invites = await service.pendingFor(CurrentBusiness.id);
    } catch (e) {
      debugPrint('Role invites error: $e');
      return;
    }
    for (final invite in invites) {
      if (!mounted) return;
      if (!_offeredInvites.add(invite.id)) continue;
      final roleName = invite.role == 'milkman'
          ? tr('Milkman Dashboard')
          : tr('Customer Dashboard');
      final usable = RoleInviteService.canAccept(invite, held: roles);
      // 'accept', 'decline' or null (Not now).
      final choice = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr('New workspace invitation')),
          content: Text(usable
              ? tr('{dairy} invited you to also use {role} as {name}, with '
                    'this same login.', {
                  'dairy': businessName ?? '',
                  'role': roleName,
                  'name': invite.name,
                })
              : tr('{dairy} invited you to {role} as {name}, but this login '
                    'already has that role. Decline it, and ask the owner to '
                    'use another email for {name}.', {
                  'dairy': businessName ?? '',
                  'role': roleName,
                  'name': invite.name,
                })),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('Not now')),
            ),
            TextButton(
              key: const Key('declineInvite'),
              style: TextButton.styleFrom(foregroundColor: AppTheme.error),
              onPressed: () => Navigator.pop(context, 'decline'),
              child: Text(tr('Decline')),
            ),
            if (usable)
              FilledButton(
                key: const Key('acceptInvite'),
                onPressed: () => Navigator.pop(context, 'accept'),
                child: Text(tr('Accept')),
              ),
          ],
        ),
      );
      if (choice == null || !mounted) continue;
      if (choice == 'decline') {
        try {
          await service.decline(invite);
          _snack(tr('Invitation declined.'));
        } catch (e) {
          debugPrint('Decline invite error: $e');
          _snack(tr('Unable to save. Please try again.'));
        }
        continue;
      }
      try {
        await service.accept(invite);
        final profile = await _authService.getUserProfile(role: role);
        if (!mounted || profile == null) return;
        setState(() {
          roles = (profile['roles'] as List?)?.cast<String>() ?? roles;
        });
        _setSession(profile);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(tr('Invitation accepted. Use Switch role in your '
              'profile to open it.')),
        ));
      } catch (e) {
        debugPrint('Accept invite error: $e');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(tr('Unable to save. Please try again.')),
          ));
        }
      }
    }
  }

  /// Opens the workspace for [next], one of this login's own roles.
  Future<void> switchToRole(String next) async {
    if (!roles.contains(next)) return;
    setState(() => restoring = true);
    try {
      if (!await _openSession(chosen: next)) {
        throw StateError('User access not configured');
      }
    } catch (e) {
      if (mounted) setState(() => error = getErrorMessage(e));
    } finally {
      if (mounted) setState(() => restoring = false);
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

      // A different login on this phone never uses the previous one's
      // quick unlock.
      final uid = FirebaseAuth.instance.currentUser?.uid;
      final enabled = await QuickLock.enabledUid();
      if (enabled != null && enabled != uid) await QuickLock.disable();
      SessionProfile.quickUnlockOn.value = enabled != null && enabled == uid;

      if (!await _openSession()) {
        throw StateError('User access not configured');
      }

      passwordController.clear();
      if (role != null) unawaited(_offerQuickUnlock());
    } catch (e) {
      try {
        await _authService.logout(force: true);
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

  /// Asks before discarding changes that never reached the server.
  Future<bool> confirmDiscardUnsynced() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Changes not synced yet')),
        content: Text(tr('Some changes made on this phone (such as '
            'deliveries) have not reached the server. Connect to the '
            'internet and wait a moment before logging out. If you log '
            'out now, these changes will be lost.')),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Stay logged in')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: AppTheme.error),
            child: Text(tr('Log out and lose changes')),
          ),
        ],
      ),
    );
    return discard == true;
  }

  /// Profile card details, from the trusted profile just loaded.
  void _setSession(Map<String, dynamic> profile) {
    SessionProfile.current.value = SessionProfile(
      name: profile['name']?.toString() ?? '',
      role: profile['role']?.toString() ?? '',
      email: _authService.email,
      phone: profile['phone']?.toString() ?? '',
      businessName: profile['businessName']?.toString() ?? '',
      roles: roles,
    );
    SessionProfile.switchRole = roles.length > 1
        ? () {
            if (mounted) setState(() => choosingRole = true);
          }
        : null;
  }

  Future<void> logout() async {
    if (loading || testing) return;

    setState(() {
      loading = true;
    });

    try {
      try {
        await _authService.logout();
      } on PendingChangesException {
        if (!mounted || !await confirmDiscardUnsynced()) return;
        await _authService.logout(force: true);
      }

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
        stage = null;
        roles = const [];
        choosingRole = false;
      });
      SessionProfile.current.value = null;
      SessionProfile.switchRole = null;
      // Logout removes this phone's quick unlock for the account.
      await QuickLock.disable();
      SessionProfile.quickUnlockOn.value = false;
      if (mounted) setState(() => locked = false);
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
    WidgetsBinding.instance.removeObserver(this);
    if (SessionProfile.setQuickUnlock == _setQuickUnlock) {
      SessionProfile.setQuickUnlock = null;
    }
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

    if (locked) {
      if (!unlocking && _pausedAt == null && !_autoTried) {
        _autoTried = true;
        WidgetsBinding.instance.addPostFrameCallback((_) => _unlock());
      }
      return _buildLocked();
    }
    _autoTried = false;

    // Old code-login customers choose an email and password once.
    if (stage == SessionStage.setEmail) {
      return SetEmailPasswordScreen(
        link: _authService.upgradeAnonymous,
        onDone: () => setState(() => stage = SessionStage.verifyEmail),
        onLogout: logout,
      );
    }

    // No role sees business data until its email is verified.
    if (stage == SessionStage.verifyEmail) {
      return VerifyEmailScreen(
        email: _authService.email,
        onResend: _authService.sendEmailVerification,
        onCheck: () async {
          final verified = await _authService.reloadEmailVerified();
          if (verified && mounted) {
            setState(() => restoring = true);
            try {
              if (!await _openSession()) {
                await _authService.logout(force: true);
                if (mounted) {
                  setState(() {
                    stage = null;
                    error = tr('Your account access is not configured.');
                  });
                }
              }
            } finally {
              if (mounted) setState(() => restoring = false);
            }
          }
          return verified;
        },
        onLogout: logout,
      );
    }

    if (choosingRole) {
      return ChooseRoleScreen(
        name: userName ?? '',
        roles: roles,
        onChoose: (next) {
          setState(() => choosingRole = false);
          if (next != role) switchToRole(next);
        },
        onLogout: logout,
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

                // Developer check; never shown in release builds.
                if (kDebugMode) ...[
                  FilledButton(
                    onPressed: testing || loading ? null : testSecurity,
                    child: Text(
                        testing ? tr('Testing...') : tr('Run Security Test')),
                  ),
                  const SizedBox(height: 14),
                ],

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

                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: loading
                              ? null
                              : () => Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => ForgotPasswordScreen(
                                        initialEmail: emailController.text,
                                        sendReset:
                                            _authService.sendPasswordReset,
                                      ),
                                    ),
                                  ),
                          child: Text(tr('Forgot password?')),
                        ),
                      ),

                      const SizedBox(height: 8),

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
