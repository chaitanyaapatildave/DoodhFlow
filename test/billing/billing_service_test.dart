import 'package:doodhdiary/features/billing/services/billing_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'billing_test_data.dart';

void main() {
  group('BillingService.formatPeriod / invoiceId', () {
    test('pads month to two digits', () {
      expect(BillingService.formatPeriod(2026, 3), '2026-03');
      expect(BillingService.formatPeriod(2026, 12), '2026-12');
    });

    test('rejects months outside 1-12', () {
      expect(() => BillingService.formatPeriod(2026, 0), throwsArgumentError);
      expect(() => BillingService.formatPeriod(2026, 13), throwsArgumentError);
    });

    test('invoice id is customer + period, so one invoice per month', () {
      expect(
        BillingService.invoiceId(customerId: 'c9', year: 2026, month: 3),
        'c9_2026-03',
      );
    });
  });

  group('BillingService.summarize', () {
    test('totals delivered milk, completed extras and day categories', () {
      final summary = BillingService.summarize(
        customerId: customerId,
        year: 2026,
        month: 3,
        deliveries: [
          ...deliveredRange(2026, 3, 1, 3), // 3 x 1 L @ Rs 60
          delivery(day(2026, 3, 4), status: 'missed', ml: 0),
          delivery(day(2026, 3, 5), status: 'pending', ml: 0),
        ],
        holidays: [holiday('2026-03-10', '2026-03-12')],
        extraOrders: [
          extraOrder('x1', day(2026, 3, 2)), // 0.5 L @ Rs 60 = Rs 30
          extraOrder('x2', day(2026, 3, 6), status: 'pending'),
          extraOrder('x3', day(2026, 3, 7), status: 'cancelled'),
        ],
      );

      expect(summary.period, '2026-03');
      expect(summary.totalDays, 31);
      expect(summary.deliveredDays, 3);
      expect(summary.deliveredQuantityMl, 3000);
      expect(summary.regularPaise, 18000);
      expect(summary.extraPaise, 3000);
      expect(summary.totalPaise, 21000);
      expect(summary.totalAmount, 210.0);
      expect(summary.holidayDays, 3);
      expect(summary.missedDays, 1);
      expect(summary.pendingDays, 1);
      expect(summary.completedExtraOrders, 1);
      expect(summary.pendingExtraOrders, 1);
      expect(summary.hasPendingRecords, isTrue);
    });

    test('February in a leap year has 29 days', () {
      final summary = BillingService.summarize(
        customerId: customerId,
        year: 2028,
        month: 2,
        deliveries: const [],
        holidays: const [],
        extraOrders: const [],
      );
      expect(summary.totalDays, 29);
      expect(summary.totalPaise, 0);
      expect(summary.hasPendingRecords, isFalse);
    });

    test('rounds each delivery amount to the nearest paisa', () {
      // 333 ml x Rs 55.55/L = 1849.815 paise -> 1850
      final summary = BillingService.summarize(
        customerId: customerId,
        year: 2026,
        month: 3,
        deliveries: [delivery(day(2026, 3, 1), ml: 333, rate: 5555)],
        holidays: const [],
        extraOrders: const [],
      );
      expect(summary.regularPaise, 1850);
    });

    test('a delivery on a holiday is billed and not counted as a holiday', () {
      final summary = BillingService.summarize(
        customerId: customerId,
        year: 2026,
        month: 3,
        deliveries: [delivery(day(2026, 3, 10))],
        holidays: [holiday('2026-03-10', '2026-03-11')],
        extraOrders: const [],
      );
      expect(summary.deliveredDays, 1);
      expect(summary.regularPaise, 6000);
      expect(summary.holidayDays, 1); // only the 11th
    });

    test('cancelled and pending holidays are not counted', () {
      final summary = BillingService.summarize(
        customerId: customerId,
        year: 2026,
        month: 3,
        deliveries: const [],
        holidays: [
          holiday('2026-03-01', '2026-03-05', status: 'cancelled'),
          holiday('2026-03-06', '2026-03-08', status: 'pending'),
        ],
        extraOrders: const [],
      );
      expect(summary.holidayDays, 0);
    });

    test('throws on duplicate delivery records for the same date', () {
      expect(
        () => BillingService.summarize(
          customerId: customerId,
          year: 2026,
          month: 3,
          deliveries: [delivery(day(2026, 3, 1)), delivery(day(2026, 3, 1))],
          holidays: const [],
          extraOrders: const [],
        ),
        throwsStateError,
      );
    });
  });
}
