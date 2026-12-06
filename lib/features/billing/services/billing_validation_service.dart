import '../../customers/models/customer_model.dart';

import '../models/billing_summary.dart';
import '../models/billing_validation_model.dart';
import '../models/delivery_reconciliation.dart';
import '../models/financial_validation_result.dart';

import 'billing_service.dart';
import 'delivery_reconciliation_service.dart';
import 'financial_validation_service.dart';

class BillingValidationService {
  final BillingService _billingService = BillingService();

  final DeliveryReconciliationService _reconciliationService =
      DeliveryReconciliationService();

  final FinancialValidationService _financialService =
      FinancialValidationService();

  Future<BillingValidationResult> validateMonthlyBill({
    required CustomerModel customer,
    required int year,
    required int month,
  }) async {
    if (month < 1 || month > 12) {
      throw ArgumentError('Invalid billing month.');
    }

    final period = BillingService.formatPeriod(year, month);

    final now = DateTime.now();

    final currentMonth = DateTime(now.year, now.month);

    final selectedMonth = DateTime(year, month);

    if (selectedMonth.isAfter(currentMonth)) {
      throw StateError('Future billing periods are not supported.');
    }

    final monthCompleted = selectedMonth.isBefore(currentMonth);

    final issues = <BillingIssue>[];

    void addBlocker(String code, String title, String message) {
      issues.add(
        BillingIssue(
          code: code,
          title: title,
          message: message,
          severity: BillingIssueSeverity.blocker,
        ),
      );
    }

    // =====================================
    // 1. CHECK EXISTING INVOICE
    // =====================================

    final existingInvoice = await _billingService.getInvoice(
      customerId: customer.id,
      year: year,
      month: month,
    );

    final invoiceExists = existingInvoice != null;

    if (invoiceExists) {
      addBlocker(
        'invoice_exists',
        'Invoice Already Exists',
        'An invoice already exists for $period. '
            'Duplicate invoice creation is blocked.',
      );
    }

    // =====================================
    // 2. CHECK BILLING PERIOD
    // =====================================

    if (!monthCompleted) {
      addBlocker(
        'month_incomplete',
        'Billing Month Incomplete',
        'Invoices can only be finalized after '
            'the billing month ends.',
      );
    }

    // =====================================
    // 3. DELIVERY RECONCILIATION
    // =====================================

    final reconciliation = await _reconciliationService.reconcile(
      customer: customer,
      year: year,
      month: month,
    );

    if (reconciliation.expectedDays == 0) {
      addBlocker(
        'no_expected_days',
        'No Expected Delivery Days',
        'No eligible delivery days exist '
            'for this billing period.',
      );
    }

    if (reconciliation.missingDates.isNotEmpty) {
      addBlocker(
        'missing_deliveries',
        'Missing Delivery Records',
        '${reconciliation.missingDays} dates '
            'require delivery reconciliation.',
      );
    }

    if (reconciliation.duplicateDates.isNotEmpty) {
      addBlocker(
        'duplicate_delivery_dates',
        'Duplicate Delivery Records',
        reconciliation.duplicateDates.join(', '),
      );
    }

    if (reconciliation.conflictDates.isNotEmpty) {
      addBlocker(
        'delivery_holiday_conflict',
        'Delivery and Holiday Conflict',
        reconciliation.conflictDates.join(', '),
      );
    }

    if (reconciliation.invalidDates.isNotEmpty) {
      addBlocker(
        'invalid_delivery_dates',
        'Invalid Delivery Records',
        reconciliation.invalidDates.join(', '),
      );
    }

    if (reconciliation.pendingDays > 0) {
      addBlocker(
        'pending_deliveries',
        'Pending Delivery Records',
        '${reconciliation.pendingDays} delivery '
            'records require review.',
      );
    }

    final accountedDays =
        reconciliation.deliveredDays +
        reconciliation.holidayDays +
        reconciliation.missedDays +
        reconciliation.pendingDays +
        reconciliation.missingDays;

    if (accountedDays != reconciliation.expectedDays) {
      addBlocker(
        'delivery_count_mismatch',
        'Delivery Count Mismatch',
        'Expected delivery days do not match '
            'the classified delivery records.',
      );
    }

    // =====================================
    // 4. FINANCIAL VALIDATION
    // =====================================

    final financial = await _financialService.validate(
      customerId: customer.id,
      year: year,
      month: month,
    );

    issues.addAll(financial.issues);

    // =====================================
    // 5. COMPARE BILL PREVIEW WITH VALIDATION
    // =====================================

    // The preview refuses to total a month with duplicate delivery records
    // (StateError). Those duplicates are already reported as blockers above,
    // so carry on and show them instead of failing the whole validation.
    BillingSummary? preview;

    try {
      preview = await _billingService.calculateMonthlyBill(
        customerId: customer.id,
        year: year,
        month: month,
      );
    } on StateError {
      preview = null;
    }

    issues.addAll(
      comparePreview(
        preview: preview,
        financial: financial,
        reconciliation: reconciliation,
      ),
    );

    // =====================================
    // 6. FINAL VALIDATION RESULT
    // =====================================

    return BillingValidationResult(
      customerId: customer.id,
      period: period,
      expectedDays: reconciliation.expectedDays,
      deliveredDays: reconciliation.deliveredDays,
      holidayDays: reconciliation.holidayDays,
      missedDays: reconciliation.missedDays,
      pendingDays: reconciliation.pendingDays,
      pendingExtraOrders: financial.pendingExtraOrders,
      totalPaise: financial.totalPaise,
      regularPaise: financial.regularPaise,
      extraPaise: financial.extraPaise,
      deliveredQuantityMl: financial.deliveredQuantityMl,
      monthCompleted: monthCompleted,
      invoiceExists: invoiceExists,
      missingDates: List.unmodifiable(reconciliation.missingDates),
      issues: List.unmodifiable(issues),
    );
  }

  // PURE PREVIEW COMPARISON (no Firestore access; unit-tested)
  // A null preview means it could not be calculated.

  static List<BillingIssue> comparePreview({
    required BillingSummary? preview,
    required FinancialValidationResult financial,
    required DeliveryReconciliation reconciliation,
  }) {
    final issues = <BillingIssue>[];

    void addBlocker(String code, String title, String message) {
      issues.add(
        BillingIssue(
          code: code,
          title: title,
          message: message,
          severity: BillingIssueSeverity.blocker,
        ),
      );
    }

    if (preview == null) {
      final duplicatesReported =
          reconciliation.duplicateDates.isNotEmpty ||
          financial.issues.any((issue) => issue.code == 'duplicate_delivery');

      // Duplicates already block the invoice with a clear message; only add
      // a generic blocker if the cause was something else.
      if (!duplicatesReported) {
        addBlocker(
          'preview_unavailable',
          'Bill Preview Unavailable',
          'The bill preview could not be calculated. '
              'Review this month\'s delivery records.',
        );
      }

      return issues;
    }

    if (preview.regularPaise != financial.regularPaise) {
      addBlocker(
        'regular_amount_mismatch',
        'Regular Milk Amount Mismatch',
        'The bill preview and validated regular '
            'milk amounts do not match.',
      );
    }

    if (preview.extraPaise != financial.extraPaise) {
      addBlocker(
        'extra_amount_mismatch',
        'Extra Order Amount Mismatch',
        'The bill preview and validated extra '
            'order amounts do not match.',
      );
    }

    if (preview.deliveredQuantityMl != financial.deliveredQuantityMl) {
      addBlocker(
        'quantity_mismatch',
        'Milk Quantity Mismatch',
        'The preview and validated milk '
            'quantities do not match.',
      );
    }

    if (preview.deliveredDays != reconciliation.deliveredDays) {
      addBlocker(
        'delivered_days_mismatch',
        'Delivered Days Mismatch',
        'The preview and reconciled delivery '
            'day counts do not match.',
      );
    }

    if (preview.completedExtraOrders != financial.completedExtraOrders ||
        preview.pendingExtraOrders != financial.pendingExtraOrders) {
      addBlocker(
        'extra_order_count_mismatch',
        'Extra Order Count Mismatch',
        'Extra order counts changed or '
            'require reconciliation.',
      );
    }

    if (preview.totalPaise != financial.totalPaise) {
      addBlocker(
        'total_amount_mismatch',
        'Total Bill Amount Mismatch',
        'The calculated bill does not match '
            'the validated bill amount.',
      );
    }

    if (financial.totalPaise < 0) {
      addBlocker(
        'negative_total',
        'Invalid Total Amount',
        'The total invoice amount cannot '
            'be negative.',
      );
    }

    return issues;
  }
}
