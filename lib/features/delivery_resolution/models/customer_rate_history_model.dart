class CustomerRateHistoryModel {
  final String id;
  final String customerId;
  final String productId;
  final String effectiveDate;
  final int ratePaise;
  final int dailyQuantityMl;
  final String milkmanId;
  final String source;

  const CustomerRateHistoryModel({
    required this.id,
    required this.customerId,
    required this.productId,
    required this.effectiveDate,
    required this.ratePaise,
    required this.dailyQuantityMl,
    required this.milkmanId,
    required this.source,
  });

  double get rateRupees => ratePaise / 100;

  double get dailyLitres => dailyQuantityMl / 1000;

  int get dailyAmountPaise => (dailyQuantityMl * ratePaise + 500) ~/ 1000;
}
