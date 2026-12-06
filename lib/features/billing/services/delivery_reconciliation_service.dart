import '../../customers/models/customer_model.dart';

import '../../deliveries/models/delivery_model.dart';

import '../../deliveries/services/delivery_service.dart';

import '../../holidays/models/holiday_model.dart';

import '../../holidays/services/holiday_service.dart';

import '../models/delivery_reconciliation.dart';

class DeliveryReconciliationService {
  final DeliveryService _deliveryService = DeliveryService();

  final HolidayService _holidayService = HolidayService();

  Future<DeliveryReconciliation> reconcile({
    required CustomerModel customer,
    required int year,
    required int month,
  }) async {
    final now = DateTime.now();

    _checkInputs(customer: customer, year: year, month: month, now: now);

    final deliveries = await _deliveryService.getMonthlyDeliveries(
      customerId: customer.id,
      year: year,
      month: month,
    );

    final holidays = await _holidayService.getMonthlyHolidays(
      customerId: customer.id,
      year: year,
      month: month,
    );

    return reconcileRecords(
      customer: customer,
      year: year,
      month: month,
      deliveries: deliveries,
      holidays: holidays,
      now: now,
    );
  }

  static DateTime _checkInputs({
    required CustomerModel customer,
    required int year,
    required int month,
    required DateTime now,
  }) {
    if (month < 1 || month > 12) {
      throw ArgumentError('Invalid billing month.');
    }

    final startDate = DateTime.tryParse(customer.deliveryStartDate);

    if (startDate == null ||
        DeliveryService.formatDate(startDate) != customer.deliveryStartDate) {
      throw StateError('Invalid customer delivery start date.');
    }

    final today = DateTime(now.year, now.month, now.day);

    if (DateTime(year, month, 1).isAfter(today)) {
      throw StateError('Future billing periods are not supported.');
    }

    return startDate;
  }

  // PURE RECONCILIATION (no Firestore access; unit-tested)
  // `now` is injectable so tests don't depend on the real clock.

  static DeliveryReconciliation reconcileRecords({
    required CustomerModel customer,
    required int year,
    required int month,
    required List<DeliveryModel> deliveries,
    required List<HolidayModel> holidays,
    required DateTime now,
  }) {
    final startDate = _checkInputs(
      customer: customer,
      year: year,
      month: month,
      now: now,
    );

    final monthStart = DateTime(year, month, 1);

    final monthEnd = DateTime(year, month + 1, 0);

    final today = DateTime(now.year, now.month, now.day);

    final records = <String, DeliveryModel>{};

    final duplicateDates = <String>{};

    final conflictDates = <String>{};

    final invalidDates = <String>{};

    final missingDates = <String>[];

    // INDEX AND VALIDATE DELIVERY RECORDS

    for (final delivery in deliveries) {
      final date = DateTime.tryParse(delivery.date);

      if (date == null ||
          DeliveryService.formatDate(date) != delivery.date ||
          delivery.customerId != customer.id ||
          date.isBefore(monthStart) ||
          date.isAfter(monthEnd) ||
          date.isBefore(startDate) ||
          date.isAfter(today)) {
        invalidDates.add(delivery.date);
        continue;
      }

      if (records.containsKey(delivery.date)) {
        duplicateDates.add(delivery.date);
        continue;
      }

      records[delivery.date] = delivery;
    }

    int expectedDays = 0;
    int deliveredDays = 0;
    int holidayDays = 0;
    int missedDays = 0;
    int pendingDays = 0;

    final lastDate = monthEnd.isAfter(today) ? today : monthEnd;

    // CHECK EVERY EXPECTED DELIVERY DATE

    for (
      DateTime date = monthStart;
      !date.isAfter(lastDate);
      date = DateTime(date.year, date.month, date.day + 1)
    ) {
      // Do not count days before customer registration.

      if (date.isBefore(startDate)) {
        continue;
      }

      expectedDays++;

      final dateString = DeliveryService.formatDate(date);

      final record = records[dateString];

      final onHoliday = holidays.any((holiday) => holiday.coversDate(date));

      // ACTUAL DELIVERY

      if (record?.isDelivered == true) {
        deliveredDays++;

        if (onHoliday) {
          conflictDates.add(dateString);
        }

        if (record!.deliveredQuantityMl <= 0 || record.ratePaise <= 0) {
          invalidDates.add(dateString);
        }

        continue;
      }

      // APPROVED HOLIDAY

      if (onHoliday) {
        holidayDays++;

        if (record != null && record.deliveredQuantityMl != 0) {
          conflictDates.add(dateString);
        }

        continue;
      }

      // UNRECORDED DELIVERY

      if (record == null) {
        missingDates.add(dateString);
        continue;
      }

      // MISSED DELIVERY

      if (record.isMissed) {
        missedDays++;

        if (record.deliveredQuantityMl != 0) {
          invalidDates.add(dateString);
        }

        continue;
      }

      // PENDING DELIVERY

      if (record.isPending) {
        pendingDays++;

        if (record.deliveredQuantityMl != 0) {
          invalidDates.add(dateString);
        }

        continue;
      }

      // UNKNOWN STATUS OR HOLIDAY WITHOUT APPROVAL

      invalidDates.add(dateString);
    }

    return DeliveryReconciliation(
      expectedDays: expectedDays,
      deliveredDays: deliveredDays,
      holidayDays: holidayDays,
      missedDays: missedDays,
      pendingDays: pendingDays,
      missingDates: List.unmodifiable(missingDates),
      duplicateDates: List.unmodifiable(duplicateDates),
      conflictDates: List.unmodifiable(conflictDates),
      invalidDates: List.unmodifiable(invalidDates),
    );
  }
}
