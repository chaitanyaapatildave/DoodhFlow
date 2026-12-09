import '../../../core/business/current_business.dart';
import '../../holidays/services/holiday_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/delivery_model.dart';
import '../../customers/models/customer_model.dart';
import '../../customers/services/customer_service.dart';

class DeliveryService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  final CustomerService _customerService = CustomerService();

  static String get businessId => CurrentBusiness.id;

  static const GetOptions _serverOptions = GetOptions(source: Source.server);

  DocumentReference<Map<String, dynamic>> get _business =>
      _db.collection('businesses').doc(businessId);

  CollectionReference<Map<String, dynamic>> get _deliveries =>
      _business.collection('deliveries');

  // FORMAT DATE

  static String formatDate(DateTime date) {
    final year = date.year.toString();
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');

    return '$year-$month-$day';
  }

  // GENERATE UNIQUE DELIVERY ID

  static String deliveryId(String customerId, DateTime date) {
    return '${customerId}_${formatDate(date)}';
  }

  // GET DELIVERIES FOR SELECTED DATE

  Future<List<DeliveryModel>> getDailyDeliveries(DateTime date) async {
    final snapshot = await _deliveries
        .where('date', isEqualTo: formatDate(date))
        .get(_serverOptions);

    return snapshot.docs.map((doc) {
      return DeliveryModel.fromMap(doc.id, doc.data());
    }).toList();
  }

  // GET ELIGIBLE CUSTOMERS FOR SELECTED DATE

  Future<List<CustomerModel>> getScheduledCustomers(DateTime date) async {
    final customers = await _customerService.getCustomers();

    final selectedDate = DateTime(date.year, date.month, date.day);

    return customers.where((customer) {
      if (!customer.isActive) {
        return false;
      }

      final startDate = DateTime.tryParse(customer.deliveryStartDate);

      if (startDate == null) {
        return false;
      }

      final startDay = DateTime(startDate.year, startDate.month, startDate.day);

      return !startDay.isAfter(selectedDate);
    }).toList();
  }

  // GET INDIVIDUAL DELIVERY

  Future<DeliveryModel?> getCustomerDelivery(
    String customerId,
    DateTime date,
  ) async {
    final id = deliveryId(customerId, date);

    final document = await _deliveries.doc(id).get(_serverOptions);

    final data = document.data();

    if (!document.exists || data == null) {
      return null;
    }

    return DeliveryModel.fromMap(document.id, data);
  }

  // GET CUSTOMER MONTHLY DELIVERY HISTORY

  /// The latest month (first day) with a delivery record of the
  /// customer, or null when it has none.
  Future<DateTime?> latestDeliveryMonth(String customerId) async {
    final snapshot = await _deliveries
        .where('customerId', isEqualTo: customerId)
        .get(_serverOptions);
    return latestMonthOf([
      for (final doc in snapshot.docs) (doc.data()['date'] ?? '').toString(),
    ]);
  }

  /// Pure helper of [latestDeliveryMonth] (unit-tested).
  static DateTime? latestMonthOf(Iterable<String> dates) {
    DateTime? latest;
    for (final s in dates) {
      final d = DateTime.tryParse(s);
      if (d == null || formatDate(d) != s) continue;
      final month = DateTime(d.year, d.month);
      if (latest == null || month.isAfter(latest)) latest = month;
    }
    return latest;
  }

  Future<List<DeliveryModel>> getMonthlyDeliveries({
    required String customerId,
    required int year,
    required int month,
  }) async {
    final firstDay = DateTime(year, month, 1);

    final lastDay = DateTime(year, month + 1, 0);

    final snapshot = await _deliveries
        .where('customerId', isEqualTo: customerId)
        .get(_serverOptions);

    final start = formatDate(firstDay);
    final end = formatDate(lastDay);

    final records = snapshot.docs
        .map((doc) => DeliveryModel.fromMap(doc.id, doc.data()))
        .where(
          (delivery) =>
              delivery.date.compareTo(start) >= 0 &&
              delivery.date.compareTo(end) <= 0,
        )
        .toList();

    records.sort((a, b) => a.date.compareTo(b.date));

    return records;
  }

  Future<void> markDelivered({
    required String customerId,
    required DateTime date,
  }) async {
    final onHoliday = await HolidayService().isCustomerOnHoliday(
      customerId: customerId,
      date: date,
    );

    if (onHoliday) {
      throw StateError('Delivery blocked: Customer is on approved holiday.');
    }

    final dateString = formatDate(date);

    if (dateString != formatDate(DateTime.now())) {
      throw StateError('Only today delivery can be marked.');
    }

    final customerRef = _business.collection('customers').doc(customerId);

    final deliveryRef = _deliveries.doc(deliveryId(customerId, date));

    await _db.runTransaction((transaction) async {
      final customerDoc = await transaction.get(customerRef);

      final existingDelivery = await transaction.get(deliveryRef);

      if (existingDelivery.exists) {
        throw StateError('Delivery record already exists.');
      }

      final customer = customerDoc.data();

      if (customer == null) {
        throw StateError('Customer not found.');
      }

      if (customer['status'] != 'active') {
        throw StateError('Customer is inactive.');
      }

      final startDate = DateTime.tryParse(
        customer['deliveryStartDate']?.toString() ?? '',
      );

      if (startDate == null ||
          formatDate(startDate).compareTo(dateString) > 0) {
        throw StateError('Delivery has not started.');
      }

      final quantity = customer['dailyQuantityMl'];

      final rate = customer['ratePaise'];

      if (quantity is! int || quantity <= 0 || rate is! int || rate <= 0) {
        throw StateError('Invalid quantity or rate.');
      }

      transaction.set(deliveryRef, {
        'customerId': customerId,
        'milkmanId': customer['milkmanId'],
        'productId': customer['productId'],
        'date': dateString,
        'scheduledQuantityMl': quantity,
        'deliveredQuantityMl': quantity,
        'ratePaise': rate,
        'status': 'delivered',
        'createdAt': FieldValue.serverTimestamp(),
      });
    });
  }

  Future<void> correctDelivery({
    required String customerId,
    required DateTime date,
    required int quantityMl,
    // Milkmen cannot read invoices; the security rules still block
    // corrections once an invoice exists.
    bool checkInvoice = true,
  }) async {
    if (formatDate(date) != formatDate(DateTime.now())) {
      throw StateError('Only today delivery can be corrected.');
    }

    if (quantityMl < 0 || quantityMl > 100000) {
      throw StateError('Invalid delivery quantity.');
    }

    final ref = _deliveries.doc(deliveryId(customerId, date));

    final period = formatDate(date).substring(0, 7);

    final invoiceRef = _business
        .collection('invoices')
        .doc('${customerId}_$period');

    final customerRef = _business.collection('customers').doc(customerId);

    await _db.runTransaction((transaction) async {
      final snapshot = await transaction.get(ref);
      final invoiceExists = checkInvoice
          ? (await transaction.get(invoiceRef)).exists
          : false;
      final customer = await transaction.get(customerRef);

      final data = snapshot.data();

      if (data == null) {
        throw StateError('Delivery record not found.');
      }

      if (invoiceExists) {
        throw StateError('Invoice already exists.');
      }

      if (quantityMl > 0 && customer.data()?['status'] != 'active') {
        throw StateError('Customer is inactive.');
      }

      if (data['status'] != 'delivered' && data['status'] != 'pending') {
        throw StateError('Delivery cannot be corrected.');
      }

      transaction.update(ref, {
        'deliveredQuantityMl': quantityMl,
        'status': quantityMl == 0 ? 'pending' : 'delivered',
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }
}
