class HistoricalRateModel {
  final String id;
  final String productId;
  final String effectiveDate;
  final int ratePaise;
  final String status;

  const HistoricalRateModel({
    required this.id,
    required this.productId,
    required this.effectiveDate,
    required this.ratePaise,
    required this.status,
  });

  double get rateRupees => ratePaise / 100;

  bool get isActive => status == 'active';
}
