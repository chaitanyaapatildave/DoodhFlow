import 'package:doodhdiary/features/billing/models/billing_summary.dart';
import 'package:doodhdiary/features/billing/services/billing_service.dart';
import 'package:doodhdiary/features/billing/services/billing_validation_service.dart';
import 'package:doodhdiary/features/billing/services/delivery_reconciliation_service.dart';
import 'package:doodhdiary/features/billing/services/financial_validation_service.dart';
import 'package:doodhdiary/features/deliveries/models/delivery_model.dart';
import 'package:flutter_test/flutter_test.dart';

import 'billing_test_data.dart';

final now = DateTime(2026, 12, 5);

/// Mirrors steps 3-5 of BillingValidationService.validateMonthlyBill using
/// the pure functions, including the StateError -> null preview handling.
List<String> issueCodes(List<DeliveryModel> deliveries) {
  final reconciliation = DeliveryReconciliationService.reconcileRecords(
    customer: customer(),
    year: 2026,
    month: 3,
    deliveries: deliveries,
    holidays: const [],
    now: now,
  );
  final financial = FinancialValidationService.validateRecords(
    customerId: customerId,
    year: 2026,
    month: 3,
    deliveries: deliveries,
    extraOrders: const [],
  );

  BillingSummary? preview;
  try {
    preview = BillingService.summarize(
      customerId: customerId,
      year: 2026,
      month: 3,
      deliveries: deliveries,
      holidays: const [],
      extraOrders: const [],
    );
  } on StateError {
    preview = null;
  }

  return [
    ...financial.issues.map((i) => i.code),
    ...BillingValidationService.comparePreview(
      preview: preview,
      financial: financial,
      reconciliation: reconciliation,
    ).map((i) => i.code),
  ];
}

void main() {
  group('BillingValidationService.comparePreview', () {
    test('a clean month produces no comparison issues', () {
      expect(issueCodes(deliveredRange(2026, 3, 5, 31)), isEmpty);
    });

    test('duplicate deliveries are reported instead of crashing validation',
        () {
      final codes = issueCodes([
        ...deliveredRange(2026, 3, 5, 31),
        delivery('2026-03-07'),
      ]);

      expect(codes, contains('duplicate_delivery'));
      // No misleading amount-mismatch or generic errors on top.
      expect(codes, isNot(contains('preview_unavailable')));
      expect(codes.where((c) => c.endsWith('_mismatch')), isEmpty);
    });

    test('a missing preview without known duplicates still blocks', () {
      final deliveries = deliveredRange(2026, 3, 5, 31);
      final issues = BillingValidationService.comparePreview(
        preview: null,
        financial: FinancialValidationService.validateRecords(
          customerId: customerId,
          year: 2026,
          month: 3,
          deliveries: deliveries,
          extraOrders: const [],
        ),
        reconciliation: DeliveryReconciliationService.reconcileRecords(
          customer: customer(),
          year: 2026,
          month: 3,
          deliveries: deliveries,
          holidays: const [],
          now: now,
        ),
      );

      expect(issues.map((i) => i.code), ['preview_unavailable']);
      expect(issues.single.isBlocker, isTrue);
    });

    test('a preview that disagrees with validation is blocked', () {
      final deliveries = deliveredRange(2026, 3, 5, 31);
      final financial = FinancialValidationService.validateRecords(
        customerId: customerId,
        year: 2026,
        month: 3,
        deliveries: deliveries,
        extraOrders: const [],
      );
      final reconciliation = DeliveryReconciliationService.reconcileRecords(
        customer: customer(),
        year: 2026,
        month: 3,
        deliveries: deliveries,
        holidays: const [],
        now: now,
      );
      // Preview calculated with one fewer delivery than was validated.
      final preview = BillingService.summarize(
        customerId: customerId,
        year: 2026,
        month: 3,
        deliveries: deliveries.sublist(1),
        holidays: const [],
        extraOrders: const [],
      );

      final codes = BillingValidationService.comparePreview(
        preview: preview,
        financial: financial,
        reconciliation: reconciliation,
      ).map((i) => i.code);

      expect(
        codes,
        containsAll([
          'regular_amount_mismatch',
          'quantity_mismatch',
          'delivered_days_mismatch',
          'total_amount_mismatch',
        ]),
      );
    });
  });
  group('imported, unpriced deliveries (Excel import)', () {
    test('a month with imported days at rate 0 cannot be billed', () {
      final deliveries = deliveredRange(2026, 3, 5, 31)
        ..removeWhere((d) => d.date == '2026-03-10' || d.date == '2026-03-11')
        ..add(delivery('2026-03-10', rate: 0, ml: 1500))
        ..add(delivery('2026-03-11', rate: 0, ml: 500));

      final reconciliation = DeliveryReconciliationService.reconcileRecords(
        customer: customer(),
        year: 2026,
        month: 3,
        deliveries: deliveries,
        holidays: const [],
        now: now,
      );

      expect(reconciliation.invalidDates, ['2026-03-10', '2026-03-11']);
      expect(reconciliation.hasIssues, isTrue);
      expect(reconciliation.isReconciled, isFalse);
    });

    test('once priced, the same days bill normally', () {
      final deliveries = deliveredRange(2026, 3, 5, 31);
      final reconciliation = DeliveryReconciliationService.reconcileRecords(
        customer: customer(),
        year: 2026,
        month: 3,
        deliveries: deliveries,
        holidays: const [],
        now: now,
      );
      expect(reconciliation.isReconciled, isTrue);
      expect(issueCodes(deliveries), isEmpty);
    });
  });
}
