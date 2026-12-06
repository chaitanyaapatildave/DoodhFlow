import '../../../core/business/current_business.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/historical_rate_model.dart';

class HistoricalRateService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  static String get businessId => CurrentBusiness.id;

  static const GetOptions _serverOptions = GetOptions(source: Source.server);

  CollectionReference<Map<String, dynamic>> get _rates =>
      _db.collection('businesses').doc(businessId).collection('rates');

  static String formatDate(DateTime date) {
    return '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
  }

  bool isValidDate(String value) {
    final date = DateTime.tryParse(value);

    return date != null && formatDate(date) == value;
  }

  Future<HistoricalRateModel> getHistoricalRate({
    required String productId,
    required String deliveryDate,
  }) async {
    if (productId.trim().isEmpty) {
      throw StateError('Product ID is required.');
    }

    if (!isValidDate(deliveryDate)) {
      throw StateError('Invalid delivery date.');
    }

    if (deliveryDate.compareTo(formatDate(DateTime.now())) > 0) {
      throw StateError('Future delivery date is not supported.');
    }

    final snapshot = await _rates
        .where('productId', isEqualTo: productId)
        .get(_serverOptions);

    final applicableRates = <HistoricalRateModel>[];

    for (final doc in snapshot.docs) {
      final data = doc.data();

      final effectiveDate = data['effectiveDate'];
      final ratePaise = data['ratePaise'];
      final status = data['status'];

      if (effectiveDate is! String || !isValidDate(effectiveDate)) {
        throw StateError('Invalid effective date in ${doc.id}.');
      }

      // Ignore rates applicable after delivery date.

      if (effectiveDate.compareTo(deliveryDate) > 0) {
        continue;
      }

      if (data['businessId'] != businessId ||
          data['productId'] != productId ||
          ratePaise is! int ||
          ratePaise <= 0 ||
          ratePaise > 100000 ||
          status is! String) {
        throw StateError('Invalid historical rate in ${doc.id}.');
      }

      applicableRates.add(
        HistoricalRateModel(
          id: doc.id,
          productId: productId,
          effectiveDate: effectiveDate,
          ratePaise: ratePaise,
          status: status,
        ),
      );
    }

    if (applicableRates.isEmpty) {
      throw StateError(
        'No historical product rate found '
        'for this delivery date.',
      );
    }

    // Latest applicable effective date first.

    applicableRates.sort((a, b) => b.effectiveDate.compareTo(a.effectiveDate));

    final selectedRate = applicableRates.first;

    final sameDateRates = applicableRates.where(
      (rate) => rate.effectiveDate == selectedRate.effectiveDate,
    );

    if (sameDateRates.length != 1) {
      throw StateError('Duplicate historical rates found.');
    }

    if (!selectedRate.isActive) {
      throw StateError('Historical rate status requires review.');
    }

    return selectedRate;
  }
}
