import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../models/customer_request_model.dart';
import '../services/customer_request_service.dart';
import '../../../core/l10n/app_language.dart';

/// Customer: send a request (pause, extra milk, message) and see answers.
class CustomerRequestsScreen extends StatefulWidget {
  final String customerId;

  const CustomerRequestsScreen({super.key, required this.customerId});

  @override
  State<CustomerRequestsScreen> createState() => _CustomerRequestsScreenState();
}

class _CustomerRequestsScreenState extends State<CustomerRequestsScreen> {
  final CustomerRequestService _service = CustomerRequestService();

  List<CustomerRequestModel> _requests = [];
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
      final list = await _service.getCustomerRequests(widget.customerId);
      if (!mounted) return;
      setState(() => _requests = list);
    } catch (e) {
      debugPrint('Requests error: $e');
      if (!mounted) return;
      setState(() => _error = 'Unable to load your requests.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void showMessage(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> cancel(CustomerRequestModel r) async {
    try {
      await _service.cancelRequest(r.id);
      showMessage('Request cancelled.');
      load();
    } catch (e) {
      showMessage('Could not cancel the request.');
    }
  }

  Future<void> newRequest() async {
    final sent = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _NewRequestSheet(
        service: _service,
        customerId: widget.customerId,
      ),
    );

    if (sent == true && mounted) {
      showMessage('Request sent to the dairy.');
      load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(title: Text(tr('My Requests'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: newRequest,
        icon: const Icon(Icons.add),
        label: Text(tr('New Request')),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text(_error!))
          : RefreshIndicator(
              onRefresh: load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                children: [
                  if (_requests.isEmpty)
                    Padding(
                      padding: EdgeInsets.only(top: 48),
                      child: Text(tr('No requests yet.\nAsk to pause delivery, order '
                        'extra milk or send a message to the dairy.'),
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
    final color = switch (r.status) {
      'approved' => AppTheme.success,
      'rejected' => AppTheme.error,
      'pending' => AppTheme.warning,
      _ => AppTheme.secondaryText,
    };

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        title: Text(CustomerRequestModel.typeLabel(r.type)),
        subtitle: Text(
          [
            r.summary,
            if (r.type != CustomerRequestModel.other && r.message.isNotEmpty)
              r.message,
            if (r.ownerNote.isNotEmpty) 'Dairy: ${r.ownerNote}',
          ].join('\n'),
        ),
        isThreeLine: r.ownerNote.isNotEmpty || r.message.isNotEmpty,
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              CustomerRequestModel.statusLabel(r.status),
              style: TextStyle(color: color, fontWeight: FontWeight.bold),
            ),
            if (r.isPending)
              InkWell(
                onTap: () => cancel(r),
                child: Text(tr('Cancel'),
                  style: TextStyle(color: AppTheme.primary, fontSize: 12),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _NewRequestSheet extends StatefulWidget {
  final CustomerRequestService service;
  final String customerId;

  const _NewRequestSheet({required this.service, required this.customerId});

  @override
  State<_NewRequestSheet> createState() => _NewRequestSheetState();
}

class _NewRequestSheetState extends State<_NewRequestSheet> {
  String _type = CustomerRequestModel.holiday;
  DateTime? _start;
  DateTime? _end;
  final _litres = TextEditingController(text: '1');
  final _message = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _litres.dispose();
    _message.dispose();
    super.dispose();
  }

  String fmt(DateTime? d) => d == null
      ? tr('Choose')
      : '${d.day.toString().padLeft(2, '0')}/'
            '${d.month.toString().padLeft(2, '0')}/${d.year}';

  Future<DateTime?> pick(DateTime? initial, DateTime first) {
    return showDatePicker(
      context: context,
      initialDate: initial ?? first,
      firstDate: first,
      lastDate: DateTime.now().add(const Duration(days: 120)),
    );
  }

  Future<void> send() async {
    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final litres = double.tryParse(_litres.text.trim()) ?? 0;

      await widget.service.createRequest(
        customerId: widget.customerId,
        type: _type,
        startDate: _start,
        endDate: _end ?? _start,
        quantityMl: (litres * 1000).round(),
        message: _message.text,
      );

      if (mounted) Navigator.pop(context, true);
    } on StateError catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      debugPrint('Send request error: $e');
      setState(() => _error = 'Could not send. Check your connection.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day + 1);

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20, 20, 20, MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr('New Request'),
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          SegmentedButton<String>(
            segments: [
              for (final t in CustomerRequestModel.types)
                ButtonSegment(
                  value: t,
                  label: Text(CustomerRequestModel.typeLabel(t)),
                ),
            ],
            selected: {_type},
            onSelectionChanged: (s) => setState(() => _type = s.first),
          ),
          const SizedBox(height: 16),
          if (_type != CustomerRequestModel.other)
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () async {
                      final d = await pick(_start, tomorrow);
                      if (d != null) {
                        setState(() {
                          _start = d;
                          if (_end != null && _end!.isBefore(d)) _end = d;
                        });
                      }
                    },
                    child: Text(
                      '${_type == CustomerRequestModel.holiday ? 'From' : 'On'}: '
                      '${fmt(_start)}',
                    ),
                  ),
                ),
                if (_type == CustomerRequestModel.holiday) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        final d = await pick(_end ?? _start, _start ?? tomorrow);
                        if (d != null) setState(() => _end = d);
                      },
                      child: Text('To: ${fmt(_end ?? _start)}'),
                    ),
                  ),
                ],
              ],
            ),
          if (_type == CustomerRequestModel.extraMilk) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _litres,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: tr('Extra litres')),
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: _message,
            maxLength: CustomerRequestModel.maxMessageLength,
            maxLines: 3,
            minLines: 1,
            decoration: InputDecoration(
              labelText: _type == CustomerRequestModel.other
                  ? tr('Message')
                  : tr('Note (optional)'),
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(_error!, style: const TextStyle(color: AppTheme.error)),
            ),
          FilledButton(
            onPressed: _saving ? null : send,
            child: _saving
                ? const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(tr('Send Request')),
          ),
        ],
      ),
    );
  }
}
