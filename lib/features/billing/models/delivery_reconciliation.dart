class DeliveryReconciliation {
  final int expectedDays;
  final int deliveredDays;
  final int holidayDays;
  final int missedDays;
  final int pendingDays;

  final List<String> missingDates;
  final List<String> duplicateDates;
  final List<String> conflictDates;
  final List<String> invalidDates;

  const DeliveryReconciliation({
    required this.expectedDays,
    required this.deliveredDays,
    required this.holidayDays,
    required this.missedDays,
    required this.pendingDays,
    required this.missingDates,
    required this.duplicateDates,
    required this.conflictDates,
    required this.invalidDates,
  });

  int get missingDays => missingDates.length;

  bool get hasIssues =>
      missingDates.isNotEmpty ||
      duplicateDates.isNotEmpty ||
      conflictDates.isNotEmpty ||
      invalidDates.isNotEmpty ||
      pendingDays > 0;

  bool get isReconciled => expectedDays > 0 && !hasIssues;
}
