import 'billing_validation_model.dart';

class FinancialValidationResult {
  final int deliveredQuantityMl;
  final int regularPaise;
  final int extraPaise;

  final int completedExtraOrders;
  final int pendingExtraOrders;
  final int cancelledExtraOrders;

  final List<BillingIssue> issues;

  const FinancialValidationResult({
    required this.deliveredQuantityMl,
    required this.regularPaise,
    required this.extraPaise,
    required this.completedExtraOrders,
    required this.pendingExtraOrders,
    required this.cancelledExtraOrders,
    required this.issues,
  });

  int get totalPaise => regularPaise + extraPaise;

  double get deliveredLitres => deliveredQuantityMl / 1000;

  double get regularAmount => regularPaise / 100;

  double get extraAmount => extraPaise / 100;

  double get totalAmount => totalPaise / 100;

  int get blockerCount => issues.where((issue) => issue.isBlocker).length;

  bool get isValid =>
      blockerCount == 0 &&
      pendingExtraOrders == 0 &&
      regularPaise >= 0 &&
      extraPaise >= 0;
}
