class ExtraOrderModel {
  final String id;
  final String customerId;
  final String productId;
  final String deliveryDate;
  final String status;
  final String unit;

  final int quantityMl;
  final int quantityGrams;
  final int ratePaise;
  final int totalPaise;

  const ExtraOrderModel({
    required this.id,
    required this.customerId,
    required this.productId,
    required this.deliveryDate,
    required this.status,
    required this.unit,
    required this.quantityMl,
    required this.quantityGrams,
    required this.ratePaise,
    required this.totalPaise,
  });

  bool get isPending => status == 'pending';

  bool get isCompleted => status == 'completed';

  bool get isCancelled => status == 'cancelled';

  double get quantityLitres => quantityMl / 1000;

  double get quantityKg => quantityGrams / 1000;

  double get rate => ratePaise / 100;

  double get totalAmount => totalPaise / 100;

  int get billableAmountPaise => isCompleted ? totalPaise : 0;

  double get billableAmount => billableAmountPaise / 100;

  factory ExtraOrderModel.fromMap(String id, Map<String, dynamic> data) {
    return ExtraOrderModel(
      id: id,
      customerId: data['customerId']?.toString() ?? '',
      productId: data['productId']?.toString() ?? '',
      deliveryDate: data['deliveryDate']?.toString() ?? '',
      status: data['status']?.toString() ?? 'unknown',
      unit: data['unit']?.toString() ?? 'unknown',
      quantityMl: _toInt(data['quantityMl']),
      quantityGrams: _toInt(data['quantityGrams']),
      ratePaise: _toInt(data['ratePaise']),
      totalPaise: _toInt(data['totalPaise']),
    );
  }

  static int _toInt(dynamic value) {
    return value is num ? value.toInt() : 0;
  }
}
