import 'package:doodhdiary/features/billing/models/billing_validation_model.dart';
import 'package:doodhdiary/features/billing/models/invoice_model.dart';
import 'package:doodhdiary/features/billing/services/invoice_service.dart';
import 'package:flutter_test/flutter_test.dart';

BillingValidationResult validation({
  int regular = 180000,
  int extra = 16000,
  int? total,
  bool monthCompleted = true,
  bool invoiceExists = false,
  int pendingDays = 0,
  List<String> missingDates = const [],
  List<BillingIssue> issues = const [],
  String period = '2026-03',
}) => BillingValidationResult(
  customerId: 'customer_001',
  period: period,
  expectedDays: 31,
  deliveredDays: 30,
  holidayDays: 1,
  missedDays: 0,
  pendingDays: pendingDays,
  pendingExtraOrders: 0,
  totalPaise: total ?? regular + extra,
  regularPaise: regular,
  extraPaise: extra,
  deliveredQuantityMl: 30000,
  monthCompleted: monthCompleted,
  invoiceExists: invoiceExists,
  missingDates: missingDates,
  issues: issues,
);

InvoiceModel invoice({
  int total = 196000,
  int paid = 0,
  String status = 'finalized',
}) => InvoiceModel(
  id: 'customer_001_2026-03',
  customerId: 'customer_001',
  invoiceNumber: 'INV-202603-customer_001',
  period: '2026-03',
  status: status,
  paymentStatus: paid == 0 ? 'unpaid' : (paid == total ? 'paid' : 'partial'),
  deliveredQuantityMl: 30000,
  regularPaise: 180000,
  extraPaise: total - 180000,
  totalPaise: total,
  paidPaise: paid,
  outstandingPaise: total - paid,
);

void main() {
  group('InvoiceService.invoiceNumber', () {
    test('matches the format the Firestore rules require', () {
      expect(
        InvoiceService.invoiceNumber(
          customerId: 'customer_001',
          year: 2026,
          month: 3,
        ),
        'INV-202603-customer_001',
      );
    });
  });

  group('InvoiceService.buildInvoiceData', () {
    test('builds an unpaid finalized invoice from a passing validation', () {
      final data = InvoiceService.buildInvoiceData(
        validation: validation(),
        year: 2026,
        month: 3,
      );

      expect(data, {
        'businessId': 'demo_business_001',
        'customerId': 'customer_001',
        'invoiceNumber': 'INV-202603-customer_001',
        'period': '2026-03',
        'status': 'finalized',
        'paymentStatus': 'unpaid',
        'deliveredQuantityMl': 30000,
        'regularPaise': 180000,
        'extraPaise': 16000,
        'totalPaise': 196000,
        'paidPaise': 0,
        'outstandingPaise': 196000,
      });
    });

    test('a zero bill is created as already paid', () {
      final data = InvoiceService.buildInvoiceData(
        validation: validation(regular: 0, extra: 0),
        year: 2026,
        month: 3,
      );
      expect(data['paymentStatus'], 'paid');
      expect(data['outstandingPaise'], 0);
    });

    test('refuses when validation has blockers', () {
      const blocker = BillingIssue(
        code: 'missing_deliveries',
        title: 'Missing',
        message: 'x',
        severity: BillingIssueSeverity.blocker,
      );

      for (final v in [
        validation(issues: const [blocker]),
        validation(monthCompleted: false),
        validation(invoiceExists: true),
        validation(pendingDays: 1),
        validation(missingDates: const ['2026-03-04']),
      ]) {
        expect(
          () => InvoiceService.buildInvoiceData(
            validation: v,
            year: 2026,
            month: 3,
          ),
          throwsStateError,
        );
      }
    });

    test('refuses a validation for a different month', () {
      expect(
        () => InvoiceService.buildInvoiceData(
          validation: validation(period: '2026-02'),
          year: 2026,
          month: 3,
        ),
        throwsStateError,
      );
    });

    test('refuses when regular + extra does not equal the total', () {
      expect(
        () => InvoiceService.buildInvoiceData(
          validation: validation(total: 1),
          year: 2026,
          month: 3,
        ),
        throwsStateError,
      );
    });
  });

  group('InvoiceService.applyPayment', () {
    test('partial payment', () {
      final r = InvoiceService.applyPayment(
        invoice: invoice(),
        amountPaise: 96000,
      );
      expect(r.paidPaise, 96000);
      expect(r.outstandingPaise, 100000);
      expect(r.paymentStatus, 'partial');
    });

    test('settling the remainder marks it paid', () {
      final r = InvoiceService.applyPayment(
        invoice: invoice(paid: 96000),
        amountPaise: 100000,
      );
      expect(r.paidPaise, 196000);
      expect(r.outstandingPaise, 0);
      expect(r.paymentStatus, 'paid');
    });

    test('rejects zero, negative and overpayments', () {
      for (final amount in [0, -100, 196001]) {
        expect(
          () => InvoiceService.applyPayment(
            invoice: invoice(),
            amountPaise: amount,
          ),
          throwsArgumentError,
        );
      }
    });

    test('rejects payments on a paid or non-finalized invoice', () {
      expect(
        () => InvoiceService.applyPayment(
          invoice: invoice(paid: 196000),
          amountPaise: 1,
        ),
        throwsArgumentError,
      );
      expect(
        () => InvoiceService.applyPayment(
          invoice: invoice(status: 'draft'),
          amountPaise: 1,
        ),
        throwsStateError,
      );
    });
  });

  group('InvoiceService.parseRupees', () {
    test('accepts rupees with up to two decimals', () {
      expect(InvoiceService.parseRupees('450'), 45000);
      expect(InvoiceService.parseRupees('450.5'), 45050);
      expect(InvoiceService.parseRupees('450.05'), 45005);
      expect(InvoiceService.parseRupees(' 1,200.75 '), 120075);
      expect(InvoiceService.parseRupees('₹1960'), 196000);
      expect(InvoiceService.parseRupees('0.01'), 1);
    });

    test('rejects empty, zero, negative and malformed amounts', () {
      for (final text in ['', '0', '0.00', '-5', 'abc', '1.234', '1.2.3', '.5']) {
        expect(InvoiceService.parseRupees(text), isNull, reason: text);
      }
    });
  });
}
