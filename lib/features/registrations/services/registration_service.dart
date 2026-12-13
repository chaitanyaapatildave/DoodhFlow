import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../../core/business/current_business.dart';
import '../../customers/services/customer_service.dart';
import 'registration_rules.dart';

/// A customer registration request as stored in Firestore.
class Registration {
  final String id;
  final RegistrationDraft draft;
  final String milkmanId;
  final String milkmanName;
  final String status;
  final String reviewNote;
  final String customerId;
  final DateTime? createdAt;

  /// Saved on this phone, not yet confirmed by the server.
  final bool pendingSync;

  const Registration({
    required this.id,
    required this.draft,
    required this.milkmanId,
    required this.milkmanName,
    required this.status,
    required this.reviewNote,
    required this.customerId,
    this.createdAt,
    this.pendingSync = false,
  });

  bool get isPending => status == 'pending';

  factory Registration.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? const {};
    final created = d['createdAt'];
    return Registration(
      id: doc.id,
      draft: RegistrationDraft.fromMap(d),
      milkmanId: d['milkmanId']?.toString() ?? '',
      milkmanName: d['milkmanName']?.toString() ?? '',
      status: d['status']?.toString() ?? 'pending',
      reviewNote: d['reviewNote']?.toString() ?? '',
      customerId: d['customerId']?.toString() ?? '',
      createdAt: created is Timestamp ? created.toDate() : null,
      pendingSync: doc.metadata.hasPendingWrites,
    );
  }
}

/// Milkman-submitted customers and the owner's approval of them.
/// A request is not a customer: it is on no route, bill or list until
/// the owner approves it, which creates customers/reg_{id} exactly once.
class RegistrationService {
  RegistrationService({FirebaseFirestore? db, FirebaseAuth? auth})
    : _db = db ?? FirebaseFirestore.instance,
      _auth = auth ?? FirebaseAuth.instance;

  final FirebaseFirestore _db;
  final FirebaseAuth _auth;

  String get _businessId => CurrentBusiness.id;

  CollectionReference<Map<String, dynamic>> get _requests => _db
      .collection('businesses')
      .doc(_businessId)
      .collection('customerRegistrations');

  List<Registration> _sorted(QuerySnapshot<Map<String, dynamic>> snap) {
    final list = snap.docs.map(Registration.fromDoc).toList();
    list.sort((a, b) {
      if (a.isPending != b.isPending) return a.isPending ? -1 : 1;
      final at = a.createdAt ?? DateTime.now();
      final bt = b.createdAt ?? DateTime.now();
      return bt.compareTo(at);
    });
    return list;
  }

  /// Active milk types as (id, name, unit, ratePaise). Falls back to the
  /// phone's cache when offline, so a milkman can still fill the form.
  Future<List<(String, String, String, int)>> products() async {
    final snap = await _db
        .collection('businesses')
        .doc(_businessId)
        .collection('products')
        .get();
    return snap.docs
        .where((d) => d.data()['status']?.toString() != 'inactive')
        .map((d) {
          final rate = d.data()['ratePaise'];
          return (
            d.id,
            d.data()['name']?.toString() ?? d.id,
            d.data()['unit']?.toString() ?? 'litre',
            rate is num ? rate.toInt() : 0,
          );
        })
        .toList();
  }

  /// The milkman's own requests, live, including ones still on the phone.
  Stream<List<Registration>> watchMine(String milkmanId) => _requests
      .where('milkmanId', isEqualTo: milkmanId)
      .snapshots(includeMetadataChanges: true)
      .map(_sorted);

  /// All requests of the dairy, for the owner.
  Stream<List<Registration>> watchAll() => _requests.snapshots().map(_sorted);

  /// Submits a new customer for owner approval. The referring milkman is
  /// the signed-in one; their name is read from their own record.
  /// Returns true when the server confirmed it, false when it is saved
  /// on the phone and will be sent once back online.
  Future<bool> submit(RegistrationDraft draft, {required String milkmanId}) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) throw StateError('Please sign in again.');

    final milkman = await _db
        .collection('businesses')
        .doc(_businessId)
        .collection('milkmen')
        .doc(milkmanId)
        .get();
    final name = milkman.data()?['name']?.toString() ?? '';

    // A fixed id per submission: a retry rewrites the same request.
    final ref = _requests.doc();
    final data = RegistrationRules.build(
      draft,
      businessId: _businessId,
      milkmanId: milkmanId,
      milkmanName: name,
      authUid: uid,
      timestamp: FieldValue.serverTimestamp(),
    );
    return _confirmed(ref.set(data));
  }

  /// Sends a request back to the owner after the requested correction.
  Future<bool> resubmit(String id, RegistrationDraft draft) {
    final problem = RegistrationRules.error(draft);
    if (problem != null) throw StateError(problem);
    return _confirmed(
      _requests.doc(id).update({
        ...draft.toDetails(),
        'status': 'pending',
        'updatedAt': FieldValue.serverTimestamp(),
      }),
    );
  }

  /// Offline, Firestore keeps the write on the phone and its future only
  /// completes once the server has it.
  Future<bool> _confirmed(Future<void> write) async {
    try {
      await write.timeout(const Duration(seconds: 8));
      return true;
    } on TimeoutException {
      unawaited(write.catchError((_) {}));
      return false;
    }
  }

  /// Owner approves: the customer (with the owner-confirmed rate and any
  /// corrected details) and the request's new status are written in one
  /// batch. Approving again is refused by the rules, so a double tap or a
  /// retry cannot create a second customer.
  Future<String> approve(
    Registration request, {
    required RegistrationDraft details,
    required int ratePaise,
    required String language,
  }) async {
    final problem = RegistrationRules.error(details);
    if (problem != null) throw StateError(problem);
    if (ratePaise <= 0 || ratePaise > 100000) {
      throw StateError('Confirm the milk rate.');
    }
    if (!request.isPending) {
      throw StateError('This request was already reviewed.');
    }

    final customerId = RegistrationRules.customerIdFor(request.id);
    final business = _db.collection('businesses').doc(_businessId);
    final customerRef = business.collection('customers').doc(customerId);

    final today = CustomerService.todayIST();
    final start = details.deliveryStartDate;
    final effectiveDate = start.compareTo(today) > 0 ? start : today;

    final batch = _db.batch()
      ..set(customerRef, {
        'name': details.name.trim(),
        'phone': details.phone.trim(),
        'address': details.address.trim(),
        'area': details.area.trim(),
        'productId': details.productId,
        // The referring milkman is kept and delivers to the customer.
        'milkmanId': request.milkmanId,
        'status': 'active',
        'language': language,
        'deliveryStartDate': start,
        'dailyQuantityMl': details.dailyQuantityMl,
        'ratePaise': ratePaise,
        'businessId': _businessId,
        'createdAt': FieldValue.serverTimestamp(),
      })
      ..set(
        customerRef.collection('rateHistory').doc(effectiveDate),
        CustomerService().buildRateHistory(
          customerId: customerId,
          productId: details.productId,
          milkmanId: request.milkmanId,
          dailyQuantityMl: details.dailyQuantityMl,
          ratePaise: ratePaise,
          effectiveDate: effectiveDate,
          source: 'customer_registration',
        ),
      )
      ..update(_requests.doc(request.id), {
        'status': 'approved',
        'customerId': customerId,
        'reviewedAt': FieldValue.serverTimestamp(),
      });

    await batch.commit();
    return customerId;
  }

  /// Owner rejects, or sends it back to the milkman for a correction.
  Future<void> decline(
    Registration request, {
    required bool correction,
    required String reason,
  }) async {
    if (reason.trim().length < 2) throw StateError('Enter a reason.');
    await _requests.doc(request.id).update({
      'status': correction ? 'correction' : 'rejected',
      'reviewNote': reason.trim(),
      'reviewedAt': FieldValue.serverTimestamp(),
    });
  }
}
