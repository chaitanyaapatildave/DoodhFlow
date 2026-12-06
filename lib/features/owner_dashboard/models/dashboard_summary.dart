class DashboardSummary {
  final String businessName;

  final int totalCustomers;
  final int activeCustomers;
  final int totalMilkmen;
  final int totalDeliveries;
  final int totalInvoices;

  final int totalBilledPaise;
  final int totalPaidPaise;
  final int outstandingPaise;
  final int deliveredQuantityMl;

  const DashboardSummary({
    required this.businessName,
    required this.totalCustomers,
    required this.activeCustomers,
    required this.totalMilkmen,
    required this.totalDeliveries,
    required this.totalInvoices,
    required this.totalBilledPaise,
    required this.totalPaidPaise,
    required this.outstandingPaise,
    required this.deliveredQuantityMl,
  });

  double get totalBilled => totalBilledPaise / 100;

  double get totalPaid => totalPaidPaise / 100;

  double get outstanding => outstandingPaise / 100;

  double get totalMilkLitres => deliveredQuantityMl / 1000;
}
