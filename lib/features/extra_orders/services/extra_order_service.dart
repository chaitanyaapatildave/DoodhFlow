import '../../../core/business/current_business.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/extra_order_model.dart';

class ExtraOrderService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  static String get businessId => CurrentBusiness.id;

  static const GetOptions _serverOptions = GetOptions(source: Source.server);

  DocumentReference<Map<String, dynamic>> get _business =>
      _db.collection('businesses').doc(businessId);

  CollectionReference<Map<String, dynamic>> get _extraOrders =>
      _business.collection('extraOrders');

  CollectionReference<Map<String, dynamic>> get _products =>
      _business.collection('products');

  // FORMAT DATE

  static String formatDate(DateTime date) {
    final year = date.year.toString();

    final month = date.month.toString().padLeft(2, '0');

    final day = date.day.toString().padLeft(2, '0');

    return '$year-$month-$day';
  }

  // GET AVAILABLE PRODUCTS

  Future<List<Map<String, dynamic>>> getProducts() async {
    final snapshot = await _products.get(_serverOptions);

    final products = snapshot.docs.map((doc) {
      return {...doc.data(), 'id': doc.id};
    }).toList();

    products.sort(
      (a, b) =>
          (a['name']?.toString() ?? '').compareTo(b['name']?.toString() ?? ''),
    );

    return products;
  }

  // GET ALL EXTRA ORDERS

  Future<List<ExtraOrderModel>> getExtraOrders() async {
    final snapshot = await _extraOrders.get(_serverOptions);

    final orders = snapshot.docs.map((doc) {
      return ExtraOrderModel.fromMap(doc.id, doc.data());
    }).toList();

    orders.sort((a, b) => b.deliveryDate.compareTo(a.deliveryDate));

    return orders;
  }

  // GET CUSTOMER EXTRA ORDERS

  Future<List<ExtraOrderModel>> getCustomerOrders(String customerId) async {
    final snapshot = await _extraOrders
        .where('customerId', isEqualTo: customerId)
        .get(_serverOptions);

    final orders = snapshot.docs.map((doc) {
      return ExtraOrderModel.fromMap(doc.id, doc.data());
    }).toList();

    orders.sort((a, b) => b.deliveryDate.compareTo(a.deliveryDate));

    return orders;
  }

  // GET DAILY EXTRA ORDERS

  Future<List<ExtraOrderModel>> getDailyOrders(DateTime date) async {
    final snapshot = await _extraOrders
        .where('deliveryDate', isEqualTo: formatDate(date))
        .get(_serverOptions);

    return snapshot.docs.map((doc) {
      return ExtraOrderModel.fromMap(doc.id, doc.data());
    }).toList();
  }

  // GET MONTHLY EXTRA ORDERS

  Future<List<ExtraOrderModel>> getMonthlyOrders({
    required String customerId,
    required int year,
    required int month,
  }) async {
    if (month < 1 || month > 12) {
      throw ArgumentError('Invalid month.');
    }

    final start = formatDate(DateTime(year, month, 1));

    final end = formatDate(DateTime(year, month + 1, 0));

    final orders = await getCustomerOrders(customerId);

    return orders.where((order) {
      return order.deliveryDate.compareTo(start) >= 0 &&
          order.deliveryDate.compareTo(end) <= 0;
    }).toList();
  }

  // CALCULATE ORDER AMOUNT

  static int calculateTotalPaise({
    required int quantity,
    required int ratePaise,
  }) {
    if (quantity <= 0 || quantity > 100000) {
      throw ArgumentError('Invalid quantity.');
    }

    if (ratePaise <= 0 || ratePaise > 100000) {
      throw ArgumentError('Invalid product rate.');
    }

    return (quantity * ratePaise + 500) ~/ 1000;
  }

  // CALCULATE MONTHLY EXTRA ORDER BILL

  Future<int> getMonthlyExtraAmountPaise({
    required String customerId,
    required int year,
    required int month,
  }) async {
    final orders = await getMonthlyOrders(
      customerId: customerId,
      year: year,
      month: month,
    );

    return orders.fold<int>(
      0,
      (total, order) => total + order.billableAmountPaise,
    );
  }

  Future<String> addExtraOrder({
    required String customerId,
    required String productId,
    required DateTime deliveryDate,
    required int quantity,
    required int expectedRatePaise,
  }) async {
    final date = formatDate(deliveryDate);
    final today = formatDate(DateTime.now());

    if (date.compareTo(today) < 0) {
      throw StateError('Past orders are not allowed.');
    }

    if (quantity <= 0 || quantity > 100000) {
      throw StateError('Invalid quantity.');
    }

    final customerRef = _business.collection('customers').doc(customerId);

    final productRef = _products.doc(productId);

    final orderRef = _extraOrders.doc('${customerId}_${productId}_$date');

    final invoiceRef = _business
        .collection('invoices')
        .doc('${customerId}_${date.substring(0, 7)}');

    await _db.runTransaction((transaction) async {
      final customer = await transaction.get(customerRef);
      final product = await transaction.get(productRef);
      final existing = await transaction.get(orderRef);
      final invoice = await transaction.get(invoiceRef);

      if (customer.data()?['status'] != 'active') {
        throw StateError('Customer is inactive.');
      }

      final data = product.data();

      if (data == null) {
        throw StateError('Product not found.');
      }

      if (data['status'] == 'inactive' || data['isActive'] == false) {
        throw StateError('Product is unavailable.');
      }

      if (existing.exists) {
        throw StateError('An order already exists for this product and date.');
      }

      if (invoice.exists) {
        throw StateError('Monthly invoice already exists.');
      }

      final rate = data['ratePaise'];

      if (rate is! int || rate <= 0 || rate > 100000) {
        throw StateError('Invalid product rate.');
      }

      if (rate != expectedRatePaise) {
        throw StateError('Product rate changed. Refresh and try again.');
      }

      final rawUnit = data['unit']?.toString().trim().toLowerCase() ?? '';

      final isMilk = [
        'l',
        'litre',
        'liter',
        'litres',
        'liters',
      ].contains(rawUnit);

      final isWeight = ['kg', 'kilogram', 'kilograms'].contains(rawUnit);

      if (!isMilk && !isWeight) {
        throw StateError('Unsupported product unit.');
      }

      final total = calculateTotalPaise(quantity: quantity, ratePaise: rate);

      transaction.set(orderRef, {
        'customerId': customerId,
        'productId': productId,
        'deliveryDate': date,
        'unit': isMilk ? 'L' : 'kg',
        'quantityMl': isMilk ? quantity : 0,
        'quantityGrams': isWeight ? quantity : 0,
        'ratePaise': rate,
        'totalPaise': total,
        'status': 'pending',
        'createdAt': FieldValue.serverTimestamp(),
      });
    });

    return orderRef.id;
  }

  Future<void> updateOrderStatus({
    required String orderId,
    required String newStatus,
  }) async {
    if (!['completed', 'cancelled'].contains(newStatus)) {
      throw StateError('Invalid order status.');
    }

    final ref = _extraOrders.doc(orderId);

    await _db.runTransaction((transaction) async {
      final snapshot = await transaction.get(ref);
      final data = snapshot.data();

      if (data == null) {
        throw StateError('Order not found.');
      }

      if (data['status'] != 'pending') {
        throw StateError('Only pending orders can be changed.');
      }

      final customerId = data['customerId']?.toString() ?? '';

      final deliveryDate = data['deliveryDate']?.toString() ?? '';

      final parsedDate = DateTime.tryParse(deliveryDate);

      if (customerId.isEmpty ||
          parsedDate == null ||
          formatDate(parsedDate) != deliveryDate) {
        throw StateError('Invalid order details.');
      }

      if (newStatus == 'completed' &&
          deliveryDate.compareTo(formatDate(DateTime.now())) > 0) {
        throw StateError('Order cannot be completed before delivery date.');
      }

      final period = deliveryDate.substring(0, 7);

      final invoiceRef = _business
          .collection('invoices')
          .doc('${customerId}_$period');

      final invoice = await transaction.get(invoiceRef);

      if (invoice.exists) {
        throw StateError('Monthly invoice already exists.');
      }

      transaction.update(ref, {
        'status': newStatus,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }
}
