import '../../../core/business/current_business.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/invoice_model.dart';
import '../models/billing_summary.dart';

import '../../deliveries/models/delivery_model.dart';
import '../../deliveries/services/delivery_service.dart';
import '../../extra_orders/models/extra_order_model.dart';
import '../../holidays/models/holiday_model.dart';
import '../../holidays/services/holiday_service.dart';
import '../../extra_orders/services/extra_order_service.dart';

class BillingService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  final DeliveryService _deliveryService = DeliveryService();

  final HolidayService _holidayService = HolidayService();

  final ExtraOrderService _extraOrderService = ExtraOrderService();

  static String get businessId => CurrentBusiness.id;

  static const GetOptions _serverOptions = GetOptions(source: Source.server);

  DocumentReference<Map<String, dynamic>> get _business =>
      _db.collection('businesses').doc(businessId);

  CollectionReference<Map<String, dynamic>> get _invoices =>
      _business.collection('invoices');

  // FORMAT BILLING PERIOD

  static String formatPeriod(int year, int month) {
    if (month < 1 || month > 12) {
      throw ArgumentError('Invalid billing month.');
    }

    return '$year-${month.toString().padLeft(2, '0')}';
  }

  // UNIQUE INVOICE ID

  static String invoiceId({
    required String customerId,
    required int year,
    required int month,
  }) {
    return '${customerId}_${formatPeriod(year, month)}';
  }

  // GET EXISTING INVOICE

  Future<InvoiceModel?> getInvoice({
    required String customerId,
    required int year,
    required int month,
  }) async {
    final id = invoiceId(customerId: customerId, year: year, month: month);

    final snapshot = await _invoices.doc(id).get(_serverOptions);

    final data = snapshot.data();

    if (!snapshot.exists || data == null) {
      return null;
    }

    return InvoiceModel.fromMap(snapshot.id, data);
  }

  // GET MONTHLY INVOICES

  Future<List<InvoiceModel>> getMonthlyInvoices({
    required int year,
    required int month,
  }) async {
    final period = formatPeriod(year, month);

    final snapshot = await _invoices
        .where('period', isEqualTo: period)
        .get(_serverOptions);

    return snapshot.docs.map((doc) {
      return InvoiceModel.fromMap(doc.id, doc.data());
    }).toList();
  }

  // GET CUSTOMER INVOICE HISTORY

  Future<List<InvoiceModel>> getCustomerInvoices(String customerId) async {
    final snapshot = await _invoices
        .where('customerId', isEqualTo: customerId)
        .get(_serverOptions);

    final invoices = snapshot.docs.map((doc) {
      return InvoiceModel.fromMap(doc.id, doc.data());
    }).toList();

    invoices.sort((a, b) => b.period.compareTo(a.period));

    return invoices;
  }

  // CALCULATE MONTHLY BILL PREVIEW

  Future<BillingSummary> calculateMonthlyBill({
    required String customerId,
    required int year,
    required int month,
  }) async {
    formatPeriod(year, month);

    final deliveries = await _deliveryService.getMonthlyDeliveries(
      customerId: customerId,
      year: year,
      month: month,
    );

    final holidays = await _holidayService.getMonthlyHolidays(
      customerId: customerId,
      year: year,
      month: month,
    );

    final extraOrders = await _extraOrderService.getMonthlyOrders(
      customerId: customerId,
      year: year,
      month: month,
    );

    return summarize(
      customerId: customerId,
      year: year,
      month: month,
      deliveries: deliveries,
      holidays: holidays,
      extraOrders: extraOrders,
    );
  }

  // PURE BILL CALCULATION (no Firestore access; unit-tested)

  static BillingSummary summarize({
    required String customerId,
    required int year,
    required int month,
    required List<DeliveryModel> deliveries,
    required List<HolidayModel> holidays,
    required List<ExtraOrderModel> extraOrders,
  }) {
    final period = formatPeriod(year, month);

    final delivered = deliveries
        .where((delivery) => delivery.isDelivered)
        .toList();

    final completedOrders = extraOrders
        .where((order) => order.isCompleted)
        .toList();

    final deliveryDates = <String>{};

    for (final delivery in deliveries) {
      if (!deliveryDates.add(delivery.date)) {
        throw StateError('Duplicate delivery records detected.');
      }
    }

    // A delivered day without a confirmed rate (for example imported
    // history not yet priced) never becomes a zero-value bill line.
    if (delivered.any((d) => d.deliveredQuantityMl > 0 && d.ratePaise <= 0)) {
      throw StateError('Some delivered days have no rate yet.');
    }

    final deliveredQuantityMl = delivered.fold<int>(
      0,
      (total, delivery) => total + delivery.deliveredQuantityMl,
    );

    final regularPaise = delivered.fold<int>(
      0,
      (total, delivery) => total + delivery.totalAmountPaise,
    );

    final extraPaise = completedOrders.fold<int>(
      0,
      (total, order) => total + order.billableAmountPaise,
    );

    final totalDays = DateTime(year, month + 1, 0).day;

    int holidayDays = 0;
    int missedDays = 0;
    int pendingDays = 0;

    final records = {
      for (final delivery in deliveries) delivery.date: delivery,
    };

    for (int day = 1; day <= totalDays; day++) {
      final date = DateTime(year, month, day);

      final dateString = DeliveryService.formatDate(date);

      final record = records[dateString];

      // Preserve actual delivered records.

      if (record?.isDelivered == true) {
        continue;
      }

      final onHoliday = holidays.any((holiday) => holiday.coversDate(date));

      if (onHoliday || record?.isHoliday == true) {
        holidayDays++;
      } else if (record?.isMissed == true) {
        missedDays++;
      } else if (record?.isPending == true) {
        pendingDays++;
      }
    }

    return BillingSummary(
      customerId: customerId,
      period: period,
      totalDays: totalDays,
      deliveredDays: delivered.length,
      holidayDays: holidayDays,
      missedDays: missedDays,
      pendingDays: pendingDays,
      completedExtraOrders: completedOrders.length,
      pendingExtraOrders: extraOrders.where((order) => order.isPending).length,
      deliveredQuantityMl: deliveredQuantityMl,
      regularPaise: regularPaise,
      extraPaise: extraPaise,
    );
  }
}
