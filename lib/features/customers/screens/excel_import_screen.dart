import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import '../../../app/theme/app_theme.dart';
import '../services/customer_service.dart';
import '../services/excel_import_service.dart';
import '../services/delivery_log.dart';
import '../services/delivery_log_import_service.dart';
import '../../../core/l10n/app_language.dart';
import '../../management/models/catalog_models.dart';
import '../../management/services/catalog_service.dart';

class ExcelImportScreen extends StatefulWidget {
  const ExcelImportScreen({super.key});

  @override
  State<ExcelImportScreen> createState() => _ExcelImportScreenState();
}

class _ExcelImportScreenState extends State<ExcelImportScreen> {
  final _excelService = ExcelImportService();
  final _customerService = CustomerService();
  final _logService = DeliveryLogImportService();

  List<Map<String, String>> _records = [];

  /// Set when the file is a delivery log (dates x customer columns).
  DeliveryLog? _log;

  /// What an import of [_log] would save, one plan per customer.
  List<LogPlan> _plans = [];

  // Optional bulk billing settings for the imported customers.
  final _catalog = CatalogService();
  List<ProductModel> _products = [];
  List<MilkmanModel> _milkmen = [];
  bool _bulk = false;
  String? _productId;
  String? _milkmanId;
  final _rate = TextEditingController();

  /// Sheet customer index -> its own rate per litre, in paise.
  final Map<int, int> _overrides = {};

  /// Sheet customer index -> owner's choice for a matching conflict.
  final Map<int, String> _resolutions = {};

  /// Owner's explicit choice: save blank and "." cells as no-milk days.
  bool _blanksAsNoMilk = false;

  // Daily quantity for activation: each customer's usual quantity from
  // its history (suggested), else the default below, else its own.
  bool _useSuggested = true;
  final _defaultQty = TextEditingController();
  final Map<int, int> _qtyOverrides = {};
  String _language = 'en';

  static int? mlOf(String litres) {
    final v = double.tryParse(litres.trim());
    if (v == null || !v.isFinite) return null;
    final ml = (v * 1000).round();
    return ImportPricing.validQuantity(ml) ? ml : null;
  }

  /// The owner resolves a matching conflict: one of the saved customers,
  /// or a new customer. Nothing is saved until the import is confirmed.
  Future<void> resolveConflict(int index) async {
    final log = _log;
    if (log == null || index >= _plans.length) return;
    final plan = _plans[index];
    final c = log.customers[index];
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text('Who is "${c.name}" in the sheet?'),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              '${plan.conflicts.join('\n')}\n'
              'Sheet mobile: ${c.phone.isEmpty ? 'none' : c.phone}',
            ),
          ),
          for (final e in plan.candidates)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, e.id),
              child: Text(
                '${e.name} · ${e.phoneLabel} · ${e.status} · ${e.rateLabel}',
              ),
            ),
          SimpleDialogOption(
            onPressed: () =>
                Navigator.pop(context, DeliveryLog.newCustomerChoice),
            child: Text(tr('A different person: add a new customer')),
          ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    _resolutions[index] = choice;
    setState(() => _loading = true);
    try {
      final plans = await _logService.planAll(log, resolutions: _resolutions);
      if (!mounted) return;
      setState(() {
        _plans = plans;
        _records = logRecords(
          log,
          plans,
          pricing: _bulk,
          blanks: _blanksAsNoMilk,
        );
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  int? suggestedFor(int index) {
    final log = _log;
    if (log == null || index >= log.customers.length) return null;
    return DeliveryLog.suggestedDailyMl(log.customers[index].deliveriesMl);
  }

  @override
  void dispose() {
    _rate.dispose();
    _defaultQty.dispose();
    super.dispose();
  }

  static int? paiseOf(String rupees) {
    final v = double.tryParse(rupees.trim());
    if (v == null || !v.isFinite) return null;
    final p = (v * 100).round();
    return ImportPricing.validRate(p) ? p : null;
  }

  /// The bulk settings as entered, or null when off or not valid yet.
  ImportPricing? get _pricing {
    if (!_bulk) return null;
    // Milk settings are needed only for customers without their own;
    // left all empty, only those with their own can be activated.
    final noMilk = _productId == null &&
        _milkmanId == null &&
        _rate.text.trim().isEmpty;
    final rate = noMilk ? 0 : paiseOf(_rate.text);
    if (!noMilk && (_productId == null || _milkmanId == null || rate == null)) {
      return null;
    }
    final defaultQty = _defaultQty.text.trim().isEmpty
        ? null
        : mlOf(_defaultQty.text);
    if (_defaultQty.text.trim().isNotEmpty && defaultQty == null) return null;
    return ImportPricing(
      productId: _productId ?? '',
      milkmanId: _milkmanId ?? '',
      ratePaise: rate!,
      language: _language,
      overrides: _overrides,
      quantityOverrides: _qtyOverrides,
      useSuggestedQuantity: _useSuggested,
      defaultQuantityMl: defaultQty,
    );
  }

  /// Owner-entered milk type, saved via [CatalogService.addProduct]
  /// (same rules as Management), then selected.
  Future<void> createMilkType() async {
    final name = TextEditingController();
    final rate = TextEditingController();
    String? error;
    final created = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: Text(tr('Create Milk Type')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                decoration: InputDecoration(labelText: tr('Milk name')),
              ),
              TextField(
                controller: rate,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration:
                    InputDecoration(labelText: tr('Rate per Litre (₹)')),
              ),
              if (error != null)
                Text(error!, style: const TextStyle(color: AppTheme.error)),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('Cancel')),
            ),
            FilledButton(
              onPressed: () async {
                final r = double.tryParse(rate.text.trim());
                final paise = r == null ? null : (r * 100).round();
                final e = CatalogService.validateName(name.text) ??
                    CatalogService.validateRate(paise);
                if (e != null) return setLocal(() => error = e);
                try {
                  final id = await _catalog.addProduct(
                    name: name.text,
                    unit: 'litre',
                    ratePaise: paise!,
                  );
                  if (context.mounted) Navigator.pop(context, id);
                } catch (x) {
                  setLocal(() => error = x is StateError
                      ? x.message
                      : 'Unable to save milk type.');
                }
              },
              child: Text(tr('Create')),
            ),
          ],
        ),
      ),
    );
    if (created == null || !mounted) return;
    await loadCatalog(force: true);
    if (!mounted) return;
    setState(() {
      _productId = created;
      final p = _products.where((x) => x.id == created).firstOrNull;
      if (p != null) _rate.text = (p.ratePaise / 100).toStringAsFixed(2);
    });
    refreshRecords();
  }

  /// Owner-entered delivery person, saved via [CatalogService.addMilkman],
  /// then selected.
  Future<void> createDeliveryPerson() async {
    final name = TextEditingController();
    final phone = TextEditingController();
    String? error;
    final created = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: Text(tr('Create Delivery Person')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                decoration: InputDecoration(labelText: tr('Name')),
              ),
              TextField(
                controller: phone,
                keyboardType: TextInputType.phone,
                decoration:
                    InputDecoration(labelText: tr('Mobile (optional)')),
              ),
              if (error != null)
                Text(error!, style: const TextStyle(color: AppTheme.error)),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('Cancel')),
            ),
            FilledButton(
              onPressed: () async {
                final e = CatalogService.validateName(name.text) ??
                    CatalogService.validatePhone(phone.text);
                if (e != null) return setLocal(() => error = e);
                try {
                  final id = await _catalog.addMilkman(
                    name: name.text,
                    phone: phone.text,
                  );
                  if (context.mounted) Navigator.pop(context, id);
                } catch (x) {
                  setLocal(() => error = x is StateError
                      ? x.message
                      : 'Unable to save delivery person.');
                }
              },
              child: Text(tr('Create')),
            ),
          ],
        ),
      ),
    );
    if (created == null || !mounted) return;
    await loadCatalog(force: true);
    if (!mounted) return;
    setState(() => _milkmanId = created);
    refreshRecords();
  }

  Future<void> loadCatalog({bool force = false}) async {
    if (!force && _products.isNotEmpty && _milkmen.isNotEmpty) return;
    try {
      final products = await _catalog.getProducts();
      final milkmen = await _catalog.getMilkmen();
      if (!mounted) return;
      setState(() {
        _products = products.where((p) => p.isActive).toList();
        _milkmen = milkmen.where((m) => m.isActive).toList();
      });
    } catch (e) {
      debugPrint('Import catalog error: $e');
    }
  }

  void refreshRecords() {
    final log = _log;
    if (log == null) return;
    setState(() {
      _records = logRecords(
        log,
        _plans,
        pricing: _bulk,
        blanks: _blanksAsNoMilk,
      );
    });
  }

  String? _fileName;
  String? _error;

  bool _loading = false;
  bool _importing = false;

  Future<void> downloadTemplate() async {
    if (_loading || _importing) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    String stage = 'Loading Excel asset';

    try {
      final data = await rootBundle.load(
        'assets/templates/customer_import_template.xlsx',
      );

      final bytes = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );

      debugPrint('Excel asset loaded: ${bytes.length} bytes');

      stage = 'Saving Excel file';

      final path = await FilePicker.saveFile(
        fileName: 'customer_import_template.xlsx',
        bytes: bytes,
        mimeType:
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      );

      if (!mounted) return;

      if (path != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr('Excel template saved successfully!')),
            backgroundColor: AppTheme.success,
          ),
        );
      }
    } catch (e) {
      debugPrint('Template error at $stage: $e');

      if (mounted) {
        setState(() {
          _error = '$stage failed: $e';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  Future<void> pickExcel() async {
    if (_loading) return;

    setState(() {
      _loading = true;
      _error = null;
      _records = [];
      _fileName = null;
      _log = null;
      _plans = [];
      _overrides.clear();
      _qtyOverrides.clear();
      _resolutions.clear();
      _blanksAsNoMilk = false;
    });

    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['xlsx'],
      );

      if (file == null) return;

      final bytes = await file.readAsBytes();

      if (bytes.length > 5 * 1024 * 1024) {
        throw const FormatException('Select an Excel file smaller than 5 MB.');
      }

      final sheets = _excelService.decodeSheets(bytes);

      // Every worksheet is read; months come from the dates themselves.
      final log = DeliveryLog.readWorkbook(sheets);

      if (log != null) {
        final plans = await _logService.planAll(log);
        _resolutions.clear();

        if (!mounted) return;

        setState(() {
          _log = log;
          _plans = plans;
          _fileName = file.name;
          _records = logRecords(
            log,
            plans,
            pricing: _bulk,
            blanks: _blanksAsNoMilk,
          );
        });
        await loadCatalog();

        return;
      }

      _log = null;

      final rows = sheets.values.first;

      final records = _excelService.readRows(rows);

      final customers = await _customerService.getCustomers();

      final products = await _customerService.getProducts();

      final milkmen = await _customerService.getMilkmen();

      final existingPhones = customers
          .map((c) => c.phone.trim())
          .where((p) => p.isNotEmpty)
          .toSet();

      final milkProducts = products
          .where(
            (p) =>
                ['litre', 'liter', 'l', 'L'].contains(p['unit']) ||
                ['cow', 'buffalo'].contains(p['id']),
          )
          .toList();

      final today = CustomerService.todayIST();

      final seenPhones = <String>{};

      for (final row in records) {
        // Normalises the row in place (phone, product, dates, defaults).
        var reason = ExcelImportService.resolveRow(
          row,
          products: milkProducts,
          milkmen: milkmen,
          today: today,
        );

        final phone = row['phone'] ?? '';

        if (reason == null &&
            (existingPhones.contains(phone) || seenPhones.contains(phone))) {
          reason = 'Duplicate mobile number';
        }

        row['status'] = reason == null ? 'Valid' : 'Invalid';

        row['reason'] = reason ?? '';

        if (reason == null) {
          seenPhones.add(phone);
        }
      }

      if (!mounted) return;

      setState(() {
        _fileName = file.name;
        _records = records;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
        });
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  /// Preview rows for a delivery log, one per customer column, shown with
  /// the existing preview list.
  static List<Map<String, String>> logRecords(
    DeliveryLog log,
    List<LogPlan> plans, {
    bool pricing = false,
    bool blanks = false,
  }) {
    String columnName(int c) {
      var n = c + 1;
      var s = '';
      while (n > 0) {
        s = String.fromCharCode(65 + (n - 1) % 26) + s;
        n = (n - 1) ~/ 26;
      }
      return s;
    }

    return [
      for (int i = 0; i < log.customers.length; i++)
        () {
          final c = log.customers[i];
          final p = plans[i];
          // The mobile that will be saved (a shared one is dropped).
          final saved = (p.newCustomer?['phone'] as String?) ?? c.phone;
          final phone = saved.isEmpty ? 'No mobile' : saved;
          final total = c.deliveriesMl.values.fold<int>(0, (a, b) => a + b);
          final noMilk = p.noMilkToCreate.length;
          final blank = p.blankToCreate.length;
          final summary = '$phone · ${c.deliveriesMl.length} days · '
              '${total / 1000} L'
              '${noMilk == 0 ? '' : ' · $noMilk days with 0'}'
              '${blank == 0 ? '' : blanks ? ' · $blank blank days as no milk' : ' · $blank blank days not saved'}';

          final String status;
          final String reason;

          if (p.conflicts.isNotEmpty) {
            status = 'Invalid';
            reason = p.conflicts.join('\n');
          } else if (!p.hasChangesWith(pricing: pricing, blanks: blanks)) {
            status = 'Skipped';
            reason = 'Already saved ($summary)';
          } else {
            status = 'Valid';
            reason = '';
          }

          return {
            'rowNumber': '${log.headerRow + 1}, column ${columnName(c.column)}',
            // Where the customer is: sheet(s) and column(s).
            'where': log.sheets.length > 1 || c.source.startsWith('Row')
                ? c.source
                : 'Row ${log.headerRow + 1}, ${c.source}',
            'name': c.name,
            'phone': p.customerId == null
                ? '$summary · new customer'
                : '$summary · ${p.deliveriesToCreate.length} new days',
            'logIndex': '$i',
            'status': status,
            'reason': reason,
            // Imported anyway; shown so the owner can correct it later.
            'warning': p.warnings.join('\n'),
            // The bulk rate may be applied to this customer.
            'priceable': p.canSetBilling
                ? 'yes'
                : p.canActivateOwn
                    ? 'own'
                    : '',
            // The owner can resolve this conflict by choosing.
            'resolvable': p.candidates.isNotEmpty ? 'yes' : '',
          };
        }(),
    ];
  }

  /// Saves a delivery log: plans again against fresh data, so a second
  /// upload or a parallel change never duplicates anything.
  Future<void> importLog(DeliveryLog log, ImportPricing? pricing) async {
    int customersCreated = 0;
    int customersUpdated = 0;
    int deliveriesSaved = 0;
    int skipped = 0;
    int conflicts = 0;
    int failed = 0;

    int customersPriced = 0;
    int activated = 0;
    int saved = 0;

    final plans =
        await _logService.planAll(log, resolutions: _resolutions);
    final fresh = logRecords(
      log,
      plans,
      pricing: pricing != null,
      blanks: _blanksAsNoMilk,
    );

    for (int i = 0; i < plans.length; i++) {
      final plan = plans[i];
      final row = _records[i];

      if (row['status'] != 'Valid' || fresh[i]['status'] != 'Valid') {
        if (fresh[i]['status'] == 'Skipped') skipped++;
        if (fresh[i]['status'] == 'Invalid') conflicts++;
        _records[i] = fresh[i];
        continue;
      }

      try {
        deliveriesSaved +=
            await _logService.apply(
              plan,
              pricing: pricing,
              index: i,
              blanksAsNoMilk: _blanksAsNoMilk,
              suggestedMl: DeliveryLog.suggestedDailyMl(
                log.customers[i].deliveriesMl,
              ),
            );
        final suggested =
            DeliveryLog.suggestedDailyMl(log.customers[i].deliveriesMl);
        if (_logService.activates(plan, pricing, i, suggested)) activated++;
        saved++;
        if (pricing != null && plan.canSetBilling && pricing.canPrice) {
          customersPriced++;
        }

        if (plan.newCustomer != null) {
          customersCreated++;
        } else if (plan.fieldUpdates.isNotEmpty ||
            plan.deliveriesToCreate.isNotEmpty) {
          customersUpdated++;
        }

        row['status'] = 'Imported';
        final why = DeliveryLogImportService.incompleteReason(
          plan: plan,
          pricing: pricing,
          activation: pricing == null
              ? null
              : _logService.activationFor(plan, pricing, i, suggested),
        );
        row['reason'] = why == null
            ? 'Imported and active'
            : 'Imported, still incomplete: $why';
      } catch (e) {
        failed++;
        row['status'] = 'Failed';
        row['reason'] = 'Unable to save customer: $e';
        debugPrint('Delivery log import failed for ${row['name']}: $e');
      }

      if (!mounted) return;
      setState(() {});
    }

    if (!mounted) return;

    // Customers of this file that are still not active after the import.
    final after = await _logService.planAll(log, resolutions: _resolutions);
    if (!mounted) return;
    final stillIncomplete = [
      for (int i = 0; i < after.length; i++)
        if (after[i].conflicts.isEmpty &&
            (after[i].canSetBilling || after[i].canActivateOwn))
          i,
    ].length;

    await showDialog<void>(
      barrierDismissible: false,
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Import Report')),
        content: Text(
          'New customers: $customersCreated\n'
          'Customers updated: $customersUpdated\n'
          'Customers activated: $activated\n'
          'Delivery days saved or priced: $deliveriesSaved\n'
          '${pricing == null ? '' : 'Customers billed at the confirmed rate: $customersPriced\n'}'
          'Already saved (skipped): $skipped\n'
          'Conflicts (not saved): $conflicts\n'
          'Failed: $failed'
          '${stillIncomplete == 0 ? '' : '\n\n$stillIncomplete customers are still incomplete: ${pricing == null ? 'turn on "Set up and activate imported customers" and upload again' : 'see the reason shown for each customer'}.'}',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Done')),
          ),
        ],
      ),
    );

    // Anything saved (also activation alone): back, so the customer
    // list and dashboard reload from the server.
    if (mounted && saved > 0) {
      Navigator.pop(context, true);
    }
  }

  /// Review of the bulk rate before it is applied to past deliveries.
  Future<bool> confirmPricing(ImportPricing pricing) async {
    final log = _log!;
    int customers = 0;
    int days = 0;
    int ml = 0;
    int paise = 0;
    int active = 0;
    int ownCount = 0;
    final incomplete = <String>[];
    final suggested = <int, int>{};
    for (int i = 0; i < _plans.length; i++) {
      final p = _plans[i];
      if (p.conflicts.isNotEmpty) continue;
      final own = p.canActivateOwn;
      if (!own && !(p.canSetBilling && pricing.canPrice)) continue;
      customers++;
      final c = log.customers[i];
      final a = _logService.activationFor(p, pricing, i, suggestedFor(i));
      if (a.activates) {
        active++;
        suggested[a.quantityMl!] = (suggested[a.quantityMl!] ?? 0) + 1;
      } else {
        incomplete.add('${c.name} (${a.missing.join(', ')})');
      }
      if (own) {
        ownCount++;
        continue;
      }
      final dates = {...p.deliveriesToCreate.keys, ...p.unpricedSaved};
      for (final d in dates) {
        final q = p.deliveriesToCreate[d] ?? c.deliveriesMl[d] ?? 0;
        days++;
        ml += q;
        paise += (q * pricing.rateFor(i) / 1000).round();
      }
    }
    final product =
        _products.where((x) => x.id == pricing.productId).firstOrNull;
    final milkman =
        _milkmen.where((x) => x.id == pricing.milkmanId).firstOrNull;
    var agreed = false;

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: Text(tr('Confirm rate for past deliveries')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (product != null) Text('Milk type: ${product.name}'),
                if (milkman != null) Text('Delivery person: ${milkman.name}'),
                if (pricing.canPrice)
                  Text('Rate: ₹${(pricing.ratePaise / 100).toStringAsFixed(2)} per litre'),
                if (ownCount > 0)
                  Text('$ownCount customers keep their own milk type, rate '
                      'and delivery person'),
                if (pricing.overrides.isNotEmpty)
                  Text('${pricing.overrides.length} customers have their own rate'),
                const SizedBox(height: 8),
                Text('Customers: $customers'),
                Text('Become active (routes and billing): $active'),
                if (suggested.isNotEmpty)
                  Text('Daily quantity: ${(suggested.entries.toList()..sort((a, b) => a.key.compareTo(b.key))).map((e) => '${e.key / 1000} L × ${e.value}').join(', ')}'),
                if (incomplete.isNotEmpty)
                  Text('Stay incomplete (not on routes): ${incomplete.length}\n'
                      '${incomplete.take(10).join('\n')}'
                      '${incomplete.length > 10 ? '\n…' : ''}'),
                Text('Delivery days priced: $days'),
                Text('Milk: ${ml / 1000} L'),
                Text('Amount: ₹${(paise / 100).toStringAsFixed(2)}'),
                const SizedBox(height: 8),
                Text(tr('Customers that already have their own milk type or '
                    'rate keep it. Billed months are not changed. Once '
                    'applied, these days keep this rate. Active customers '
                    'join the daily route from today; a mobile is not '
                    'needed, but customer login needs a verified mobile.')),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: agreed,
                  onChanged: (v) => setDialog(() => agreed = v ?? false),
                  title: Text(tr('I confirm this rate for these past deliveries '
                      'and these daily quantities')),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('Cancel')),
            ),
            FilledButton(
              onPressed: agreed ? () => Navigator.pop(context, true) : null,
              child: Text(tr('Import and apply rate')),
            ),
          ],
        ),
      ),
    );
    return ok == true;
  }

  Future<void> editOverride(
    int index,
    String name, {
    bool ownRate = false,
  }) async {
    final pricing = _pricing;
    if (pricing == null) return;
    final c = TextEditingController(
      text: _overrides[index] == null
          ? ''
          : (_overrides[index]! / 100).toStringAsFixed(2),
    );
    final q = TextEditingController(
      text: _qtyOverrides[index] == null
          ? ''
          : '${_qtyOverrides[index]! / 1000}',
    );
    final usual = suggestedFor(index);
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(name),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!ownRate)
              TextField(
                controller: c,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: tr('Rate per Litre (₹)'),
                  helperText: 'Empty: ₹${(pricing.ratePaise / 100).toStringAsFixed(2)} (default)',
                ),
              )
            else
              Text(tr('Keeps its own milk type, rate and delivery person.')),
            TextField(
              controller: q,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: tr('Daily Quantity (Litres)'),
                helperText: usual == null
                    ? 'No milk days in the sheet'
                    : 'Usual from the sheet: ${usual / 1000} L',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Save')),
          ),
        ],
      ),
    );
    final rateText = c.text;
    final qtyText = q.text;
    c.dispose();
    q.dispose();
    if (result != true || !mounted) return;
    final paise = rateText.trim().isEmpty ? null : paiseOf(rateText);
    final ml = qtyText.trim().isEmpty ? null : mlOf(qtyText);
    if ((rateText.trim().isNotEmpty && paise == null) ||
        (qtyText.trim().isNotEmpty && ml == null)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Enter a valid amount'))),
      );
      return;
    }
    setState(() {
      paise == null ? _overrides.remove(index) : _overrides[index] = paise;
      ml == null ? _qtyOverrides.remove(index) : _qtyOverrides[index] = ml;
    });
  }

  Widget bulkCard() {
    final priceable =
        _records.where((r) => r['priceable'] == 'yes' && r['status'] == 'Valid').length;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _bulk,
              title: Text(tr('Set up and activate imported customers')),
              subtitle: Text(tr('Milk type, rate, delivery staff and daily '
                  'quantity for all of them at once. Customers become active '
                  'with or without a mobile; login needs a verified mobile.')),
              onChanged: _importing
                  ? null
                  : (v) {
                      _bulk = v;
                      refreshRecords();
                    },
            ),
            if (_bulk && (_products.isEmpty || _milkmen.isEmpty))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  tr('This dairy has no milk type or delivery staff yet. '
                      'Create them here to activate the imported customers.'),
                  style: const TextStyle(color: AppTheme.error),
                ),
              ),
            if (_bulk)
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _importing ? null : createMilkType,
                    icon: const Icon(Icons.add),
                    label: Text(tr('Create Milk Type')),
                  ),
                  OutlinedButton.icon(
                    onPressed: _importing ? null : createDeliveryPerson,
                    icon: const Icon(Icons.person_add_alt),
                    label: Text(tr('Create Delivery Person')),
                  ),
                ],
              ),
            if (_bulk) ...[
              DropdownButtonFormField<String>(
                key: ValueKey('product_${_productId}_${_products.length}'),
                initialValue: _productId,
                decoration: InputDecoration(labelText: tr('Milk Type')),
                items: [
                  for (final p in _products)
                    DropdownMenuItem(
                      value: p.id,
                      child: Text('${p.name} (₹${(p.ratePaise / 100).toStringAsFixed(2)}/L)'),
                    ),
                ],
                onChanged: (v) => setState(() {
                  _productId = v;
                  final p = _products.where((x) => x.id == v);
                  if (p.isNotEmpty && _rate.text.trim().isEmpty) {
                    _rate.text = (p.first.ratePaise / 100).toStringAsFixed(2);
                  }
                }),
              ),
              TextField(
                controller: _rate,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: tr('Rate per Litre (₹)')),
                onChanged: (_) => setState(() {}),
              ),
              DropdownButtonFormField<String>(
                key: ValueKey('milkman_${_milkmanId}_${_milkmen.length}'),
                initialValue: _milkmanId,
                decoration: InputDecoration(labelText: tr('Delivery Staff')),
                items: [
                  for (final m in _milkmen)
                    DropdownMenuItem(value: m.id, child: Text(m.name)),
                ],
                onChanged: (v) => setState(() => _milkmanId = v),
              ),
              DropdownButtonFormField<String>(
                initialValue: _language,
                decoration: InputDecoration(labelText: tr('Language')),
                items: const [
                  DropdownMenuItem(value: 'en', child: Text('English')),
                  DropdownMenuItem(value: 'mr', child: Text('मराठी')),
                  DropdownMenuItem(value: 'hi', child: Text('हिंदी')),
                ],
                onChanged: (v) => setState(() => _language = v ?? 'en'),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _useSuggested,
                title: Text(tr('Daily quantity: use each customer\'s usual '
                    'quantity from the sheet')),
                subtitle: Text(tr('The quantity delivered on most days. Tap a '
                    'customer to change it.')),
                onChanged: (v) => setState(() => _useSuggested = v),
              ),
              TextField(
                controller: _defaultQty,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: _useSuggested
                      ? tr('Daily quantity (L) for customers with no milk days')
                      : tr('Daily quantity (L) for all customers'),
                  helperText: tr('Empty: those customers stay incomplete and '
                      'off the daily route.'),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              Text(
                _pricing == null
                    ? tr('Choose a milk type, a valid rate, delivery staff '
                        'and a valid quantity.')
                    : 'Applies to $priceable customers. Tap a customer to '
                        'give it its own rate or quantity. Customers already '
                        'set up keep their own settings.',
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> importCustomers() async {
    if (_loading || _importing || validCount == 0) return;

    ImportPricing? pricing;
    if (_log != null && _bulk) {
      pricing = _pricing;
      if (pricing == null) {
        setState(() => _error =
            tr('Choose a milk type, a valid rate, delivery staff and a valid quantity, or turn off the setup.'));
        return;
      }
      final problem = DeliveryLogImportService.setupProblem(
        plans: _plans,
        pricing: pricing,
        hasProducts: _products.isNotEmpty,
        hasMilkmen: _milkmen.isNotEmpty,
      );
      if (problem != null) {
        setState(() => _error = problem);
        return;
      }
      if (!await confirmPricing(pricing) || !mounted) return;
      await runImport(pricing);
      return;
    }
    if (_log != null &&
        _plans.any((p) => p.conflicts.isNotEmpty && p.candidates.isNotEmpty)) {
      // Unresolved conflicts are simply not saved; say so first.
      setState(() => _error = tr('Some customers need your choice (tap '
          'them). They are not saved until resolved.'));
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Confirm Customer Import')),
        content: Text('Import $validCount valid customers into Firebase?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Import')),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted || _importing) return;
    await runImport(null);
  }

  Future<void> runImport(ImportPricing? pricing) async {
    if (_importing) return;
    setState(() {
      _importing = true;
      _error = null;
    });

    int success = 0;
    int failed = 0;
    int duplicates = 0;

    try {
      final log = _log;

      if (log != null) {
        await importLog(log, pricing);
        return;
      }

      final customers = await _customerService.getCustomers();

      final existingPhones = customers
          .map((c) => c.phone.trim())
          .where((p) => p.isNotEmpty)
          .toSet();

      final validRecords = _records
          .where((r) => r['status'] == 'Valid')
          .toList();

      for (final row in validRecords) {
        try {
          final phone = row['phone']!.trim();

          if (existingPhones.contains(phone)) {
            duplicates++;

            row['status'] = 'Duplicate';
            row['reason'] = 'Mobile number already exists';

            continue;
          }

          await _customerService.addCustomer(
            name: row['name']!,
            phone: phone,
            address: row['address']!,
            area: row['area']!,
            productId: row['productId']!,
            milkmanId: row['milkmanId']!,
            language: row['language']!,
            deliveryStartDate: row['deliveryStartDate']!,
            dailyQuantityMl: (double.parse(row['quantityLitres']!) * 1000)
                .round(),
            ratePaise: (double.parse(row['rateRupees']!) * 100).round(),
          );

          existingPhones.add(phone);

          row['status'] = 'Imported';
          row['reason'] = 'Successfully imported';

          success++;
        } catch (e) {
          failed++;

          row['status'] = 'Failed';
          row['reason'] = 'Unable to save customer';

          debugPrint('Import failed at row ${row['rowNumber']}: $e');
        }

        if (!mounted) return;

        setState(() {});
      }

      if (!mounted) return;

      await showDialog<void>(
        barrierDismissible: false,
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr('Import Report')),
          content: Text(
            'Successfully imported: $success\n'
            'Duplicate records: $duplicates\n'
            'Failed records: $failed',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('Done')),
            ),
          ],
        ),
      );

      if (mounted && success > 0) {
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = tr('Unable to complete customer import.');
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _importing = false;
        });
      }
    }
  }

  int get validCount => _records.where((r) => r['status'] == 'Valid').length;

  int get blankDays => _plans
      .where((p) => p.conflicts.isEmpty)
      .fold(0, (n, p) => n + p.blankToCreate.length);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(title: Text(tr('Excel Bulk Import'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Icon(
            Icons.table_chart_outlined,
            color: AppTheme.success,
            size: 72,
          ),

          const SizedBox(height: 16),

          Text(tr('Upload Customer Excel'),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
              color: AppTheme.navy,
            ),
          ),

          const SizedBox(height: 12),

          Text(tr('Supported format: .xlsx\nMaximum 500 records'),
            textAlign: TextAlign.center,
          ),

          const SizedBox(height: 24),

          OutlinedButton.icon(
            onPressed: _loading || _importing ? null : downloadTemplate,
            icon: const Icon(Icons.download_rounded),
            label: Text(tr('Download Excel Template')),
          ),

          const SizedBox(height: 16),

          FilledButton.icon(
            onPressed: _loading || _importing ? null : pickExcel,
            icon: const Icon(Icons.upload_file),
            label: Text(tr('Select Excel File')),
          ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Center(child: CircularProgressIndicator()),
            ),

          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                _error!,
                style: const TextStyle(color: AppTheme.error),
              ),
            ),

          if (_fileName != null) ...[
            const SizedBox(height: 20),

            Text('File: $_fileName'),

            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Total: ${_records.length}'),
                    Text(
                      'Valid: $validCount',
                      style: const TextStyle(color: AppTheme.success),
                    ),
                    Text(
                      'Invalid: ${_records.length - validCount}',
                      style: const TextStyle(color: AppTheme.error),
                    ),
                  ],
                ),
              ),
            ),

            if (_log != null) bulkCard(),

            if (_log != null && blankDays > 0)
              Card(
                child: CheckboxListTile(
                  value: _blanksAsNoMilk,
                  title: Text('$blankDays blank or "." cells: save them as '
                      '"no milk" days?'),
                  subtitle: Text(tr('Off: they are not saved, and those '
                      'months cannot be billed until you record the days in '
                      'the delivery calendar.')),
                  onChanged: _importing
                      ? null
                      : (v) {
                          _blanksAsNoMilk = v ?? false;
                          refreshRecords();
                        },
                ),
              ),

            ..._records.map((row) {
              final valid = row['status'] == 'Valid';
              final warning = row['warning'] ?? '';
              final index = int.tryParse(row['logIndex'] ?? '');
              final own = row['priceable'] == 'own';
              final priced = _bulk &&
                  valid &&
                  (row['priceable'] == 'yes' || own) &&
                  index != null &&
                  _pricing != null &&
                  (own || _pricing!.canPrice);
              final ownRate = own && index != null && index < _plans.length
                  ? _logService.savedRate(_plans[index].customerId)
                  : 0;
              final rate = !priced
                  ? 0
                  : own
                      ? ownRate
                      : _pricing!.rateFor(index);
              final resolvable = row['resolvable'] == 'yes' && index != null;
              final qty = priced
                  ? _pricing!.quantityFor(index, suggestedFor(index))
                  : null;

              return Card(
                child: ListTile(
                  leading: Icon(
                    !valid
                        ? Icons.error
                        : warning.isNotEmpty
                            ? Icons.warning_amber_rounded
                            : Icons.check_circle,
                    color: !valid
                        ? AppTheme.error
                        : warning.isNotEmpty
                            ? Colors.orange
                            : AppTheme.success,
                  ),
                  title: Text(row['name'] ?? ''),
                  subtitle: Text(
                    '${row['where'] ?? 'Row ${row['rowNumber']}'}\n'
                    '${valid ? row['phone'] : row['reason']}'
                    '${warning.isEmpty ? '' : '\n$warning'}',
                  ),
                  trailing: Text(
                    priced
                        ? '₹${(rate / 100).toStringAsFixed(2)}/L'
                            '${_overrides.containsKey(index) ? ' *' : ''}\n'
                            '${qty == null ? 'No quantity' : '${qty / 1000} L/day'}'
                            '${_qtyOverrides.containsKey(index) ? ' *' : ''}'
                        : tr(row['status'] ?? ''),
                    textAlign: TextAlign.end,
                  ),
                  onTap: resolvable
                      ? () => resolveConflict(index)
                      : priced
                          ? () => editOverride(index, row['name'] ?? '',
                              ownRate: own)
                          : null,
                ),
              );
            }),

            const SizedBox(height: 16),

            FilledButton.icon(
              onPressed: _loading || _importing || validCount == 0
                  ? null
                  : importCustomers,
              icon: const Icon(Icons.cloud_upload_outlined),
              label: Text(
                _importing
                    ? tr('Importing Customers...')
                    : 'Import $validCount Customers',
              ),
            ),

            if (_importing)
              const Padding(
                padding: EdgeInsets.all(20),
                child: LinearProgressIndicator(),
              ),
          ],
        ],
      ),
    );
  }
}
