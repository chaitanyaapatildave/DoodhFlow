import 'billing_validation_screen.dart';
import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../customers/models/customer_model.dart';

import '../models/billing_summary.dart';
import '../models/invoice_model.dart';
import '../models/payment_model.dart';
import '../services/billing_service.dart';
import '../services/invoice_pdf_service.dart';
import '../services/invoice_service.dart';
import '../widgets/record_payment_sheet.dart';
import '../../../core/l10n/app_language.dart';

class MonthlyBillPreviewScreen extends StatefulWidget {
  final CustomerModel customer;
  final DateTime? initialMonth;

  const MonthlyBillPreviewScreen({
    super.key,
    required this.customer,
    this.initialMonth,
  });

  @override
  State<MonthlyBillPreviewScreen> createState() =>
      _MonthlyBillPreviewScreenState();
}

class _MonthlyBillPreviewScreenState extends State<MonthlyBillPreviewScreen> {
  final BillingService _service = BillingService();

  final InvoiceService _invoiceService = InvoiceService();

  DateTime _selectedMonth = DateTime(DateTime.now().year, DateTime.now().month);

  BillingSummary? _summary;
  InvoiceModel? _invoice;
  List<PaymentModel> _payments = [];

  bool _loading = true;
  String? _error;

  static const List<String> _months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  @override
  void initState() {
    super.initState();

    final initial = widget.initialMonth;

    if (initial != null) {
      _selectedMonth = DateTime(initial.year, initial.month);
    }

    loadBill();
  }

  String money(double amount) {
    return '\u20B9${amount.toStringAsFixed(2)}';
  }

  String get monthLabel {
    return '${tr(_months[_selectedMonth.month - 1])} '
        '${_selectedMonth.year}';
  }

  bool get canGoNext {
    final now = DateTime.now();

    final currentMonth = DateTime(now.year, now.month);

    return _selectedMonth.isBefore(currentMonth);
  }

  Future<void> loadBill() async {
    if (!mounted) return;

    setState(() {
      _loading = true;
      _error = null;
      _summary = null;
      _invoice = null;
      _payments = [];
    });

    try {
      final invoice = await _service.getInvoice(
        customerId: widget.customer.id,
        year: _selectedMonth.year,
        month: _selectedMonth.month,
      );

      // Existing invoices remain authoritative.
      if (invoice != null) {
        final payments = await _invoiceService.getInvoicePayments(invoice.id);

        if (!mounted) return;

        setState(() {
          _invoice = invoice;
          _payments = payments;
        });

        return;
      }

      final summary = await _service.calculateMonthlyBill(
        customerId: widget.customer.id,
        year: _selectedMonth.year,
        month: _selectedMonth.month,
      );

      if (!mounted) return;

      setState(() {
        _summary = summary;
      });
    } catch (e) {
      debugPrint('Monthly billing error: $e');

      if (!mounted) return;

      setState(() {
        _error = tr('Unable to load monthly bill.');
      });
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  void changeMonth(int offset) {
    if (_loading) return;

    if (offset > 0 && !canGoNext) return;

    setState(() {
      _selectedMonth = DateTime(
        _selectedMonth.year,
        _selectedMonth.month + offset,
      );
    });

    loadBill();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: Text(tr('Monthly Bill')),
        actions: [
          IconButton(
            onPressed: _loading ? null : loadBill,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: buildMonthSelector(),
            ),

            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                  ? buildError()
                  : RefreshIndicator(
                      onRefresh: loadBill,
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.all(16),
                        children: [
                          buildCustomerCard(),

                          const SizedBox(height: 16),

                          if (_invoice != null)
                            buildExistingInvoice(_invoice!)
                          else if (_summary != null)
                            buildBillSummary(_summary!),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget buildMonthSelector() {
    return Card(
      child: Row(
        children: [
          IconButton(
            onPressed: _loading ? null : () => changeMonth(-1),
            icon: const Icon(Icons.chevron_left),
          ),

          Expanded(
            child: Text(
              monthLabel,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: AppTheme.navy,
              ),
            ),
          ),

          IconButton(
            onPressed: _loading || !canGoNext ? null : () => changeMonth(1),
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
    );
  }

  Widget buildCustomerCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Row(
          children: [
            const CircleAvatar(
              radius: 26,
              backgroundColor: Color(0xFFDBEAFE),
              child: Icon(
                Icons.person_outline,
                color: AppTheme.primary,
                size: 28,
              ),
            ),

            const SizedBox(width: 14),

            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.customer.name,
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.navy,
                    ),
                  ),

                  const SizedBox(height: 4),

                  Text(tr('Monthly billing summary'),
                    style: TextStyle(color: AppTheme.secondaryText),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget buildBillSummary(BillingSummary summary) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: () async {
              final generated = await Navigator.push<bool>(
                context,
                MaterialPageRoute(
                  builder: (_) => BillingValidationScreen(
                    customer: widget.customer,
                    selectedMonth: _selectedMonth,
                  ),
                ),
              );

              if (generated == true) loadBill();
            },
            icon: const Icon(Icons.verified_user_outlined),
            label: Text(tr('Validate & Generate Invoice')),
          ),
        ),

        const SizedBox(height: 16),

        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          childAspectRatio: 1.25,
          children: [
            statCard(tr('Delivered Days'),
              '${summary.deliveredDays}',
              Icons.local_shipping_outlined,
              AppTheme.success,
            ),

            statCard(tr('Holiday Days'),
              '${summary.holidayDays}',
              Icons.event_busy_outlined,
              const Color(0xFFD97706),
            ),

            statCard(tr('Total Milk'),
              '${summary.deliveredLitres.toStringAsFixed(2)} L',
              Icons.water_drop_outlined,
              AppTheme.primary,
            ),

            statCard(tr('Extra Orders'),
              '${summary.completedExtraOrders}',
              Icons.shopping_bag_outlined,
              const Color(0xFF7C3AED),
            ),
          ],
        ),

        const SizedBox(height: 16),

        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr('Bill Breakdown'),
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.navy,
                  ),
                ),

                const SizedBox(height: 18),

                amountRow(tr('Regular Milk Amount'), money(summary.regularAmount)),

                amountRow(tr('Completed Extra Orders'), money(summary.extraAmount)),

                const Divider(height: 28),

                totalCard(tr('Calculated Monthly Bill'),
                  money(summary.totalAmount),
                  'Bill preview - Not finalized',
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 16),

        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr('Delivery Record Summary'),
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.navy,
                  ),
                ),

                const SizedBox(height: 16),

                amountRow(tr('Total Calendar Days'), '${summary.totalDays}'),

                amountRow(tr('Delivered Days'), '${summary.deliveredDays}'),

                amountRow(tr('Holiday Days'), '${summary.holidayDays}'),

                amountRow(tr('Missed Records'), '${summary.missedDays}'),

                amountRow(tr('Pending Records'), '${summary.pendingDays}'),

                amountRow(tr('Unclassified Calendar Days'),
                  '${summary.totalDays - summary.deliveredDays - summary.holidayDays - summary.missedDays - summary.pendingDays}',
                ),

                amountRow(tr('Pending Extra Orders'),
                  '${summary.pendingExtraOrders}',
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 16),

        if (summary.hasPendingRecords)
          infoCard(tr('Some delivery or extra order records '
            'are still pending.'),
            const Color(0xFFFFF7ED),
            const Color(0xFFD97706),
          ),

        infoCard(tr('Only delivered milk and completed extra '
          'orders are charged. This is a preview until '
          'you validate and generate the invoice. '
          'Unclassified days must be resolved first.'),
          const Color(0xFFDBEAFE),
          AppTheme.primary,
        ),
      ],
    );
  }

  Widget buildExistingInvoice(InvoiceModel invoice) {
    return Column(
      children: [
        infoCard(tr('An invoice already exists for this month. '
          'Showing stored invoice amounts.'),
          const Color(0xFFDCFCE7),
          AppTheme.success,
        ),

        const SizedBox(height: 16),

        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Invoice: ${invoice.invoiceNumber}',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.navy,
                  ),
                ),

                const SizedBox(height: 16),

                amountRow(tr('Billing Period'), invoice.period),

                amountRow(tr('Invoice Status'), invoice.status.toUpperCase()),

                amountRow(tr('Total Milk'),
                  '${invoice.deliveredLitres.toStringAsFixed(2)} L',
                ),

                amountRow(tr('Regular Milk Amount'), money(invoice.regularAmount)),

                amountRow(tr('Extra Orders'), money(invoice.extraAmount)),

                const Divider(height: 28),

                totalCard(tr('Total Invoice Amount'),
                  money(invoice.totalAmount),
                  'Stored invoice',
                ),

                const SizedBox(height: 20),

                amountRow(tr('Paid Amount'), money(invoice.paidAmount)),

                amountRow(tr('Outstanding Amount'),
                  money(invoice.outstandingAmount),
                ),

                amountRow(tr('Payment Status'),
                  invoice.paymentStatus.toUpperCase(),
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 16),

        if (invoice.isFinalized && invoice.outstandingPaise > 0)
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () async {
                final saved = await showRecordPaymentSheet(context, invoice);

                if (!saved || !mounted) return;

                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(tr('Payment recorded.'))),
                );

                loadBill();
              },
              icon: const Icon(Icons.payments_outlined),
              label: Text(tr('Record Payment')),
            ),
          ),

        const SizedBox(height: 12),

        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: () async {
              try {
                await InvoicePdfService().share(
                  customer: widget.customer,
                  invoice: invoice,
                  payments: _payments,
                );
              } catch (e) {
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(tr('Could not create the PDF bill.'))),
                );
              }
            },
            icon: const Icon(Icons.picture_as_pdf_outlined),
            label: Text(tr('Share PDF Bill')),
          ),
        ),

        const SizedBox(height: 16),

        buildPaymentHistory(),
      ],
    );
  }

  Widget buildPaymentHistory() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('Payment History'),
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
                color: AppTheme.navy,
              ),
            ),

            const SizedBox(height: 12),

            if (_payments.isEmpty)
              Text(tr('No payments recorded yet.'),
                style: TextStyle(color: AppTheme.secondaryText),
              )
            else
              for (final payment in _payments)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(
                    Icons.check_circle_outline,
                    color: AppTheme.success,
                  ),
                  title: Text(money(payment.amount)),
                  subtitle: Text(
                    [
                      PaymentModel.methodLabel(payment.method),
                      payment.paidOn,
                      if (payment.note.isNotEmpty) payment.note,
                    ].join(' - '),
                  ),
                ),
          ],
        ),
      ),
    );
  }

  Widget statCard(String label, String value, IconData icon, Color color) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 25),

            const SizedBox(height: 8),

            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.navy,
                ),
              ),
            ),

            const SizedBox(height: 4),

            Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                color: AppTheme.secondaryText,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget amountRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(color: AppTheme.secondaryText),
            ),
          ),

          const SizedBox(width: 12),

          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                color: AppTheme.navy,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget totalCard(String label, String amount, String description) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppTheme.navy,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: Colors.white70)),

          const SizedBox(height: 10),

          Text(
            amount,
            style: const TextStyle(
              fontSize: 30,
              color: Colors.white,
              fontWeight: FontWeight.bold,
            ),
          ),

          const SizedBox(height: 8),

          Text(
            description,
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget infoCard(String message, Color background, Color foreground) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, color: foreground),

          const SizedBox(width: 12),

          Expanded(
            child: Text(
              message,
              style: TextStyle(color: foreground, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  Widget buildError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: AppTheme.error, size: 44),

            const SizedBox(height: 12),

            Text(_error ?? tr('Something went wrong.')),

            const SizedBox(height: 16),

            FilledButton.icon(
              onPressed: loadBill,
              icon: const Icon(Icons.refresh),
              label: Text(tr('Retry')),
            ),
          ],
        ),
      ),
    );
  }
}
