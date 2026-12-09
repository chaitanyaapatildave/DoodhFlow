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

  static final RegExp _mobile = RegExp(r'^[6-9][0-9]{9}$');

  /// A well-formed Indian mobile number is saved.
  bool get hasValidPhone => _mobile.hasMatch(phone);

  /// Imported customer still missing details (for example the mobile).
  bool get isIncomplete => status == 'incomplete';

  /// Archived by the owner (e.g. an import duplicate): kept with its
  /// history, but left out of counts, routes, billing and totals.
  bool get isArchived => status == 'archived';

  /// Billing needs only the financial details: milk type, delivery
  /// person and a confirmed rate. No mobile number is required.
  bool get isBillingReady => billingReadyData({
    'status': status,
    'productId': productId,
    'milkmanId': milkmanId,
    'ratePaise': ratePaise,
  });

  static bool billingReadyData(Map<String, dynamic> d) {
    final rate = d['ratePaise'];
    return ['active', 'inactive', 'incomplete'].contains(d['status']) &&
        (d['productId'] ?? '').toString().isNotEmpty &&
        (d['milkmanId'] ?? '').toString().isNotEmpty &&
        rate is num &&
        rate > 0 &&
        rate <= 100000;
  }

  /// Customer login, SMS and WhatsApp: only an active customer with a
  /// valid mobile (uniqueness is checked where the login is linked).
  bool get canUsePhoneFeatures => isActive && hasValidPhone;

  /// Daily routes and scheduled deliveries: active customers only.
  bool get canBeOnRoute => isActive;

  /// Card label: the mobile, never an internal id.
  String get phoneLabel => phone.trim().isEmpty ? 'Mobile not added' : phone;

  /// Card label: a rate only when one is set, never "₹0.00/L".
  String get rateLabel =>
      ratePaise > 0 ? '₹${rate.toStringAsFixed(2)}/L' : 'Rate not set';

  /// Card label: a daily quantity only when one is set.
  String get quantityLabel =>
      dailyQuantityMl > 0 ? '$dailyLitres L/day' : 'Quantity not set';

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
