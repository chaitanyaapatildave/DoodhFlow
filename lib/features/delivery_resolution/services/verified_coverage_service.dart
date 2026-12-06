import '../../../core/business/current_business.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/verified_coverage_model.dart';
import '../models/customer_rate_history_model.dart';
import 'customer_rate_history_service.dart';

class VerifiedCoverageService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  final CustomerRateHistoryService _historyService =
      CustomerRateHistoryService();

  static String get businessId => CurrentBusiness.id;

  static const GetOptions _serverOptions = GetOptions(source: Source.server);

  DocumentReference<Map<String, dynamic>> get _business =>
      _db.collection('businesses').doc(businessId);

  // TRUSTED VERIFICATION SOURCES

  static const Set<String> _trustedSources = {'admin_verified_evidence'};

  // GET COVERAGE COLLECTION

  CollectionReference<Map<String, dynamic>> coverageCollection(
    String customerId,
  ) {
    return _business
        .collection('customers')
        .doc(customerId)
        .collection('verifiedCoverage');
  }

  // PARSE AND VALIDATE COVERAGE

  VerifiedCoverageModel parseCoverage(
    String id,
    String customerId,
    Map<String, dynamic> data,
  ) {
    final fields = [
      'businessId',
      'customerId',
      'historyId',
      'startDate',
      'endDate',
      'productId',
      'milkmanId',
      'customerStatus',
      'verificationStatus',
      'verificationSource',
    ];

    for (final field in fields) {
      if (data[field] is! String) {
        throw StateError('Invalid coverage field: $field');
      }
    }

    if (data['businessId'] != businessId ||
        data['customerId'] != customerId ||
        data['ratePaise'] is! int ||
        data['dailyQuantityMl'] is! int ||
        data['verifiedAt'] is! Timestamp ||
        !_trustedSources.contains(data['verificationSource'])) {
      throw StateError('Invalid or untrusted coverage: $id');
    }

    final coverage = VerifiedCoverageModel(
      id: id,
      businessId: data['businessId'] as String,
      customerId: data['customerId'] as String,
      historyId: data['historyId'] as String,
      startDate: data['startDate'] as String,
      endDate: data['endDate'] as String,
      productId: data['productId'] as String,
      milkmanId: data['milkmanId'] as String,
      ratePaise: data['ratePaise'] as int,
      dailyQuantityMl: data['dailyQuantityMl'] as int,
      customerStatus: data['customerStatus'] as String,
      verificationStatus: data['verificationStatus'] as String,
      verificationSource: data['verificationSource'] as String,
      verifiedAt: (data['verifiedAt'] as Timestamp).toDate(),
    );

    if (!coverage.isValid) {
      throw StateError('Coverage validation failed: $id');
    }

    return coverage;
  }

  // GET COMPLETE VERIFIED COVERAGE

  Future<List<VerifiedCoverageModel>> getCustomerCoverage(
    String customerId,
  ) async {
    if (!VerifiedCoverageModel.isValidId(customerId)) {
      throw StateError('Invalid customer ID.');
    }

    final snapshot = await coverageCollection(customerId).get(_serverOptions);

    final records = snapshot.docs.map((doc) {
      return parseCoverage(doc.id, customerId, doc.data());
    }).toList();

    records.sort((a, b) => a.startDate.compareTo(b.startDate));

    // REJECT OVERLAPPING COVERAGE

    for (var i = 1; i < records.length; i++) {
      final previous = records[i - 1];
      final current = records[i];

      if (current.startDate.compareTo(previous.endDate) <= 0) {
        throw StateError('Overlapping verified coverage detected.');
      }
    }

    return records;
  }

  // VERIFY HISTORICAL SETTINGS

  Future<CustomerRateHistoryModel> getVerifiedHistory({
    required String customerId,
    required String deliveryDate,
  }) async {
    if (!VerifiedCoverageModel.isValidId(customerId)) {
      throw StateError('Invalid customer ID.');
    }

    if (!VerifiedCoverageModel.isValidDate(deliveryDate)) {
      throw StateError('Invalid delivery date.');
    }

    final today = CustomerRateHistoryService.todayIST();

    if (deliveryDate.compareTo(today) >= 0) {
      throw StateError('Only past delivery dates are supported.');
    }

    // VERIFY CUSTOMER

    final customerSnapshot = await _business
        .collection('customers')
        .doc(customerId)
        .get(_serverOptions);

    final customer = customerSnapshot.data();

    if (!customerSnapshot.exists ||
        customer == null ||
        customer['businessId'] != businessId) {
      throw StateError('Customer verification failed.');
    }

    final startDate = customer['deliveryStartDate'];

    if (startDate is! String ||
        !VerifiedCoverageModel.isValidDate(startDate) ||
        deliveryDate.compareTo(startDate) < 0) {
      throw StateError('Invalid customer delivery start date.');
    }

    // FIND VERIFIED COVERAGE

    final records = await getCustomerCoverage(customerId);

    final matching = records
        .where(
          (record) =>
              deliveryDate.compareTo(record.startDate) >= 0 &&
              deliveryDate.compareTo(record.endDate) <= 0,
        )
        .toList();

    if (matching.length != 1) {
      throw StateError(
        'Verified historical coverage is unavailable '
        'for the selected delivery date.',
      );
    }

    final coverage = matching.single;

    if (!coverage.coversDate(deliveryDate)) {
      throw StateError(
        'Customer was not verified as active '
        'on the selected date.',
      );
    }

    // LOAD CUSTOMER RATE HISTORY

    final history = await _historyService.getCustomerHistory(customerId);

    if (history.isEmpty) {
      throw StateError('Customer rate history is unavailable.');
    }

    // VERIFY LATEST CUSTOMER SETTINGS

    if (!_historyService.matchesCustomerSettings(history.first, customer)) {
      throw StateError(
        'Current customer settings do not match '
        'the latest rate history.',
      );
    }

    final applicable = history
        .where((record) => record.effectiveDate.compareTo(deliveryDate) <= 0)
        .toList();

    if (applicable.isEmpty) {
      throw StateError('No applicable historical rate found.');
    }

    final selected = applicable.first;

    // MATCH COVERAGE WITH APPLICABLE HISTORY

    if (selected.id != coverage.historyId ||
        selected.productId != coverage.productId ||
        selected.milkmanId != coverage.milkmanId ||
        selected.ratePaise != coverage.ratePaise ||
        selected.dailyQuantityMl != coverage.dailyQuantityMl) {
      throw StateError(
        'Verified coverage does not match '
        'customer rate history.',
      );
    }

    // PREVENT COVERAGE FROM CROSSING RATE CHANGES

    final conflictingHistory = history.any(
      (record) =>
          record.effectiveDate.compareTo(selected.effectiveDate) > 0 &&
          record.effectiveDate.compareTo(coverage.endDate) <= 0,
    );

    if (conflictingHistory) {
      throw StateError('Verified coverage crosses a rate change.');
    }

    return selected;
  }
}
