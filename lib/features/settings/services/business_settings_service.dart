import '../../../core/business/current_business.dart';
import 'package:cloud_firestore/cloud_firestore.dart';


class BusinessSettings {
  final String businessName;
  final String phone;
  final String address;
  final String billNote;

  const BusinessSettings({
    required this.businessName,
    required this.phone,
    required this.address,
    required this.billNote,
  });

  factory BusinessSettings.fromMap(Map<String, dynamic>? d) => BusinessSettings(
    businessName: d?['businessName']?.toString() ?? '',
    phone: d?['phone']?.toString() ?? '',
    address: d?['address']?.toString() ?? '',
    billNote: d?['billNote']?.toString() ?? '',
  );
}

/// Business profile shown on bills: name, phone, address and a note.
class BusinessSettingsService {
  static String get businessId => CurrentBusiness.id;

  DocumentReference<Map<String, dynamic>> get _doc =>
      FirebaseFirestore.instance.collection('businesses').doc(businessId);

  /// Validates and returns the fields to save. Throws [StateError].
  static Map<String, dynamic> buildUpdate({
    required String businessName,
    required String phone,
    required String address,
    required String billNote,
  }) {
    final name = businessName.trim();
    final ph = phone.trim();
    final addr = address.trim();
    final note = billNote.trim();

    if (name.length < 2 || name.length > 80) {
      throw StateError('Business name must be 2 to 80 characters.');
    }

    if (ph.isNotEmpty && !RegExp(r'^[0-9]{10}$').hasMatch(ph)) {
      throw StateError('Enter a valid 10-digit number.');
    }

    if (addr.length > 200) throw StateError('Address is too long.');

    if (note.length > 200) throw StateError('Bill note is too long.');

    return {
      'businessName': name,
      'phone': ph,
      'address': addr,
      'billNote': note,
    };
  }

  Future<BusinessSettings> load() async =>
      BusinessSettings.fromMap((await _doc.get()).data());

  Future<void> save({
    required String businessName,
    required String phone,
    required String address,
    required String billNote,
  }) {
    return _doc.update({
      ...buildUpdate(
        businessName: businessName,
        phone: phone,
        address: address,
        billNote: billNote,
      ),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }
}
