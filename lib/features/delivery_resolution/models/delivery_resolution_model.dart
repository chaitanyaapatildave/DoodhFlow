enum DeliveryResolutionType { delivered, missed, holiday }

class DeliveryResolutionModel {
  final String customerId;
  final String deliveryDate;
  final DeliveryResolutionType type;

  final int quantityMl;
  final int ratePaise;

  final String reason;

  const DeliveryResolutionModel({
    required this.customerId,
    required this.deliveryDate,
    required this.type,
    required this.quantityMl,
    required this.ratePaise,
    required this.reason,
  });

  String get status => type.name;

  int get totalPaise => type == DeliveryResolutionType.delivered
      ? (quantityMl * ratePaise + 500) ~/ 1000
      : 0;

  double get totalAmount => totalPaise / 100;

  double get quantityLitres => quantityMl / 1000;

  bool get isValid {
    final date = DateTime.tryParse(deliveryDate);

    if (date == null ||
        customerId.trim().isEmpty ||
        reason.trim().length < 5 ||
        reason.trim().length > 300) {
      return false;
    }

    final formattedDate =
        '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';

    if (formattedDate != deliveryDate) {
      return false;
    }

    if (type == DeliveryResolutionType.delivered) {
      return quantityMl > 0 &&
          quantityMl <= 100000 &&
          ratePaise > 0 &&
          ratePaise <= 100000;
    }

    return quantityMl == 0 && ratePaise == 0;
  }
}
