import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../models/catalog_models.dart';
import '../services/catalog_service.dart';
import '../services/milkman_login_service.dart';
import '../../auth/services/auth_rules.dart';
import '../../../core/l10n/app_language.dart';

/// Details entered in the Add / Edit Milkman form.
class MilkmanDetails {
  final String name;
  final String phone;
  final String email;
  final String address;

  const MilkmanDetails(this.name, this.phone, this.email, this.address);
}

/// The one Add / Edit Milkman form: name, mobile, email and address.
/// The email is asked for only when adding; it becomes the milkman's
/// login, which they activate from the setup email.
class MilkmanForm extends StatefulWidget {
  final String title;
  final MilkmanModel? milkman;

  const MilkmanForm({super.key, required this.title, this.milkman});

  bool get isNew => milkman == null;

  @override
  State<MilkmanForm> createState() => _MilkmanFormState();
}

class _MilkmanFormState extends State<MilkmanForm> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.milkman?.name);
  late final _phone = TextEditingController(text: widget.milkman?.phone);
  final _email = TextEditingController();
  late final _address = TextEditingController(text: widget.milkman?.address);

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _email.dispose();
    _address.dispose();
    super.dispose();
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(
      context,
      MilkmanDetails(
        _name.text.trim(),
        _phone.text.trim(),
        _email.text.trim(),
        _address.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                key: const Key('milkmanName'),
                controller: _name,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  labelText: tr('Full name'),
                  prefixIcon: const Icon(Icons.person_outline),
                ),
                validator: (v) => _t(CatalogService.validateName(v ?? '')),
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('milkmanPhone'),
                controller: _phone,
                keyboardType: TextInputType.phone,
                maxLength: 10,
                decoration: InputDecoration(
                  labelText: tr('Mobile number'),
                  prefixIcon: const Icon(Icons.phone_outlined),
                  counterText: '',
                ),
                validator: (v) => (v ?? '').trim().isEmpty
                    ? tr('Enter a 10-digit mobile number.')
                    : _t(CatalogService.validatePhone(v ?? '')),
              ),
              if (widget.isNew) ...[
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('milkmanEmail'),
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: InputDecoration(
                    labelText: tr('Email (login ID)'),
                    prefixIcon: const Icon(Icons.email_outlined),
                    helperText: tr(
                      'A link to verify and set a password is sent here.',
                    ),
                    helperMaxLines: 2,
                  ),
                  validator: (v) => AuthRules.validEmail(v ?? '')
                      ? null
                      : tr('Please enter a valid email address.'),
                ),
              ],
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('milkmanAddress'),
                controller: _address,
                minLines: 2,
                maxLines: 3,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  labelText: tr('Address'),
                  prefixIcon: const Icon(Icons.home_outlined),
                ),
                validator: (v) => (v ?? '').trim().isEmpty
                    ? tr('Enter the complete address.')
                    : _t(CatalogService.validateAddress(v ?? '')),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Cancel')),
        ),
        FilledButton(
          key: const Key('saveMilkman'),
          onPressed: _save,
          child: Text(tr('Save')),
        ),
      ],
    );
  }

  static String? _t(String? message) => message == null ? null : tr(message);
}

/// Owner screen: delivery staff.
class MilkmenScreen extends StatefulWidget {
  const MilkmenScreen({super.key});

  @override
  State<MilkmenScreen> createState() => _MilkmenScreenState();
}

class _MilkmenScreenState extends State<MilkmenScreen> {
  final CatalogService _service = CatalogService();
  final MilkmanLoginService _logins = MilkmanLoginService();

  List<MilkmanModel> _milkmen = [];
  Map<String, MilkmanLogin> _loginById = {};
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    if (!mounted) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final milkmen = await _service.getMilkmen();

      // Login status is extra information: the list still shows without it.
      var logins = <String, MilkmanLogin>{};
      try {
        logins = await _logins.getLogins();
      } catch (e) {
        debugPrint('Milkman logins load error: $e');
      }

      if (!mounted) return;

      setState(() {
        // Removed milkmen stay in the database for history only.
        _milkmen = milkmen.where((m) => !m.isArchived).toList();
        _loginById = logins;
      });
    } catch (e) {
      debugPrint('Milkmen load error: $e');

      if (mounted) setState(() => _error = 'Unable to load delivery staff.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _show(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  String _messageFor(Object e) => e is StateError
      ? tr(e.message.toString())
      : e is FirebaseException && e.code == 'permission-denied'
      ? tr('Not allowed. Make sure the latest Firestore rules are deployed.')
      : tr('Unable to save. Please try again.');

  bool _lastSaveOk = false;

  Future<void> save(Future<void> Function() action, String done) async {
    setState(() => _saving = true);
    _lastSaveOk = false;

    try {
      await action();
      _lastSaveOk = true;

      if (!mounted) return;
      if (done.isNotEmpty) _show(done);
      await load();
    } catch (e) {
      debugPrint('Milkman save error: $e');

      if (mounted) _show(_messageFor(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// One form: the milkman is added, then their login is created and the
  /// verification / password-setup email sent.
  Future<void> addMilkman() async {
    final details = await showDialog<MilkmanDetails>(
      context: context,
      builder: (_) => MilkmanForm(title: tr('Add Milkman')),
    );

    if (details == null || !mounted) return;

    setState(() => _saving = true);
    String? id;
    try {
      id = await _service.addMilkman(
        name: details.name,
        phone: details.phone,
        address: details.address,
      );
      final result = await _logins.createLogin(
        milkmanId: id,
        email: details.email,
      );
      if (mounted) {
        _show(
          result == LoginResult.invited
              ? _invitedMessage(details.name, details.email)
              : tr(
                  '{name} added. A link to verify the email and set a '
                  'password was sent to {email}.',
                  {'name': details.name, 'email': details.email},
                ),
        );
      }
    } catch (e) {
      debugPrint('Add milkman error: $e');
      if (mounted) {
        // The milkman exists even if the login could not be made; the
        // owner can retry with Create login on their card.
        _show(
          id == null
              ? _messageFor(e)
              : tr(
                  '{name} added, but the login was not created: {reason} '
                  'Use Create login to try again.',
                  {'name': details.name, 'reason': _messageFor(e)},
                ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    await load();
  }

  /// Asks for the milkman's email, creates the login and emails the
  /// password-setup link (for milkmen added before the email was asked).
  Future<void> createLogin(MilkmanModel milkman) async {
    final controller = TextEditingController();
    String? problem;

    final email = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: Text(tr('Create login for {name}', {'name': milkman.name})),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(
                  'The milkman will get an email with a link to set their '
                  'own password. You will never see their password.',
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: controller,
                autofocus: true,
                keyboardType: TextInputType.emailAddress,
                decoration: InputDecoration(
                  labelText: tr('Milkman email'),
                  errorText: problem,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('Cancel')),
            ),
            FilledButton(
              onPressed: () {
                if (!AuthRules.validEmail(controller.text)) {
                  setDialog(
                    () => problem = tr('Please enter a valid email address.'),
                  );
                  return;
                }
                Navigator.pop(context, controller.text.trim());
              },
              child: Text(tr('Create login')),
            ),
          ],
        ),
      ),
    );

    Future.delayed(const Duration(milliseconds: 500), controller.dispose);

    if (email == null || !mounted) return;

    var result = LoginResult.created;
    await save(
      () async => result = await _logins.createLogin(
        milkmanId: milkman.id,
        email: email,
      ),
      '',
    );
    if (!mounted) return;
    // save() shows errors itself; an empty message means it succeeded.
    if (_lastSaveOk) {
      _show(
        result == LoginResult.invited
            ? _invitedMessage(milkman.name, email)
            : tr('Login created. A setup email was sent to {email}.', {
                'email': email,
              }),
      );
    }
  }

  String _invitedMessage(String name, String email) => tr(
    '{email} already has a DoodhFlow login. {name} was invited: after '
    'logging in with that email they accept, and use one login for both.',
    {'name': name, 'email': email},
  );

  Future<void> resendSetup(String email) {
    return save(
      () => _logins.resendSetupEmail(email),
      tr('Setup email sent again to {email}.', {'email': email}),
    );
  }

  Future<void> edit(MilkmanModel milkman) async {
    final details = await showDialog<MilkmanDetails>(
      context: context,
      builder: (_) => MilkmanForm(title: tr('Edit Milkman'), milkman: milkman),
    );

    if (details == null || !mounted) return;

    await save(
      () => _service.updateMilkman(
        milkman: milkman,
        name: details.name,
        phone: details.phone,
        address: details.address,
      ),
      tr('Saved.'),
    );
  }

  Future<bool> _confirm(String title, String body, String action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.error),
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    );
    return ok == true && mounted;
  }

  Future<void> setActive(MilkmanModel milkman, bool activate) async {
    if (!activate &&
        !await _confirm(
          tr('Deactivate {name}?', {'name': milkman.name}),
          tr(
            'They will no longer be able to sign in or be assigned '
            'new customers.',
          ),
          tr('Deactivate'),
        )) {
      return;
    }

    await save(
      () => _service.updateMilkman(milkman: milkman, active: activate),
      activate
          ? tr('{name} reactivated.', {'name': milkman.name})
          : tr('{name} deactivated.', {'name': milkman.name}),
    );
  }

  /// Delete = remove from the list. Nothing is erased: past deliveries and
  /// bills keep the milkman's name, and their login stops working.
  Future<void> remove(MilkmanModel milkman) async {
    if (!await _confirm(
      tr('Delete {name}?', {'name': milkman.name}),
      tr(
        '{name} is removed from your staff and can no longer sign in. '
        'Past deliveries and bills are kept.',
        {'name': milkman.name},
      ),
      tr('Delete'),
    )) {
      return;
    }

    await save(
      () => _service.updateMilkman(milkman: milkman, remove: true),
      tr('{name} deleted.', {'name': milkman.name}),
    );
  }

  @override
  Widget build(BuildContext context) {
    final active = _milkmen.where((m) => m.isActive).length;

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: Text(tr('Delivery Staff')),
        actions: [
          IconButton(
            onPressed: _loading ? null : load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _saving || _loading ? null : addMilkman,
        icon: const Icon(Icons.person_add_alt_1),
        label: Text(tr('Add Milkman')),
      ),
      body: SafeArea(
        child: _loading && _milkmen.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(tr(_error!)),
                    const SizedBox(height: 12),
                    FilledButton(onPressed: load, child: Text(tr('Retry'))),
                  ],
                ),
              )
            : RefreshIndicator(
                onRefresh: load,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                  children: [
                    if (_saving) const LinearProgressIndicator(),
                    if (_milkmen.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(
                          tr('{total} milkmen  -  {active} active', {
                            'total': '${_milkmen.length}',
                            'active': '$active',
                          }),
                          style: const TextStyle(
                            color: AppTheme.secondaryText,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    if (_milkmen.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(32),
                        child: Center(
                          child: Text(tr('No delivery staff yet.')),
                        ),
                      ),
                    ..._milkmen.map(buildMilkman),
                  ],
                ),
              ),
      ),
    );
  }

  TableRow _row(IconData icon, String label, String value) {
    return TableRow(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              Icon(icon, size: 16, color: AppTheme.secondaryText),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  style: const TextStyle(
                    color: AppTheme.secondaryText,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text(
            value.isEmpty ? '-' : value,
            style: const TextStyle(
              color: AppTheme.navy,
              fontWeight: FontWeight.w600,
              fontSize: 14,
            ),
          ),
        ),
      ],
    );
  }

  /// Milkmen whose details are open (the list shows names only).
  final Set<String> _open = {};

  Widget buildMilkman(MilkmanModel milkman) {
    final open = _open.contains(milkman.id);
    final login = _loginById[milkman.id];
    final hasLogin = login?.linked == true;
    final accent = milkman.isActive
        ? const Color(0xFF7C3AED)
        : AppTheme.secondaryText;

    return Card(
      key: ValueKey('milkman-${milkman.id}'),
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppTheme.border),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header: avatar, name, customer count. Tap opens the details.
            InkWell(
              key: Key('open-${milkman.id}'),
              borderRadius: BorderRadius.circular(12),
              onTap: () => setState(() {
                if (!_open.remove(milkman.id)) _open.add(milkman.id);
              }),
              child: Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: milkman.isActive
                          ? const Color(0xFFEDE9FE)
                          : const Color(0xFFF1F5F9),
                      child: Icon(Icons.delivery_dining_rounded, color: accent),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        milkman.name,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: milkman.isActive
                              ? AppTheme.navy
                              : AppTheme.secondaryText,
                        ),
                      ),
                    ),
                    Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text(
                        tr('{count} customers', {
                          'count': '${milkman.activeCustomers}',
                        }),
                      ),
                    ),
                    Icon(
                      open
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      color: AppTheme.secondaryText,
                    ),
                  ],
                ),
              ),
            ),
            if (open) ...[
              const SizedBox(height: 8),

              // Details table.
              Table(
                columnWidths: const {
                  0: FlexColumnWidth(2),
                  1: FlexColumnWidth(3),
                },
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                children: [
                  _row(Icons.phone_outlined, tr('Mobile'), milkman.phone),
                  _row(
                    Icons.email_outlined,
                    tr('Email'),
                    hasLogin ? login!.email : '',
                  ),
                  _row(Icons.home_outlined, tr('Address'), milkman.address),
                  _row(
                    Icons.verified_user_outlined,
                    tr('Login'),
                    login == null
                        ? ''
                        : hasLogin
                        ? tr('Created')
                        : tr('No login'),
                  ),
                ],
              ),
              const Divider(height: 20),

              // Actions row: edit, delete, login.
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  OutlinedButton.icon(
                    key: Key('edit-${milkman.id}'),
                    onPressed: _saving ? null : () => edit(milkman),
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: Text(tr('Edit')),
                  ),
                  OutlinedButton.icon(
                    key: Key('delete-${milkman.id}'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.error,
                    ),
                    onPressed: _saving ? null : () => remove(milkman),
                    icon: const Icon(Icons.delete_outline, size: 18),
                    label: Text(tr('Delete')),
                  ),
                  if (login != null && !hasLogin && milkman.isActive)
                    TextButton.icon(
                      onPressed: _saving ? null : () => createLogin(milkman),
                      icon: const Icon(Icons.key_outlined, size: 18),
                      label: Text(tr('Create login')),
                    ),
                  if (hasLogin && login!.email.isNotEmpty)
                    TextButton.icon(
                      onPressed: _saving
                          ? null
                          : () => resendSetup(login.email),
                      icon: const Icon(
                        Icons.forward_to_inbox_outlined,
                        size: 18,
                      ),
                      label: Text(tr('Resend setup email')),
                    ),
                ],
              ),

              // Status row: editable active / inactive.
              Row(
                children: [
                  Text(
                    tr('Status'),
                    style: const TextStyle(color: AppTheme.secondaryText),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    milkman.isActive ? tr('Active') : tr('Inactive'),
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: milkman.isActive
                          ? AppTheme.success
                          : AppTheme.secondaryText,
                    ),
                  ),
                  const Spacer(),
                  Switch(
                    key: Key('status-${milkman.id}'),
                    value: milkman.isActive,
                    onChanged: _saving ? null : (v) => setActive(milkman, v),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
