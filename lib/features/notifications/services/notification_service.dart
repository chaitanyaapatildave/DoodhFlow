import '../../../core/business/current_business.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../../../core/l10n/app_language.dart';
import '../../billing/services/invoice_pdf_service.dart';

class AppNotification {
  static const String invoice = 'invoice';
  static const String payment = 'payment';
  static const String requestApproved = 'request_approved';
  static const String requestDeclined = 'request_declined';

  static const List<String> types = [
    invoice,
    payment,
    requestApproved,
    requestDeclined,
  ];

  final String id;
  final String type;
  final Map<String, String> args;
  final bool read;
  final DateTime? createdAt;

  const AppNotification({
    required this.id,
    required this.type,
    required this.args,
    required this.read,
    this.createdAt,
  });

  /// Text in the current language. Stored as type + values so each
  /// customer sees it in their own language.
  String get text {
    final a = {
      ...args,
      if (args['period'] != null)
        'period': InvoicePdfService.periodLabel(args['period']!),
    };

    return switch (type) {
      invoice => tr('Your bill for {period} is ready: {amount}.', a),
      payment => tr('Payment of {amount} received. Thank you!', a),
      requestApproved => tr('Your request was approved: {summary}', a),
      requestDeclined => (args['note'] ?? '').isEmpty
          ? tr('Your request was declined: {summary}', a)
          : tr('Your request was declined: {summary}. Note: {note}', a),
      _ => type,
    };
  }

  factory AppNotification.fromMap(String id, Map<String, dynamic> d) {
    final raw = d['args'];
    final created = d['createdAt'];

    return AppNotification(
      id: id,
      type: d['type']?.toString() ?? '',
      args: raw is Map
          ? raw.map((k, v) => MapEntry(k.toString(), v.toString()))
          : const {},
      read: d['read'] == true,
      createdAt: created is Timestamp ? created.toDate() : null,
    );
  }
}

/// In-app messages to customers. The owner's app writes them when it
/// creates a bill, records a payment or answers a request.
class NotificationService {
  static String get businessId => CurrentBusiness.id;

  CollectionReference<Map<String, dynamic>> get _col => FirebaseFirestore
      .instance
      .collection('businesses')
      .doc(businessId)
      .collection('notifications');

  /// Best effort: a failed notification never fails the main action.
  Future<void> send({
    required String customerId,
    required String type,
    Map<String, String> args = const {},
  }) async {
    try {
      await _col.add({
        'businessId': businessId,
        'customerId': customerId,
        'type': type,
        'args': args,
        'read': false,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      debugPrint('Notification not sent: $e');
    }
  }

  Future<List<AppNotification>> getForCustomer(String customerId) async {
    final snap = await _col.where('customerId', isEqualTo: customerId).get();

    final list = snap.docs
        .map((d) => AppNotification.fromMap(d.id, d.data()))
        .toList()
      ..sort((a, b) => (b.createdAt ?? DateTime(2100))
          .compareTo(a.createdAt ?? DateTime(2100)));

    return list;
  }

  Future<void> markRead(List<AppNotification> items) async {
    final batch = FirebaseFirestore.instance.batch();
    var any = false;

    for (final n in items.where((n) => !n.read)) {
      batch.update(_col.doc(n.id), {'read': true});
      any = true;
    }

    if (any) await batch.commit();
  }
}
