class ProductModel {
  final String id;
  final String name;
  final String unit;
  final int ratePaise;
  final String status;

  const ProductModel({
    required this.id,
    required this.name,
    required this.unit,
    required this.ratePaise,
    required this.status,
  });

  /// Units the rest of the app understands (see extra order rules).
  static const List<String> units = ['litre', 'kg'];

  bool get isActive => status != 'inactive';

  bool get isWeight =>
      ['kg', 'kilogram', 'kilograms'].contains(unit.trim().toLowerCase());

  String get unitLabel => isWeight ? 'kg' : 'L';

  factory ProductModel.fromMap(String id, Map<String, dynamic> data) {
    return ProductModel(
      id: id,
      name: data['name']?.toString() ?? id,
      unit: data['unit']?.toString() ?? 'litre',
      ratePaise: data['ratePaise'] is num
          ? (data['ratePaise'] as num).toInt()
          : 0,
      status: data['status']?.toString() ?? 'active',
    );
  }
}

class MilkmanModel {
  final String id;
  final String name;
  final String phone;
  final String status;

  /// Active customers currently assigned (filled in by the service).
  final int activeCustomers;

  const MilkmanModel({
    required this.id,
    required this.name,
    required this.phone,
    this.address = '',
    required this.status,
    this.activeCustomers = 0,
  });

  final String address;

  /// Removed by the owner: kept for history, hidden from lists.
  bool get isArchived => status == 'archived';

  bool get isActive => status != 'inactive' && !isArchived;

  factory MilkmanModel.fromMap(
    String id,
    Map<String, dynamic> data, {
    int activeCustomers = 0,
  }) {
    return MilkmanModel(
      id: id,
      name: data['name']?.toString() ?? id,
      phone: data['phone']?.toString() ?? '',
      address: data['address']?.toString() ?? '',
      status: data['status']?.toString() ?? 'active',
      activeCustomers: activeCustomers,
    );
  }
}
