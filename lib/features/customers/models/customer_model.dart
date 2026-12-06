class CustomerModel {
  final String id;
  final String name;
  final String phone;
  final String address;
  final String area;
  final String productId;
  final String milkmanId;
  final String status;
  final String language;
  final String deliveryStartDate;

  final int dailyQuantityMl;
  final int ratePaise;

  const CustomerModel({
    required this.id,
    required this.name,
    required this.phone,
    required this.address,
    required this.area,
    required this.productId,
    required this.milkmanId,
    required this.status,
    required this.language,
    required this.deliveryStartDate,
    required this.dailyQuantityMl,
    required this.ratePaise,
  });

  double get dailyLitres => dailyQuantityMl / 1000;

  double get rate => ratePaise / 100;

  double get dailyAmount => dailyLitres * rate;

  bool get isActive => status == 'active';

  factory CustomerModel.fromMap(String id, Map<String, dynamic> data) {
    return CustomerModel(
      id: id,
      name: data['name']?.toString() ?? '',
      phone: data['phone']?.toString() ?? '',
      address: data['address']?.toString() ?? '',
      area: data['area']?.toString() ?? '',
      productId: data['productId']?.toString() ?? '',
      milkmanId: data['milkmanId']?.toString() ?? '',
      status: data['status']?.toString() ?? 'unknown',
      language: data['language']?.toString() ?? 'en',
      deliveryStartDate: data['deliveryStartDate']?.toString() ?? '',
      dailyQuantityMl: _toInt(data['dailyQuantityMl']),
      ratePaise: _toInt(data['ratePaise']),
    );
  }

  static int _toInt(dynamic value) {
    return value is num ? value.toInt() : 0;
  }
}
