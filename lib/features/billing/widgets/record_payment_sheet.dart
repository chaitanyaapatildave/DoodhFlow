import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../models/invoice_model.dart';
import '../models/payment_model.dart';
import '../services/invoice_service.dart';
import '../../../core/l10n/app_language.dart';

/// Bottom sheet for recording a cash / bank / cheque payment against an
/// invoice. Returns true when a payment was saved.
Future<bool> showRecordPaymentSheet(
  BuildContext context,
  InvoiceModel invoice,
) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _RecordPaymentSheet(invoice: invoice),
  );

  return saved == true;
}

class _RecordPaymentSheet extends StatefulWidget {
  final InvoiceModel invoice;

  const _RecordPaymentSheet({required this.invoice});

  @override
  State<_RecordPaymentSheet> createState() => _RecordPaymentSheetState();
}

class _RecordPaymentSheetState extends State<_RecordPaymentSheet> {
  final InvoiceService _service = InvoiceService();

  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _amount;
  final TextEditingController _note = TextEditingController();

  String _method = 'cash';
  DateTime _paidOn = DateTime.now();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _amount = TextEditingController(
      text: (widget.invoice.outstandingPaise / 100).toStringAsFixed(2),
    );
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  String money(int paise) => '₹${(paise / 100).toStringAsFixed(2)}';

  String formatDate(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/'
      '${d.month.toString().padLeft(2, '0')}/${d.year}';

  String? validateAmount(String? value) {
    final paise = InvoiceService.parseRupees(value ?? '');

    if (paise == null) return tr('Enter a valid amount, e.g. 450 or 450.50');

    if (paise > widget.invoice.outstandingPaise) {
      return 'Cannot exceed outstanding '
          '${money(widget.invoice.outstandingPaise)}';
    }

    return null;
  }

  Future<void> pickDate() async {
    final now = DateTime.now();

    final picked = await showDatePicker(
      context: context,
      initialDate: _paidOn,
      firstDate: DateTime(now.year - 2),
      lastDate: now,
    );

    if (picked != null) setState(() => _paidOn = picked);
  }

  Future<void> save() async {
    if (_saving || !_formKey.currentState!.validate()) return;

    setState(() => _saving = true);

    try {
      await _service.recordPayment(
        invoiceId: widget.invoice.id,
        amountPaise: InvoiceService.parseRupees(_amount.text)!,
        method: _method,
        paidOn: _paidOn,
        note: _note.text,
      );

      if (!mounted) return;

      Navigator.pop(context, true);
    } catch (e) {
      debugPrint('Record payment error: $e');

      if (!mounted) return;

      final message = e is ArgumentError
          ? e.message.toString()
          : e is StateError
          ? e.message.toString()
          : e is FirebaseException && e.code == 'permission-denied'
          ? tr('Not allowed. Make sure the latest Firestore rules are deployed.')
          : tr('Unable to record payment. Please try again.');

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));

      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        20,
        20,
        20 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('Record Payment'),
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: AppTheme.navy,
              ),
            ),

            const SizedBox(height: 4),

            Text(
              '${widget.invoice.invoiceNumber} - outstanding '
              '${money(widget.invoice.outstandingPaise)}',
              style: const TextStyle(color: AppTheme.secondaryText),
            ),

            const SizedBox(height: 20),

            TextFormField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: tr('Amount received'),
                prefixText: '₹ ',
              ),
              validator: validateAmount,
            ),

            const SizedBox(height: 16),

            Text(tr('Payment method'),
              style: TextStyle(color: AppTheme.secondaryText),
            ),

            const SizedBox(height: 8),

            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final method in PaymentModel.methods)
                  ChoiceChip(
                    label: Text(PaymentModel.methodLabel(method)),
                    selected: _method == method,
                    onSelected: (_) => setState(() => _method = method),
                  ),
              ],
            ),

            const SizedBox(height: 16),

            OutlinedButton.icon(
              onPressed: pickDate,
              icon: const Icon(Icons.calendar_today_outlined),
              label: Text('Paid on ${formatDate(_paidOn)}'),
            ),

            const SizedBox(height: 16),

            TextFormField(
              controller: _note,
              maxLength: 200,
              decoration: InputDecoration(
                labelText: tr('Note (optional)'),
                hintText: tr('e.g. cheque number or who paid'),
              ),
            ),

            const SizedBox(height: 8),

            FilledButton.icon(
              onPressed: _saving ? null : save,
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.check),
              label: Text(_saving ? tr('Saving...') : tr('Save Payment')),
            ),
          ],
        ),
      ),
    );
  }
}
