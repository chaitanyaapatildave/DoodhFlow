import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/business/current_business.dart';
import '../models/customer_model.dart';
import 'customer_service.dart';
import 'delivery_log.dart';

/// Loads what is already saved for a delivery-log sheet, plans each
/// customer column (see [DeliveryLog.plan]) and writes only new data.
class DeliveryLogImportService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final CustomerService _customerService = CustomerService();

  static const GetOptions _server = GetOptions(source: Source.server);

  DocumentReference<Map<String, dynamic>> get _business =>
      _db.collection('businesses').doc(CurrentBusiness.id);

  /// Customers the latest [planAll] matched, by id.
  final Map<String, CustomerModel> _matched = {};

  /// One plan per sheet customer, in sheet order.
  Future<List<LogPlan>> planAll(DeliveryLog log) async {
    final existing = await _customerService.getCustomers();
    final today = CustomerService.todayIST();

    LogPlan planFor(
      LogCustomer c,
      Map<String, Map<String, int>> saved,
      Set<String> invoiced,
    ) =>
        DeliveryLog.plan(
          c,
          existing: existing,
          savedDeliveries: saved,
          invoicedMonths: invoiced,
          today: today,
        );

    // First pass finds which saved customers the columns refer to.
    final first = [
      for (final c in log.customers) planFor(c, const {}, const {}),
    ];

    final ids = first.map((p) => p.customerId).whereType<String>().toSet();

    final months = {
      for (final c in log.customers)
        for (final d in c.deliveriesMl.keys) d.substring(0, 7),
    };

    final saved = <String, Map<String, int>>{};
    final invoiced = <String>{};

    for (final id in ids) {
      final snapshot = await _business
          .collection('deliveries')
          .where('customerId', isEqualTo: id)
          .get(_server);

      saved[id] = {
        for (final doc in snapshot.docs)
          (doc.data()['date'] ?? '').toString():
              (doc.data()['deliveredQuantityMl'] as num?)?.toInt() ?? 0,
      };

      for (final month in months) {
        final invoice = await _business
            .collection('invoices')
            .doc('${id}_$month')
            .get(_server);
        if (invoice.exists) invoiced.add('${id}_$month');
      }
    }

    final plans = [
      for (final c in log.customers) planFor(c, saved, invoiced),
    ];

    // Two columns must not land on the same saved customer.
    for (final p in plans) {
      final id = p.customerId;
      if (id == null) continue;
      if (plans.where((o) => o.customerId == id).length > 1) {
        p.conflicts.add('Another column matches the same customer');
        p.fieldUpdates.clear();
        p.deliveriesToCreate.clear();
      }
    }

    // Two new columns must not bring the same mobile number.
    for (final p in plans) {
      final phone = p.newCustomer?['phone'] as String? ?? '';
      if (phone.isEmpty) continue;
      if (plans.where((o) => o.newCustomer?['phone'] == phone).length > 1) {
        p.conflicts.add('Mobile $phone is in more than one column');
        p.newCustomer = null;
        p.deliveriesToCreate.clear();
      }
    }

    _matched
      ..clear()
      ..addEntries(
        existing.where((e) => ids.contains(e.id)).map((e) => MapEntry(e.id, e)),
      );

    return plans;
  }

  // ==========================================
  // PRICING IMPORTED DAYS
  // ==========================================

  Future<List<Map<String, dynamic>>> _customerDeliveries(String id) async {
    final snapshot = await _business
        .collection('deliveries')
        .where('customerId', isEqualTo: id)
        .get(_server);
    return [for (final doc in snapshot.docs) doc.data()];
  }

  /// Imported days of [customerId] that still have no rate, any month.
  Future<List<String>> unpricedImportedDates(String customerId) async {
    return DeliveryLog.unpricedDates(
      await _customerDeliveries(customerId),
      from: '0000-00-00',
      to: '9999-99-99',
    );
  }

  /// Applies the owner-confirmed [ratePaise] to imported, still unpriced
  /// days from [from] to [to]. Invoiced months are left untouched.
  /// Returns how many days were priced.
  Future<int> priceImported({
    required String customerId,
    required int ratePaise,
    required String from,
    required String to,
  }) async {
    if (ratePaise <= 0 || ratePaise > 100000) {
      throw ArgumentError('Invalid milk rate.');
    }
    if (from.compareTo(to) > 0) {
      throw ArgumentError('Start date is after end date.');
    }

    final customerDoc = await _business
        .collection('customers')
        .doc(customerId)
        .get(_server);
    final customer = customerDoc.data();
    if (customer == null || customer['status'] != 'active') {
      throw StateError('Complete and activate the customer first.');
    }

    final deliveries = await _customerDeliveries(customerId);

    final invoiced = <String>{};
    final months = {
      for (final d in deliveries) '${d['date']}'.substring(0, 7),
    };
    for (final month in months) {
      final invoice = await _business
          .collection('invoices')
          .doc('${customerId}_$month')
          .get(_server);
      if (invoice.exists) invoiced.add(month);
    }

    final dates = DeliveryLog.unpricedDates(
      deliveries,
      from: from,
      to: to,
      invoicedMonths: invoiced,
    );

    final ref = _business.collection('deliveries');
    for (int i = 0; i < dates.length; i += 400) {
      final batch = _db.batch();
      for (final date in dates.skip(i).take(400)) {
        batch.update(ref.doc('${customerId}_$date'), {
          'ratePaise': ratePaise,
          'productId': customer['productId'],
          'milkmanId': customer['milkmanId'],
          'pricedAt': FieldValue.serverTimestamp(),
        });
      }
      await batch.commit();
    }

    return dates.length;
  }

  /// Saves one customer's plan; returns the number of deliveries saved.
  /// Existing records are never written: a new customer and its first
  /// deliveries are saved in one batch, and rules refuse to overwrite a
  /// delivery that already exists.
  Future<int> apply(LogPlan plan) async {
    if (!plan.hasChanges || plan.conflicts.isNotEmpty) return 0;

    final customers = _business.collection('customers');
    final deliveries = _business.collection('deliveries');

    final ref = plan.customerId == null
        ? customers.doc()
        : customers.doc(plan.customerId);

    final String productId;
    final String milkmanId;

    if (plan.newCustomer != null) {
      productId = '';
      milkmanId = '';
    } else {
      final match = _matched[plan.customerId];
      if (match == null) throw StateError('Customer not found.');
      productId = match.productId;
      milkmanId = match.milkmanId;
    }

    final writes = <void Function(WriteBatch)>[];

    if (plan.newCustomer != null) {
      writes.add(
        (b) => b.set(ref, {
          ...plan.newCustomer!,
          'businessId': CurrentBusiness.id,
          'createdAt': FieldValue.serverTimestamp(),
        }),
      );
    }

    if (plan.fieldUpdates.isNotEmpty) {
      writes.add(
        (b) => b.update(ref, {
          ...plan.fieldUpdates,
          'updatedAt': FieldValue.serverTimestamp(),
        }),
      );
    }

    final dates = plan.deliveriesToCreate.keys.toList()..sort();
    for (final date in dates) {
      final ml = plan.deliveriesToCreate[date]!;
      writes.add(
        (b) => b.set(deliveries.doc('${ref.id}_$date'), {
          'customerId': ref.id,
          'milkmanId': milkmanId,
          'productId': productId,
          'date': date,
          'scheduledQuantityMl': ml,
          'deliveredQuantityMl': ml,
          // No confirmed rate: billing stays blocked for these days.
          'ratePaise': 0,
          'status': 'delivered',
          'source': 'excel_import',
          'createdAt': FieldValue.serverTimestamp(),
        }),
      );
    }

    for (int i = 0; i < writes.length; i += 400) {
      final batch = _db.batch();
      for (final write in writes.skip(i).take(400)) {
        write(batch);
      }
      await batch.commit();
    }

    return dates.length;
  }
}
