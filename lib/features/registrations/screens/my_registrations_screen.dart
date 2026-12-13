import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/l10n/app_language.dart';
import '../services/registration_rules.dart';
import '../services/registration_service.dart';
import 'registration_form.dart';

/// Coloured chip for a request's status.
class RegistrationStatusChip extends StatelessWidget {
  final String status;
  final bool pendingSync;

  const RegistrationStatusChip({
    super.key,
    required this.status,
    this.pendingSync = false,
  });

  @override
  Widget build(BuildContext context) {
    final (color, icon) = pendingSync
        ? (AppTheme.warning, Icons.cloud_upload_outlined)
        : switch (status) {
            'approved' => (AppTheme.success, Icons.check_circle_outline),
            'rejected' => (AppTheme.error, Icons.cancel_outlined),
            'correction' => (AppTheme.warning, Icons.edit_note),
            _ => (AppTheme.primary, Icons.hourglass_top),
          };
    return Chip(
      visualDensity: VisualDensity.compact,
      avatar: Icon(icon, size: 16, color: color),
      side: BorderSide(color: color.withValues(alpha: 0.4)),
      backgroundColor: color.withValues(alpha: 0.08),
      label: Text(
        pendingSync
            ? tr('Pending Sync')
            : tr(RegistrationRules.statusLabel(status)),
        style: TextStyle(color: color, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// Milkman: add a new customer for owner approval and follow the status
/// of the customers they have submitted.
class MyRegistrationsScreen extends StatefulWidget {
  final String milkmanId;
  final String milkmanName;
  final RegistrationService? service;

  const MyRegistrationsScreen({
    super.key,
    required this.milkmanId,
    required this.milkmanName,
    this.service,
  });

  @override
  State<MyRegistrationsScreen> createState() => _MyRegistrationsScreenState();
}

class _MyRegistrationsScreenState extends State<MyRegistrationsScreen> {
  late final RegistrationService _service =
      widget.service ?? RegistrationService();
  StreamSubscription<List<Registration>>? _sub;
  List<Registration>? _requests;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _sub = _service
        .watchMine(widget.milkmanId)
        .listen(
          (list) => setState(() {
            _requests = list;
            _error = null;
          }),
          onError: (Object e) {
            debugPrint('My registrations error: $e');
            setState(() => _error = tr('Unable to load your requests.'));
          },
        );
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void _show(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _open({Registration? fix}) async {
    setState(() => _busy = true);
    List<(String, String, String, int)> products;
    try {
      products = await _service.products();
    } catch (e) {
      debugPrint('Products load error: $e');
      if (mounted) {
        _show(tr('Unable to load milk types. Please try again.'));
        setState(() => _busy = false);
      }
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);

    final result = await Navigator.push<RegistrationFormResult>(
      context,
      MaterialPageRoute(
        builder: (_) => RegistrationForm(
          title: fix == null ? tr('Add Customer') : tr('Fix and resubmit'),
          submitLabel: tr('Submit for Owner Approval'),
          products: products,
          referringMilkman: widget.milkmanName,
          initial: fix?.draft,
          note: fix?.reviewNote,
        ),
      ),
    );
    if (result == null || !mounted) return;

    setState(() => _busy = true);
    try {
      final confirmed = fix == null
          ? await _service.submit(result.draft, milkmanId: widget.milkmanId)
          : await _service.resubmit(fix.id, result.draft);
      if (mounted) {
        _show(
          confirmed
              ? tr('Sent to the owner for approval.')
              : tr('Saved on this phone. It will be sent when you are online.'),
        );
      }
    } catch (e) {
      debugPrint('Registration submit error: $e');
      if (mounted) {
        _show(
          e is StateError
              ? tr(e.message.toString())
              : tr('Unable to send. Please try again.'),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final requests = _requests;
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(title: Text(tr('My customer requests'))),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('addRegistration'),
        onPressed: _busy ? null : () => _open(),
        icon: const Icon(Icons.person_add_alt_1),
        label: Text(tr('Add Customer')),
      ),
      body: SafeArea(
        child: _error != null
            ? Center(child: Text(_error!))
            : requests == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                children: [
                  if (_busy) const LinearProgressIndicator(),
                  Text(
                    tr('New customers start delivery only after the owner '
                        'approves them.'),
                    style: const TextStyle(color: AppTheme.secondaryText),
                  ),
                  const SizedBox(height: 12),
                  if (requests.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(32),
                      child: Center(
                        child: Text(tr('You have not added any customers yet.')),
                      ),
                    ),
                  for (final r in requests)
                    Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: ListTile(
                        title: Text(
                          r.draft.name,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: Text(
                          [
                            '+91 ${r.draft.phone}',
                            r.draft.address,
                            if (r.reviewNote.isNotEmpty)
                              tr('Owner: {note}', {'note': r.reviewNote}),
                          ].join('\n'),
                        ),
                        isThreeLine: true,
                        trailing: RegistrationStatusChip(
                          status: r.status,
                          pendingSync: r.pendingSync,
                        ),
                        onTap: r.status == 'correction' && !_busy
                            ? () => _open(fix: r)
                            : null,
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}
