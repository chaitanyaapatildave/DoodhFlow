class BillingSummary {
  final String customerId;
  final String period;

  final int totalDays;
  final int deliveredDays;
  final int holidayDays;
  final int missedDays;
  final int pendingDays;
  final int completedExtraOrders;
  final int pendingExtraOrders;

  final int deliveredQuantityMl;
  final int regularPaise;
  final int extraPaise;

  const BillingSummary({
    required this.customerId,
    required this.period,
    required this.totalDays,
    required this.deliveredDays,
    required this.holidayDays,
    required this.missedDays,
    required this.pendingDays,
    required this.completedExtraOrders,
    required this.pendingExtraOrders,
    required this.deliveredQuantityMl,
    required this.regularPaise,
    required this.extraPaise,
  });

  int get totalPaise => regularPaise + extraPaise;

  double get deliveredLitres => deliveredQuantityMl / 1000;

  double get regularAmount => regularPaise / 100;

  double get extraAmount => extraPaise / 100;

  double get totalAmount => totalPaise / 100;

  bool get hasPendingRecords => pendingDays > 0 || pendingExtraOrders > 0;
}
