import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../core/l10n/app_language.dart';
import '../../customers/models/customer_model.dart';
import '../models/invoice_model.dart';
import '../models/payment_model.dart';
import 'billing_service.dart';

/// Builds a printable / shareable PDF for a finalized invoice.
///
/// Uses the PDF's built-in font, which has no rupee glyph, so amounts
/// are written as "Rs. 1,234.50".
class InvoicePdfService {
  static const List<String> _months = [
    'January', 'February', 'March', 'April', 'May', 'June', 'July',
    'August', 'September', 'October', 'November', 'December',
  ];

  /// "Rs. 12,345.50" with Indian digit grouping.
  static String rupees(int paise) {
    final negative = paise < 0;
    final abs = paise.abs();
    final whole = (abs ~/ 100).toString();
    final fraction = (abs % 100).toString().padLeft(2, '0');

    String grouped;

    if (whole.length <= 3) {
      grouped = whole;
    } else {
      final last3 = whole.substring(whole.length - 3);
      var rest = whole.substring(0, whole.length - 3);
      final parts = <String>[];

      while (rest.length > 2) {
        parts.insert(0, rest.substring(rest.length - 2));
        rest = rest.substring(0, rest.length - 2);
      }

      if (rest.isNotEmpty) parts.insert(0, rest);

      grouped = '${parts.join(',')},$last3';
    }

    return '${negative ? '-' : ''}Rs. $grouped.$fraction';
  }

  /// "2026-03" -> "March 2026".
  static String periodLabel(String period) {
    final parts = period.split('-');
    final month = parts.length == 2 ? int.tryParse(parts[1]) : null;

    if (month == null || month < 1 || month > 12) return period;

    return '${tr(_months[month - 1])} ${parts[0]}';
  }

  static String fileName(InvoiceModel invoice) => '${invoice.invoiceNumber}.pdf';

  /// The PDF document for [invoice]. Pure: no Firestore access.
  static Future<Uint8List> build({
    required String businessName,
    String businessPhone = '',
    String businessAddress = '',
    String billNote = '',
    required CustomerModel customer,
    required InvoiceModel invoice,
    required List<PaymentModel> payments,
    pw.ThemeData? theme,
  }) {
    final doc = pw.Document(
      title: invoice.invoiceNumber,
      author: businessName,
      theme: theme,
    );

    const navy = PdfColor.fromInt(0xFF0F2A4A);
    const grey = PdfColor.fromInt(0xFF6B7280);

    pw.Widget row(String label, String value, {bool bold = false}) {
      final style = pw.TextStyle(
        fontSize: bold ? 13 : 11,
        fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
      );

      return pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 4),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [pw.Text(label, style: style), pw.Text(value, style: style)],
        ),
      );
    }

    final litres = (invoice.deliveredQuantityMl / 1000).toStringAsFixed(2);

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              businessName,
              style: pw.TextStyle(
                fontSize: 22,
                fontWeight: pw.FontWeight.bold,
                color: navy,
              ),
            ),
            if (businessAddress.isNotEmpty)
              pw.Text(businessAddress, style: const pw.TextStyle(color: grey)),
            if (businessPhone.isNotEmpty)
              pw.Text(tr('Phone: {phone}', {'phone': businessPhone}),
                  style: const pw.TextStyle(color: grey)),
            pw.Text(tr('Milk Bill'), style: const pw.TextStyle(color: grey)),
            pw.SizedBox(height: 20),
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(tr('Bill to'),
                        style: const pw.TextStyle(color: grey, fontSize: 10)),
                    pw.Text(customer.name,
                        style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                    pw.Text(customer.address),
                    if (customer.area.isNotEmpty) pw.Text(customer.area),
                    pw.Text(tr('Phone: {phone}', {'phone': customer.phone})),
                  ],
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text(tr('Invoice {number}', {'number': invoice.invoiceNumber}),
                        style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                    pw.Text(tr('Period: {period}', {'period': periodLabel(invoice.period)})),
                    pw.Text(tr('Status: {status}', {'status': tr(invoice.paymentStatus.toUpperCase())})),
                  ],
                ),
              ],
            ),
            pw.SizedBox(height: 24),
            pw.Divider(color: grey),
            row(tr('Milk delivered'), '$litres L'),
            row(tr('Regular milk'), rupees(invoice.regularPaise)),
            row(tr('Extra orders'), rupees(invoice.extraPaise)),
            pw.Divider(color: grey),
            row(tr('Total'), rupees(invoice.totalPaise), bold: true),
            row(tr('Paid'), rupees(invoice.paidPaise)),
            row(tr('Balance due'), rupees(invoice.outstandingPaise), bold: true),
            pw.SizedBox(height: 24),
            if (payments.isNotEmpty) ...[
              pw.Text(tr('Payments received'),
                  style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
              pw.SizedBox(height: 6),
              pw.TableHelper.fromTextArray(
                headers: [tr('Date'), tr('Method'), tr('Amount')],
                data: [
                  for (final p in payments)
                    [p.paidOn, PaymentModel.methodLabel(p.method),
                      rupees(p.amountPaise)],
                ],
                headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                cellAlignments: {2: pw.Alignment.centerRight},
              ),
            ],
            pw.Spacer(),
            pw.Text(
              billNote.isNotEmpty
                  ? billNote
                  : tr('Thank you! Please pay by cash, bank transfer or cheque.'),
              style: const pw.TextStyle(color: grey, fontSize: 10),
            ),
          ],
        ),
      ),
    );

    return doc.save();
  }

  /// Noto Sans Devanagari (covers English too), fetched once and cached
  /// by the printing package. Without internet the bill falls back to
  /// the built-in font, which shows English letters only.
  static Future<pw.ThemeData?> _devanagariTheme() async {
    try {
      final regular = await PdfGoogleFonts.notoSansDevanagariRegular()
          .timeout(const Duration(seconds: 8));
      final bold = await PdfGoogleFonts.notoSansDevanagariBold()
          .timeout(const Duration(seconds: 8));

      return pw.ThemeData.withFont(base: regular, bold: bold);
    } catch (_) {
      return null;
    }
  }

  /// Reads the business name, builds the PDF and opens the share sheet
  /// (WhatsApp, email, print, save...).
  Future<void> share({
    required CustomerModel customer,
    required InvoiceModel invoice,
    required List<PaymentModel> payments,
  }) async {
    String? name;
    Map<String, dynamic>? info;

    try {
      final business = await FirebaseFirestore.instance
          .collection('businesses')
          .doc(BillingService.businessId)
          .get();

      info = business.data();
      name = info?['businessName']?.toString();
    } catch (_) {
      // Customers may not be allowed to read the business record.
      name = null;
    }

    final bytes = await build(
      businessName: (name == null || name.isEmpty) ? 'DoodhFlow' : name,
      businessPhone: info?['phone']?.toString() ?? '',
      businessAddress: info?['address']?.toString() ?? '',
      billNote: info?['billNote']?.toString() ?? '',
      customer: customer,
      invoice: invoice,
      payments: payments,
      theme: await _devanagariTheme(),
    );

    await Printing.sharePdf(bytes: bytes, filename: fileName(invoice));
  }
}
