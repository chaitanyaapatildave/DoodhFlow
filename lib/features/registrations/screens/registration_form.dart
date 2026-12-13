import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/l10n/app_language.dart';
import '../services/registration_rules.dart';

/// What the form returns: the customer details, plus the rate when the
/// owner is approving.
class RegistrationFormResult {
  final RegistrationDraft draft;
  final int ratePaise;

  const RegistrationFormResult(this.draft, this.ratePaise);
}

/// New-customer form used by the milkman (submit / fix and resubmit) and
/// by the owner (review, correct, confirm the rate, approve).
class RegistrationForm extends StatefulWidget {
  final String title;
  final String submitLabel;

  /// Milk types as (id, name, unit, ratePaise).
  final List<(String, String, String, int)> products;

  /// Filled in when fixing or reviewing an existing request.
  final RegistrationDraft? initial;

  /// The referring milkman, shown read-only (never editable).
  final String referringMilkman;

  /// The owner confirms the milk rate; the milkman never sets one.
  final bool askRate;

  final String? note;

  const RegistrationForm({
    super.key,
    required this.title,
    required this.submitLabel,
    required this.products,
    required this.referringMilkman,
    this.initial,
    this.askRate = false,
    this.note,
  });

  @override
  State<RegistrationForm> createState() => _RegistrationFormState();
}

class _RegistrationFormState extends State<RegistrationForm> {
  late final _name = TextEditingController(text: widget.initial?.name);
  late final _phone = TextEditingController(text: widget.initial?.phone);
  late final _email = TextEditingController(text: widget.initial?.email);
  late final _address = TextEditingController(text: widget.initial?.address);
  late final _area = TextEditingController(text: widget.initial?.area);
  late final _litres = TextEditingController(
    text: widget.initial == null
        ? ''
        : _plain(widget.initial!.dailyQuantityMl / 1000),
  );
  late final _notes = TextEditingController(text: widget.initial?.notes);
  final _rate = TextEditingController();

  late String _productId;
  late String _schedule = widget.initial?.schedule ?? 'morning';
  late DateTime _start =
      DateTime.tryParse(widget.initial?.deliveryStartDate ?? '') ??
      DateTime.now().add(const Duration(days: 1));
  String? _problem;

  static String _plain(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  static String _ymd(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  @override
  void initState() {
    super.initState();
    final ids = widget.products.map((p) => p.$1).toList();
    final wanted = widget.initial?.productId ?? '';
    _productId = ids.contains(wanted) ? wanted : (ids.isEmpty ? '' : ids.first);
    _fillRate();
  }

  void _fillRate() {
    if (!widget.askRate) return;
    for (final p in widget.products) {
      if (p.$1 == _productId && p.$4 > 0) {
        _rate.text = _plain(p.$4 / 100);
      }
    }
  }

  @override
  void dispose() {
    for (final c in [_name, _phone, _email, _address, _area, _litres, _notes, _rate]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _start,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 1, 12, 31),
    );
    if (picked != null) setState(() => _start = picked);
  }

  void _submit() {
    final litres = double.tryParse(_litres.text.trim().replaceAll(',', '.'));
    final draft = RegistrationDraft(
      name: _name.text.trim(),
      phone: _phone.text.trim(),
      email: _email.text.trim(),
      address: _address.text.trim(),
      area: _area.text.trim(),
      productId: _productId,
      dailyQuantityMl: litres == null ? 0 : (litres * 1000).round(),
      schedule: _schedule,
      deliveryStartDate: _ymd(_start),
      notes: _notes.text.trim(),
    );
    final problem = RegistrationRules.error(draft);
    var ratePaise = 0;
    String? rateProblem;
    if (widget.askRate) {
      final rate = double.tryParse(_rate.text.trim().replaceAll(',', '.'));
      ratePaise = rate == null ? 0 : (rate * 100).round();
      if (ratePaise <= 0 || ratePaise > 100000) {
        rateProblem = 'Confirm the milk rate.';
      }
    }
    final error = problem ?? rateProblem;
    if (error != null) {
      setState(() => _problem = tr(error));
      return;
    }
    Navigator.pop(context, RegistrationFormResult(draft, ratePaise));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(title: Text(widget.title)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (widget.note != null && widget.note!.isNotEmpty)
              Card(
                color: const Color(0xFFFFF7ED),
                child: ListTile(
                  leading: const Icon(
                    Icons.info_outline,
                    color: AppTheme.warning,
                  ),
                  title: Text(widget.note!),
                ),
              ),
            // Referral: from the signed-in milkman, not editable.
            Card(
              child: ListTile(
                key: const Key('referringMilkman'),
                leading: const Icon(Icons.delivery_dining_rounded),
                title: Text(tr('Referred by')),
                subtitle: Text(widget.referringMilkman),
                trailing: const Icon(Icons.lock_outline, size: 18),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('regName'),
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: tr('Customer full name'),
                prefixIcon: const Icon(Icons.person_outline),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('regPhone'),
              controller: _phone,
              keyboardType: TextInputType.phone,
              maxLength: 10,
              decoration: InputDecoration(
                labelText: tr('Mobile number'),
                prefixText: '+91 ',
                prefixIcon: const Icon(Icons.phone_outlined),
                counterText: '',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('regEmail'),
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: InputDecoration(
                labelText: tr('Customer email (for login)'),
                prefixIcon: const Icon(Icons.email_outlined),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('regAddress'),
              controller: _address,
              minLines: 2,
              maxLines: 3,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: tr('Complete address'),
                prefixIcon: const Icon(Icons.home_outlined),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _area,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: tr('Area (optional)'),
                prefixIcon: const Icon(Icons.map_outlined),
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: const Key('regProduct'),
              initialValue: _productId.isEmpty ? null : _productId,
              decoration: InputDecoration(
                labelText: tr('Milk type'),
                prefixIcon: const Icon(Icons.local_drink_outlined),
              ),
              items: [
                for (final p in widget.products)
                  DropdownMenuItem(value: p.$1, child: Text(p.$2)),
              ],
              onChanged: (v) => setState(() {
                _productId = v ?? '';
                _fillRate();
              }),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('regLitres'),
              controller: _litres,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: tr('Daily quantity (litres)'),
                prefixIcon: const Icon(Icons.scale_outlined),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              tr('Delivery time'),
              style: const TextStyle(color: AppTheme.secondaryText),
            ),
            const SizedBox(height: 6),
            SegmentedButton<String>(
              segments: [
                ButtonSegment(
                  value: 'morning',
                  icon: const Icon(Icons.wb_sunny_outlined),
                  label: Text(tr('Morning')),
                ),
                ButtonSegment(
                  value: 'evening',
                  icon: const Icon(Icons.nights_stay_outlined),
                  label: Text(tr('Evening')),
                ),
              ],
              selected: {_schedule},
              onSelectionChanged: (s) => setState(() => _schedule = s.first),
            ),
            const SizedBox(height: 12),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event_outlined),
              title: Text(tr('Delivery start date')),
              subtitle: Text(_ymd(_start)),
              trailing: TextButton(
                onPressed: _pickDate,
                child: Text(tr('Change')),
              ),
            ),
            if (widget.askRate) ...[
              TextField(
                key: const Key('regRate'),
                controller: _rate,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: tr('Confirmed rate (Rs per litre)'),
                  prefixIcon: const Icon(Icons.currency_rupee),
                ),
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _notes,
              maxLength: 300,
              minLines: 1,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: tr('Notes (optional)'),
                prefixIcon: const Icon(Icons.notes_outlined),
              ),
            ),
            if (_problem != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  _problem!,
                  key: const Key('regProblem'),
                  style: const TextStyle(color: AppTheme.error),
                ),
              ),
            FilledButton.icon(
              key: const Key('regSubmit'),
              onPressed: widget.products.isEmpty ? null : _submit,
              icon: const Icon(Icons.send_outlined),
              label: Text(widget.submitLabel),
            ),
          ],
        ),
      ),
    );
  }
}
