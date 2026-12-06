class VerifiedCoverageModel {
  final String id;
  final String businessId;
  final String customerId;
  final String historyId;

  final String startDate;
  final String endDate;

  final String productId;
  final String milkmanId;

  final int ratePaise;
  final int dailyQuantityMl;

  final String customerStatus;
  final String verificationStatus;

  final String verificationSource;
  final DateTime verifiedAt;

  const VerifiedCoverageModel({
    required this.id,
    required this.businessId,
    required this.customerId,
    required this.historyId,
    required this.startDate,
    required this.endDate,
    required this.productId,
    required this.milkmanId,
    required this.ratePaise,
    required this.dailyQuantityMl,
    required this.customerStatus,
    required this.verificationStatus,
    required this.verificationSource,
    required this.verifiedAt,
  });

  // DATE VALIDATION

  static bool isValidDate(String value) {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
      return false;
    }

    final date = DateTime.tryParse(value);

    return date != null && date.toIso8601String().substring(0, 10) == value;
  }

  // ID VALIDATION

  static bool isValidId(String value) {
    return RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(value);
  }

  // VERIFICATION STATUS

  bool get isVerified => verificationStatus == 'verified';

  bool get isActive => customerStatus == 'active';

  // MILK RATE IN RUPEES

  double get rateRupees => ratePaise / 100;

  // DAILY QUANTITY IN LITRES

  double get dailyLitres => dailyQuantityMl / 1000;

  // DAILY BILLING AMOUNT

  int get dailyAmountPaise => (dailyQuantityMl * ratePaise + 500) ~/ 1000;

  double get dailyAmount => dailyAmountPaise / 100;

  // TOTAL COVERAGE DAYS

  int get totalDays {
    if (!isValidDate(startDate) ||
        !isValidDate(endDate) ||
        endDate.compareTo(startDate) < 0) {
      return 0;
    }

    final start = DateTime.parse('${startDate}T00:00:00Z');

    final end = DateTime.parse('${endDate}T00:00:00Z');

    return end.difference(start).inDays + 1;
  }

  // VALIDATE COMPLETE COVERAGE

  bool get isValid {
    final verificationDateIST = verifiedAt
        .toUtc()
        .add(const Duration(hours: 5, minutes: 30))
        .toIso8601String()
        .substring(0, 10);

    return isValidId(id) &&
        isValidId(businessId) &&
        isValidId(customerId) &&
        isValidId(productId) &&
        isValidId(milkmanId) &&
        isValidDate(historyId) &&
        isValidDate(startDate) &&
        isValidDate(endDate) &&
        startDate.compareTo(historyId) >= 0 &&
        endDate.compareTo(startDate) >= 0 &&
        endDate.compareTo(verificationDateIST) <= 0 &&
        ratePaise > 0 &&
        ratePaise <= 100000 &&
        dailyQuantityMl > 0 &&
        dailyQuantityMl <= 100000 &&
        ['active', 'inactive'].contains(customerStatus) &&
        isVerified &&
        verificationSource.trim().isNotEmpty;
  }

  // CHECK WHETHER DATE IS COVERED

  bool coversDate(String deliveryDate) {
    if (!isValid || !isActive || !isValidDate(deliveryDate)) {
      return false;
    }

    return deliveryDate.compareTo(startDate) >= 0 &&
        deliveryDate.compareTo(endDate) <= 0;
  }
}
