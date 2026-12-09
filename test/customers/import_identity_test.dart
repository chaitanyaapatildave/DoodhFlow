import 'dart:io';

import 'package:doodhdiary/features/customers/models/customer_model.dart';
import 'package:doodhdiary/features/customers/services/delivery_log.dart';
import 'package:doodhdiary/features/customers/services/delivery_log_import_service.dart';
import 'package:doodhdiary/features/customers/services/excel_import_service.dart';
import 'package:flutter_test/flutter_test.dart';

const today = '2026-12-09';

CustomerModel saved(
  String id,
  String name, {
  String phone = '',
  String status = 'incomplete',
  String productId = '',
  String milkmanId = '',
  int ratePaise = 0,
  int dailyQuantityMl = 0,
}) =>
    CustomerModel.fromMap(id, {
      'name': name,
      'phone': phone,
      'address': 'Kolhapur',
      'status': status,
      'productId': productId,
      'milkmanId': milkmanId,
      'ratePaise': ratePaise,
      'dailyQuantityMl': dailyQuantityMl,
      'language': '',
      'deliveryStartDate': '2026-11-01',
    });

LogCustomer sheet(String name, {String phone = '', Map<String, int>? days}) {
  final c = LogCustomer(name: name, column: 1)
    ..phone = phone
    ..address = 'Kolhapur';
  c.deliveriesMl.addAll(days ?? {'2026-11-01': 1000});
  return c;
}

LogPlan plan(
  LogCustomer c,
  List<CustomerModel> existing, {
  Map<String, String> links = const {},
  String? resolvedTo,
  Map<String, Map<String, int>> savedDays = const {},
}) =>
    DeliveryLog.plan(
      c,
      existing: existing,
      savedDeliveries: savedDays,
      invoicedMonths: const {},
      today: today,
      links: links,
      resolvedTo: resolvedTo,
    );

void main() {
  group('import identity', () {
    test('key is stable, case/space-insensitive and Firestore-safe', () {
      expect(DeliveryLog.importKey('a.bhone'), 'n_612e62686f6e65');
      expect(DeliveryLog.importKey(' A.Bhone  '), DeliveryLog.importKey('a.bhone'));
      expect(DeliveryLog.importKey('s.patil (2)'),
          isNot(DeliveryLog.importKey('s.patil')));
      expect(RegExp(r'^n_[0-9a-f]+$').hasMatch(DeliveryLog.importKey('शिंदे')),
          isTrue);
    });

    test('first match creates a link; a linked column needs none', () {
      final e = saved('c1', 'kajal');
      final first = plan(sheet('kajal'), [e]);
      expect(first.customerId, 'c1');
      expect(first.linkToCreate, isTrue);
      final again = plan(sheet('kajal'), [e],
          links: {DeliveryLog.importKey('kajal'): 'c1'});
      expect(again.customerId, 'c1');
      expect(again.linkToCreate, isFalse);
    });

    test('renamed customer or changed mobile: same customer, no duplicate', () {
      final e = saved('c1', 'Kajal Patil', phone: '9876500001');
      final links = {DeliveryLog.importKey('kajal'): 'c1'};
      final p = plan(sheet('kajal', phone: '8010023839'), [e], links: links);
      expect(p.customerId, 'c1');
      expect(p.newCustomer, isNull);
      expect(p.conflicts, isEmpty);
      // The saved mobile is never overwritten by the sheet.
      expect(p.fieldUpdates.containsKey('phone'), isFalse);
    });

    test('same name, different mobile (no link): a conflict, not a new customer',
        () {
      final e = saved('orig', 'a.bhone',
          phone: '8844553677', status: 'active', productId: 'buffalo',
          milkmanId: 'milkman_1', ratePaise: 11000, dailyQuantityMl: 1000);
      final p = plan(sheet('a.bhone', phone: '8013023836'), [e]);
      expect(p.newCustomer, isNull);
      expect(p.customerId, isNull);
      expect(p.conflicts.single, contains('8844553677'));
      expect(p.candidates.map((c) => c.id), ['orig']);
      expect(p.hasChanges, isFalse);
    });

    test('owner resolves: chosen customer, or a new one (mobile not reused)', () {
      final e = saved('orig', 'a.bhone', phone: '8844553677', status: 'active');
      final chosen = plan(sheet('a.bhone', phone: '8013023836'), [e],
          resolvedTo: 'orig');
      expect(chosen.customerId, 'orig');
      expect(chosen.linkToCreate, isTrue);
      expect(chosen.conflicts, isEmpty);

      final other = saved('x', 'kajal', phone: '8013023836');
      final fresh = plan(sheet('a.bhone', phone: '8013023836'), [e, other],
          resolvedTo: DeliveryLog.newCustomerChoice);
      expect(fresh.newCustomer, isNotNull);
      expect(fresh.newCustomer!['phone'], '');
      expect(fresh.warnings.single, contains('already saved'));
    });

    test('two saved namesakes: owner chooses; archived ones are ignored', () {
      final a = saved('orig', 'a.bhone', phone: '8844553677', status: 'active');
      final dup = saved('dup', 'a.bhone');
      final p = plan(sheet('a.bhone'), [a, dup]);
      expect(p.conflicts.single, contains('Several customers'));
      expect(p.candidates.map((c) => c.id), unorderedEquals(['orig', 'dup']));

      final archived = saved('dup', 'a.bhone', status: 'archived');
      expect(plan(sheet('a.bhone'), [a, archived]).customerId, 'orig');
    });

    test('legitimate namesakes: linked customers are not taken by another column',
        () {
      final one = saved('p1', 's.patil');
      final two = saved('p2', 's.patil');
      final links = {
        DeliveryLog.importKey('s.patil'): 'p1',
        DeliveryLog.importKey('s.patil (2)'): 'p2',
      };
      expect(plan(sheet('s.patil'), [one, two], links: links).customerId, 'p1');
      expect(plan(sheet('s.patil (2)'), [one, two], links: links).customerId,
          'p2');
    });

    test('reordered namesake columns: a link is cross-checked, not trusted blindly',
        () {
      final one = saved('p1', 's.patil', phone: '9876500001');
      final two = saved('p2', 's.patil (2)', phone: '9876500002');
      final links = {
        DeliveryLog.importKey('s.patil'): 'p1',
        DeliveryLog.importKey('s.patil (2)'): 'p2',
      };
      // Columns swapped: "s.patil" now carries p2's mobile.
      final p = plan(sheet('s.patil', phone: '9876500002'), [one, two],
          links: links);
      expect(p.conflicts.single, contains('reordered'));
      expect(p.candidates.map((c) => c.id), unorderedEquals(['p1', 'p2']));
      expect(p.hasChanges, isFalse);
      // The owner's choice resolves it.
      final r = plan(sheet('s.patil', phone: '9876500002'), [one, two],
          links: links, resolvedTo: 'p2');
      expect(r.customerId, 'p2');
      expect(r.linkToCreate, isFalse);
    });

    test('swapped columns with different saved milk are a conflict', () {
      final one = saved('p1', 's.patil');
      final links = {DeliveryLog.importKey('s.patil'): 'p1'};
      final p = plan(sheet('s.patil', days: {'2026-11-01': 2000}), [one],
          links: links, savedDays: {'p1': {'2026-11-01': 500}});
      expect(p.conflicts.single, contains('saved 0.5 L'));
    });

    test('a linked non-namesake with a new sheet mobile: kept, owner warned', () {
      final e = saved('c1', 'kajal', phone: '9876500001');
      final p = plan(sheet('kajal', phone: '9876500009'), [e],
          links: {DeliveryLog.importKey('kajal'): 'c1'});
      expect(p.customerId, 'c1');
      expect(p.warnings.single, contains('kept'));
      expect(p.conflicts, isEmpty);
    });

    test('unresolved conflict writes nothing', () {
      final p = plan(sheet('a.bhone', phone: '8013023836'),
          [saved('orig', 'a.bhone', phone: '8844553677')]);
      expect(p.deliveriesToCreate, isEmpty);
      expect(p.hasChangesWith(pricing: true, blanks: true), isFalse);
    });
  });

  group('activation keeping own settings', () {
    test('incomplete with complete own settings: activate only', () {
      final e = saved('c1', 'kajal',
          productId: 'buffalo', milkmanId: 'milkman_1', ratePaise: 11000);
      final p = plan(sheet('kajal'), [e], savedDays: {
        'c1': {'2026-11-01': 1000},
      });
      DeliveryLogImportService.markBillable([p], [e], const {}, const {});
      expect(p.canSetBilling, isFalse);
      expect(p.canActivateOwn, isTrue);
      expect(p.hasChangesWith(pricing: true), isTrue);
    });

    test('partial or active settings are not activated by import', () {
      final partial = saved('c1', 'kajal', productId: 'buffalo');
      final active = saved('c2', 'iskon',
          status: 'active', productId: 'buffalo', milkmanId: 'm', ratePaise: 1);
      final p1 = plan(sheet('kajal'), [partial]);
      final p2 = plan(sheet('iskon'), [active]);
      DeliveryLogImportService.markBillable(
          [p1, p2], [partial, active], const {}, const {});
      expect(p1.canActivateOwn, isFalse);
      expect(p2.canActivateOwn, isFalse);
    });

    test('quantity-only settings are valid; half-filled milk settings are not', () {
      ImportPricing q({String p = '', String m = '', int r = 0}) => ImportPricing(
          productId: p, milkmanId: m, ratePaise: r, quantityOverrides: {0: 750});
      expect(q().isValid, isTrue);
      expect(q().canPrice, isFalse);
      expect(q(p: 'cow').isValid, isFalse);
      expect(q(p: 'cow', m: 'm1', r: 6000).canPrice, isTrue);
    });
  });

  group('real New.xlsx against the live state (in memory only)', () {
    final file = File('C:/Users/chait/Downloads/New.xlsx');

    test('73 customers, 1,491.7 L; 66 activate, 6 wait, a.bhone needs a choice;'
        ' a repeat upload changes nothing', () {
      final log = DeliveryLog.readWorkbook(
        ExcelImportService().decodeSheets(file.readAsBytesSync()),
      )!;
      final ml = log.customers
          .expand((c) => c.deliveriesMl.values)
          .fold<int>(0, (a, b) => a + b);
      expect(log.customers.length, 73);
      expect(ml, 1491700);

      // Live state: 72 incomplete at buffalo ₹110/L milkman_1, the
      // original a.bhone active, plus the duplicate a.bhone.
      final existing = <CustomerModel>[];
      final savedDays = <String, Map<String, int>>{};
      for (var i = 0; i < log.customers.length; i++) {
        final c = log.customers[i];
        if (c.name == 'a.bhone') continue;
        existing.add(saved('id$i', c.name,
            phone: c.phone, productId: 'buffalo', milkmanId: 'milkman_1',
            ratePaise: 11000));
        savedDays['id$i'] = {...c.deliveriesMl};
      }
      // The original a.bhone has its imported days saved already.
      savedDays['orig'] = {
        ...log.customers.firstWhere((c) => c.name == 'a.bhone').deliveriesMl,
      };
      existing
        ..add(saved('orig', 'a.bhone', phone: '8844553677', status: 'active',
            productId: 'buffalo', milkmanId: 'milkman_1', ratePaise: 11000,
            dailyQuantityMl: 1000))
        ..add(saved('dup', 'a.bhone', productId: 'buffalo',
            milkmanId: 'milkman_1', ratePaise: 11000));

      List<LogPlan> planAll({Map<String, String> links = const {},
          Map<int, String> resolutions = const {}}) {
        final plans = [
          for (var i = 0; i < log.customers.length; i++)
            plan(log.customers[i], existing,
                links: links, resolvedTo: resolutions[i], savedDays: savedDays),
        ];
        DeliveryLogImportService.markBillable(
            plans, existing, const {}, const {});
        return plans;
      }

      final bulk = ImportPricing(productId: '', milkmanId: '', ratePaise: 0);
      final plans = planAll();
      final bhone = log.customers.indexWhere((c) => c.name == 'a.bhone');

      expect(plans.where((p) => p.newCustomer != null), isEmpty);
      expect(plans[bhone].candidates.map((c) => c.id),
          unorderedEquals(['orig', 'dup']));
      expect(plans.where((p) => p.conflicts.isNotEmpty).length, 1);
      expect(plans.where((p) => p.canActivateOwn).length, 72);
      expect(plans.expand((p) => p.deliveriesToCreate.keys), isEmpty);

      var activates = 0;
      final waiting = <String>[];
      for (var i = 0; i < plans.length; i++) {
        if (!plans[i].canActivateOwn) continue;
        final a = ImportActivation.of(
          pricing: bulk,
          index: i,
          suggestedMl: DeliveryLog.suggestedDailyMl(log.customers[i].deliveriesMl),
          address: 'Kolhapur',
        );
        a.activates ? activates++ : waiting.add(log.customers[i].name);
      }
      expect(activates, 66);
      expect(waiting, unorderedEquals(
          ['m.dere', 'rathod', 'namrata.v', 'b.jiju', 'misra', 'Narayani']));

      // Owner picks the original a.bhone: it keeps its settings (active,
      // not re-activated) and the column is linked to it.
      final resolved = planAll(resolutions: {bhone: 'orig'});
      expect(resolved[bhone].customerId, 'orig');
      expect(resolved[bhone].canActivateOwn, isFalse);
      expect(resolved[bhone].canSetBilling, isFalse);
      expect(resolved.where((p) => p.conflicts.isNotEmpty), isEmpty);
      expect(resolved[bhone].deliveriesToCreate, isEmpty);

      // After saving, every column has its link: a repeat upload, even
      // with a renamed customer and a changed mobile, matches the same
      // 73 customers and creates no customer or delivery.
      final links = {
        for (final p in resolved) p.importKey: p.customerId!,
      };
      final k = log.customers.indexWhere((c) => c.name == 'kajal');
      final renamed = existing.indexWhere((e) => e.id == 'id$k');
      existing[renamed] = saved('id$k', 'Kajal Renamed', phone: '9999900000',
          productId: 'buffalo', milkmanId: 'milkman_1', ratePaise: 11000);
      // While the duplicate a.bhone is not archived, the owner is asked
      // again (namesake with a different sheet mobile) - never silent.
      expect(planAll(links: links)[bhone].conflicts, isNotEmpty);
      final d = existing.indexWhere((e) => e.id == 'dup');
      existing[d] = saved('dup', 'a.bhone', status: 'archived',
          productId: 'buffalo', milkmanId: 'milkman_1', ratePaise: 11000);
      final repeat = planAll(links: links);
      expect(repeat.where((p) => p.conflicts.isNotEmpty), isEmpty);
      expect(repeat.where((p) => p.newCustomer != null), isEmpty);
      expect(repeat.where((p) => p.linkToCreate), isEmpty);
      expect(repeat.expand((p) => p.deliveriesToCreate.keys), isEmpty);
      expect(repeat.map((p) => p.customerId).toSet().length, 73);
      expect(repeat.map((p) => p.customerId), isNot(contains('dup')));
    }, skip: file.existsSync() ? false : 'New.xlsx not available');
  });

  group('regression: new dairy without milk type or staff (Ritesh Dairy)', () {
    final file = File('C:/Users/chait/Downloads/New.xlsx');

    test('setup is never skipped silently; with a milk type 67 activate', () {
      final log = DeliveryLog.readWorkbook(
        ExcelImportService().decodeSheets(file.readAsBytesSync()),
      )!;
      // Live state of that dairy: all 73 imported incomplete without
      // settings, every column linked, every day saved.
      final existing = <CustomerModel>[];
      final links = <String, String>{};
      final savedDays = <String, Map<String, int>>{};
      for (var i = 0; i < log.customers.length; i++) {
        final c = log.customers[i];
        existing.add(saved('r$i', c.name, phone: c.phone));
        links[DeliveryLog.importKey(c.name)] = 'r$i';
        savedDays['r$i'] = {...c.deliveriesMl};
      }
      final plans = [
        for (var i = 0; i < log.customers.length; i++)
          plan(log.customers[i], existing, links: links, savedDays: savedDays),
      ];
      DeliveryLogImportService.markBillable(plans, existing, const {}, const {});
      expect(plans.where((p) => p.conflicts.isNotEmpty), isEmpty);
      expect(plans.where((p) => p.canSetBilling).length, 73);
      expect(plans.expand((p) => p.deliveriesToCreate.keys), isEmpty);

      // The failure: setup on, but the dairy has no milk type or staff -
      // previously imported nothing and said nothing.
      final empty = ImportPricing(productId: '', milkmanId: '', ratePaise: 0);
      final problem = DeliveryLogImportService.setupProblem(
          plans: plans, pricing: empty, hasProducts: false, hasMilkmen: false);
      expect(problem, contains('no milk type or delivery staff'));
      expect(problem, contains('73 customers'));
      expect(DeliveryLogImportService.setupProblem(
          plans: plans, pricing: null, hasProducts: true, hasMilkmen: true),
          contains('Choose the milk type'));

      // After adding a milk type and staff, the confirmed setup activates
      // every customer with milk days; the 6 without stay incomplete.
      final bulk = ImportPricing(
          productId: 'buffalo', milkmanId: 'milkman_1', ratePaise: 11000);
      expect(DeliveryLogImportService.setupProblem(
          plans: plans, pricing: bulk, hasProducts: true, hasMilkmen: true),
          isNull);
      var active = 0;
      for (var i = 0; i < plans.length; i++) {
        final a = ImportActivation.of(
          pricing: bulk,
          index: i,
          suggestedMl:
              DeliveryLog.suggestedDailyMl(log.customers[i].deliveriesMl),
          address: 'Kolhapur',
        );
        if (a.activates) active++;
      }
      expect(active, 67);
    }, skip: file.existsSync() ? false : 'New.xlsx not available');

    test('no problem when nobody needs the bulk milk settings', () {
      final e = saved('c1', 'kajal',
          productId: 'buffalo', milkmanId: 'milkman_1', ratePaise: 11000);
      final p = plan(sheet('kajal'), [e]);
      DeliveryLogImportService.markBillable([p], [e], const {}, const {});
      expect(DeliveryLogImportService.setupProblem(
          plans: [p],
          pricing: ImportPricing(productId: '', milkmanId: '', ratePaise: 0),
          hasProducts: false,
          hasMilkmen: false), isNull);
    });
  });

  group('onboarding: exact incomplete reasons', () {
    LogPlan billable() {
      final e = saved('c1', 'kajal');
      final p = plan(sheet('kajal'), [e]);
      DeliveryLogImportService.markBillable([p], [e], const {}, const {});
      return p;
    }

    test('setup off, no catalog chosen, missing quantity, active', () {
      final p = billable();
      expect(p.canSetBilling, isTrue);
      expect(DeliveryLogImportService.incompleteReason(
          plan: p, pricing: null, activation: null), contains('Setup was turned off'));
      expect(DeliveryLogImportService.incompleteReason(
          plan: p,
          pricing: ImportPricing(productId: '', milkmanId: '', ratePaise: 0),
          activation: null), contains('No milk type'));
      final bulk = ImportPricing(
          productId: 'buffalo_milk', milkmanId: 'milkman_1', ratePaise: 11000);
      final none = ImportActivation.of(
          pricing: bulk, index: 0, suggestedMl: null, address: 'Kolhapur');
      expect(DeliveryLogImportService.incompleteReason(
          plan: p, pricing: bulk, activation: none), contains('daily quantity'));
      final noAddr = ImportActivation.of(
          pricing: bulk, index: 0, suggestedMl: 1000, address: '');
      expect(DeliveryLogImportService.incompleteReason(
          plan: p, pricing: bulk, activation: noAddr), contains('address'));
      final ok = ImportActivation.of(
          pricing: bulk, index: 0, suggestedMl: 1000, address: 'Kolhapur');
      expect(DeliveryLogImportService.incompleteReason(
          plan: p, pricing: bulk, activation: ok), isNull);
    });

    test('owner quantity override activates a customer without milk days', () {
      final bulk = ImportPricing(
          productId: 'buffalo_milk', milkmanId: 'milkman_1', ratePaise: 11000,
          quantityOverrides: {0: 500});
      expect(ImportActivation.of(
          pricing: bulk, index: 0, suggestedMl: null, address: 'Kolhapur')
          .activates, isTrue);
    });
  });
}
