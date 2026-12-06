import 'package:doodhdiary/features/billing/services/delivery_reconciliation_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'billing_test_data.dart';

void main() {
  // Customer starts on 2026-03-05; March 2026 is a completed month.
  final now = DateTime(2026, 12, 5, 10, 30);

  group('DeliveryReconciliationService.reconcileRecords', () {
    test('a fully delivered month from the start date is reconciled', () {
      final result = DeliveryReconciliationService.reconcileRecords(
        customer: customer(),
        year: 2026,
        month: 3,
        deliveries: deliveredRange(2026, 3, 5, 31),
        holidays: const [],
        now: now,
      );

      expect(result.expectedDays, 27); // 5th..31st
      expect(result.deliveredDays, 27);
      expect(result.hasIssues, isFalse);
      expect(result.isReconciled, isTrue);
    });

    test('days without any record are reported as missing', () {
      final deliveries = deliveredRange(2026, 3, 5, 31)
        ..removeWhere((d) => d.date == '2026-03-10' || d.date == '2026-03-20');

      final result = DeliveryReconciliationService.reconcileRecords(
        customer: customer(),
        year: 2026,
        month: 3,
        deliveries: deliveries,
        holidays: const [],
        now: now,
      );

      expect(result.missingDates, ['2026-03-10', '2026-03-20']);
      expect(result.isReconciled, isFalse);
    });

    test('approved holidays cover days with no record', () {
      final deliveries = deliveredRange(2026, 3, 5, 31)
        ..removeWhere((d) => d.date.compareTo('2026-03-10') >= 0 &&
            d.date.compareTo('2026-03-12') <= 0);

      final result = DeliveryReconciliationService.reconcileRecords(
        customer: customer(),
        year: 2026,
        month: 3,
        deliveries: deliveries,
        holidays: [holiday('2026-03-10', '2026-03-12')],
        now: now,
      );

      expect(result.holidayDays, 3);
      expect(result.missingDates, isEmpty);
      expect(result.isReconciled, isTrue);
    });

    test('a delivery on an approved holiday is a conflict', () {
      final result = DeliveryReconciliationService.reconcileRecords(
        customer: customer(),
        year: 2026,
        month: 3,
        deliveries: deliveredRange(2026, 3, 5, 31),
        holidays: [holiday('2026-03-15', '2026-03-15')],
        now: now,
      );

      expect(result.conflictDates, ['2026-03-15']);
      expect(result.isReconciled, isFalse);
    });

    test('duplicate records for a date are flagged', () {
      final result = DeliveryReconciliationService.reconcileRecords(
        customer: customer(),
        year: 2026,
        month: 3,
        deliveries: [
          ...deliveredRange(2026, 3, 5, 31),
          delivery('2026-03-07'),
        ],
        holidays: const [],
        now: now,
      );

      expect(result.duplicateDates, ['2026-03-07']);
    });

    test('records before the start date or for another customer are invalid',
        () {
      final result = DeliveryReconciliationService.reconcileRecords(
        customer: customer(),
        year: 2026,
        month: 3,
        deliveries: [
          ...deliveredRange(2026, 3, 5, 31),
          delivery('2026-03-02'),
          delivery('2026-03-08', forCustomer: 'someone_else'),
        ],
        holidays: const [],
        now: now,
      );

      expect(result.invalidDates, containsAll(['2026-03-02', '2026-03-08']));
      expect(result.deliveredDays, 27);
    });

    test('a "holiday" status without an approved holiday is invalid', () {
      final deliveries = deliveredRange(2026, 3, 5, 31)
        ..removeWhere((d) => d.date == '2026-03-09')
        ..add(delivery('2026-03-09', status: 'holiday', ml: 0));

      final result = DeliveryReconciliationService.reconcileRecords(
        customer: customer(),
        year: 2026,
        month: 3,
        deliveries: deliveries,
        holidays: const [],
        now: now,
      );

      expect(result.invalidDates, ['2026-03-09']);
    });

    test('a delivered record with zero quantity or rate is invalid', () {
      final deliveries = deliveredRange(2026, 3, 5, 31)
        ..removeWhere((d) => d.date == '2026-03-06' || d.date == '2026-03-07')
        ..add(delivery('2026-03-06', ml: 0))
        ..add(delivery('2026-03-07', rate: 0));

      final result = DeliveryReconciliationService.reconcileRecords(
        customer: customer(),
        year: 2026,
        month: 3,
        deliveries: deliveries,
        holidays: const [],
        now: now,
      );

      expect(result.invalidDates, containsAll(['2026-03-06', '2026-03-07']));
    });

    test('missed and pending days are counted; pending blocks reconciliation',
        () {
      final deliveries = deliveredRange(2026, 3, 5, 31)
        ..removeWhere((d) => d.date == '2026-03-06' || d.date == '2026-03-07')
        ..add(delivery('2026-03-06', status: 'missed', ml: 0))
        ..add(delivery('2026-03-07', status: 'pending', ml: 0));

      final result = DeliveryReconciliationService.reconcileRecords(
        customer: customer(),
        year: 2026,
        month: 3,
        deliveries: deliveries,
        holidays: const [],
        now: now,
      );

      expect(result.missedDays, 1);
      expect(result.pendingDays, 1);
      expect(result.invalidDates, isEmpty);
      expect(result.isReconciled, isFalse);
    });

    test('the current month only expects days up to today', () {
      final result = DeliveryReconciliationService.reconcileRecords(
        customer: customer(),
        year: 2026,
        month: 3,
        deliveries: deliveredRange(2026, 3, 5, 15),
        holidays: const [],
        now: DateTime(2026, 3, 15, 8),
      );

      expect(result.expectedDays, 11); // 5th..15th
      expect(result.isReconciled, isTrue);
    });

    test('rejects future months and malformed start dates', () {
      expect(
        () => DeliveryReconciliationService.reconcileRecords(
          customer: customer(),
          year: 2027,
          month: 1,
          deliveries: const [],
          holidays: const [],
          now: now,
        ),
        throwsStateError,
      );

      expect(
        () => DeliveryReconciliationService.reconcileRecords(
          customer: customer(startDate: '2026-3-5'),
          year: 2026,
          month: 3,
          deliveries: const [],
          holidays: const [],
          now: now,
        ),
        throwsStateError,
      );
    });
  });
}
