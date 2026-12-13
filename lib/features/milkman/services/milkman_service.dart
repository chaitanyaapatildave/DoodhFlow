import '../../../core/business/current_business.dart';
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../../customers/models/customer_model.dart';
import '../../deliveries/models/delivery_model.dart';
import '../../deliveries/services/delivery_service.dart';
import '../../holidays/models/holiday_model.dart';
import '../../routes/services/route_order_service.dart';

/// What the milkman should do for one customer today.
enum StopStatus {
  /// Not marked yet.
  toDeliver,

  /// Marked delivered.
  delivered,

  /// Marked, then undone (0 ml) - nothing delivered.
  skipped,

  /// Customer is on an approved holiday.
  holiday,
}

class RouteStop {
  final CustomerModel customer;
  final StopStatus status;
  final DeliveryModel? delivery;

  /// Saved on this phone but not yet confirmed by the server.
  final bool pendingSync;

  const RouteStop({
    required this.customer,
    required this.status,
    this.delivery,
    this.pendingSync = false,
  });
}

class RouteSummary {
  final List<RouteStop> stops;

  /// True when the data came from the phone's cache (no connection).
  final bool fromCache;

  /// Active customers whose delivery starts after today (e.g. just
  /// approved), earliest first. Shown only; nothing to deliver yet.
  final List<CustomerModel> upcoming;

  const RouteSummary(
    this.stops, {
    this.fromCache = false,
    this.upcoming = const [],
  });

  int count(StopStatus status) => stops.where((s) => s.status == status).length;

  int get pendingSyncCount => stops.where((s) => s.pendingSync).length;

  int get deliveredMl => stops
      .where((s) => s.status == StopStatus.delivered)
      .fold(0, (total, s) => total + (s.delivery?.deliveredQuantityMl ?? 0));

  /// Litres still to be delivered on this route today.
  int get remainingMl => stops
      .where((s) => s.status == StopStatus.toDeliver)
      .fold(0, (total, s) => total + s.customer.dailyQuantityMl);
}

/// Outcome of a milkman action.
enum SaveResult {
  /// Confirmed by the server.
  saved,

  /// Stored on the phone; Firestore uploads it when back online.
  queuedOffline,
}

/// The milkman's daily route. Works offline: reads fall back to the
/// phone's Firestore cache and writes are queued until the connection
/// returns. Security rules still check every write when it syncs.
class MilkmanService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  static String get businessId => CurrentBusiness.id;

  /// How long to wait for the server before treating a write as queued.
  static const Duration onlineWait = Duration(seconds: 4);

  DocumentReference<Map<String, dynamic>> get _business =>
      _db.collection('businesses').doc(businessId);

  // =====================================
  // PURE HELPERS (unit-tested)
  // =====================================

  /// Builds today's route: active customers who have started delivery,
  /// in the owner's stop order (others after, by area then name), with
  /// their status for [today].
  static RouteSummary buildRoute({
    required List<CustomerModel> customers,
    required List<DeliveryModel> deliveries,
    required Map<String, List<HolidayModel>> holidaysByCustomer,
    required DateTime today,
    Set<String> pendingCustomerIds = const {},
    bool fromCache = false,
    List<String> routeOrder = const [],
  }) {
    final day = DateTime(today.year, today.month, today.day);
    final dateString = DeliveryService.formatDate(day);

    final byCustomer = {
      for (final d in deliveries)
        if (d.date == dateString) d.customerId: d,
    };

    final stops = <RouteStop>[];
    final upcoming = <CustomerModel>[];

    for (final customer in customers) {
      if (!customer.isActive) continue;

      final start = DateTime.tryParse(customer.deliveryStartDate);

      if (start == null) continue;
      if (DateTime(start.year, start.month, start.day).isAfter(day)) {
        upcoming.add(customer);
        continue;
      }

      final delivery = byCustomer[customer.id];

      final onHoliday = (holidaysByCustomer[customer.id] ?? const [])
          .any((h) => h.coversDate(day));

      final StopStatus status;

      if (delivery?.isDelivered == true) {
        status = StopStatus.delivered;
      } else if (onHoliday) {
        status = StopStatus.holiday;
      } else if (delivery != null) {
        status = StopStatus.skipped;
      } else {
        status = StopStatus.toDeliver;
      }

      stops.add(
        RouteStop(
          customer: customer,
          status: status,
          delivery: delivery,
          pendingSync: pendingCustomerIds.contains(customer.id),
        ),
      );
    }

    final ordered = RouteOrderService.applyOrder(
      [for (final s in stops) s.customer],
      routeOrder,
    );
    final byId = {for (final s in stops) s.customer.id: s};

    upcoming.sort(
      (a, b) => a.deliveryStartDate.compareTo(b.deliveryStartDate),
    );

    return RouteSummary(
      [for (final c in ordered) byId[c.id]!],
      fromCache: fromCache,
      upcoming: upcoming,
    );
  }

  /// The delivery record for [customer] on [date], matching what the
  /// security rules require for a new delivery.
  static Map<String, dynamic> buildDeliveryData(
    CustomerModel customer,
    DateTime date,
  ) {
    if (!customer.isActive) {
      throw StateError('Customer is inactive.');
    }

    final dateString = DeliveryService.formatDate(date);

    if (customer.deliveryStartDate.compareTo(dateString) > 0) {
      throw StateError('Delivery has not started for this customer.');
    }

    if (customer.dailyQuantityMl <= 0 ||
        customer.dailyQuantityMl > 100000 ||
        customer.ratePaise <= 0 ||
        customer.ratePaise > 100000) {
      throw StateError('Customer quantity or rate is invalid.');
    }

    return {
      'customerId': customer.id,
      'milkmanId': customer.milkmanId,
      'productId': customer.productId,
      'date': dateString,
      'scheduledQuantityMl': customer.dailyQuantityMl,
      'deliveredQuantityMl': customer.dailyQuantityMl,
      'ratePaise': customer.ratePaise,
      'status': 'delivered',
      'createdAt': FieldValue.serverTimestamp(),
    };
  }

  // =====================================
  // LIVE ROUTE (works offline)
  // =====================================

  /// Customers and holidays come from the server when online, otherwise
  /// from the phone's cache. Today's deliveries are watched live, so the
  /// route updates as soon as queued changes reach the server.
  Stream<RouteSummary> watchTodayRoute(String milkmanId) async* {
    final today = DateTime.now();

    // Default get() uses the server and falls back to the cache offline.
    final customerSnap = await _business
        .collection('customers')
        .where('milkmanId', isEqualTo: milkmanId)
        .get();

    final customers = customerSnap.docs
        .map((doc) => CustomerModel.fromMap(doc.id, doc.data()))
        .toList();

    final active = customers.where((c) => c.isActive).toList();

    final holidaySnaps = await Future.wait(
      active.map(
        (c) => _business
            .collection('holidays')
            .where('customerId', isEqualTo: c.id)
            .get(),
      ),
    );

    final holidaysByCustomer = {
      for (var i = 0; i < active.length; i++)
        active[i].id: holidaySnaps[i].docs
            .map((doc) => HolidayModel.fromMap(doc.id, doc.data()))
            .toList(),
    };

    final routeOrder = await RouteOrderService().getOrder(milkmanId);

    final deliveries = _business
        .collection('deliveries')
        .where('milkmanId', isEqualTo: milkmanId)
        .where('date', isEqualTo: DeliveryService.formatDate(today))
        .snapshots(includeMetadataChanges: true);

    await for (final snap in deliveries) {
      yield buildRoute(
        customers: customers,
        deliveries: snap.docs
            .map((doc) => DeliveryModel.fromMap(doc.id, doc.data()))
            .toList(),
        holidaysByCustomer: holidaysByCustomer,
        today: today,
        pendingCustomerIds: {
          for (final doc in snap.docs)
            if (doc.metadata.hasPendingWrites)
              doc.data()['customerId']?.toString() ?? '',
        },
        routeOrder: routeOrder,
        fromCache: customerSnap.metadata.isFromCache ||
            snap.metadata.isFromCache,
      );
    }
  }

  // =====================================
  // OFFLINE-SAFE WRITES
  // =====================================

  /// Waits briefly for the server. If it does not answer, the write is
  /// already stored on the phone and syncs later. A rejection after
  /// syncing is reported through [onSyncError].
  Future<SaveResult> _write(
    Future<void> write,
    void Function(Object error)? onSyncError,
  ) async {
    final tracked = write.catchError((Object e) {
      onSyncError?.call(e);
      throw e;
    });

    try {
      await tracked.timeout(onlineWait);
      return SaveResult.saved;
    } on TimeoutException {
      // Keep listening so a later rejection is still reported.
      unawaited(tracked.catchError((_) {}));
      return SaveResult.queuedOffline;
    }
  }

  /// Marks today's delivery. Use only for a stop that shows "to deliver".
  Future<SaveResult> markDelivered(
    RouteStop stop, {
    void Function(Object error)? onSyncError,
  }) {
    if (stop.status != StopStatus.toDeliver) {
      throw StateError('This delivery is already recorded.');
    }

    final today = DateTime.now();
    final data = buildDeliveryData(stop.customer, today);

    final ref = _business
        .collection('deliveries')
        .doc(DeliveryService.deliveryId(stop.customer.id, today));

    return _write(ref.set(data), onSyncError);
  }

  /// Changes today's delivered quantity; 0 undoes the delivery.
  Future<SaveResult> setQuantity(
    RouteStop stop,
    int quantityMl, {
    void Function(Object error)? onSyncError,
  }) {
    if (stop.delivery == null) {
      throw StateError('Mark the delivery first.');
    }

    if (quantityMl < 0 || quantityMl > 100000) {
      throw StateError('Invalid delivery quantity.');
    }

    final ref = _business.collection('deliveries').doc(stop.delivery!.id);

    return _write(
      ref.update({
        'deliveredQuantityMl': quantityMl,
        'status': quantityMl == 0 ? 'pending' : 'delivered',
        'updatedAt': FieldValue.serverTimestamp(),
      }),
      onSyncError,
    );
  }
}
