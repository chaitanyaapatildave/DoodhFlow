import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/business/current_business.dart';
import '../models/customer_model.dart';
import 'customer_service.dart';
import 'delivery_log.dart';

/// Bulk settings chosen on the import screen and confirmed by the owner:
/// one milk type, delivery person, language and rate per litre for the
/// imported customers (some with their own rate), and the daily quantity
/// (each customer's usual quantity from its history, a quantity for
/// customers without history, or the owner's own per customer). Applied
/// only to customers without settings of their own.
///
/// A customer whose operational details are then complete (address,
/// milk type, delivery person, rate and daily quantity) becomes active
/// for business management, daily routes and billing - with or without
/// a mobile. Customer login is separate and needs a verified mobile.
class ImportPricing {
  ImportPricing({
    required this.productId,
    required this.milkmanId,
    required this.ratePaise,
    this.language = 'en',
    Map<int, int>? overrides,
    Map<int, int>? quantityOverrides,
    this.useSuggestedQuantity = true,
    this.defaultQuantityMl,
  })  : overrides = Map.unmodifiable(overrides ?? const {}),
        quantityOverrides = Map.unmodifiable(quantityOverrides ?? const {});

  final String productId;
  final String milkmanId;

  /// Language for customers that have none ('en', 'mr' or 'hi').
  final String language;

  /// Default rate per litre, in paise.
  final int ratePaise;

  /// Sheet customer index -> its own rate per litre, in paise.
  final Map<int, int> overrides;

  /// Sheet customer index -> its own daily quantity, in ml.
  final Map<int, int> quantityOverrides;

  /// Use each customer's usual quantity from its delivery history.
  final bool useSuggestedQuantity;

  /// Daily quantity (ml) when there is no own or suggested one.
  final int? defaultQuantityMl;

  int rateFor(int index) => overrides[index] ?? ratePaise;

  /// The daily quantity a customer gets, or null (it stays incomplete).
  int? quantityFor(int index, int? suggestedMl) {
    final own = quantityOverrides[index];
    if (own != null) return own;
    if (useSuggestedQuantity && suggestedMl != null) return suggestedMl;
    return defaultQuantityMl;
  }

  static bool validRate(int paise) => paise > 0 && paise <= 100000;

  static bool validQuantity(int ml) => ml > 0 && ml <= 100000;

  /// Complete bulk milk settings, for customers without their own.
  bool get canPrice =>
      productId.isNotEmpty && milkmanId.isNotEmpty && validRate(ratePaise);

  /// Valid on its own: the quantities and language, and the bulk milk
  /// settings either complete or left empty (then only customers with
  /// their own milk type and rate can be activated).
  bool get isValid =>
      ['en', 'mr', 'hi'].contains(language) &&
      (canPrice ||
          (productId.isEmpty && milkmanId.isEmpty && ratePaise == 0)) &&
      overrides.values.every(validRate) &&
      quantityOverrides.values.every(validQuantity) &&
      (defaultQuantityMl == null || validQuantity(defaultQuantityMl!));
}

/// What the bulk settings make of one customer: active with complete
/// operational details, or still incomplete (and why).
class ImportActivation {
  const ImportActivation({this.quantityMl, this.missing = const []});

  final int? quantityMl;

  /// Operational details still missing; empty means it becomes active.
  final List<String> missing;

  bool get activates => missing.isEmpty;

  /// [address] is the customer's address after the import.
  static ImportActivation of({
    required ImportPricing pricing,
    required int index,
    required int? suggestedMl,
    required String address,
  }) {
    final q = pricing.quantityFor(index, suggestedMl);
    return ImportActivation(
      quantityMl: q,
      missing: [
        if (address.trim().isEmpty) 'address',
        if (q == null || !ImportPricing.validQuantity(q)) 'daily quantity',
      ],
    );
  }
}

/// Loads what is already saved for a delivery-log sheet, plans each
/// customer column (see [DeliveryLog.plan]) and writes only new data.
class DeliveryLogImportService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final CustomerService _customerService = CustomerService();

  static const GetOptions _server = GetOptions(source: Source.server);

  DocumentReference<Map<String, dynamic>> get _business =>
      _db.collection('businesses').doc(CurrentBusiness.id);

  /// Customers the latest [planAll] matched, by id.
  final Map<String, CustomerModel> _matched = {};

  /// One plan per sheet customer, in sheet order.
  ///
  /// [resolutions]: sheet customer index -> the owner's choice for a
  /// conflict (a saved customer id, or [DeliveryLog.newCustomerChoice]).
  Future<List<LogPlan>> planAll(
    DeliveryLog log, {
    Map<int, String> resolutions = const {},
  }) async {
    final existing = await _customerService.getCustomers();
    final today = CustomerService.todayIST();
    final links = await importLinks();

    LogPlan planFor(
      int i,
      Map<String, Map<String, int>> saved,
      Set<String> invoiced,
    ) =>
        DeliveryLog.plan(
          log.customers[i],
          existing: existing,
          savedDeliveries: saved,
          invoicedMonths: invoiced,
          today: today,
          links: links,
          resolvedTo: resolutions[i],
        );

    // First pass finds which saved customers the columns refer to.
    final first = [
      for (int i = 0; i < log.customers.length; i++)
        planFor(i, const {}, const {}),
    ];

    final ids = first.map((p) => p.customerId).whereType<String>().toSet();

    final months = {
      for (final c in log.customers)
        for (final d in c.deliveriesMl.keys) d.substring(0, 7),
    };

    final saved = <String, Map<String, int>>{};
    final invoiced = <String>{};
    final unpriced = <String, List<String>>{};

    for (final id in ids) {
      final snapshot = await _business
          .collection('deliveries')
          .where('customerId', isEqualTo: id)
          .get(_server);

      saved[id] = {
        for (final doc in snapshot.docs)
          (doc.data()['date'] ?? '').toString():
              (doc.data()['deliveredQuantityMl'] as num?)?.toInt() ?? 0,
      };
      unpriced[id] = DeliveryLog.unpricedDates(
        [for (final doc in snapshot.docs) doc.data()],
        from: '0000-00-00',
        to: '9999-99-99',
      );

      for (final month in months) {
        final invoice = await _business
            .collection('invoices')
            .doc('${id}_$month')
            .get(_server);
        if (invoice.exists) invoiced.add('${id}_$month');
      }
    }

    final plans = [
      for (int i = 0; i < log.customers.length; i++)
        planFor(i, saved, invoiced),
    ];
    for (final p in plans) {
      p.deliveredToday = saved[p.customerId]?.containsKey(today) ?? false;
    }

    // Two columns must not land on the same saved customer.
    for (final p in plans) {
      final id = p.customerId;
      if (id == null) continue;
      if (plans.where((o) => o.customerId == id).length > 1) {
        p.conflicts.add('Another column matches the same customer');
        p.linkToCreate = false;
        p.fieldUpdates.clear();
        p.deliveriesToCreate.clear();
        p.noMilkToCreate.clear();
        p.blankToCreate.clear();
      }
    }

    DeliveryLog.dropSharedPhones(plans);

    markBillable(plans, existing, unpriced, invoiced);

    _matched
      ..clear()
      ..addEntries(
        existing.where((e) => ids.contains(e.id)).map((e) => MapEntry(e.id, e)),
      );

    return plans;
  }

  /// Which customers a confirmed bulk rate may set up: new ones, and
  /// saved incomplete ones with no milk type or rate yet (their unpriced
  /// imported days outside invoiced months get priced too). Customers
  /// with settings of their own - active ones, or a rate already
  /// confirmed - are never changed. Pure (unit-tested).
  static void markBillable(
    List<LogPlan> plans,
    List<CustomerModel> existing,
    Map<String, List<String>> unpriced,
    Set<String> invoiced,
  ) {
    final byId = {for (final e in existing) e.id: e};
    for (final p in plans) {
      p.canSetBilling = false;
      p.canActivateOwn = false;
      p.unpricedSaved.clear();
      if (p.conflicts.isNotEmpty) continue;
      final id = p.customerId;
      if (id == null) {
        p.canSetBilling = p.newCustomer != null;
        continue;
      }
      final e = byId[id];
      if (e == null || e.status != 'incomplete') continue;
      if (e.productId.isNotEmpty || e.milkmanId.isNotEmpty || e.ratePaise > 0) {
        // Its own complete settings are kept; only activation remains.
        p.canActivateOwn = e.productId.isNotEmpty &&
            e.milkmanId.isNotEmpty &&
            ImportPricing.validRate(e.ratePaise);
        continue;
      }
      p.canSetBilling = true;
      p.unpricedSaved.addAll([
        for (final d in unpriced[id] ?? const <String>[])
          if (!invoiced.contains('${id}_${d.substring(0, 7)}')) d,
      ]);
    }
  }

  /// Why the bulk setup cannot activate the customers that need it, or
  /// null. Never skipped silently: customers without milk settings of
  /// their own need a milk type, rate and delivery staff from the bulk
  /// setup, and those must exist in this dairy. Pure (unit-tested).
  static String? setupProblem({
    required List<LogPlan> plans,
    required ImportPricing? pricing,
    required bool hasProducts,
    required bool hasMilkmen,
  }) {
    final need = plans
        .where((p) => p.conflicts.isEmpty && p.canSetBilling)
        .length;
    if (need == 0 || (pricing != null && pricing.canPrice)) return null;
    if (!hasProducts || !hasMilkmen) {
      return 'This dairy has no '
          '${!hasProducts && !hasMilkmen ? 'milk type or delivery staff' : !hasProducts ? 'milk type' : 'delivery staff'}'
          ' yet, so the $need customers without their own settings cannot '
          'be activated. Create ${!hasProducts ? 'a milk type' : ''}'
          '${!hasProducts && !hasMilkmen ? ' and ' : ''}'
          '${!hasMilkmen ? 'a delivery person' : ''} in the setup card above, then import '
          'again.';
    }
    return '$need customers have no milk type or rate yet. Choose the milk '
        'type, rate and delivery staff to activate them.';
  }

  /// Whether [apply] with [pricing] makes the customer of [plan] active.
  bool activates(
    LogPlan plan,
    ImportPricing? pricing,
    int index,
    int? suggestedMl,
  ) {
    if (pricing == null || plan.conflicts.isNotEmpty) return false;
    final eligible = plan.canActivateOwn ||
        (plan.canSetBilling && pricing.canPrice);
    return eligible &&
        activationFor(plan, pricing, index, suggestedMl).activates;
  }

  /// The exact reason a customer of [plan] stays incomplete after [apply]
  /// with [pricing], or null when it becomes (or already is) active.
  /// Pure (unit-tested).
  static String? incompleteReason({
    required LogPlan plan,
    required ImportPricing? pricing,
    required ImportActivation? activation,
  }) {
    if (plan.conflicts.isNotEmpty) return 'Needs your choice: ${plan.conflicts.first}';
    if (!plan.canSetBilling && !plan.canActivateOwn) return null;
    if (pricing == null) {
      return 'Setup was turned off: no milk type, rate, staff or quantity applied';
    }
    if (plan.canSetBilling && !pricing.canPrice) {
      return 'No milk type, rate or delivery staff chosen in the setup';
    }
    final missing = activation?.missing ?? const <String>[];
    if (missing.isEmpty) return null;
    return 'Missing ${missing.join(' and ')}'
        '${missing.contains('daily quantity') ? ' (no milk days in the sheet; enter a quantity)' : ''}';
  }

  /// The saved rate of a customer matched by the latest [planAll].
  int savedRate(String? customerId) => _matched[customerId]?.ratePaise ?? 0;

  /// Saved import links: sheet column key -> customer id.
  Future<Map<String, String>> importLinks() async {
    final snapshot = await _business.collection('importLinks').get(_server);
    return {
      for (final doc in snapshot.docs)
        if ((doc.data()['customerId'] ?? '').toString().isNotEmpty)
          doc.id: doc.data()['customerId'].toString(),
    };
  }

  // ==========================================
  // PRICING IMPORTED DAYS
  // ==========================================

  Future<List<Map<String, dynamic>>> _customerDeliveries(String id) async {
    final snapshot = await _business
        .collection('deliveries')
        .where('customerId', isEqualTo: id)
        .get(_server);
    return [for (final doc in snapshot.docs) doc.data()];
  }

  /// Imported days of [customerId] that still have no rate, any month.
  Future<List<String>> unpricedImportedDates(String customerId) async {
    return DeliveryLog.unpricedDates(
      await _customerDeliveries(customerId),
      from: '0000-00-00',
      to: '9999-99-99',
    );
  }

  /// Applies the owner-confirmed [ratePaise] to imported, still unpriced
  /// days from [from] to [to]. Invoiced months are left untouched.
  /// Returns how many days were priced.
  Future<int> priceImported({
    required String customerId,
    required int ratePaise,
    required String from,
    required String to,
  }) async {
    if (ratePaise <= 0 || ratePaise > 100000) {
      throw ArgumentError('Invalid milk rate.');
    }
    if (from.compareTo(to) > 0) {
      throw ArgumentError('Start date is after end date.');
    }

    final customerDoc = await _business
        .collection('customers')
        .doc(customerId)
        .get(_server);
    final customer = customerDoc.data();
    if (customer == null || !CustomerModel.billingReadyData(customer)) {
      throw StateError('Set the milk type, delivery person and rate first.');
    }

    final deliveries = await _customerDeliveries(customerId);

    final invoiced = <String>{};
    final months = {
      for (final d in deliveries) '${d['date']}'.substring(0, 7),
    };
    for (final month in months) {
      final invoice = await _business
          .collection('invoices')
          .doc('${customerId}_$month')
          .get(_server);
      if (invoice.exists) invoiced.add(month);
    }

    final dates = DeliveryLog.unpricedDates(
      deliveries,
      from: from,
      to: to,
      invoicedMonths: invoiced,
    );

    final ref = _business.collection('deliveries');
    for (int i = 0; i < dates.length; i += 400) {
      final batch = _db.batch();
      for (final date in dates.skip(i).take(400)) {
        batch.update(ref.doc('${customerId}_$date'), {
          'ratePaise': ratePaise,
          'productId': customer['productId'],
          'milkmanId': customer['milkmanId'],
          'pricedAt': FieldValue.serverTimestamp(),
        });
      }
      await batch.commit();
    }

    return dates.length;
  }

  /// What the bulk settings make of a customer of the latest [planAll]:
  /// active, or incomplete with the details still missing.
  ImportActivation activationFor(
    LogPlan plan,
    ImportPricing pricing,
    int index,
    int? suggestedMl,
  ) {
    final address = (plan.fieldUpdates['address']) ??
        (plan.newCustomer?['address'] as String?) ??
        _matched[plan.customerId]?.address ??
        '';
    return ImportActivation.of(
      pricing: pricing,
      index: index,
      suggestedMl: suggestedMl,
      address: address,
    );
  }

  /// Saves one customer's plan; returns the number of delivery days
  /// saved or priced. Existing records are never overwritten: a new
  /// customer and its deliveries are saved in one batch, rules refuse to
  /// create a delivery that already exists, and an imported day is
  /// priced only once (from no rate to the confirmed rate).
  ///
  /// With [pricing] (confirmed by the owner), a customer it may set up
  /// ([LogPlan.canSetBilling]) gets the milk type, delivery person and
  /// rate (the rate for sheet customer [index]), and its imported milk
  /// days carry that rate, so its bill can be made. The customer stays
  /// incomplete (no login, no daily route) until a mobile is added.
  ///
  /// [blanksAsNoMilk]: the owner explicitly chose to save blank and "."
  /// cells as no-milk days; otherwise they are not saved.
  ///
  /// [suggestedMl]: the customer's usual daily quantity from the sheet
  /// ([DeliveryLog.suggestedDailyMl]).
  Future<int> apply(
    LogPlan plan, {
    ImportPricing? pricing,
    int index = 0,
    bool blanksAsNoMilk = false,
    int? suggestedMl,
  }) async {
    if (pricing != null && !pricing.isValid) {
      throw ArgumentError('Invalid milk type, delivery person or rate.');
    }
    final priced = pricing != null && plan.canSetBilling && pricing.canPrice;
    final ownSettings = pricing != null && plan.canActivateOwn;
    if (!plan.hasChangesWith(
          pricing: priced || ownSettings,
          blanks: blanksAsNoMilk,
        ) ||
        plan.conflicts.isNotEmpty) {
      return 0;
    }

    final customers = _business.collection('customers');
    final deliveries = _business.collection('deliveries');

    final ref = plan.customerId == null
        ? customers.doc()
        : customers.doc(plan.customerId);

    final String productId;
    final String milkmanId;
    final int ratePaise = priced ? pricing.rateFor(index) : 0;

    if (priced) {
      productId = pricing.productId;
      milkmanId = pricing.milkmanId;
    } else if (plan.newCustomer != null) {
      productId = '';
      milkmanId = '';
    } else {
      final match = _matched[plan.customerId];
      if (match == null) throw StateError('Customer not found.');
      productId = match.productId;
      milkmanId = match.milkmanId;
    }

    // With the bulk settings, a customer with complete operational
    // details becomes active (mobile optional); otherwise it stays
    // incomplete with only the billing details.
    final activation = priced || ownSettings
        ? activationFor(plan, pricing, index, suggestedMl)
        : null;
    final activate = activation?.activates ?? false;
    final today = CustomerService.todayIST();
    // The rate the customer is activated at: the confirmed bulk rate, or
    // its own (kept unchanged).
    final activationRate =
        priced ? ratePaise : (_matched[plan.customerId]?.ratePaise ?? 0);

    final billing = <String, dynamic>{
      if (priced) ...{
        'productId': productId,
        'milkmanId': milkmanId,
        'ratePaise': ratePaise,
      },
      if (activate) ...{
        'status': 'active',
        'dailyQuantityMl': activation!.quantityMl!,
        if (((plan.newCustomer?['language'] as String?) ??
                _matched[plan.customerId]?.language ??
                '')
            .isEmpty)
          'language': pricing!.language,
      },
    };

    final writes = <void Function(WriteBatch)>[];

    if (plan.newCustomer != null) {
      writes.add(
        (b) => b.set(ref, {
          ...plan.newCustomer!,
          ...billing,
          'businessId': CurrentBusiness.id,
          'createdAt': FieldValue.serverTimestamp(),
        }),
      );
    } else if (plan.fieldUpdates.isNotEmpty || billing.isNotEmpty) {
      writes.add(
        (b) => b.update(ref, {
          ...plan.fieldUpdates,
          ...billing,
          'updatedAt': FieldValue.serverTimestamp(),
        }),
      );
    }

    // The column's import link, in the same batch as the customer, so a
    // later upload always finds this customer again (never a duplicate).
    if (plan.linkToCreate) {
      final sheetName = (plan.newCustomer?['name'] as String?) ??
          _matched[plan.customerId]?.name ??
          '';
      writes.add(
        (b) => b.set(_business.collection('importLinks').doc(plan.importKey), {
          'customerId': ref.id,
          'sheetName': sheetName.length > 100
              ? sheetName.substring(0, 100)
              : sheetName,
          'createdAt': FieldValue.serverTimestamp(),
        }),
      );
    }

    // Activation is recorded in the rate history, in the same batch, as
    // the rules require: on registration for a new customer, as a
    // settings change (from today) for a saved one.
    if (activate) {
      final start = (plan.newCustomer?['deliveryStartDate'] as String?) ??
          _matched[plan.customerId]?.deliveryStartDate ??
          today;
      final isNew = plan.newCustomer != null;
      final day = isNew
          ? (start.compareTo(today) > 0 ? start : today)
          // Today's delivery keeps the old settings: from tomorrow.
          : (plan.deliveredToday ? CustomerService.nextDay(today) : today);
      if (!isNew && start.compareTo(today) > 0) {
        throw StateError('Delivery starts after today; activate it then.');
      }
      final history = _customerService.buildRateHistory(
        customerId: ref.id,
        productId: productId,
        milkmanId: milkmanId,
        dailyQuantityMl: activation!.quantityMl!,
        ratePaise: activationRate,
        effectiveDate: day,
        source: isNew ? 'customer_registration' : 'customer_settings_update',
      );
      writes.add((b) => b.set(ref.collection('rateHistory').doc(day), history));
    }

    final dates = plan.deliveriesToCreate.keys.toList()..sort();
    for (final date in dates) {
      final ml = plan.deliveriesToCreate[date]!;
      writes.add(
        (b) => b.set(deliveries.doc('${ref.id}_$date'), {
          'customerId': ref.id,
          'milkmanId': milkmanId,
          'productId': productId,
          'date': date,
          'scheduledQuantityMl': ml,
          'deliveredQuantityMl': ml,
          // Without a confirmed rate billing stays blocked for the day.
          'ratePaise': ratePaise,
          'status': 'delivered',
          'source': 'excel_import',
          if (priced) 'pricedAt': FieldValue.serverTimestamp(),
          'createdAt': FieldValue.serverTimestamp(),
        }),
      );
    }

    final noMilk = {
      ...plan.noMilkToCreate,
      if (blanksAsNoMilk) ...plan.blankToCreate,
    }.toList()
      ..sort();
    for (final date in noMilk) {
      writes.add(
        (b) => b.set(deliveries.doc('${ref.id}_$date'), {
          'customerId': ref.id,
          'milkmanId': milkmanId,
          'productId': productId,
          'date': date,
          'scheduledQuantityMl': 0,
          'deliveredQuantityMl': 0,
          'ratePaise': 0,
          'status': 'missed',
          'source': 'excel_import',
          'createdAt': FieldValue.serverTimestamp(),
        }),
      );
    }

    final reprice = priced ? (plan.unpricedSaved.toList()..sort()) : <String>[];
    for (final date in reprice) {
      writes.add(
        (b) => b.update(deliveries.doc('${ref.id}_$date'), {
          'ratePaise': ratePaise,
          'productId': productId,
          'milkmanId': milkmanId,
          'pricedAt': FieldValue.serverTimestamp(),
        }),
      );
    }

    // The customer write comes first, so its deliveries can be checked
    // against it (rules use getAfter).
    for (int i = 0; i < writes.length; i += 400) {
      final batch = _db.batch();
      for (final write in writes.skip(i).take(400)) {
        write(batch);
      }
      await batch.commit();
    }

    return dates.length + noMilk.length + reprice.length;
  }
}
