import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/utils/xlsx_writer.dart';
import '../../../core/l10n/app_language.dart';
import '../../billing/models/payment_model.dart';
import '../../billing/services/invoice_pdf_service.dart';
import '../services/report_service.dart';

/// Owner: monthly sales, payments received, dues and milk by area.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  final _service = ReportService();

  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  MonthlyReport? _report;
  bool _loading = true;
  bool _exporting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final r = await _service.load(_month.year, _month.month);
      if (!mounted) return;
      setState(() => _report = r);
    } catch (e) {
      debugPrint('Report error: $e');
      if (!mounted) return;
      setState(() => _error = tr('Unable to load report.'));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Saves the selected month's customer-wise report as an Excel file.
  Future<void> downloadExcel() async {
    setState(() => _exporting = true);
    final messenger = ScaffoldMessenger.of(context);

    try {
      final bytes = await _service.exportExcel(_month.year, _month.month);
      final saved = await FilePicker.saveFile(
        fileName: ReportService.excelFileName(_month.year, _month.month),
        bytes: bytes,
        mimeType: XlsxWriter.mimeType,
      );
      if (saved != null) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(tr('Excel report saved.')),
            backgroundColor: AppTheme.success,
          ),
        );
      }
    } catch (e) {
      debugPrint('Excel report error: $e');
      messenger.showSnackBar(
        SnackBar(content: Text(tr('Unable to create the Excel report.'))),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  void shiftMonth(int by) {
    final next = DateTime(_month.year, _month.month + by);
    final now = DateTime.now();
    if (next.isAfter(DateTime(now.year, now.month))) return;
    setState(() => _month = next);
    load();
  }

  String money(int paise) => InvoicePdfService.rupees(paise).replaceFirst('Rs. ', '₹');

  String litres(int ml) => '${(ml / 1000).toStringAsFixed(1)} L';

  @override
  Widget build(BuildContext context) {
    final r = _report;
    final now = DateTime.now();
    final isCurrent = _month.year == now.year && _month.month == now.month;

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: Text(tr('Reports')),
        actions: [
          IconButton(
            tooltip: tr('Download Excel'),
            onPressed: _loading || _exporting ? null : downloadExcel,
            icon: _exporting
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.download),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
            child: Row(
              children: [
                IconButton(
                  onPressed: _loading ? null : () => shiftMonth(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: Text(
                    (InvoicePdfService.periodLabel(
                      '${_month.year}-${_month.month.toString().padLeft(2, '0')}',
                    )),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.navy,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: _loading || isCurrent ? null : () => shiftMonth(1),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null || r == null
                ? Center(child: Text(_error ?? ''))
                : RefreshIndicator(
                    onRefresh: load,
                    child: ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        section(tr('Milk delivered'), [
                          line(tr('Total Milk'), litres(r.deliveredMl)),
                          line(tr('Delivery value'), money(r.deliveryValuePaise)),
                          line(tr('Delivery days'), '${r.deliveredDays}'),
                        ]),
                        section(tr('Bills for this month'), [
                          line(tr('Total Invoices'), '${r.invoiceCount}'),
                          line(tr('Billed'), money(r.billedPaise)),
                          line(tr('Paid'), money(r.paidOnInvoicesPaise)),
                          line(tr('Due'), money(r.outstandingOnInvoicesPaise)),
                          if (isCurrent)
                            note(tr('Bills for this month are made after it ends.')),
                        ]),
                        section(tr('Payments received this month'), [
                          for (final m in PaymentModel.methods)
                            if ((r.receivedByMethod[m] ?? 0) > 0)
                              line(PaymentModel.methodLabel(m),
                                  money(r.receivedByMethod[m]!)),
                          line(tr('Total'), money(r.receivedPaise), bold: true),
                        ]),
                        section(tr('Milk by area'), [
                          if (r.byArea.isEmpty) note(tr('No deliveries this month.')),
                          for (final a in r.byArea)
                            line(
                              '${a.area} (${tr('{count} customers', {'count': a.customers})})',
                              '${litres(a.deliveredMl)} - ${money(a.amountPaise)}',
                            ),
                        ]),
                        section(
                          tr('Customers with dues (all months)'),
                          [
                            if (r.dues.isEmpty) note(tr('No dues. Everyone has paid.')),
                            for (final d in r.dues)
                              line(
                                '${d.customer.name} - ${d.customer.area}',
                                money(d.outstandingPaise),
                              ),
                            if (r.dues.isNotEmpty)
                              line(tr('Total'), money(r.totalDuesPaise), bold: true),
                          ],
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget section(String title, List<Widget> children) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: AppTheme.navy,
              ),
            ),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      ),
    );
  }

  Widget line(String label, String value, {bool bold = false}) {
    final style = TextStyle(fontWeight: bold ? FontWeight.bold : FontWeight.normal);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          Text(value, style: style),
        ],
      ),
    );
  }

  Widget note(String text) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Text(text, style: const TextStyle(color: AppTheme.secondaryText)),
  );
}
