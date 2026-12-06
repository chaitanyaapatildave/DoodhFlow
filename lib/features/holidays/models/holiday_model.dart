class HolidayModel {
  final String id;
  final String customerId;
  final String startDate;
  final String endDate;
  final String status;
  final String reason;

  const HolidayModel({
    required this.id,
    required this.customerId,
    required this.startDate,
    required this.endDate,
    required this.status,
    required this.reason,
  });

  bool get isApproved => status == 'approved';

  bool get isCancelled => status == 'cancelled';

  bool get isPending => status == 'pending';

  int get totalDays {
    final start = DateTime.tryParse(startDate);
    final end = DateTime.tryParse(endDate);

    if (start == null || end == null || end.isBefore(start)) {
      return 0;
    }

    final first = DateTime.utc(start.year, start.month, start.day);

    final last = DateTime.utc(end.year, end.month, end.day);

    return last.difference(first).inDays + 1;
  }

  bool coversDate(DateTime date) {
    if (!isApproved) return false;

    final start = DateTime.tryParse(startDate);
    final end = DateTime.tryParse(endDate);

    if (start == null || end == null) {
      return false;
    }

    final selected = DateTime(date.year, date.month, date.day);

    return !selected.isBefore(start) && !selected.isAfter(end);
  }

  factory HolidayModel.fromMap(String id, Map<String, dynamic> data) {
    return HolidayModel(
      id: id,
      customerId: data['customerId']?.toString() ?? '',
      startDate: data['startDate']?.toString() ?? '',
      endDate: data['endDate']?.toString() ?? '',
      status: data['status']?.toString() ?? 'unknown',
      reason: data['reason']?.toString() ?? '',
    );
  }
}
