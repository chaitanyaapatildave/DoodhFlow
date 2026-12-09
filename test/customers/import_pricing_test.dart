import 'package:doodhdiary/features/billing/services/billing_service.dart';
import 'package:doodhdiary/features/billing/services/delivery_reconciliation_service.dart';
import 'package:doodhdiary/features/customers/models/customer_model.dart';
import 'package:doodhdiary/features/customers/services/delivery_log.dart';
import 'package:doodhdiary/features/customers/services/delivery_log_import_service.dart';
import 'package:doodhdiary/features/deliveries/models/delivery_model.dart';
import 'package:doodhdiary/features/deliveries/services/delivery_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const today = '2026-12-09';

  LogPlan planOf(
    LogCustomer c, {
    List<CustomerModel> existing = const [],
    Map<String, Map<String, int>> saved = const {},
    Set<String> invoiced = const {},
  }) =>
      DeliveryLog.plan(
        c,
        existing: existing,
        savedDeliveries: saved,
        invoicedMonths: invoiced,
        today: today,
      );

  group('no-milk days from the sheet', () {
    // Column layout: dates down, names across; 0, blank and "." = no milk.
    List<List<dynamic>> sheet() => [
          ['Date', 'Ram', 'Sita'],
          ['2026-11-01', 0, 1],
          ['2026-11-02', 1, ''],
          ['2026-11-03', 0, '.'],
          ['2026-11-04', 1.5, 1],
        ];

    test('are kept apart from milk days, never invented', () {
      final log = DeliveryLog.read(sheet())!;
      final ram = log.customers[0];
      expect(ram.deliveriesMl, {'2026-11-02': 1000, '2026-11-04': 1500});
      expect(ram.zeroDates, {'2026-11-01', '2026-11-03'});
      expect(ram.blankDates, isEmpty);

      final plan = planOf(ram);
      // Starts at the first milk day: 1 Nov is before it, not a day.
      expect(plan.newCustomer!['deliveryStartDate'], '2026-11-02');
      expect(plan.noMilkToCreate, {'2026-11-03'});
      expect(plan.deliveriesToCreate, {'2026-11-02': 1000, '2026-11-04': 1500});

      // Blank and "." are not "no milk": kept apart for the owner.
      final sita = planOf(log.customers[1]);
      expect(log.customers[1].blankDates, {'2026-11-02', '2026-11-03'});
      expect(sita.noMilkToCreate, isEmpty);
      expect(sita.blankToCreate, {'2026-11-02', '2026-11-03'});
      expect(sita.hasChangesWith(pricing: false, blanks: false), isTrue);
    });

    test('"0", "0 L" are zero; blank, "-" and "." are not', () {
      expect(DeliveryLog.zeroCell(0), isTrue);
      expect(DeliveryLog.zeroCell(0.0), isTrue);
      expect(DeliveryLog.zeroCell('0'), isTrue);
      expect(DeliveryLog.zeroCell('0 L'), isTrue);
      expect(DeliveryLog.zeroCell(''), isFalse);
      expect(DeliveryLog.zeroCell(null), isFalse);
      expect(DeliveryLog.zeroCell('.'), isFalse);
      expect(DeliveryLog.zeroCell('. '), isFalse);
      expect(DeliveryLog.zeroCell('-'), isFalse);
      expect(DeliveryLog.zeroCell(1), isFalse);
    });

    test('blank days already recorded are left alone', () {
      final log = DeliveryLog.read(sheet())!;
      final saved = CustomerModel.fromMap('s1', {
        'name': 'Sita', 'phone': '', 'status': 'incomplete',
        'deliveryStartDate': '2026-11-01',
      });
      final plan = planOf(log.customers[1], existing: [saved], saved: {
        's1': {'2026-11-01': 1000, '2026-11-02': 500, '2026-11-04': 1000},
      });
      expect(plan.conflicts, isEmpty);
      expect(plan.blankToCreate, {'2026-11-03'});
    });

    test('rows layout records them too', () {
      final log = DeliveryLog.read([
        ['Date', '01/11/2026', '02/11/2026', '03/11/2026', 'Mobile'],
        ['Anil', 1, 0, 1, ''],
        ['Sunil', 1, 1, 1, ''],
      ])!;
      final plan = planOf(log.customers.first);
      expect(plan.noMilkToCreate, {'2026-11-02'});
      expect(plan.deliveriesToCreate.values, [1000, 1000]);
    });

    test('a customer with no milk at all gets no days (no zero bill)', () {
      final log = DeliveryLog.read([
        ['Date', 'Ram', 'Sita'],
        ['2026-11-01', 0, 1],
        ['2026-11-02', 0, 1],
        ['2026-11-03', '', 1],
      ])!;
      final plan = planOf(log.customers[0]);
      expect(plan.newCustomer!['deliveryStartDate'], today);
      expect(plan.deliveriesToCreate, isEmpty);
      expect(plan.noMilkToCreate, isEmpty);
    });

    test('re-import: saved no-milk days are skipped; a saved litre is a '
        'conflict', () {
      final log = DeliveryLog.read(sheet())!;
      final saved = CustomerModel.fromMap('r1', {
        'name': 'Ram', 'phone': '', 'status': 'incomplete',
        'deliveryStartDate': '2026-11-02',
      });
      final again = planOf(log.customers[0], existing: [saved], saved: {
        'r1': {'2026-11-02': 1000, '2026-11-03': 0, '2026-11-04': 1500},
      });
      expect(again.conflicts, isEmpty);
      expect(again.hasChanges, again.linkToCreate);
      expect(again.deliveriesToCreate, isEmpty);
      expect(again.skippedDeliveries, 3);

      final changed = planOf(log.customers[0], existing: [saved], saved: {
        'r1': {'2026-11-02': 1000, '2026-11-03': 500, '2026-11-04': 1500},
      });
      expect(changed.conflicts.single, contains('2026-11-03'));
      expect(changed.noMilkToCreate, isEmpty);
    });

    test('not in a billed month', () {
      final log = DeliveryLog.read(sheet())!;
      final saved = CustomerModel.fromMap('r1', {
        'name': 'Ram', 'phone': '', 'status': 'incomplete',
        'deliveryStartDate': '2026-11-02',
      });
      final plan = planOf(log.customers[0],
          existing: [saved], invoiced: {'r1_2026-11'});
      expect(plan.conflicts.single, contains('already billed'));
      expect(plan.noMilkToCreate, isEmpty);
    });
  });

  group('ImportPricing', () {
    test('default rate with per-customer overrides', () {
      final p = ImportPricing(
        productId: 'cow',
        milkmanId: 'm1',
        ratePaise: 6000,
        overrides: {2: 6500},
      );
      expect(p.rateFor(0), 6000);
      expect(p.rateFor(2), 6500);
      expect(p.isValid, isTrue);
    });

    test('needs a milk type, delivery person and valid rates', () {
      ImportPricing make({
        String product = 'cow',
        String milkman = 'm1',
        int rate = 6000,
        Map<int, int>? overrides,
      }) =>
          ImportPricing(
            productId: product,
            milkmanId: milkman,
            ratePaise: rate,
            overrides: overrides,
          );
      expect(make(product: '').isValid, isFalse);
      expect(make(milkman: '').isValid, isFalse);
      expect(make(rate: 0).isValid, isFalse);
      expect(make(rate: 100001).isValid, isFalse);
      expect(make(overrides: {1: 0}).isValid, isFalse);
    });

    test('a plan with only billing to set counts as a change', () {
      final plan = LogPlan()..canSetBilling = true;
      expect(plan.hasChanges, isFalse);
      expect(plan.hasChangesWith(pricing: false), isFalse);
      expect(plan.hasChangesWith(pricing: true), isTrue);
    });
  });

  group('which customers the bulk rate may set up', () {
    final log = DeliveryLog.read([
      ['Date', 'a.bhone', 'Ram', 'Sita', 'Gita'],
      ['2026-11-01', 1, 1, 1, 1],
      ['2026-11-02', 1, 1, 1, 1],
      ['2026-11-03', 1, 1, 1, 1],
    ])!;
    CustomerModel saved(String id, String name, Map<String, dynamic> d) =>
        CustomerModel.fromMap(id, {
          'name': name, 'phone': '', 'deliveryStartDate': '2026-11-01', ...d,
        });
    final existing = [
      // Completed by the owner: buffalo milk at 110/L.
      saved('ab', 'a.bhone', {
        'status': 'active', 'phone': '8844553677', 'productId': 'buffalo',
        'milkmanId': 'm1', 'ratePaise': 11000, 'dailyQuantityMl': 1000,
      }),
      saved('r', 'Ram', {'status': 'incomplete'}),
      saved('s', 'Sita', {
        'status': 'incomplete', 'productId': 'cow', 'milkmanId': 'm1',
        'ratePaise': 6000,
      }),
    ];
    final days = ['2026-11-01', '2026-11-02', '2026-11-03'];

    List<LogPlan> plans() {
      final ps = [
        for (final c in log.customers) planOf(c, existing: existing, saved: {
          for (final id in ['ab', 'r', 's']) id: {for (final d in days) d: 1000},
        }),
      ];
      DeliveryLogImportService.markBillable(
        ps,
        existing,
        {'ab': days, 'r': days, 's': days},
        {'r_2026-10'},
      );
      return ps;
    }

    test('an active customer keeps its own milk type and rate', () {
      final p = plans()[0];
      expect(p.customerId, 'ab');
      expect(p.canSetBilling, isFalse);
      expect(p.unpricedSaved, isEmpty);
      expect(p.canActivateOwn, isFalse);
      expect(p.hasChangesWith(pricing: true), p.linkToCreate);
    });

    test('a rate already confirmed is never replaced', () {
      final p = plans()[2];
      expect(p.customerId, 's');
      expect(p.canSetBilling, isFalse);
      expect(p.unpricedSaved, isEmpty);
    });

    test('an incomplete customer without settings gets it, with its unpriced '
        'days', () {
      final p = plans()[1];
      expect(p.canSetBilling, isTrue);
      expect(p.unpricedSaved, days);
    });

    test('a new customer gets it; invoiced months are never priced', () {
      expect(plans()[3].canSetBilling, isTrue);
      final ps = [planOf(log.customers[1], existing: existing)];
      DeliveryLogImportService.markBillable(
          ps, existing, {'r': days}, {'r_2026-11'});
      expect(ps.single.unpricedSaved, isEmpty);
    });
  });

  group('activation on import', () {
    test('usual daily quantity: most frequent, ties to the larger', () {
      expect(DeliveryLog.suggestedDailyMl({'a': 1000, 'b': 1000, 'c': 500}), 1000);
      expect(DeliveryLog.suggestedDailyMl({'a': 500, 'b': 1000}), 1000);
      expect(DeliveryLog.suggestedDailyMl({'a': 1500, 'b': 2000, 'c': 1500}), 1500);
      expect(DeliveryLog.suggestedDailyMl(const {}), isNull);
    });

    ImportPricing bulk({
      bool suggested = true,
      int? fallback,
      Map<int, int>? qty,
      String language = 'en',
    }) =>
        ImportPricing(
          productId: 'cow',
          milkmanId: 'm1',
          ratePaise: 6000,
          language: language,
          useSuggestedQuantity: suggested,
          defaultQuantityMl: fallback,
          quantityOverrides: qty,
        );

    test('quantity: own, else usual, else the default', () {
      final p = bulk(fallback: 500, qty: {3: 2500});
      expect(p.quantityFor(3, 1000), 2500);
      expect(p.quantityFor(0, 1000), 1000);
      expect(p.quantityFor(0, null), 500);
      expect(bulk(suggested: false, fallback: 750).quantityFor(0, 1000), 750);
      expect(bulk().quantityFor(0, null), isNull);
    });

    test('invalid quantities or language are refused', () {
      expect(bulk(fallback: 0).isValid, isFalse);
      expect(bulk(qty: {1: 100001}).isValid, isFalse);
      expect(bulk(language: 'xx').isValid, isFalse);
      expect(bulk().isValid, isTrue);
    });

    test('active with complete details - a mobile is not needed', () {
      final a = ImportActivation.of(
        pricing: bulk(), index: 0, suggestedMl: 1000, address: 'Kolhapur');
      expect(a.activates, isTrue);
      expect(a.quantityMl, 1000);
    });

    test('missing quantity or address keeps it incomplete, off routes', () {
      final noQty = ImportActivation.of(
        pricing: bulk(), index: 0, suggestedMl: null, address: 'Kolhapur');
      expect(noQty.activates, isFalse);
      expect(noQty.missing, ['daily quantity']);
      final noAddress = ImportActivation.of(
        pricing: bulk(), index: 0, suggestedMl: 1000, address: ' ');
      expect(noAddress.missing, ['address']);
    });
  });

  group('customer card labels', () {
    CustomerModel c(Map<String, dynamic> d) => CustomerModel.fromMap(
        'TLI79dpv37m4PEmK2cRI', {'name': 'A', 'deliveryStartDate': '2026-11-01', ...d});

    test('mobile or "Mobile not added", never the document id', () {
      expect(c({'phone': ''}).phoneLabel, 'Mobile not added');
      expect(c({'phone': '9876500001'}).phoneLabel, '9876500001');
      expect(c({}).phoneLabel, isNot(contains('TLI79')));
    });

    test('"Rate not set" instead of ₹0.00/L', () {
      expect(c({'ratePaise': 0}).rateLabel, 'Rate not set');
      expect(c({'ratePaise': 11000}).rateLabel, '₹110.00/L');
      expect(c({'dailyQuantityMl': 0}).quantityLabel, 'Quantity not set');
      expect(c({'dailyQuantityMl': 1500}).quantityLabel, '1.5 L/day');
    });
  });

  group('eligibility is separate', () {
    CustomerModel c(Map<String, dynamic> d) => CustomerModel.fromMap('x', {
          'name': 'A', 'deliveryStartDate': '2026-11-01', ...d,
        });

    test('billing needs milk type, delivery person and rate - no mobile', () {
      final billing = c({
        'status': 'incomplete', 'phone': '',
        'productId': 'cow', 'milkmanId': 'm1', 'ratePaise': 6000,
      });
      expect(billing.isBillingReady, isTrue);
      expect(billing.canUsePhoneFeatures, isFalse);
      expect(billing.canBeOnRoute, isFalse);

      // Active without a mobile: managed, routed and billed; no login.
      final active = c({
        'status': 'active', 'phone': '', 'productId': 'cow',
        'milkmanId': 'm1', 'ratePaise': 6000, 'dailyQuantityMl': 1000,
      });
      expect(active.isBillingReady, isTrue);
      expect(active.canBeOnRoute, isTrue);
      expect(active.canUsePhoneFeatures, isFalse);

      expect(c({'status': 'incomplete', 'ratePaise': 0}).isBillingReady, isFalse);
      expect(
        c({'status': 'incomplete', 'productId': 'cow', 'ratePaise': 6000})
            .isBillingReady,
        isFalse,
      );
    });

    test('login, SMS and WhatsApp need an active customer with a valid mobile',
        () {
      expect(c({'status': 'active', 'phone': '9876500001'}).canUsePhoneFeatures,
          isTrue);
      expect(c({'status': 'active', 'phone': ''}).canUsePhoneFeatures, isFalse);
      expect(c({'status': 'active', 'phone': '4'}).canUsePhoneFeatures, isFalse);
      expect(
        c({'status': 'incomplete', 'phone': '9876500001'}).canUsePhoneFeatures,
        isFalse,
      );
    });
  });

  group('imported history in billing', () {
    final customer = CustomerModel.fromMap('c1', {
      'name': 'Ram', 'phone': '', 'status': 'incomplete',
      'productId': 'cow', 'milkmanId': 'm1', 'ratePaise': 6000,
      'deliveryStartDate': '2026-11-01',
    });

    DeliveryModel day(int d, {int ml = 1000, int rate = 6000, String? status}) =>
        DeliveryModel.fromMap('c1_2026-11-${'$d'.padLeft(2, '0')}', {
          'customerId': 'c1',
          'milkmanId': 'm1',
          'productId': 'cow',
          'date': '2026-11-${'$d'.padLeft(2, '0')}',
          'status': status ?? (ml == 0 ? 'missed' : 'delivered'),
          'scheduledQuantityMl': ml,
          'deliveredQuantityMl': ml,
          'ratePaise': ml == 0 ? 0 : rate,
          'source': 'excel_import',
        });

    final month = [for (int d = 1; d <= 30; d++) day(d, ml: d % 7 == 0 ? 0 : 1000)];

    test('priced days and no-milk days reconcile the month', () {
      final r = DeliveryReconciliationService.reconcileRecords(
        customer: customer,
        year: 2026,
        month: 11,
        deliveries: month,
        holidays: const [],
        now: DateTime(2026, 12, 9),
      );
      expect(r.isReconciled, isTrue);
      expect(r.missedDays, 4);
      expect(r.deliveredDays, 26);

      final bill = BillingService.summarize(
        customerId: 'c1',
        year: 2026,
        month: 11,
        deliveries: month,
        holidays: const [],
        extraOrders: const [],
      );
      expect(bill.deliveredQuantityMl, 26000);
      expect(bill.regularPaise, 26 * 6000);
    });

    test('an unpriced day blocks the bill; never a zero-value line', () {
      final unpriced = [...month]..[0] = day(1, rate: 0);
      final r = DeliveryReconciliationService.reconcileRecords(
        customer: customer,
        year: 2026,
        month: 11,
        deliveries: unpriced,
        holidays: const [],
        now: DateTime(2026, 12, 9),
      );
      expect(r.invalidDates, ['2026-11-01']);
      expect(
        () => BillingService.summarize(
          customerId: 'c1',
          year: 2026,
          month: 11,
          deliveries: unpriced,
          holidays: const [],
          extraOrders: const [],
        ),
        throwsStateError,
      );
    });

    test('a sheet day left out (no record) still blocks: nothing guessed', () {
      final gap = [...month]..removeAt(9);
      final r = DeliveryReconciliationService.reconcileRecords(
        customer: customer,
        year: 2026,
        month: 11,
        deliveries: gap,
        holidays: const [],
        now: DateTime(2026, 12, 9),
      );
      expect(r.missingDates, ['2026-11-10']);
    });
  });

  test('calendar opens on the latest month with records', () {
    expect(
      DeliveryService.latestMonthOf(['2026-11-30', '2026-10-01', 'bad', '']),
      DateTime(2026, 11),
    );
    expect(DeliveryService.latestMonthOf(const []), isNull);
  });
}
