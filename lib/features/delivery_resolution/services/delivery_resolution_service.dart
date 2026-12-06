import '../../../core/business/current_business.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../../holidays/services/holiday_service.dart';

import '../models/delivery_resolution_model.dart';
import '../models/customer_rate_history_model.dart';

import 'customer_rate_history_service.dart';

class DeliveryResolutionService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  final HolidayService _holidayService = HolidayService();

  final CustomerRateHistoryService _rateHistoryService =
      CustomerRateHistoryService();

  static String get businessId => CurrentBusiness.id;

  static const GetOptions _serverOptions = GetOptions(source: Source.server);

  DocumentReference<Map<String, dynamic>> get _business =>
      _db.collection('businesses').doc(businessId);

  // ==========================================
  // 1. FORMAT DATE
  // ==========================================

  static String formatDate(DateTime date) {
    return '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
  }

  static String todayIST() {
    final now = DateTime.now().toUtc().add(
      const Duration(hours: 5, minutes: 30),
    );

    return formatDate(now);
  }

  bool isValidDate(String value) {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
      return false;
    }

    final parsed = DateTime.tryParse(value);

    return parsed != null && formatDate(parsed) == value;
  }

  bool isValidId(String value) {
    return RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(value);
  }

  // ==========================================
  // 2. GET VERIFIED HISTORICAL SETTINGS
  // ==========================================

  Future<CustomerRateHistoryModel> getVerifiedHistoricalSettings({
    required String customerId,
    required String deliveryDate,
  }) async {
    if (!isValidId(customerId)) {
      throw StateError('Invalid customer ID.');
    }

    if (!isValidDate(deliveryDate)) {
      throw StateError('Invalid delivery date.');
    }

    if (deliveryDate.compareTo(todayIST()) >= 0) {
      throw StateError('Only past delivery dates are supported.');
    }

    return _rateHistoryService.getApplicableHistory(
      customerId: customerId,
      deliveryDate: deliveryDate,
    );
  }

  // ==========================================
  // 3. VALIDATE HISTORICAL DELIVERY
  // ==========================================

  Future<CustomerRateHistoryModel?> _validateAndGetHistory(
    DeliveryResolutionModel resolution,
  ) async {
    if (!resolution.isValid) {
      throw StateError('Invalid delivery resolution details.');
    }

    final date = resolution.deliveryDate;
    final customerId = resolution.customerId;

    if (!isValidId(customerId)) {
      throw StateError('Invalid customer ID.');
    }

    if (!isValidDate(date)) {
      throw StateError('Invalid delivery date.');
    }

    final parsedDate = DateTime.parse(date);

    final today = todayIST();

    // ONLY PAST DELIVERY DATES

    if (date.compareTo(today) >= 0) {
      throw StateError('Only past delivery dates can be resolved here.');
    }

    final period = date.substring(0, 7);

    final deliveryId = '${customerId}_$date';

    final invoiceId = '${customerId}_$period';

    // CHECK CUSTOMER DOCUMENT

    final customerSnapshot = await _business
        .collection('customers')
        .doc(customerId)
        .get(_serverOptions);

    final customer = customerSnapshot.data();

    if (!customerSnapshot.exists || customer == null) {
      throw StateError('Customer not found.');
    }

    // VERIFY BUSINESS

    if (customer['businessId'] != businessId) {
      throw StateError('Customer business verification failed.');
    }

    // CHECK CUSTOMER START DATE

    final startDate = customer['deliveryStartDate'];

    if (startDate is! String || !isValidDate(startDate)) {
      throw StateError('Invalid customer delivery start date.');
    }

    if (date.compareTo(startDate) < 0) {
      throw StateError('Date is before customer delivery start date.');
    }

    // CHECK EXISTING DELIVERY

    final deliverySnapshot = await _business
        .collection('deliveries')
        .doc(deliveryId)
        .get(_serverOptions);

    if (deliverySnapshot.exists) {
      throw StateError('Delivery already exists for this date.');
    }

    // CHECK EXISTING MONTHLY INVOICE

    final invoiceSnapshot = await _business
        .collection('invoices')
        .doc(invoiceId)
        .get(_serverOptions);

    if (invoiceSnapshot.exists) {
      throw StateError(
        'Monthly invoice already exists. '
        'Historical delivery changes are blocked.',
      );
    }

    // CHECK APPROVED HOLIDAY

    final holidays = await _holidayService.getMonthlyHolidays(
      customerId: customerId,
      year: parsedDate.year,
      month: parsedDate.month,
    );

    final approvedHoliday = holidays.any(
      (holiday) => holiday.coversDate(parsedDate),
    );

    // HOLIDAY RESOLUTION

    if (resolution.type == DeliveryResolutionType.holiday) {
      if (!approvedHoliday) {
        throw StateError('No approved holiday exists for this date.');
      }

      // Existing holidays require no new record.

      return null;
    }

    if (approvedHoliday) {
      throw StateError(
        'An approved holiday already exists '
        'for this date.',
      );
    }

    // REQUIRE VERIFIED HISTORICAL SETTINGS

    final history = await getVerifiedHistoricalSettings(
      customerId: customerId,
      deliveryDate: date,
    );

    // DELIVERED RESOLUTION VALIDATION

    if (resolution.type == DeliveryResolutionType.delivered) {
      if (resolution.ratePaise != history.ratePaise) {
        throw StateError(
          'Entered rate does not match the verified '
          'historical customer rate.',
        );
      }

      if (resolution.quantityMl <= 0 || resolution.quantityMl > 100000) {
        throw StateError('Invalid delivered milk quantity.');
      }

      final expectedTotalPaise =
          (resolution.quantityMl * history.ratePaise + 500) ~/ 1000;

      if (resolution.totalPaise != expectedTotalPaise) {
        throw StateError('Historical delivery amount mismatch.');
      }
    }

    // MISSED DELIVERY VALIDATION

    if (resolution.type == DeliveryResolutionType.missed) {
      if (resolution.quantityMl != 0 ||
          resolution.ratePaise != 0 ||
          resolution.totalPaise != 0) {
        throw StateError(
          'Missed delivery must have zero '
          'quantity and zero billing amount.',
        );
      }
    }

    return history;
  }

  // ==========================================
  // 4. PUBLIC VALIDATION METHOD
  // ==========================================

  Future<void> validateResolution(DeliveryResolutionModel resolution) async {
    await _validateAndGetHistory(resolution);
  }

  // ==========================================
  // 5. PREPARE VERIFIED RECORD FOR REVIEW
  // ==========================================

  Future<Map<String, dynamic>> prepareResolution(
    DeliveryResolutionModel resolution,
  ) async {
    final history = await _validateAndGetHistory(resolution);

    final isDelivered = resolution.type == DeliveryResolutionType.delivered;

    final isHoliday = resolution.type == DeliveryResolutionType.holiday;

    final verifiedRatePaise = isDelivered ? history!.ratePaise : 0;

    final deliveredQuantityMl = isDelivered ? resolution.quantityMl : 0;

    final totalPaise = isDelivered
        ? (deliveredQuantityMl * verifiedRatePaise + 500) ~/ 1000
        : 0;

    return {
      'businessId': businessId,

      'customerId': resolution.customerId,

      'deliveryDate': resolution.deliveryDate,

      'status': resolution.status,

      'quantityMl': deliveredQuantityMl,

      'deliveredQuantityMl': deliveredQuantityMl,

      'scheduledQuantityMl': history?.dailyQuantityMl ?? 0,

      'ratePaise': verifiedRatePaise,

      'historicalRatePaise': history?.ratePaise,

      'totalPaise': totalPaise,

      'reason': resolution.reason.trim(),

      'productId': history?.productId,

      'milkmanId': history?.milkmanId,

      'historyId': history?.id,

      'historyEffectiveDate': history?.effectiveDate,

      'historySource': history?.source,

      'historicalRateVerified': history != null,

      'requiresHistoricalRateVerification': !isHoliday,

      'requiresDeliveryWrite': !isHoliday,

      'reviewOnly': true,

      'canSave': false,
    };
  }
}
