import '../../../core/business/current_business.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/holiday_model.dart';

class HolidayService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  static String get businessId => CurrentBusiness.id;

  static const GetOptions _serverOptions = GetOptions(source: Source.server);

  DocumentReference<Map<String, dynamic>> get _business =>
      _db.collection('businesses').doc(businessId);

  CollectionReference<Map<String, dynamic>> get _holidays =>
      _business.collection('holidays');

  static String formatDate(DateTime date) {
    final year = date.year.toString();

    final month = date.month.toString().padLeft(2, '0');

    final day = date.day.toString().padLeft(2, '0');

    return '$year-$month-$day';
  }

  // GET ALL HOLIDAYS

  Future<List<HolidayModel>> getHolidays() async {
    final snapshot = await _holidays.get(_serverOptions);

    final holidays = snapshot.docs
        .map((doc) => HolidayModel.fromMap(doc.id, doc.data()))
        .toList();

    holidays.sort((a, b) => b.startDate.compareTo(a.startDate));

    return holidays;
  }

  // GET CUSTOMER HOLIDAYS

  Future<List<HolidayModel>> getCustomerHolidays(String customerId) async {
    final snapshot = await _holidays
        .where('customerId', isEqualTo: customerId)
        .get(_serverOptions);

    final holidays = snapshot.docs
        .map((doc) => HolidayModel.fromMap(doc.id, doc.data()))
        .toList();

    holidays.sort((a, b) => b.startDate.compareTo(a.startDate));

    return holidays;
  }

  // GET HOLIDAYS FOR SELECTED DATE

  Future<List<HolidayModel>> getDailyHolidays(DateTime date) async {
    final holidays = await getHolidays();

    return holidays.where((holiday) => holiday.coversDate(date)).toList();
  }

  // CHECK CUSTOMER HOLIDAY

  Future<bool> isCustomerOnHoliday({
    required String customerId,
    required DateTime date,
  }) async {
    final holidays = await getCustomerHolidays(customerId);

    return holidays.any((holiday) => holiday.coversDate(date));
  }

  // CHECK OVERLAPPING HOLIDAYS

  Future<bool> hasOverlappingHoliday({
    required String customerId,
    required DateTime startDate,
    required DateTime endDate,
  }) async {
    final start = formatDate(startDate);
    final end = formatDate(endDate);

    if (start.compareTo(end) > 0) {
      throw StateError('Invalid holiday date range.');
    }

    final holidays = await getCustomerHolidays(customerId);

    return holidays.any((holiday) {
      if (!holiday.isApproved) {
        return false;
      }

      return holiday.startDate.compareTo(end) <= 0 &&
          holiday.endDate.compareTo(start) >= 0;
    });
  }

  // GET MONTHLY HOLIDAYS

  Future<List<HolidayModel>> getMonthlyHolidays({
    required String customerId,
    required int year,
    required int month,
  }) async {
    final firstDay = formatDate(DateTime(year, month, 1));

    final lastDay = formatDate(DateTime(year, month + 1, 0));

    final holidays = await getCustomerHolidays(customerId);

    return holidays.where((holiday) {
      if (!holiday.isApproved) {
        return false;
      }

      return holiday.startDate.compareTo(lastDay) <= 0 &&
          holiday.endDate.compareTo(firstDay) >= 0;
    }).toList();
  }

  Future<String> addHoliday({
    required String customerId,
    required DateTime startDate,
    required DateTime endDate,
    required String reason,
  }) async {
    final start = formatDate(startDate);
    final end = formatDate(endDate);
    final today = formatDate(DateTime.now());

    if (customerId.trim().isEmpty) {
      throw StateError('Invalid customer.');
    }

    if (start.compareTo(today) < 0) {
      throw StateError('Past holidays are not allowed.');
    }

    if (end.compareTo(start) < 0) {
      throw StateError('Invalid holiday date range.');
    }

    final totalDays =
        DateTime.utc(endDate.year, endDate.month, endDate.day)
            .difference(
              DateTime.utc(startDate.year, startDate.month, startDate.day),
            )
            .inDays +
        1;

    if (totalDays > 31) {
      throw StateError('Maximum holiday is 31 days.');
    }

    if (reason.trim().length > 200) {
      throw StateError('Reason is too long.');
    }

    final overlap = await hasOverlappingHoliday(
      customerId: customerId,
      startDate: startDate,
      endDate: endDate,
    );

    if (overlap) {
      throw StateError('An approved holiday already exists for these dates.');
    }

    final customerRef = _business.collection('customers').doc(customerId);

    final holidayId = '${customerId}_$start';

    final holidayRef = _holidays.doc(holidayId);

    final deliveryRefs = List.generate(totalDays, (index) {
      final date = DateTime(
        startDate.year,
        startDate.month,
        startDate.day + index,
      );

      return _business
          .collection('deliveries')
          .doc('${customerId}_${formatDate(date)}');
    });

    final periods = List.generate(
      totalDays,
      (index) => formatDate(
        DateTime(startDate.year, startDate.month, startDate.day + index),
      ).substring(0, 7),
    ).toSet();

    await _db.runTransaction((transaction) async {
      final customerDoc = await transaction.get(customerRef);

      final existingHoliday = await transaction.get(holidayRef);

      final customer = customerDoc.data();

      if (customer == null) {
        throw StateError('Customer not found.');
      }

      if (customer['status'] != 'active') {
        throw StateError('Customer is inactive.');
      }

      final deliveryStart = DateTime.tryParse(
        customer['deliveryStartDate']?.toString() ?? '',
      );

      if (deliveryStart == null ||
          formatDate(deliveryStart).compareTo(start) > 0) {
        throw StateError('Delivery subscription has not started.');
      }

      if (existingHoliday.exists) {
        throw StateError('Holiday record already exists.');
      }

      for (final ref in deliveryRefs) {
        final delivery = await transaction.get(ref);

        if (delivery.data()?['status'] == 'delivered') {
          throw StateError(
            'Milk has already been delivered on a selected date.',
          );
        }
      }

      for (final period in periods) {
        final invoiceRef = _business
            .collection('invoices')
            .doc('${customerId}_$period');

        final invoice = await transaction.get(invoiceRef);

        if (invoice.exists) {
          throw StateError(
            'An invoice already exists for the selected period.',
          );
        }
      }

      transaction.set(holidayRef, {
        'customerId': customerId,
        'startDate': start,
        'endDate': end,
        'reason': reason.trim(),
        'status': 'approved',
        'createdAt': FieldValue.serverTimestamp(),
      });
    });

    return holidayId;
  }

  Future<void> cancelHoliday(String holidayId) async {
    final ref = _holidays.doc(holidayId);

    await _db.runTransaction((transaction) async {
      final snapshot = await transaction.get(ref);

      final data = snapshot.data();

      if (data == null) {
        throw StateError('Holiday not found.');
      }

      if (data['status'] != 'approved') {
        throw StateError('Only approved holidays can be cancelled.');
      }

      final today = formatDate(DateTime.now());

      final startDate = data['startDate']?.toString() ?? '';

      if (DateTime.tryParse(startDate) == null ||
          startDate.compareTo(today) <= 0) {
        throw StateError('Only future holidays can be cancelled.');
      }

      transaction.update(ref, {
        'status': 'cancelled',
        'cancelledAt': FieldValue.serverTimestamp(),
      });
    });
  }
}
