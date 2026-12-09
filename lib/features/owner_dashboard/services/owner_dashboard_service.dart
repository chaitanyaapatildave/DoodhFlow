import '../../../core/business/current_business.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/dashboard_summary.dart';

class OwnerDashboardService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  static String get businessId => CurrentBusiness.id;

  static const GetOptions _serverOptions = GetOptions(source: Source.server);

  Future<DashboardSummary> getDashboardSummary() async {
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

    final customers = snapshots[0];
    final milkmen = snapshots[1];
    final deliveries = snapshots[2];
    final invoices = snapshots[3];

    final activeCustomers = customers.docs.where((doc) {
      return doc.data()['status'] == 'active';
    }).length;

    // Archived customers (and their kept deliveries) are not counted.
    final archived = {
      for (final doc in customers.docs)
        if (doc.data()['status'] == 'archived') doc.id,
    };
    final liveDeliveries = deliveries.docs
        .where((d) => !archived.contains(d.data()['customerId']))
        .toList();

    int totalBilledPaise = 0;
    int totalPaidPaise = 0;
    int outstandingPaise = 0;
    int deliveredQuantityMl = 0;

    for (final invoice in invoices.docs) {
      final data = invoice.data();

      totalBilledPaise += _toInt(data['totalPaise']);
      totalPaidPaise += _toInt(data['paidPaise']);
      outstandingPaise += _toInt(data['outstandingPaise']);
    }

    for (final delivery in liveDeliveries) {
      final data = delivery.data();

      if (data['status'] == 'delivered') {
        deliveredQuantityMl += _toInt(data['deliveredQuantityMl']);
      }
    }

    return DashboardSummary(
      businessName:
          businessDoc.data()?['businessName']?.toString() ?? 'DoodhFlow',
      totalCustomers: customers.docs.length - archived.length,
      activeCustomers: activeCustomers,
      totalMilkmen: milkmen.docs.length,
      totalDeliveries: liveDeliveries.length,
      totalInvoices: invoices.docs.length,
      totalBilledPaise: totalBilledPaise,
      totalPaidPaise: totalPaidPaise,
      outstandingPaise: outstandingPaise,
      deliveredQuantityMl: deliveredQuantityMl,
    );
  }

  int _toInt(dynamic value) {
    return value is num ? value.toInt() : 0;
  }
}
