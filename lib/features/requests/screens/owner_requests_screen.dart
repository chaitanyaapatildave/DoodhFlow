import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../customers/models/customer_model.dart';
import '../../customers/services/customer_service.dart';
import '../models/customer_request_model.dart';
import '../services/customer_request_service.dart';
import '../../../core/l10n/app_language.dart';

/// Owner: pending customer requests to approve or decline.
class OwnerRequestsScreen extends StatefulWidget {
  /// False inside the combined Customer Requests page (it has the bar).
  final bool showAppBar;

  const OwnerRequestsScreen({super.key, this.showAppBar = true});

  @override
  State<OwnerRequestsScreen> createState() => _OwnerRequestsScreenState();
}

class _OwnerRequestsScreenState extends State<OwnerRequestsScreen> {
  final CustomerRequestService _service = CustomerRequestService();
  final CustomerService _customers = CustomerService();

  List<CustomerRequestModel> _requests = [];
  final Map<String, CustomerModel?> _customerById = {};
  String? _busyId;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final list = await _service.getPendingRequests();

      for (final id in list.map((r) => r.customerId).toSet()) {
        if (!_customerById.containsKey(id)) {
          _customerById[id] = await _customers.getCustomerById(id);
        }
      }

      if (!mounted) return;
      setState(() => _requests = list);
    } catch (e) {
      debugPrint('Owner requests error: $e');
      if (!mounted) return;
      setState(() => _error = 'Unable to load requests.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void showMessage(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> run(String id, Future<void> Function() action, String done) async {
    setState(() => _busyId = id);

    try {
      await action();
      showMessage(done);
      await load();
    } on StateError catch (e) {
      showMessage(e.message);
    } catch (e) {
      debugPrint('Request action error: $e');
      showMessage('Could not save. Check your connection.');
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> decline(CustomerRequestModel r) async {
    final controller = TextEditingController();

    final note = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Decline request')),
        content: TextField(
          controller: controller,
          maxLength: CustomerRequestModel.maxMessageLength,
          decoration: InputDecoration(labelText: tr('Reason (optional)')),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Back')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: Text(tr('Decline')),
          ),
        ],
      ),
    );

    // Dialog is still animating closed; dispose afterwards.
    Future.delayed(const Duration(milliseconds: 500), controller.dispose);

    if (note == null) return;

    await run(r.id, () => _service.decline(r, note), 'Request declined.');
  }

  Future<void> approve(CustomerRequestModel r) async {
    final customer = _customerById[r.customerId];

    if (customer == null) {
      showMessage('Customer not found.');
      return;
    }

    final done = switch (r.type) {
      CustomerRequestModel.holiday => 'Approved. Holiday added.',
      CustomerRequestModel.extraMilk => 'Approved. Extra order added.',
      _ => 'Marked as seen.',
    };

    await run(r.id, () => _service.approve(r, customer), done);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: widget.showAppBar
          ? AppBar(title: Text(tr('Customer Requests')))
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text(_error!))
          : RefreshIndicator(
              onRefresh: load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                children: [
                  if (_requests.isEmpty)
                    Padding(
                      padding: EdgeInsets.only(top: 48),
                      child: Text(tr('No pending requests.'),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppTheme.secondaryText),
                      ),
                    ),
                  for (final r in _requests) requestCard(r),
                ],
              ),
            ),
    );
  }

  Widget requestCard(CustomerRequestModel r) {
    final customer = _customerById[r.customerId];
    final busy = _busyId == r.id;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              customer?.name ?? r.customerId,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: AppTheme.navy,
              ),
            ),
            if (customer != null)
              Text(
                '${customer.area} - ${customer.phone}',
                style: const TextStyle(color: AppTheme.secondaryText),
              ),
            const SizedBox(height: 8),
            Text(
              CustomerRequestModel.typeLabel(r.type),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            Text(r.summary),
            if (r.type != CustomerRequestModel.other && r.message.isNotEmpty)
              Text('Note: ${r.message}'),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: busy ? null : () => decline(r),
                  child: Text(tr('Decline')),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: busy ? null : () => approve(r),
                  child: busy
                      ? const SizedBox(
                          height: 16,
                          width: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(
                          r.type == CustomerRequestModel.other
                              ? tr('Mark seen')
                              : tr('Approve'),
                        ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
