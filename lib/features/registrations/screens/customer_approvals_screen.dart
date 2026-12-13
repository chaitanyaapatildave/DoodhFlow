import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/l10n/app_language.dart';
import '../../management/services/milkman_login_service.dart';
import '../services/registration_service.dart';
import 'my_registrations_screen.dart';
import 'registration_form.dart';

/// Owner: customers submitted by milkmen, to review, correct, price and
/// approve, reject, or send back for a correction.
class CustomerApprovalsScreen extends StatefulWidget {
  /// False inside the combined Customer Requests page (it has the bar).
  final bool showAppBar;

  const CustomerApprovalsScreen({super.key, this.showAppBar = true});

  @override
  State<CustomerApprovalsScreen> createState() =>
      _CustomerApprovalsScreenState();
}

class _CustomerApprovalsScreenState extends State<CustomerApprovalsScreen> {
  final RegistrationService _service = RegistrationService();
  final MilkmanLoginService _logins = MilkmanLoginService();
  StreamSubscription<List<Registration>>? _sub;
  List<Registration>? _requests;
  String? _error;
  bool _busy = false;
  bool _showAll = false;

  @override
  void initState() {
    super.initState();
    _sub = _service.watchAll().listen(
      (list) => setState(() {
        _requests = list;
        _error = null;
      }),
      onError: (Object e) {
        debugPrint('Approvals load error: $e');
        setState(() => _error = tr('Unable to load customer approvals.'));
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

  String _message(Object e) => e is StateError
      ? tr(e.message.toString())
      : e is FirebaseException && e.code == 'permission-denied'
      ? tr('This request was already reviewed, or the latest Firestore rules '
            'are not deployed.')
      : tr('Unable to save. Please try again.');

  Future<void> _approve(Registration r) async {
    setState(() => _busy = true);
    List<(String, String, String, int)> products;
    try {
      products = await _service.products();
    } catch (e) {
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
          title: tr('Review and approve'),
          submitLabel: tr('Approve customer'),
          products: products,
          referringMilkman: r.milkmanName,
          initial: r.draft,
          askRate: true,
          note: r.draft.notes,
        ),
      ),
    );
    if (result == null || !mounted) return;

    setState(() => _busy = true);
    try {
      final customerId = await _service.approve(
        r,
        details: result.draft,
        ratePaise: result.ratePaise,
        language: AppLanguage.current.value,
      );
      final name = result.draft.name.trim();
      final email = result.draft.email.trim().toLowerCase();
      var message = tr('{name} approved and added to your customers.', {
        'name': name,
      });
      if (email.isNotEmpty) {
        // The customer's login invite, sent automatically. The customer is
        // already approved even if this fails; Customer login retries it.
        try {
          final login = await _logins.createLogin(
            milkmanId: customerId, email: email, role: 'customer',
            name: name,
          );
          message = login == LoginResult.invited
              ? tr('{name} approved. {email} already has a DoodhFlow login, '
                    'so it was invited to add this customer account.',
                    {'name': name, 'email': email})
              : tr('{name} approved. A link to verify the email and set a '
                    'password was sent to {email}.',
                    {'name': name, 'email': email});
        } catch (e) {
          debugPrint('Customer login error: $e');
          message = tr('{name} approved, but the login email was not sent. '
              'Use Customer login on the customer list to try again.',
              {'name': name});
        }
      }
      if (mounted) _show(message);
    } catch (e) {
      debugPrint('Approve error: $e');
      if (mounted) _show(_message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _decline(Registration r, {required bool correction}) async {
    final controller = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(correction ? tr('Request correction') : tr('Reject')),
        content: TextField(
          key: const Key('declineReason'),
          controller: controller,
          autofocus: true,
          maxLength: 300,
          maxLines: 3,
          decoration: InputDecoration(
            labelText: correction
                ? tr('What should the milkman fix?')
                : tr('Reason for rejecting'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            onPressed: () {
              if (controller.text.trim().length >= 2) {
                Navigator.pop(context, controller.text.trim());
              }
            },
            child: Text(correction ? tr('Send back') : tr('Reject')),
          ),
        ],
      ),
    );
    Future.delayed(const Duration(milliseconds: 500), controller.dispose);
    if (reason == null || !mounted) return;

    setState(() => _busy = true);
    try {
      await _service.decline(r, correction: correction, reason: reason);
      if (mounted) {
        _show(correction
            ? tr('Sent back to {name} for correction.', {
                'name': r.milkmanName,
              })
            : tr('Request rejected.'));
      }
    } catch (e) {
      debugPrint('Decline error: $e');
      if (mounted) _show(_message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final all = _requests;
    final pending = all?.where((r) => r.isPending).toList() ?? const [];
    final shown = _showAll ? (all ?? const <Registration>[]) : pending;

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: widget.showAppBar
          ? AppBar(title: Text(tr('Customer Approvals')))
          : null,
      body: SafeArea(
        child: _error != null
            ? Center(child: Text(_error!))
            : all == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (_busy) const LinearProgressIndicator(),
                  SegmentedButton<bool>(
                    segments: [
                      ButtonSegment(
                        value: false,
                        label: Text(
                          tr('Pending ({count})', {'count': pending.length}),
                        ),
                      ),
                      ButtonSegment(value: true, label: Text(tr('All'))),
                    ],
                    selected: {_showAll},
                    onSelectionChanged: (s) =>
                        setState(() => _showAll = s.first),
                  ),
                  const SizedBox(height: 12),
                  if (shown.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(32),
                      child: Center(
                        child: Text(tr('No customer requests waiting.')),
                      ),
                    ),
                  ...shown.map(_card),
                ],
              ),
      ),
    );
  }

  Widget _card(Registration r) {
    final d = r.draft;
    Widget line(IconData icon, String text) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: AppTheme.secondaryText),
          const SizedBox(width: 8),
          Expanded(child: Text(text)),
        ],
      ),
    );

    return Card(
      key: ValueKey('reg-${r.id}'),
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppTheme.border),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    d.name,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.navy,
                    ),
                  ),
                ),
                RegistrationStatusChip(status: r.status),
              ],
            ),
            const SizedBox(height: 6),
            line(Icons.phone_outlined, '+91 ${d.phone}'),
            line(Icons.home_outlined,
                [d.address, if (d.area.isNotEmpty) d.area].join(', ')),
            line(
              Icons.local_drink_outlined,
              tr('{litres} L daily, {time}, from {date}', {
                'litres': (d.dailyQuantityMl / 1000).toStringAsFixed(1),
                'time': d.schedule == 'evening' ? tr('Evening') : tr('Morning'),
                'date': d.deliveryStartDate,
              }),
            ),
            line(
              Icons.delivery_dining_rounded,
              tr('Referred by {name}', {'name': r.milkmanName}),
            ),
            if (r.createdAt != null)
              line(
                Icons.event_outlined,
                tr('Submitted {date}', {
                  'date': r.createdAt!.toLocal().toString().substring(0, 16),
                }),
              ),
            if (r.reviewNote.isNotEmpty)
              line(Icons.comment_outlined, r.reviewNote),
            if (r.isPending) ...[
              const Divider(height: 20),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  FilledButton.icon(
                    key: Key('approve-${r.id}'),
                    onPressed: _busy ? null : () => _approve(r),
                    icon: const Icon(Icons.check, size: 18),
                    label: Text(tr('Review and approve')),
                  ),
                  OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => _decline(r, correction: true),
                    child: Text(tr('Request correction')),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: AppTheme.error,
                    ),
                    onPressed: _busy
                        ? null
                        : () => _decline(r, correction: false),
                    child: Text(tr('Reject')),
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
