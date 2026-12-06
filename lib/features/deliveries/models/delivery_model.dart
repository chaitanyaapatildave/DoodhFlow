class DeliveryModel {
  final String id;
  final String customerId;
  final String milkmanId;
  final String productId;
  final String date;
  final String status;

  final int scheduledQuantityMl;
  final int deliveredQuantityMl;
  final int ratePaise;

  const DeliveryModel({
    required this.id,
    required this.customerId,
    required this.milkmanId,
    required this.productId,
    required this.date,
    required this.status,
    required this.scheduledQuantityMl,
    required this.deliveredQuantityMl,
    required this.ratePaise,
  });

  double get scheduledLitres => scheduledQuantityMl / 1000;

  double get deliveredLitres => deliveredQuantityMl / 1000;

  double get rate => ratePaise / 100;

  bool get isDelivered => status == 'delivered';

  bool get isPending => status == 'pending';

  bool get isHoliday => status == 'holiday';

  bool get isMissed => status == 'missed';

  int get totalAmountPaise {
    if (!isDelivered) return 0;

    return (deliveredQuantityMl * ratePaise / 1000).round();
  }

  double get totalAmount => totalAmountPaise / 100;

  factory DeliveryModel.fromMap(String id, Map<String, dynamic> data) {
    return DeliveryModel(
      id: id,
      customerId: data['customerId']?.toString() ?? '',
      milkmanId: data['milkmanId']?.toString() ?? '',
      productId: data['productId']?.toString() ?? '',
      date: data['date']?.toString() ?? '',
      status: data['status']?.toString() ?? 'unknown',
      scheduledQuantityMl: _toInt(data['scheduledQuantityMl']),
      deliveredQuantityMl: _toInt(data['deliveredQuantityMl']),
      ratePaise: _toInt(data['ratePaise']),
    );
  }

  static int _toInt(dynamic value) {
    return value is num ? value.toInt() : 0;
  }
}
