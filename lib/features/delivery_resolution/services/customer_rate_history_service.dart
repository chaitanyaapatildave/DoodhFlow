import '../../../core/business/current_business.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/customer_rate_history_model.dart';

class CustomerRateHistoryService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  static String get businessId => CurrentBusiness.id;

  static const GetOptions _serverOptions = GetOptions(source: Source.server);

  // TRUSTED HISTORY SOURCES

  static const Set<String> _trustedSources = {
    'current_customer_baseline',
    'customer_registration',
    'customer_settings_update',
  };

  // FIREBASE REFERENCES

  DocumentReference<Map<String, dynamic>> get _business =>
      _db.collection('businesses').doc(businessId);

  CollectionReference<Map<String, dynamic>> historyCollection(
    String customerId,
  ) {
    return _business
        .collection('customers')
        .doc(customerId)
        .collection('rateHistory');
  }

  // ==========================================
  // 1. DATE AND ID VALIDATION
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
  // 2. VALIDATE HISTORY DOCUMENT
  // ==========================================

  CustomerRateHistoryModel parseHistory(
    String id,
    String customerId,
    Map<String, dynamic> data,
  ) {
    final productId = data['productId'];
    final effectiveDate = data['effectiveDate'];
    final ratePaise = data['ratePaise'];
    final dailyQuantityMl = data['dailyQuantityMl'];
    final milkmanId = data['milkmanId'];
    final source = data['source'];
    final createdAt = data['createdAt'];

    if (data['businessId'] != businessId ||
        data['customerId'] != customerId ||
        data['isDemo'] != true ||
        !isValidId(customerId) ||
        productId is! String ||
        !isValidId(productId) ||
        effectiveDate is! String ||
        !isValidDate(effectiveDate) ||
        id != effectiveDate ||
        ratePaise is! int ||
        ratePaise <= 0 ||
        ratePaise > 100000 ||
        dailyQuantityMl is! int ||
        dailyQuantityMl <= 0 ||
        dailyQuantityMl > 100000 ||
        milkmanId is! String ||
        !isValidId(milkmanId) ||
        source is! String ||
        !_trustedSources.contains(source) ||
        createdAt is! Timestamp) {
      throw StateError('Invalid or untrusted customer rate history: $id');
    }

    // VERIFY HISTORY CREATION DATE IN IST

    final createdDate = formatDate(
      createdAt.toDate().toUtc().add(const Duration(hours: 5, minutes: 30)),
    );

    if (effectiveDate.compareTo(createdDate) < 0) {
      throw StateError('Unverified backdated rate history: $id');
    }

    if (source != 'customer_registration' && effectiveDate != createdDate) {
      throw StateError('Invalid history effective date: $id');
    }

    return CustomerRateHistoryModel(
      id: id,
      customerId: customerId,
      productId: productId,
      effectiveDate: effectiveDate,
      ratePaise: ratePaise,
      dailyQuantityMl: dailyQuantityMl,
      milkmanId: milkmanId,
      source: source,
    );
  }

  // ==========================================
  // 3. GET COMPLETE CUSTOMER HISTORY
  // ==========================================

  Future<List<CustomerRateHistoryModel>> getCustomerHistory(
    String customerId,
  ) async {
    if (!isValidId(customerId)) {
      throw StateError('Invalid customer ID.');
    }

    final snapshot = await historyCollection(customerId).get(_serverOptions);

    final history = snapshot.docs.map((doc) {
      return parseHistory(doc.id, customerId, doc.data());
    }).toList();

    history.sort((a, b) => b.effectiveDate.compareTo(a.effectiveDate));

    final dates = <String>{};

    for (final record in history) {
      if (!dates.add(record.effectiveDate)) {
        throw StateError('Duplicate customer history detected.');
      }
    }

    return history;
  }

  // ==========================================
  // 4. VERIFY CURRENT SETTINGS CONSISTENCY
  // ==========================================

  bool matchesCustomerSettings(
    CustomerRateHistoryModel history,
    Map<String, dynamic> customer,
  ) {
    return history.productId == customer['productId'] &&
        history.milkmanId == customer['milkmanId'] &&
        history.dailyQuantityMl == customer['dailyQuantityMl'] &&
        history.ratePaise == customer['ratePaise'];
  }

  // ==========================================
  // 5. GET APPLICABLE HISTORICAL RATE
  // ==========================================

  Future<CustomerRateHistoryModel> getApplicableHistory({
    required String customerId,
    required String deliveryDate,
  }) async {
    if (!isValidId(customerId)) {
      throw StateError('Invalid customer ID.');
    }

    if (!isValidDate(deliveryDate)) {
      throw StateError('Invalid delivery date.');
    }

    final today = todayIST();

    if (deliveryDate.compareTo(today) > 0) {
      throw StateError('Future delivery dates are not supported.');
    }

    // GET CUSTOMER DETAILS

    final customerSnapshot = await _business
        .collection('customers')
        .doc(customerId)
        .get(_serverOptions);

    final customer = customerSnapshot.data();

    if (!customerSnapshot.exists || customer == null) {
      throw StateError('Customer not found.');
    }

    if (customer['businessId'] != businessId) {
      throw StateError('Customer business verification failed.');
    }

    final startDate = customer['deliveryStartDate'];

    if (startDate is! String || !isValidDate(startDate)) {
      throw StateError('Invalid customer delivery start date.');
    }

    if (deliveryDate.compareTo(startDate) < 0) {
      throw StateError('Delivery date is before customer start date.');
    }

    // LOAD VERIFIED CUSTOMER HISTORY

    final history = await getCustomerHistory(customerId);

    if (history.isEmpty) {
      throw StateError('Customer historical rate is unavailable.');
    }

    // VALIDATE LATEST SETTINGS

    final latest = history.first;

    if (!matchesCustomerSettings(latest, customer)) {
      throw StateError(
        'Customer settings do not match the latest '
        'rate history. Verification required.',
      );
    }

    // FIND RECORDS EFFECTIVE ON DELIVERY DATE

    final applicable = history
        .where((record) => record.effectiveDate.compareTo(deliveryDate) <= 0)
        .toList();

    if (applicable.isEmpty) {
      throw StateError(
        'Verified rate history is unavailable '
        'for the selected delivery date.',
      );
    }

    final selected = applicable.first;

    // CONSERVATIVE HISTORICAL VERIFICATION
    //
    // Until continuous historical coverage is
    // independently verified, only an exact
    // effective-date record is accepted.

    if (selected.effectiveDate != deliveryDate) {
      throw StateError(
        'Historical rate coverage is not verified '
        'for this date. Manual verification required.',
      );
    }

    if (selected.effectiveDate.compareTo(startDate) < 0) {
      throw StateError('Rate history is before customer start date.');
    }

    return selected;
  }
}
