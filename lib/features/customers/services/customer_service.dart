import '../../../core/business/current_business.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/customer_model.dart';

/// Thrown when delivery settings change after today's delivery is already
/// recorded. The change can instead apply from tomorrow.
class TodayDeliveryRecordedError extends StateError {
  TodayDeliveryRecordedError()
    : super(
        'Today\'s delivery is already recorded. '
        'Change milk settings on the next day.',
      );
}

class CustomerService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  static String get businessId => CurrentBusiness.id;

  // ==========================================
  // 1. GET CURRENT INDIA DATE
  // ==========================================

  static String todayIST() {
    final now = DateTime.now().toUtc().add(
      const Duration(hours: 5, minutes: 30),
    );

    return '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
  }

  /// The day after [day] ('YYYY-MM-DD'), calendar-safe.
  static String nextDay(String day) {
    final d = DateTime.utc(
      int.parse(day.substring(0, 4)),
      int.parse(day.substring(5, 7)),
      int.parse(day.substring(8, 10)) + 1,
    );

    return '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
  }

  // ==========================================
  // 2. PREPARE CUSTOMER RATE HISTORY
  // ==========================================

  Map<String, dynamic> buildRateHistory({
    required String customerId,
    required String productId,
    required String milkmanId,
    required int dailyQuantityMl,
    required int ratePaise,
    required String effectiveDate,
    required String source,
  }) {
    if (dailyQuantityMl <= 0 ||
        dailyQuantityMl > 100000 ||
        ratePaise <= 0 ||
        ratePaise > 100000) {
      throw ArgumentError('Invalid rate history details.');
    }

    if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(customerId) ||
        !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(productId) ||
        !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(milkmanId)) {
      throw ArgumentError('Invalid rate history identifiers.');
    }

    final date = DateTime.tryParse(effectiveDate);

    if (date == null ||
        !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(effectiveDate) ||
        date.toIso8601String().substring(0, 10) != effectiveDate) {
      throw ArgumentError('Invalid rate history effective date.');
    }

    if (![
      'customer_registration',
      'customer_settings_update',
    ].contains(source)) {
      throw ArgumentError('Invalid rate history source.');
    }

    return {
      'businessId': businessId,
      'customerId': customerId,
      'productId': productId,
      'milkmanId': milkmanId,
      'dailyQuantityMl': dailyQuantityMl,
      'ratePaise': ratePaise,
      'effectiveDate': effectiveDate,
      'source': source,
      'isDemo': true,
      'createdAt': FieldValue.serverTimestamp(),
    };
  }

  // ==========================================
  // 3. FIREBASE COLLECTION REFERENCES
  // ==========================================

  DocumentReference<Map<String, dynamic>> get _business =>
      _db.collection('businesses').doc(businessId);

  CollectionReference<Map<String, dynamic>> get _customers =>
      _business.collection('customers');

  // ==========================================
  // 4. GET ALL CUSTOMERS
  // ==========================================

  Future<List<CustomerModel>> getCustomers() async {
    final snapshot = await _customers.get(
      const GetOptions(source: Source.server),
    );

    final customers = snapshot.docs.map((doc) {
      return CustomerModel.fromMap(doc.id, doc.data());
    }).toList();

    customers.sort(
      (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
    );

    return customers;
  }

  /// Marks an incomplete customer (e.g. a duplicate made by an import)
  /// as archived, only on the owner's explicit choice: nothing is
  /// deleted, its deliveries stay, but it is no longer billed, routed or
  /// matched by later imports. Returns false when it is not incomplete.
  Future<bool> archiveIncomplete(String customerId) async {
    final ref = _customers.doc(customerId);
    final invoices = await ref.parent.parent!
        .collection('invoices')
        .where('customerId', isEqualTo: customerId)
        .limit(1)
        .get(const GetOptions(source: Source.server));
    if (invoices.docs.isNotEmpty) {
      throw StateError('This customer has an invoice and cannot be archived.');
    }
    return _db.runTransaction((t) async {
      final doc = await t.get(ref);
      if (doc.data()?['status'] != 'incomplete') return false;
      t.update(ref, {
        'status': 'archived',
        'updatedAt': FieldValue.serverTimestamp(),
      });
      return true;
    });
  }

  // ==========================================
  // 5. GET CUSTOMER BY ID
  // ==========================================

  Future<CustomerModel?> getCustomerById(String customerId) async {
    final document = await _customers
        .doc(customerId)
        .get(const GetOptions(source: Source.server));

    final data = document.data();

    if (!document.exists || data == null) {
      return null;
    }

    return CustomerModel.fromMap(document.id, data);
  }

  // ==========================================
  // 6. GET MILK PRODUCTS
  // ==========================================

  Future<List<Map<String, dynamic>>> getProducts() async {
    final snapshot = await _business
        .collection('products')
        .get(const GetOptions(source: Source.server));

    return snapshot.docs.map((doc) {
      return {...doc.data(), 'id': doc.id};
    }).toList();
  }

  // ==========================================
  // 7. GET DELIVERY STAFF
  // ==========================================

  Future<List<Map<String, dynamic>>> getMilkmen() async {
    final snapshot = await _business
        .collection('milkmen')
        .get(const GetOptions(source: Source.server));

    return snapshot.docs.map((doc) {
      return {...doc.data(), 'id': doc.id};
    }).toList();
  }

  // ==========================================
  // 8. ADD NEW CUSTOMER WITH RATE HISTORY
  // ==========================================

  Future<String> addCustomer({
    required String name,
    required String phone,
    required String address,
    required String area,
    required String productId,
    required String milkmanId,
    required String language,
    required String deliveryStartDate,
    required int dailyQuantityMl,
    required int ratePaise,
  }) async {
    // VALIDATE CUSTOMER NAME

    if (name.trim().length < 2 || name.trim().length > 100) {
      throw ArgumentError('Invalid customer name');
    }

    // VALIDATE MOBILE NUMBER

    if (!RegExp(r'^[6-9][0-9]{9}$').hasMatch(phone.trim())) {
      throw ArgumentError('Invalid mobile number');
    }

    // VALIDATE ADDRESS

    if (address.trim().isEmpty || address.trim().length > 500) {
      throw ArgumentError('Invalid address');
    }

    // VALIDATE AREA

    if (area.trim().length > 100) {
      throw ArgumentError('Invalid area');
    }

    // VALIDATE MILK QUANTITY

    if (dailyQuantityMl <= 0 || dailyQuantityMl > 100000) {
      throw ArgumentError('Invalid milk quantity');
    }

    // VALIDATE MILK RATE

    if (ratePaise <= 0 || ratePaise > 100000) {
      throw ArgumentError('Invalid milk rate');
    }

    // VALIDATE LANGUAGE

    if (!['mr', 'en', 'hi'].contains(language)) {
      throw ArgumentError('Invalid language');
    }

    // VALIDATE DELIVERY START DATE

    final date = DateTime.tryParse(deliveryStartDate);

    if (date == null ||
        !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(deliveryStartDate) ||
        date.toIso8601String().substring(0, 10) != deliveryStartDate) {
      throw ArgumentError('Invalid start date');
    }

    // CREATE CUSTOMER DOCUMENT REFERENCE

    final document = _customers.doc();

    // DETERMINE EFFECTIVE DATE

    final today = todayIST();

    final effectiveDate = deliveryStartDate.compareTo(today) > 0
        ? deliveryStartDate
        : today;

    // CREATE RATE HISTORY REFERENCE

    final historyRef = document.collection('rateHistory').doc(effectiveDate);

    // PREPARE CUSTOMER DATA

    final customerData = <String, dynamic>{
      'name': name.trim(),
      'phone': phone.trim(),
      'address': address.trim(),
      'area': area.trim(),
      'productId': productId,
      'milkmanId': milkmanId,
      'language': language,
      'deliveryStartDate': deliveryStartDate,
      'dailyQuantityMl': dailyQuantityMl,
      'ratePaise': ratePaise,
      'businessId': businessId,
      'status': 'active',
      'createdAt': FieldValue.serverTimestamp(),
    };

    // PREPARE INITIAL RATE HISTORY

    final historyData = buildRateHistory(
      customerId: document.id,
      productId: productId,
      milkmanId: milkmanId,
      dailyQuantityMl: dailyQuantityMl,
      ratePaise: ratePaise,
      effectiveDate: effectiveDate,
      source: 'customer_registration',
    );

    // ATOMIC FIREBASE TRANSACTION

    await _db.runTransaction((transaction) async {
      transaction.set(document, customerData);

      transaction.set(historyRef, historyData);
    });

    return document.id;
  }

  // ==========================================
  // 9. UPDATE CUSTOMER WITH RATE HISTORY
  // ==========================================

  Future<void> updateCustomer({
    required String customerId,
    required String name,
    required String phone,
    required String address,
    required String area,
    required String productId,
    required String milkmanId,
    required String language,
    required String status,
    required int dailyQuantityMl,
    required int ratePaise,
    // Apply delivery-setting changes from tomorrow (allowed only once
    // today's delivery is recorded, so today keeps the old settings).
    bool fromTomorrow = false,
  }) async {
    // CHECK DUPLICATE MOBILE NUMBER

    final customers = await getCustomers();

    final duplicate = customers.any(
      (c) =>
          c.id != customerId &&
          phone.trim().isNotEmpty &&
          c.phone.trim() == phone.trim(),
    );

    if (duplicate) {
      throw StateError('Mobile number already registered.');
    }

    // VALIDATE CUSTOMER STATUS

    if (!['active', 'inactive'].contains(status)) {
      throw ArgumentError('Invalid customer status.');
    }

    // VALIDATE MILK QUANTITY

    if (dailyQuantityMl <= 0 || dailyQuantityMl > 100000) {
      throw ArgumentError('Invalid milk quantity.');
    }

    // VALIDATE MILK RATE

    if (ratePaise <= 0 || ratePaise > 100000) {
      throw ArgumentError('Invalid milk rate.');
    }

    final customerRef = _customers.doc(customerId);

    final today = todayIST();

    // PREPARE CUSTOMER UPDATES

    final updates = <String, dynamic>{
      'name': name.trim(),
      'address': address.trim(),
      'area': area.trim(),
      'productId': productId,
      'milkmanId': milkmanId,
      'language': language,
      'status': status,
      'dailyQuantityMl': dailyQuantityMl,
      'ratePaise': ratePaise,
      'updatedAt': FieldValue.serverTimestamp(),
    };

    if (phone.trim().isNotEmpty) {
      updates['phone'] = phone.trim();
    }

    // START ATOMIC TRANSACTION

    await _db.runTransaction((transaction) async {
      final snapshot = await transaction.get(customerRef);

      final old = snapshot.data();

      if (!snapshot.exists || old == null) {
        throw StateError('Customer not found.');
      }

      // A mobile is optional for an active customer (business
      // management and billing); if given it must be valid. Customer
      // login is linked separately, only for a verified unique mobile.
      if (phone.trim().isNotEmpty &&
          !RegExp(r'^[6-9][0-9]{9}$').hasMatch(phone.trim())) {
        throw StateError('Enter a valid mobile number.');
      }

      // DETECT DELIVERY SETTINGS CHANGES

      final settingsChanged =
          old['productId'] != productId ||
          old['milkmanId'] != milkmanId ||
          old['dailyQuantityMl'] != dailyQuantityMl ||
          old['ratePaise'] != ratePaise;

      // PROFILE-ONLY UPDATE

      if (!settingsChanged) {
        transaction.update(customerRef, updates);

        return;
      }

      // VALIDATE CUSTOMER START DATE

      final startDate = old['deliveryStartDate'];

      if (startDate is! String) {
        throw StateError('Customer delivery start date is missing.');
      }

      final parsedStart = DateTime.tryParse(startDate);

      if (parsedStart == null ||
          !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(startDate) ||
          parsedStart.toIso8601String().substring(0, 10) != startDate) {
        throw StateError('Invalid customer delivery start date.');
      }

      // PREVENT CHANGES BEFORE START DATE

      if (startDate.compareTo(today) > 0) {
        throw StateError(
          'Delivery settings cannot be changed '
          'before the scheduled start date.',
        );
      }

      // DATE THE NEW SETTINGS TAKE EFFECT

      final effectiveDate = fromTomorrow ? nextDay(today) : today;

      // CHECK EXISTING RATE HISTORY

      final historyRef = customerRef
          .collection('rateHistory')
          .doc(effectiveDate);

      final historySnapshot = await transaction.get(historyRef);

      if (historySnapshot.exists) {
        throw StateError(
          fromTomorrow
              ? 'A change is already scheduled for tomorrow.'
              : 'Rate history already exists for today. '
                    'Settings cannot be changed again today.',
        );
      }

      // CHECK TODAY'S DELIVERY

      final deliveryRef = _business
          .collection('deliveries')
          .doc('${customerId}_$today');

      final deliverySnapshot = await transaction.get(deliveryRef);

      if (!fromTomorrow && deliverySnapshot.exists) {
        throw TodayDeliveryRecordedError();
      }

      if (fromTomorrow && !deliverySnapshot.exists) {
        throw StateError(
          'Today\'s delivery is not recorded yet, '
          'so the change can apply from today.',
        );
      }

      // CHECK MONTHLY INVOICE

      final period = effectiveDate.substring(0, 7);

      final invoiceRef = _business
          .collection('invoices')
          .doc('${customerId}_$period');

      final invoiceSnapshot = await transaction.get(invoiceRef);

      if (invoiceSnapshot.exists) {
        throw StateError(
          'Monthly invoice already exists. '
          'Delivery settings cannot be changed.',
        );
      }

      // PREVENT DATE CHANGE DURING TRANSACTION

      if (todayIST() != today) {
        throw StateError('Date has changed. Please try again.');
      }

      // PREPARE NEW RATE HISTORY

      final historyData = buildRateHistory(
        customerId: customerId,
        productId: productId,
        milkmanId: milkmanId,
        dailyQuantityMl: dailyQuantityMl,
        ratePaise: ratePaise,
        effectiveDate: effectiveDate,
        source: 'customer_settings_update',
      );

      // UPDATE CUSTOMER AND CREATE HISTORY
      // BOTH OPERATIONS ARE ATOMIC

      transaction.update(customerRef, updates);

      transaction.set(historyRef, historyData);
    });
  }
}
