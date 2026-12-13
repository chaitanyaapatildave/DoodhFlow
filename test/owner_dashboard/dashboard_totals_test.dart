import 'package:doodhdiary/features/owner_dashboard/services/owner_dashboard_service.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';

// Slow-loading bug: the dashboard downloaded every customer, delivery and
// invoice to add them up on the phone. It now asks Firestore for the
// totals only; these are the same numbers the old loop produced.
void main() {
  test('totals leave out archived customers and their deliveries', () {
    final t = DashboardTotals(
      customers: 10,
      activeCustomers: 6,
      archivedCustomers: 2,
      milkmen: 3,
      deliveries: 100,
      deliveredMl: 50000,
      archivedDeliveries: 15,
      archivedDeliveredMl: 7000,
      invoices: 4,
      billedPaise: 40000,
      paidPaise: 25000,
      outstandingPaise: 15000,
    );

    final s = t.toSummary('Demo Dairy');

    expect(s.businessName, 'Demo Dairy');
    expect(s.totalCustomers, 8);
    expect(s.activeCustomers, 6);
    expect(s.totalMilkmen, 3);
    expect(s.totalDeliveries, 85);
    expect(s.deliveredQuantityMl, 43000);
    expect(s.totalInvoices, 4);
    expect(s.totalBilledPaise, 40000);
    expect(s.totalPaidPaise, 25000);
    expect(s.outstandingPaise, 15000);
  });

  // Phone bug: the live project had no index for the sums, so the
  // dashboard showed "Unable to load". A missing index must fall back to
  // the full download; other errors (no permission, offline) must not.
  test('a missing index falls back to the full download', () {
    expect(
      OwnerDashboardService.needsFallback(FirebaseException(
          plugin: 'cloud_firestore', code: 'failed-precondition')),
      isTrue,
    );
    expect(
      OwnerDashboardService.needsFallback(FirebaseException(
          plugin: 'cloud_firestore', code: 'permission-denied')),
      isFalse,
    );
    expect(OwnerDashboardService.needsFallback(StateError('x')), isFalse);
  });

  test('archived customers are asked about in groups of at most 30', () {
    final ids = [for (var i = 0; i < 65; i++) 'c$i'];
    final groups = OwnerDashboardService.chunks(ids);

    expect(groups.map((g) => g.length), [30, 30, 5]);
    expect(groups.expand((g) => g), ids);
    expect(OwnerDashboardService.chunks(const []), isEmpty);
  });
}
