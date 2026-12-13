import '../../../core/business/current_business.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/dashboard_summary.dart';

/// Counts and sums for the owner dashboard, computed by Firestore.
class DashboardTotals {
  final int customers;
  final int activeCustomers;
  final int archivedCustomers;
  final int milkmen;
  final int deliveries;
  final int deliveredMl;
  final int archivedDeliveries;
  final int archivedDeliveredMl;
  final int invoices;
  final int billedPaise;
  final int paidPaise;
  final int outstandingPaise;

  const DashboardTotals({
    required this.customers,
    required this.activeCustomers,
    required this.archivedCustomers,
    required this.milkmen,
    required this.deliveries,
    required this.deliveredMl,
    required this.archivedDeliveries,
    required this.archivedDeliveredMl,
    required this.invoices,
    required this.billedPaise,
    required this.paidPaise,
    required this.outstandingPaise,
  });

  /// Archived customers (and their kept deliveries) are not counted.
  DashboardSummary toSummary(String businessName) => DashboardSummary(
    businessName: businessName,
    totalCustomers: customers - archivedCustomers,
    activeCustomers: activeCustomers,
    totalMilkmen: milkmen,
    totalDeliveries: deliveries - archivedDeliveries,
    totalInvoices: invoices,
    totalBilledPaise: billedPaise,
    totalPaidPaise: paidPaise,
    outstandingPaise: outstandingPaise,
    deliveredQuantityMl: deliveredMl - archivedDeliveredMl,
  );
}

class OwnerDashboardService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  static String get businessId => CurrentBusiness.id;

  static const GetOptions _serverOptions = GetOptions(source: Source.server);

  /// Firestore allows at most 30 values in one whereIn filter.
  static List<List<String>> chunks(List<String> ids, [int size = 30]) => [
    for (var i = 0; i < ids.length; i += size)
      ids.sublist(i, i + size > ids.length ? ids.length : i + size),
  ];

  /// A missing Firestore index (the sums need composite indexes in the
  /// live project). Only this falls back; other errors are shown.
  static bool needsFallback(Object error) =>
      error is FirebaseException && error.code == 'failed-precondition';

  Future<DashboardSummary> getDashboardSummary() async {
    try {
      return await _serverTotals();
    } catch (e) {
      if (!needsFallback(e)) rethrow;
      return _downloadedTotals();
    }
  }

  /// The previous way: download everything and add it up on the phone.
  /// Slower, but needs no index.
  Future<DashboardSummary> _downloadedTotals() async {
    final business = _db.collection('businesses').doc(businessId);
    final businessDoc = await business.get(_serverOptions);
    if (!businessDoc.exists) {
      throw StateError('Business not found');
    }

    final snapshots = await Future.wait([
      business.collection('customers').get(_serverOptions),
      business.collection('milkmen').get(_serverOptions),
      business.collection('deliveries').get(_serverOptions),
      business.collection('invoices').get(_serverOptions),
    ]);
    final customers = snapshots[0].docs;
    final archived = {
      for (final d in customers)
        if (d.data()['status'] == 'archived') d.id,
    };
    var archivedDeliveries = 0;
    var deliveredMl = 0;
    var archivedDeliveredMl = 0;
    for (final d in snapshots[2].docs) {
      final data = d.data();
      final isArchived = archived.contains(data['customerId']);
      if (isArchived) archivedDeliveries++;
      if (data['status'] == 'delivered') {
        final ml = _toInt(data['deliveredQuantityMl']);
        deliveredMl += ml;
        if (isArchived) archivedDeliveredMl += ml;
      }
    }
    var billed = 0, paid = 0, outstanding = 0;
    for (final i in snapshots[3].docs) {
      billed += _toInt(i.data()['totalPaise']);
      paid += _toInt(i.data()['paidPaise']);
      outstanding += _toInt(i.data()['outstandingPaise']);
    }

    return DashboardTotals(
      customers: customers.length,
      activeCustomers:
          customers.where((d) => d.data()['status'] == 'active').length,
      archivedCustomers: archived.length,
      milkmen: snapshots[1].docs.length,
      deliveries: snapshots[2].docs.length,
      deliveredMl: deliveredMl,
      archivedDeliveries: archivedDeliveries,
      archivedDeliveredMl: archivedDeliveredMl,
      invoices: snapshots[3].docs.length,
      billedPaise: billed,
      paidPaise: paid,
      outstandingPaise: outstanding,
    ).toSummary(
      businessDoc.data()?['businessName']?.toString() ?? 'DoodhFlow',
    );
  }

  static int _toInt(dynamic value) => value is num ? value.toInt() : 0;

  /// The totals are counted and summed by Firestore, so the phone no
  /// longer downloads every delivery and invoice (this grew without limit
  /// and made the dashboard slower every day).
  Future<DashboardSummary> _serverTotals() async {
    final business = _db.collection('businesses').doc(businessId);
    final customers = business.collection('customers');
    final deliveries = business.collection('deliveries');
    final delivered = deliveries.where('status', isEqualTo: 'delivered');

    final results = await Future.wait<Object>([
      business.get(_serverOptions),
      customers.count().get(),
      customers.where('status', isEqualTo: 'active').count().get(),
      // Archived customers are few; only their ids are fetched.
      customers.where('status', isEqualTo: 'archived').get(_serverOptions),
      business.collection('milkmen').count().get(),
      deliveries.count().get(),
      delivered.aggregate(sum('deliveredQuantityMl')).get(),
      business
          .collection('invoices')
          .aggregate(
            count(),
            sum('totalPaise'),
            sum('paidPaise'),
            sum('outstandingPaise'),
          )
          .get(),
    ]);

    final businessDoc = results[0] as DocumentSnapshot<Map<String, dynamic>>;
    if (!businessDoc.exists) {
      throw StateError('Business not found');
    }

    final archivedIds = [
      for (final d in (results[3] as QuerySnapshot<Map<String, dynamic>>).docs)
        d.id,
    ];

    var archivedDeliveries = 0;
    var archivedDeliveredMl = 0;
    for (final group in chunks(archivedIds)) {
      final both = await Future.wait([
        deliveries.where('customerId', whereIn: group).count().get(),
        delivered
            .where('customerId', whereIn: group)
            .aggregate(sum('deliveredQuantityMl'))
            .get(),
      ]);
      archivedDeliveries += both[0].count ?? 0;
      archivedDeliveredMl += _sum(both[1], 'deliveredQuantityMl');
    }

    final invoices = results[7] as AggregateQuerySnapshot;

    return DashboardTotals(
      customers: (results[1] as AggregateQuerySnapshot).count ?? 0,
      activeCustomers: (results[2] as AggregateQuerySnapshot).count ?? 0,
      archivedCustomers: archivedIds.length,
      milkmen: (results[4] as AggregateQuerySnapshot).count ?? 0,
      deliveries: (results[5] as AggregateQuerySnapshot).count ?? 0,
      deliveredMl: _sum(
        results[6] as AggregateQuerySnapshot,
        'deliveredQuantityMl',
      ),
      archivedDeliveries: archivedDeliveries,
      archivedDeliveredMl: archivedDeliveredMl,
      invoices: invoices.count ?? 0,
      billedPaise: _sum(invoices, 'totalPaise'),
      paidPaise: _sum(invoices, 'paidPaise'),
      outstandingPaise: _sum(invoices, 'outstandingPaise'),
    ).toSummary(
      businessDoc.data()?['businessName']?.toString() ?? 'DoodhFlow',
    );
  }

  static int _sum(AggregateQuerySnapshot s, String field) =>
      (s.getSum(field) ?? 0).round();
}
