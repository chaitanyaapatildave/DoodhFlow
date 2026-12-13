/// A new customer as a milkman enters it, before owner approval.
class RegistrationDraft {
  final String name;
  final String phone;
  final String address;
  final String area;
  final String productId;
  final int dailyQuantityMl;
  final String schedule; // 'morning' or 'evening'
  final String deliveryStartDate; // yyyy-MM-dd
  final String notes;

  /// Required; used to send the customer's login invite on approval.
  final String email;

  const RegistrationDraft({
    this.email = '',
    required this.name,
    required this.phone,
    required this.address,
    required this.area,
    required this.productId,
    required this.dailyQuantityMl,
    required this.schedule,
    required this.deliveryStartDate,
    required this.notes,
  });

  factory RegistrationDraft.fromMap(Map<String, dynamic> d) => RegistrationDraft(
    name: d['name']?.toString() ?? '',
    phone: d['phone']?.toString() ?? '',
    address: d['address']?.toString() ?? '',
    area: d['area']?.toString() ?? '',
    productId: d['productId']?.toString() ?? '',
    dailyQuantityMl: d['dailyQuantityMl'] is num
        ? (d['dailyQuantityMl'] as num).toInt()
        : 0,
    schedule: d['schedule']?.toString() ?? 'morning',
    deliveryStartDate: d['deliveryStartDate']?.toString() ?? '',
    notes: d['notes']?.toString() ?? '',
    email: d['email']?.toString() ?? '',
  );

  Map<String, dynamic> toDetails() => {
    'email': email.trim().toLowerCase(),
    'name': name.trim(),
    'phone': phone.trim(),
    'address': address.trim(),
    'area': area.trim(),
    'productId': productId,
    'dailyQuantityMl': dailyQuantityMl,
    'schedule': schedule,
    'deliveryStartDate': deliveryStartDate,
    'notes': notes.trim(),
  };
}

/// Checks and documents for customer registration requests. They mirror
/// the customerRegistrations security rules, so a request the app
/// accepts is one Firestore accepts.
class RegistrationRules {
  static final _mobile = RegExp(r'^[6-9][0-9]{9}$');
  static final _date = RegExp(r'^\d{4}-\d{2}-\d{2}$');
  // Same pattern as the security rules' validEmailText.
  static final _email = RegExp(r'^[^@ ]+@[^@ ]+[.][^@ ]+$');

  static String? error(RegistrationDraft d) {
    if (d.name.trim().length < 2 || d.name.length > 100) {
      return 'Enter the customer\'s full name.';
    }
    if (!_mobile.hasMatch(d.phone.trim())) {
      return 'Enter a valid 10-digit mobile number.';
    }
    if (d.address.trim().isEmpty || d.address.length > 500) {
      return 'Enter the complete address.';
    }
    if (d.area.length > 100) return 'Area can be at most 100 characters.';
    if (d.productId.isEmpty) return 'Choose the milk type.';
    if (d.dailyQuantityMl <= 0 || d.dailyQuantityMl > 100000) {
      return 'Enter the daily milk quantity.';
    }
    if (!['morning', 'evening'].contains(d.schedule)) {
      return 'Choose morning or evening delivery.';
    }
    final date = DateTime.tryParse(d.deliveryStartDate);
    if (!_date.hasMatch(d.deliveryStartDate) || date == null) {
      return 'Choose the delivery start date.';
    }
    if (d.notes.length > 300) return 'Notes can be at most 300 characters.';
    // Needed for the customer's login invite on approval.
    final email = d.email.trim();
    if (email.isEmpty) return 'Enter the customer\'s email address.';
    if (!_email.hasMatch(email) || email.length > 254) {
      return 'Please enter a valid email address.';
    }
    return null;
  }

  /// The new request document. The referring milkman always comes from
  /// the signed-in login, never from the form.
  static Map<String, dynamic> build(
    RegistrationDraft d, {
    required String businessId,
    required String milkmanId,
    required String milkmanName,
    required String authUid,
    required Object timestamp,
  }) {
    final problem = error(d);
    if (problem != null) throw StateError(problem);
    return {
      ...d.toDetails(),
      'businessId': businessId,
      'milkmanId': milkmanId,
      'milkmanName': milkmanName,
      'submittedBy': authUid,
      'status': 'pending',
      'reviewNote': '',
      'customerId': '',
      'createdAt': timestamp,
    };
  }

  /// One fixed customer id per request, so approving twice (double tap,
  /// retry) can never create two customers.
  static String customerIdFor(String registrationId) => 'reg_$registrationId';

  static String statusLabel(String status) => switch (status) {
    'approved' => 'Approved',
    'rejected' => 'Rejected',
    'correction' => 'Correction Required',
    _ => 'Pending Approval',
  };
}
