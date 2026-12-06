import '../../../core/l10n/app_language.dart';

/// Something a customer asks the owner for. Nothing changes until the
/// owner approves it; approving creates the real holiday or extra order.
class CustomerRequestModel {
  static const String holiday = 'holiday';
  static const String extraMilk = 'extra_milk';
  static const String other = 'other';

  static const List<String> types = [holiday, extraMilk, other];

  static const int maxMessageLength = 300;

  final String id;
  final String customerId;
  final String type;
  final String startDate;
  final String endDate;
  final int quantityMl;
  final String message;
  final String status;
  final String ownerNote;
  final DateTime? createdAt;

  const CustomerRequestModel({
    required this.id,
    required this.customerId,
    required this.type,
    required this.startDate,
    required this.endDate,
    required this.quantityMl,
    required this.message,
    required this.status,
    required this.ownerNote,
    this.createdAt,
  });

  bool get isPending => status == 'pending';

  static String typeLabel(String type) => switch (type) {
    holiday => tr('Pause / holiday'),
    extraMilk => tr('Extra milk'),
    other => tr('Message'),
    _ => type,
  };

  static String statusLabel(String status) => switch (status) {
    'pending' => tr('Waiting'),
    'approved' => tr('Approved'),
    'rejected' => tr('Declined'),
    'cancelled' => tr('Cancelled'),
    _ => status,
  };

  /// Short description, e.g. "2026-03-10 to 2026-03-12" or "1.50 L on ...".
  String get summary => switch (type) {
    holiday => startDate == endDate ? startDate : '$startDate to $endDate',
    extraMilk =>
      '${(quantityMl / 1000).toStringAsFixed(2)} L extra on $startDate',
    _ => message,
  };

  factory CustomerRequestModel.fromMap(String id, Map<String, dynamic> d) {
    final created = d['createdAt'];

    return CustomerRequestModel(
      id: id,
      customerId: d['customerId']?.toString() ?? '',
      type: d['type']?.toString() ?? other,
      startDate: d['startDate']?.toString() ?? '',
      endDate: d['endDate']?.toString() ?? '',
      quantityMl: d['quantityMl'] is num ? (d['quantityMl'] as num).toInt() : 0,
      message: d['message']?.toString() ?? '',
      status: d['status']?.toString() ?? 'pending',
      ownerNote: d['ownerNote']?.toString() ?? '',
      // Timestamp has toDate(); avoid importing Firestore in the model.
      createdAt: created == null ? null : (created as dynamic).toDate() as DateTime?,
    );
  }
}
