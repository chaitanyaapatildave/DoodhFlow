import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import '../services/invoice_service.dart';
import '../../delivery_resolution/screens/delivery_resolution_screen.dart';
import '../../../app/theme/app_theme.dart';
import '../../customers/models/customer_model.dart';

import '../models/billing_validation_model.dart';
import '../services/billing_validation_service.dart';
import '../../../core/l10n/app_language.dart';

class BillingValidationScreen extends StatefulWidget {
  final CustomerModel customer;
  final DateTime selectedMonth;

  const BillingValidationScreen({
    super.key,
    required this.customer,
    required this.selectedMonth,
  });

  @override
  State<BillingValidationScreen> createState() =>
      _BillingValidationScreenState();
}

class _BillingValidationScreenState extends State<BillingValidationScreen> {
  final BillingValidationService _service = BillingValidationService();

  final InvoiceService _invoiceService = InvoiceService();

  BillingValidationResult? _result;

  bool _loading = true;

  bool _generating = false;

  String? _error;

  @override
  void initState() {
    super.initState();
    loadValidation();
  }

  Future<void> loadValidation() async {
    if (!mounted) return;

    setState(() {
      _loading = true;
      _error = null;
      _result = null;
    });

    try {
      final result = await _service.validateMonthlyBill(
        customer: widget.customer,
        year: widget.selectedMonth.year,
        month: widget.selectedMonth.month,
      );

      if (!mounted) return;

      setState(() {
        _result = result;
      });
    } catch (e) {
      debugPrint('Billing validation error: $e');

      if (!mounted) return;

      setState(() {
        _error = e is StateError
            ? e.message.toString()
            : tr('Unable to validate monthly bill.');
      });
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  String money(int paise) {
    return '\u20B9${(paise / 100).toStringAsFixed(2)}';
  }

  Future<void> generateInvoice(BillingValidationResult result) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Generate Invoice?')),
        content: Text(
          '${widget.customer.name}\n'
          'Period: ${result.period}\n'
          'Amount: ${money(result.totalPaise)}\n\n'
          'Deliveries and extra orders for this month will be locked.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Generate')),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _generating = true);

    try {
      final invoice = await _invoiceService.generateInvoice(
        customer: widget.customer,
        year: widget.selectedMonth.year,
        month: widget.selectedMonth.month,
      );

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Invoice ${invoice.invoiceNumber} generated.')),
      );

      Navigator.pop(context, true);
    } catch (e) {
      debugPrint('Invoice generation error: $e');

      if (!mounted) return;

      final message = e is StateError
          ? e.message.toString()
          : e is FirebaseException && e.code == 'permission-denied'
          ? tr('Not allowed. Make sure the latest Firestore rules are deployed.')
          : tr('Unable to generate invoice. Please try again.');

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));

      await loadValidation();
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: Text(tr('Billing Validation')),
        actions: [
          IconButton(
            onPressed: _loading ? null : loadValidation,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? buildError()
            : _result == null
            ? Center(child: Text(tr('No validation result available.')))
            : RefreshIndicator(
                onRefresh: loadValidation,
                child: buildReport(_result!),
              ),
      ),
    );
  }

  Widget buildReport(BillingValidationResult result) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: [
        buildCustomerSummary(result),

        const SizedBox(height: 16),

        buildEligibilityCard(result),

        const SizedBox(height: 16),

        buildDeliveryStatistics(result),

        const SizedBox(height: 20),

        Text(tr('Validation Report'),
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.bold,
            color: AppTheme.navy,
          ),
        ),

        const SizedBox(height: 12),

        buildCheck('Billing Month Completed', result.monthCompleted),

        buildCheck('No Existing Invoice', !result.invoiceExists),

        buildCheck(
          'Missing Delivery Records Resolved',
          result.missingDates.isEmpty,
        ),

        buildCheck('Pending Deliveries Resolved', result.pendingDays == 0),

        buildCheck(
          'Pending Extra Orders Resolved',
          result.pendingExtraOrders == 0,
        ),

        buildCheck('No Blocking Issues', result.blockerCount == 0),

        const SizedBox(height: 20),

        if (result.missingDates.isNotEmpty) buildMissingDates(result),

        if (result.issues.isNotEmpty) ...[
          Text(tr('Issues Requiring Review'),
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: AppTheme.navy,
            ),
          ),

          const SizedBox(height: 12),

          ...result.issues.map(buildIssueCard),
        ],

        const SizedBox(height: 20),

        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: result.canGenerateInvoice && !_generating
                ? () => generateInvoice(result)
                : null,
            icon: _generating
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.receipt_long),
            label: Text(_generating ? tr('Generating...') : tr('Generate Invoice')),
          ),
        ),
        const SizedBox(height: 12),

        Text(
          result.canGenerateInvoice
              ? tr('Generating locks this month\'s deliveries and extra '
                    'orders. The invoice cannot be edited afterwards.')
              : tr('Resolve every blocking issue above to enable '
                    'invoice generation.'),
          textAlign: TextAlign.center,
          style: const TextStyle(color: AppTheme.secondaryText, fontSize: 12),
        ),

        const SizedBox(height: 24),
      ],
    );
  }

  Widget buildCustomerSummary(BillingValidationResult result) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppTheme.navy,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.customer.name,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 20,
              fontWeight: FontWeight.bold,
            ),
          ),

          const SizedBox(height: 6),

          Text(
            'Billing Period: ${result.period}',
            style: const TextStyle(color: Colors.white70),
          ),

          const Divider(color: Colors.white24, height: 32),

          Text(tr('Validated Subtotal'),
            style: TextStyle(color: Colors.white70),
          ),

          const SizedBox(height: 8),

          Text(
            money(result.totalPaise),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 30,
              fontWeight: FontWeight.bold,
            ),
          ),

          const SizedBox(height: 8),

          Text(tr('Review all issues before accepting this amount.'),
            style: TextStyle(color: Colors.white70, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget buildEligibilityCard(BillingValidationResult result) {
    final eligible = result.canGenerateInvoice;

    final color = eligible ? AppTheme.success : const Color(0xFFD97706);

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: eligible ? const Color(0xFFDCFCE7) : const Color(0xFFFFF7ED),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            eligible ? Icons.verified_outlined : Icons.lock_outline,
            color: color,
            size: 30,
          ),

          const SizedBox(width: 12),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  eligible ? tr('Ready to Invoice') : tr('Invoice Generation Blocked'),
                  style: TextStyle(
                    color: color,
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),

                const SizedBox(height: 8),

                Text(
                  eligible
                      ? tr('All checks passed. You can generate the invoice.')
                      : '${result.blockerCount} blocking '
                            'issues require review.',
                  style: TextStyle(color: color, fontSize: 13),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget buildDeliveryStatistics(BillingValidationResult result) {
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisSpacing: 12,
      mainAxisSpacing: 12,
      childAspectRatio: 1.5,
      children: [
        statCard(tr('Expected Days'), result.expectedDays, AppTheme.primary),

        statCard(tr('Delivered Days'), result.deliveredDays, AppTheme.success),

        statCard(tr('Holiday Days'), result.holidayDays, const Color(0xFFD97706)),

        statCard(tr('Missing Days'), result.missingDays, AppTheme.error),

        statCard(tr('Missed Days'), result.missedDays, AppTheme.secondaryText),

        statCard(tr('Pending Deliveries'),
          result.pendingDays,
          const Color(0xFFD97706),
        ),

        statCard(tr('Pending Extra Orders'),
          result.pendingExtraOrders,
          const Color(0xFFD97706),
        ),

        statCard(tr('Blocking Issues'), result.blockerCount, AppTheme.error),
      ],
    );
  }

  Widget statCard(String label, int count, Color color) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$count',
              style: TextStyle(
                color: color,
                fontSize: 26,
                fontWeight: FontWeight.bold,
              ),
            ),

            Text(
              label,
              style: const TextStyle(
                color: AppTheme.secondaryText,
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget buildCheck(String label, bool passed) {
    final color = passed ? AppTheme.success : AppTheme.error;

    return Card(
      child: ListTile(
        leading: Icon(
          passed ? Icons.check_circle_outline : Icons.error_outline,
          color: color,
        ),

        title: Text(label, style: const TextStyle(fontSize: 13)),

        trailing: Text(
          passed ? tr('PASS') : tr('REVIEW'),
          style: TextStyle(
            color: color,
            fontWeight: FontWeight.bold,
            fontSize: 11,
          ),
        ),
      ),
    );
  }

  Widget buildMissingDates(BillingValidationResult result) {
    return Card(
      margin: const EdgeInsets.only(bottom: 20),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('Missing Delivery Dates'),
              style: TextStyle(
                color: AppTheme.error,
                fontSize: 17,
                fontWeight: FontWeight.bold,
              ),
            ),

            const SizedBox(height: 12),

            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: result.missingDates.map((date) {
                final today = DateTime.now();

                final todayString =
                    '${today.year.toString().padLeft(4, '0')}-'
                    '${today.month.toString().padLeft(2, '0')}-'
                    '${today.day.toString().padLeft(2, '0')}';

                final isPast = date.compareTo(todayString) < 0;

                return ActionChip(
                  avatar: const Icon(
                    Icons.edit_calendar_outlined,
                    size: 16,
                    color: AppTheme.error,
                  ),

                  label: Text(date),

                  backgroundColor: const Color(0xFFFEE2E2),

                  labelStyle: const TextStyle(
                    color: AppTheme.error,
                    fontSize: 12,
                  ),

                  onPressed: !isPast || result.invoiceExists
                      ? null
                      : () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => DeliveryResolutionScreen(
                                customer: widget.customer,
                                deliveryDate: date,
                              ),
                            ),
                          );

                          if (mounted) {
                            await loadValidation();
                          }
                        },
                );
              }).toList(),
            ),

            const SizedBox(height: 12),

            Text(tr('Review these dates against actual '
              'delivery records. Missing records must '
              'not automatically be charged.'),
              style: TextStyle(color: AppTheme.secondaryText, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  Widget buildIssueCard(BillingIssue issue) {
    final color = issue.isBlocker ? AppTheme.error : const Color(0xFFD97706);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.warning_amber_outlined, color: color),

            const SizedBox(width: 12),

            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    issue.title,
                    style: TextStyle(color: color, fontWeight: FontWeight.bold),
                  ),

                  const SizedBox(height: 6),

                  Text(
                    issue.message,
                    style: const TextStyle(
                      color: AppTheme.secondaryText,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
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

            Text(_error ?? tr('Validation failed.'), textAlign: TextAlign.center),

            const SizedBox(height: 16),

            FilledButton.icon(
              onPressed: loadValidation,
              icon: const Icon(Icons.refresh),
              label: Text(tr('Retry')),
            ),
          ],
        ),
      ),
    );
  }
}
