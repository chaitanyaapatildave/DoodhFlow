import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import '../../../app/theme/app_theme.dart';
import '../services/customer_service.dart';
import '../services/excel_import_service.dart';
import '../services/delivery_log.dart';
import '../services/delivery_log_import_service.dart';
import '../../../core/l10n/app_language.dart';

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

        if (!mounted) return;

        setState(() {
          _log = log;
          _fileName = file.name;
          _records = logRecords(log, plans);
        });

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
    List<LogPlan> plans,
  ) {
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
          final phone = c.phone.isEmpty ? 'No mobile' : c.phone;
          final total = c.deliveriesMl.values.fold<int>(0, (a, b) => a + b);
          final summary = '$phone · ${c.deliveriesMl.length} days · '
              '${total / 1000} L';

          final String status;
          final String reason;

          if (p.conflicts.isNotEmpty) {
            status = 'Invalid';
            reason = p.conflicts.join('\n');
          } else if (!p.hasChanges) {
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
          };
        }(),
    ];
  }

  /// Saves a delivery log: plans again against fresh data, so a second
  /// upload or a parallel change never duplicates anything.
  Future<void> importLog(DeliveryLog log) async {
    int customersCreated = 0;
    int customersUpdated = 0;
    int deliveriesSaved = 0;
    int skipped = 0;
    int conflicts = 0;
    int failed = 0;

    final plans = await _logService.planAll(log);
    final fresh = logRecords(log, plans);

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
        deliveriesSaved += await _logService.apply(plan);

        if (plan.newCustomer != null) {
          customersCreated++;
        } else if (plan.fieldUpdates.isNotEmpty ||
            plan.deliveriesToCreate.isNotEmpty) {
          customersUpdated++;
        }

        row['status'] = 'Imported';
        row['reason'] = 'Successfully imported';
      } catch (e) {
        failed++;
        row['status'] = 'Failed';
        row['reason'] = 'Unable to save customer';
        debugPrint('Delivery log import failed for ${row['name']}: $e');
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
          'New customers: $customersCreated\n'
          'Customers updated: $customersUpdated\n'
          'Delivery days saved: $deliveriesSaved\n'
          'Already saved (skipped): $skipped\n'
          'Conflicts (not saved): $conflicts\n'
          'Failed: $failed',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Done')),
          ),
        ],
      ),
    );

    if (mounted && customersCreated + customersUpdated > 0) {
      Navigator.pop(context, true);
    }
  }

  Future<void> importCustomers() async {
    if (_loading || _importing || validCount == 0) return;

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
        await importLog(log);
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

            ..._records.map((row) {
              final valid = row['status'] == 'Valid';

              return Card(
                child: ListTile(
                  leading: Icon(
                    valid ? Icons.check_circle : Icons.error,
                    color: valid ? AppTheme.success : AppTheme.error,
                  ),
                  title: Text(row['name'] ?? ''),
                  subtitle: Text(
                    '${row['where'] ?? 'Row ${row['rowNumber']}'}\n'
                    '${valid ? row['phone'] : row['reason']}',
                  ),
                  trailing: Text(tr(row['status'] ?? '')),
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
