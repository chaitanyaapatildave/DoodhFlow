import '../../../core/business/current_business.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../../customers/models/customer_model.dart';
import '../../deliveries/services/delivery_service.dart';
import '../../extra_orders/services/extra_order_service.dart';
import '../../holidays/services/holiday_service.dart';
import '../../notifications/services/notification_service.dart';
import '../models/customer_request_model.dart';

/// Customer requests (pause, extra milk, message) and the owner's answer.
/// Security rules: a customer creates only their own pending requests and
/// may cancel them; only the owner approves or declines.
class CustomerRequestService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  static String get businessId => CurrentBusiness.id;

  CollectionReference<Map<String, dynamic>> get _requests =>
      _db.collection('businesses').doc(businessId).collection('requests');

  // =====================================
  // PURE HELPERS (unit-tested)
  // =====================================

  /// Validates a new request and returns the document to write.
  static Map<String, dynamic> buildRequestData({
    required String customerId,
    required String type,
    required DateTime today,
    DateTime? startDate,
    DateTime? endDate,
    int quantityMl = 0,
    String message = '',
  }) {
    final todayStr = DeliveryService.formatDate(today);
    final text = message.trim();

    if (!CustomerRequestModel.types.contains(type)) {
      throw StateError('Unknown request type.');
    }

    if (text.length > CustomerRequestModel.maxMessageLength) {
      throw StateError('Message is too long.');
    }

    var start = '';
    var end = '';
    var quantity = 0;

    if (type == CustomerRequestModel.holiday ||
        type == CustomerRequestModel.extraMilk) {
      if (startDate == null) throw StateError('Choose a date.');

      start = DeliveryService.formatDate(startDate);
      end = type == CustomerRequestModel.holiday && endDate != null
          ? DeliveryService.formatDate(endDate)
          : start;

      // Today's milk may already be out, so requests start tomorrow.
      if (start.compareTo(todayStr) <= 0) {
        throw StateError('Requests must be for tomorrow or later.');
      }

      if (end.compareTo(start) < 0) {
        throw StateError('End date is before start date.');
      }

      final days = DateTime.utc(endDate?.year ?? startDate.year,
                  endDate?.month ?? startDate.month,
                  endDate?.day ?? startDate.day)
              .difference(DateTime.utc(
                  startDate.year, startDate.month, startDate.day))
              .inDays +
          1;

      if (type == CustomerRequestModel.holiday && days > 31) {
        throw StateError('A pause can be at most 31 days.');
      }
    }

    if (type == CustomerRequestModel.extraMilk) {
      if (quantityMl <= 0 || quantityMl > 20000) {
        throw StateError('Extra milk must be between 0 and 20 L.');
      }
      quantity = quantityMl;
    }

    if (type == CustomerRequestModel.other && text.isEmpty) {
      throw StateError('Write a message.');
    }

    return {
      'businessId': businessId,
      'customerId': customerId,
      'type': type,
      'startDate': start,
      'endDate': end,
      'quantityMl': quantity,
      'message': text,
      'status': 'pending',
      'ownerNote': '',
    };
  }

  // =====================================
  // CUSTOMER
  // =====================================

  Future<void> createRequest({
    required String customerId,
    required String type,
    DateTime? startDate,
    DateTime? endDate,
    int quantityMl = 0,
    String message = '',
  }) {
    final data = buildRequestData(
      customerId: customerId,
      type: type,
      today: DateTime.now(),
      startDate: startDate,
      endDate: endDate,
      quantityMl: quantityMl,
      message: message,
    );

    return _requests.add({
      ...data,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<List<CustomerRequestModel>> getCustomerRequests(
    String customerId,
  ) async {
    final snap = await _requests
        .where('customerId', isEqualTo: customerId)
        .get();

    return _sorted(snap);
  }

  Future<void> cancelRequest(String requestId) {
    return _requests.doc(requestId).update({
      'status': 'cancelled',
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  // =====================================
  // OWNER
  // =====================================

  Future<List<CustomerRequestModel>> getPendingRequests() async {
    final snap = await _requests.where('status', isEqualTo: 'pending').get();

    return _sorted(snap);
  }

  /// Creates the holiday / extra order (if any), then marks it approved.
  Future<void> approve(
    CustomerRequestModel request,
    CustomerModel customer,
  ) async {
    if (!request.isPending) throw StateError('Already answered.');

    switch (request.type) {
      case CustomerRequestModel.holiday:
        await HolidayService().addHoliday(
          customerId: request.customerId,
          startDate: DateTime.parse(request.startDate),
          endDate: DateTime.parse(request.endDate),
          reason: 'Customer request',
        );
      case CustomerRequestModel.extraMilk:
        final extra = ExtraOrderService();
        final products = await extra.getProducts();
        final product = products.firstWhere(
          (p) => p['id'] == customer.productId,
          orElse: () => throw StateError('Product not found.'),
        );
        await extra.addExtraOrder(
          customerId: request.customerId,
          productId: customer.productId,
          deliveryDate: DateTime.parse(request.startDate),
          quantity: request.quantityMl,
          expectedRatePaise: (product['ratePaise'] as num).toInt(),
        );
    }

    await _answer(request.id, 'approved', '');

    await NotificationService().send(
      customerId: request.customerId,
      type: AppNotification.requestApproved,
      args: {'summary': request.summary},
    );
  }

  Future<void> decline(CustomerRequestModel request, String note) async {
    await _answer(request.id, 'rejected', note.trim());

    await NotificationService().send(
      customerId: request.customerId,
      type: AppNotification.requestDeclined,
      args: {'summary': request.summary, 'note': note.trim()},
    );
  }

  Future<void> _answer(String id, String status, String note) {
    if (note.length > CustomerRequestModel.maxMessageLength) {
      throw StateError('Note is too long.');
    }

    return _requests.doc(id).update({
      'status': status,
      'ownerNote': note,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  List<CustomerRequestModel> _sorted(
    QuerySnapshot<Map<String, dynamic>> snap,
  ) {
    final list = snap.docs
        .map((d) => CustomerRequestModel.fromMap(d.id, d.data()))
        .toList();

    list.sort((a, b) => (b.createdAt ?? DateTime(2100))
        .compareTo(a.createdAt ?? DateTime(2100)));

    return list;
  }
}
