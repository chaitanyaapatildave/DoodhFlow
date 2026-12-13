import '../../../core/business/current_business.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../customers/services/customer_service.dart';
import '../models/catalog_models.dart';

/// Owner management of products (with dated rate history) and milkmen.
/// The Firestore rules re-check every write.
class CatalogService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  static String get businessId => CurrentBusiness.id;

  static const GetOptions _serverOptions = GetOptions(source: Source.server);

  DocumentReference<Map<String, dynamic>> get _business =>
      _db.collection('businesses').doc(businessId);

  CollectionReference<Map<String, dynamic>> get _products =>
      _business.collection('products');

  CollectionReference<Map<String, dynamic>> get _rates =>
      _business.collection('rates');

  CollectionReference<Map<String, dynamic>> get _milkmen =>
      _business.collection('milkmen');

  CollectionReference<Map<String, dynamic>> get _users =>
      _business.collection('users');

  String _requireUid() {
    final uid = FirebaseAuth.instance.currentUser?.uid;

    if (uid == null) throw StateError('Please sign in again.');

    return uid;
  }

  // =====================================
  // PURE HELPERS (unit-tested)
  // =====================================

  /// Product id from its name: "Buffalo Milk" -> "buffalo_milk".
  static String productIdFor(String name) {
    final slug = name
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');

    return slug.length > 40 ? slug.substring(0, 40) : slug;
  }

  /// Rate history document id, e.g. cow_20261205.
  static String rateId(String productId, String effectiveDate) =>
      '${productId}_${effectiveDate.replaceAll('-', '')}';

  /// Next free id in the milkman_N sequence.
  static String nextMilkmanId(Iterable<String> existingIds) {
    var max = 0;

    for (final id in existingIds) {
      final match = RegExp(r'^milkman_(\d+)$').firstMatch(id);

      if (match != null) {
        final n = int.parse(match.group(1)!);
        if (n > max) max = n;
      }
    }

    return 'milkman_${max + 1}';
  }

  /// Returns an error message, or null when the name is valid.
  static String? validateName(String name) {
    final trimmed = name.trim();

    if (trimmed.length < 2) return 'Enter at least 2 characters.';
    if (trimmed.length > 60) return 'Keep it under 60 characters.';

    return null;
  }

  /// Empty is allowed; otherwise a 10-digit Indian mobile number.
  static String? validatePhone(String phone) {
    final trimmed = phone.trim();

    if (trimmed.isEmpty) return null;

    return RegExp(r'^[6-9][0-9]{9}$').hasMatch(trimmed)
        ? null
        : 'Enter a 10-digit mobile number.';
  }

  /// Milkman address: optional, at most 300 characters.
  static String? validateAddress(String address) =>
      address.trim().length > 300
      ? 'Address can be at most 300 characters.'
      : null;

  static String? validateRate(int? ratePaise) {
    if (ratePaise == null || ratePaise <= 0) return 'Enter a valid rate.';
    if (ratePaise > 100000) return 'Rate cannot exceed ₹1000.';

    return null;
  }

  // =====================================
  // PRODUCTS
  // =====================================

  Future<List<ProductModel>> getProducts() async {
    final snapshot = await _products.get(_serverOptions);

    final products = snapshot.docs
        .map((doc) => ProductModel.fromMap(doc.id, doc.data()))
        .toList();

    products.sort((a, b) {
      if (a.isActive != b.isActive) return a.isActive ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

    return products;
  }

  Future<String> addProduct({
    required String name,
    required String unit,
    required int ratePaise,
  }) async {
    final uid = _requireUid();

    final error = validateName(name) ?? validateRate(ratePaise);
    if (error != null) throw StateError(error);

    if (!ProductModel.units.contains(unit)) {
      throw StateError('Choose litre or kg.');
    }

    final id = productIdFor(name);

    if (id.length < 2) throw StateError('Use letters or numbers in the name.');

    final today = CustomerService.todayIST();
    final productRef = _products.doc(id);
    final rateRef = _rates.doc(rateId(id, today));

    await _db.runTransaction((transaction) async {
      final existing = await transaction.get(productRef);

      if (existing.exists) {
        throw StateError('A product with this name already exists.');
      }

      transaction.set(productRef, {
        'businessId': businessId,
        'name': name.trim(),
        'unit': unit,
        'ratePaise': ratePaise,
        'status': 'active',
        'createdBy': uid,
        'createdAt': FieldValue.serverTimestamp(),
      });

      transaction.set(rateRef, _newRate(id, ratePaise, today, uid));
    });

    return id;
  }

  Map<String, dynamic> _newRate(
    String productId,
    int ratePaise,
    String today,
    String uid,
  ) => {
    'businessId': businessId,
    'productId': productId,
    'ratePaise': ratePaise,
    'effectiveDate': today,
    'status': 'active',
    'createdBy': uid,
    'createdAt': FieldValue.serverTimestamp(),
  };

  /// New rate from today. Recorded in rate history; a second change on
  /// the same day corrects today's entry.
  Future<void> changeProductRate({
    required String productId,
    required int ratePaise,
  }) async {
    final uid = _requireUid();

    final error = validateRate(ratePaise);
    if (error != null) throw StateError(error);

    final today = CustomerService.todayIST();
    final productRef = _products.doc(productId);
    final rateRef = _rates.doc(rateId(productId, today));

    await _db.runTransaction((transaction) async {
      final product = await transaction.get(productRef);
      final rate = await transaction.get(rateRef);

      if (!product.exists) throw StateError('Product not found.');

      if (product.data()?['ratePaise'] == ratePaise) {
        throw StateError('That is already the current rate.');
      }

      transaction.update(productRef, {
        'ratePaise': ratePaise,
        'updatedAt': FieldValue.serverTimestamp(),
      });

      if (rate.exists) {
        transaction.update(rateRef, {
          'ratePaise': ratePaise,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      } else {
        transaction.set(rateRef, _newRate(productId, ratePaise, today, uid));
      }
    });
  }

  Future<void> updateProduct({
    required String productId,
    String? name,
    bool? active,
  }) async {
    _requireUid();

    if (name != null) {
      final error = validateName(name);
      if (error != null) throw StateError(error);
    }

    await _products.doc(productId).update({
      if (name != null) 'name': name.trim(),
      if (active != null) 'status': active ? 'active' : 'inactive',
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  // =====================================
  // MILKMEN
  // =====================================

  Future<List<MilkmanModel>> getMilkmen() async {
    final results = await Future.wait([
      _milkmen.get(_serverOptions),
      _business
          .collection('customers')
          .where('status', isEqualTo: 'active')
          .get(_serverOptions),
    ]);

    final counts = <String, int>{};

    for (final doc in results[1].docs) {
      final id = doc.data()['milkmanId']?.toString();
      if (id != null) counts[id] = (counts[id] ?? 0) + 1;
    }

    final milkmen = results[0].docs
        .map(
          (doc) => MilkmanModel.fromMap(
            doc.id,
            doc.data(),
            activeCustomers: counts[doc.id] ?? 0,
          ),
        )
        .toList();

    milkmen.sort((a, b) {
      if (a.isActive != b.isActive) return a.isActive ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

    return milkmen;
  }

  /// Adds a milkman and the matching (not yet linked) user record, so a
  /// login can later be attached with demo-database/link-users.cjs.
  Future<String> addMilkman({
    required String name,
    String phone = '',
    String address = '',
  }) async {
    final uid = _requireUid();

    final error =
        validateName(name) ?? validatePhone(phone) ?? validateAddress(address);
    if (error != null) throw StateError(error);

    final existing = await _milkmen.get(_serverOptions);
    final id = nextMilkmanId(existing.docs.map((d) => d.id));

    final milkmanRef = _milkmen.doc(id);
    final userRef = _users.doc(id);

    await _db.runTransaction((transaction) async {
      final current = await transaction.get(milkmanRef);

      if (current.exists) {
        throw StateError('Please try again.');
      }

      transaction.set(milkmanRef, {
        'businessId': businessId,
        'name': name.trim(),
        'phone': phone.trim(),
        if (address.trim().isNotEmpty) 'address': address.trim(),
        'status': 'active',
        'createdBy': uid,
        'createdAt': FieldValue.serverTimestamp(),
      });

      transaction.set(userRef, {
        'businessId': businessId,
        'isDemo': true,
        'role': 'milkman',
        'name': name.trim(),
        'status': 'active',
        'authLinked': false,
        'createdAt': FieldValue.serverTimestamp(),
      });
    });

    return id;
  }

  Future<void> updateMilkman({
    required MilkmanModel milkman,
    String? name,
    String? phone,
    String? address,
    bool? active,
    bool remove = false,
  }) async {
    _requireUid();

    if (address != null) {
      final error = validateAddress(address);
      if (error != null) throw StateError(error);
    }

    if (remove && milkman.activeCustomers > 0) {
      throw StateError(
        'Move this milkman\'s ${milkman.activeCustomers} customers '
        'to someone else first.',
      );
    }

    // Removing never deletes: the milkman is archived (kept with its
    // delivery history, hidden from lists) and its login stops working.
    final status = remove
        ? 'archived'
        : active == null
        ? null
        : (active ? 'active' : 'inactive');

    if (name != null) {
      final error = validateName(name);
      if (error != null) throw StateError(error);
    }

    if (phone != null) {
      final error = validatePhone(phone);
      if (error != null) throw StateError(error);
    }

    if (active == false && milkman.activeCustomers > 0) {
      throw StateError(
        'Move this milkman\'s ${milkman.activeCustomers} customers '
        'to someone else first.',
      );
    }

    final milkmanRef = _milkmen.doc(milkman.id);
    final userRef = _users.doc(milkman.id);

    await _db.runTransaction((transaction) async {
      final user = await transaction.get(userRef);

      transaction.update(milkmanRef, {
        if (name != null) 'name': name.trim(),
        if (phone != null) 'phone': phone.trim(),
        if (address != null) 'address': address.trim(),
        'status': ?status,
        'updatedAt': FieldValue.serverTimestamp(),
      });

      // Keep the login record in step: an inactive milkman cannot sign in.
      if (user.exists && (name != null || status != null)) {
        transaction.update(userRef, {
          if (name != null) 'name': name.trim(),
          'status': ?status,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    });
  }
}
