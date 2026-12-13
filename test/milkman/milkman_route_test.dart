import 'package:doodhdiary/features/customers/models/customer_model.dart';
import 'package:doodhdiary/features/milkman/services/milkman_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../billing/billing_test_data.dart';

CustomerModel cust(
  String id, {
  String name = 'Name',
  String area = 'A',
  String status = 'active',
  String start = '2026-03-01',
  int ml = 1000,
}) => CustomerModel(
  id: id,
  name: name,
  phone: '9999999999',
  address: 'Addr',
  area: area,
  productId: 'cow_milk',
  milkmanId: 'mm_1',
  status: status,
  language: 'en',
  deliveryStartDate: start,
  dailyQuantityMl: ml,
  ratePaise: ratePerLitre,
);

void main() {
  final today = DateTime(2026, 3, 15, 7, 30);
  const todayStr = '2026-03-15';

  group('MilkmanService.buildRoute', () {
    test('classifies each customer for today', () {
      final route = MilkmanService.buildRoute(
        customers: [
          cust('c1', name: 'Asha'),
          cust('c2', name: 'Bala'),
          cust('c3', name: 'Chetan'),
          cust('c4', name: 'Deepa'),
        ],
        deliveries: [
          delivery(todayStr, forCustomer: 'c1'),
          delivery(todayStr, forCustomer: 'c3', status: 'pending', ml: 0),
        ],
        holidaysByCustomer: {
          'c4': [holiday('2026-03-14', '2026-03-16')],
        },
        today: today,
      );

      final byId = {for (final s in route.stops) s.customer.id: s.status};

      expect(byId, {
        'c1': StopStatus.delivered,
        'c2': StopStatus.toDeliver,
        'c3': StopStatus.skipped,
        'c4': StopStatus.holiday,
      });
      expect(route.count(StopStatus.delivered), 1);
      expect(route.deliveredMl, 1000);
      expect(route.remainingMl, 1000); // only c2
    });

    test('leaves out inactive customers and ones not started yet', () {
      final route = MilkmanService.buildRoute(
        customers: [
          cust('c1'),
          cust('c2', status: 'inactive'),
          cust('c3', start: '2026-03-16'),
          cust('c4', start: 'bad-date'),
        ],
        deliveries: const [],
        holidaysByCustomer: const {},
        today: today,
      );

      expect(route.stops.map((s) => s.customer.id), ['c1']);
    });

    // Phone bug: an approved customer starting tomorrow (the form's
    // default) was invisible to the milkman. They are listed as upcoming,
    // never as a stop to deliver today.
    test('customers starting later are listed as upcoming, by date', () {
      final route = MilkmanService.buildRoute(
        customers: [
          cust('c1'),
          cust('c3', start: '2026-03-20'),
          cust('c5', start: '2026-03-16'),
          cust('c2', status: 'inactive', start: '2026-03-16'),
        ],
        deliveries: const [],
        holidaysByCustomer: const {},
        today: today,
      );

      expect(route.stops.map((s) => s.customer.id), ['c1']);
      expect(route.upcoming.map((c) => c.id), ['c5', 'c3']);
    });

    test('ignores deliveries from other days', () {
      final route = MilkmanService.buildRoute(
        customers: [cust('c1')],
        deliveries: [delivery('2026-03-14', forCustomer: 'c1')],
        holidaysByCustomer: const {},
        today: today,
      );

      expect(route.stops.single.status, StopStatus.toDeliver);
    });

    test('a delivery already marked on a holiday still shows delivered', () {
      final route = MilkmanService.buildRoute(
        customers: [cust('c1')],
        deliveries: [delivery(todayStr, forCustomer: 'c1')],
        holidaysByCustomer: {
          'c1': [holiday(todayStr, todayStr)],
        },
        today: today,
      );

      expect(route.stops.single.status, StopStatus.delivered);
    });

    test('cancelled holidays do not skip the customer', () {
      final route = MilkmanService.buildRoute(
        customers: [cust('c1')],
        deliveries: const [],
        holidaysByCustomer: {
          'c1': [holiday(todayStr, todayStr, status: 'cancelled')],
        },
        today: today,
      );

      expect(route.stops.single.status, StopStatus.toDeliver);
    });

    test('sorted by area, then name', () {
      final route = MilkmanService.buildRoute(
        customers: [
          cust('c1', name: 'Zara', area: 'North'),
          cust('c2', name: 'Amit', area: 'South'),
          cust('c3', name: 'Bina', area: 'North'),
        ],
        deliveries: const [],
        holidaysByCustomer: const {},
        today: today,
      );

      expect(route.stops.map((s) => s.customer.name), ['Bina', 'Zara', 'Amit']);
    });
  });

  group('offline sync status', () {
    test('marks stops with pending writes and the cache flag', () {
      final route = MilkmanService.buildRoute(
        customers: [cust('c1', name: 'Asha'), cust('c2', name: 'Bala')],
        deliveries: [delivery(todayStr, forCustomer: 'c1')],
        holidaysByCustomer: const {},
        today: today,
        pendingCustomerIds: {'c1'},
        fromCache: true,
      );

      expect(route.fromCache, isTrue);
      expect(route.pendingSyncCount, 1);
      expect(route.stops.first.pendingSync, isTrue);
      expect(route.stops.last.pendingSync, isFalse);
    });
  });

  group('MilkmanService.buildDeliveryData', () {
    test('builds a delivered record for today', () {
      final data = MilkmanService.buildDeliveryData(cust('c1'), today);

      expect(data['customerId'], 'c1');
      expect(data['date'], todayStr);
      expect(data['deliveredQuantityMl'], 1000);
      expect(data['scheduledQuantityMl'], 1000);
      expect(data['status'], 'delivered');
    });

    test('rejects inactive, not-started or invalid customers', () {
      expect(() => MilkmanService.buildDeliveryData(
          cust('c1', status: 'inactive'), today), throwsStateError);
      expect(() => MilkmanService.buildDeliveryData(
          cust('c1', start: '2026-03-16'), today), throwsStateError);
      expect(() => MilkmanService.buildDeliveryData(
          cust('c1', ml: 0), today), throwsStateError);
    });
  });
}
