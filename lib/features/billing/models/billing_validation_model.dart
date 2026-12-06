enum BillingIssueSeverity { warning, blocker }

class BillingIssue {
  final String code;
  final String title;
  final String message;
  final BillingIssueSeverity severity;

  const BillingIssue({
    required this.code,
    required this.title,
    required this.message,
    required this.severity,
  });

  bool get isBlocker => severity == BillingIssueSeverity.blocker;
}

class BillingValidationResult {
  final String customerId;
  final String period;

  final int expectedDays;
  final int deliveredDays;
  final int holidayDays;
  final int missedDays;

  final int pendingDays;
  final int pendingExtraOrders;

  final int totalPaise;

  // Validated breakdown, stored on the invoice when it is generated.
  final int regularPaise;
  final int extraPaise;
  final int deliveredQuantityMl;

  final bool monthCompleted;
  final bool invoiceExists;

  final List<String> missingDates;
  final List<BillingIssue> issues;

  const BillingValidationResult({
    required this.customerId,
    required this.period,
    required this.expectedDays,
    required this.deliveredDays,
    required this.holidayDays,
    required this.missedDays,
    required this.pendingDays,
    required this.pendingExtraOrders,
    required this.totalPaise,
    required this.regularPaise,
    required this.extraPaise,
    required this.deliveredQuantityMl,
    required this.monthCompleted,
    required this.invoiceExists,
    required this.missingDates,
    required this.issues,
  });

  int get blockerCount => issues.where((issue) => issue.isBlocker).length;

  int get warningCount => issues.where((issue) => !issue.isBlocker).length;

  int get missingDays => missingDates.length;

  double get totalAmount => totalPaise / 100;

  bool get canGenerateInvoice =>
      monthCompleted &&
      !invoiceExists &&
      expectedDays > 0 &&
      missingDates.isEmpty &&
      pendingDays == 0 &&
      pendingExtraOrders == 0 &&
      blockerCount == 0 &&
      totalPaise >= 0;
}
