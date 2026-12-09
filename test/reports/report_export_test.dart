import 'package:doodhdiary/core/utils/xlsx_writer.dart';
import 'package:doodhdiary/features/billing/models/invoice_model.dart';
import 'package:doodhdiary/features/billing/models/payment_model.dart';
import 'package:doodhdiary/features/customers/models/customer_model.dart';
import 'package:doodhdiary/features/customers/services/excel_import_service.dart';
import 'package:doodhdiary/features/deliveries/models/delivery_model.dart';
import 'package:doodhdiary/features/reports/services/report_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  CustomerModel customer(
    String id,
    String name, {
    String phone = '',
    String status = 'active',
  }) =>
      CustomerModel.fromMap(id, {
        'name': name,
        'phone': phone,
        'status': status,
        'productId': 'cow',
        'milkmanId': 'm1',
        'deliveryStartDate': '2026-10-01',
      });

  DeliveryModel delivery(
    String customerId,
    String date,
    int ml,
    int ratePaise, {
    String milkmanId = 'm1',
  }) =>
      DeliveryModel.fromMap('${customerId}_$date', {
        'customerId': customerId,
        'milkmanId': milkmanId,
        'productId': 'cow',
        'date': date,
        'status': 'delivered',
        'scheduledQuantityMl': ml,
        'deliveredQuantityMl': ml,
        'ratePaise': ratePaise,
      });

  InvoiceModel invoice(
    String customerId,
    int total,
    int paid, {
    String period = '2026-11',
  }) =>
      InvoiceModel.fromMap('${customerId}_$period', {
        'customerId': customerId,
        'period': period,
        'status': 'finalized',
        'paymentStatus': paid >= total
            ? 'paid'
            : paid > 0
                ? 'partial'
                : 'unpaid',
        'totalPaise': total,
        'paidPaise': paid,
        'outstandingPaise': total - paid,
      });

  final customers = [
    customer('a', 'Asha', phone: '9876500001'), // invoiced, partly paid
    customer('b', 'Bhim', phone: '9876500002'), // priced, not invoiced
    customer('c', 'Chetan', status: 'incomplete'), // imported, unpriced
    customer('d', 'Dipa', phone: '9876500004'), // no milk in November
  ];

  final deliveries = [
    // Asha: entered by a milkman, Rs 60/L.
    delivery('a', '2026-11-01', 1000, 6000),
    delivery('a', '2026-11-02', 1500, 6000),
    // Bhim: two rates in the month.
    delivery('b', '2026-11-01', 1000, 6000),
    delivery('b', '2026-11-20', 1000, 6500),
    // Chetan: imported from Excel, no confirmed rate yet.
    delivery('c', '2026-11-01', 500, 0, milkmanId: ''),
    delivery('c', '2026-11-02', 500, 0, milkmanId: ''),
    // October belongs to October only.
    delivery('a', '2026-10-31', 9000, 6000),
  ];

  final invoices = [
    invoice('a', 15000, 5000),
    invoice('d', 3000, 3000, period: '2026-10'),
  ];

  final payments = [
    PaymentModel.fromMap('p1', {
      'customerId': 'a',
      'amountPaise': 5000,
      'method': 'cash',
      'paidOn': '2026-11-05',
      'status': 'active',
    }),
  ];

  group('archived customers', () {
    final cs = [
      customer('live', 'Asha'),
      customer('dup', 'Asha copy', status: 'archived'),
    ];
    final ds = [
      delivery('live', '2026-11-01', 1000, 11000),
      delivery('dup', '2026-11-01', 1000, 11000),
    ];

    test('their kept deliveries are left out of rows and totals', () {
      final rows = ReportService.customerRows(
        year: 2026, month: 11, customers: cs, deliveries: ds,
        allInvoices: const [],
      );
      expect(rows.map((r) => r.customerId), ['live']);
      final report = ReportService.build(
        year: 2026, month: 11, customers: cs, deliveries: ds,
        allInvoices: const [], payments: const [],
      );
      expect(ReportService.withoutArchived(cs, ds).length, 1);
      expect(report, isNotNull);
    });
  });

  group('ReportService.customerRows', () {
    final rows = ReportService.customerRows(
      year: 2026,
      month: 11,
      customers: customers,
      deliveries: deliveries,
      allInvoices: invoices,
      productNames: {'cow': 'Cow Milk'},
      milkmanNames: {'m1': 'Ravi'},
    );
    final byName = {for (final r in rows) r.name: r};

    test('only customers with milk or a bill in the month', () {
      expect(rows.map((r) => r.name), ['Asha', 'Bhim', 'Chetan']);
    });

    test('invoiced customer: bill, paid and pending from the invoice', () {
      final a = byName['Asha']!;
      expect(a.deliveryDays, 2);
      expect(a.deliveredMl, 2500); // October day not counted
      expect(a.rate, '60.00');
      expect(a.billPaise, 15000);
      expect(a.paidPaise, 5000);
      expect(a.pendingPaise, 10000);
      expect(a.status, 'Partial');
      expect(a.milkType, 'Cow Milk');
      expect(a.milkman, 'Ravi');
    });

    test('priced but not invoiced: amount from deliveries, marked', () {
      final b = byName['Bhim']!;
      expect(b.rate, 'Variable 60.00 - 65.00');
      expect(b.billPaise, 6000 + 6500);
      expect(b.paidPaise, 0);
      expect(b.pendingPaise, 12500);
      expect(b.status, 'Pending');
      expect(b.remarks, contains('Not invoiced'));
    });

    test('unpriced imported days: quantity shown, bill kept pending, no Rs 0',
        () {
      final c = byName['Chetan']!;
      expect(c.deliveredMl, 1000);
      expect(c.rate, 'Not confirmed');
      expect(c.billPaise, isNull);
      expect(c.pendingPaise, isNull);
      expect(c.status, 'Unpriced');
      expect(c.remarks, contains('Incomplete customer details'));
      expect(c.remarks, contains('No mobile'));
    });
  });

  group('ReportService.buildExcel', () {
    final bytes = ReportService.buildExcel(
      dairyName: 'Shree Dairy',
      year: 2026,
      month: 11,
      generatedAt: DateTime(2026, 12, 8, 10, 30),
      customers: customers,
      deliveries: deliveries,
      allInvoices: invoices,
      payments: payments,
      productNames: {'cow': 'Cow Milk'},
      milkmanNames: {'m1': 'Ravi'},
    );

    // Read the file back with the app's own Excel reader.
    final sheets = ExcelImportService().decodeSheets(bytes);
    String text(dynamic v) => v?.toString() ?? '';

    test('a real .xlsx with both sheets', () {
      expect(sheets.keys, ['Customer Summary', 'Date-wise Deliveries']);
      expect(
        ReportService.excelFileName(2026, 11),
        'DoodhFlow_Monthly_Report_November_2026.xlsx',
      );
    });

    test('header details, columns and customer rows', () {
      final s = sheets['Customer Summary']!;
      expect(text(s[0][0]), 'Shree Dairy - Monthly Milk Report');
      expect(text(s[1][1]), 'Shree Dairy');
      expect(text(s[2][1]), 'November');
      expect(s[3][1], 2026);
      expect(text(s[4][1]), '08-12-2026 10:30');
      expect(s[6].map(text).toList(), [
        'Sr. No.', 'Customer Name', 'Mobile Number', 'Milk Type',
        'Milkman Name', 'Total Delivery Days', 'Total Milk (L)',
        'Rate per Litre (Rs.)', 'Total Bill (Rs.)', 'Paid Amount (Rs.)',
        'Pending Amount (Rs.)', 'Payment Status', 'Remarks',
      ]);
      final asha = s[7];
      expect(text(asha[1]), 'Asha');
      expect(text(asha[2]), '9876500001');
      expect(asha[6], 2.5);
      expect(asha[8], 150);
      expect(asha[9], 50);
      expect(asha[10], 100);
      expect(text(asha[11]), 'Partial');
      final chetan = s[9];
      expect(text(chetan[8]), 'Pending');
      expect(text(chetan[11]), 'Unpriced');
    });

    test('grand total adds up without double counting', () {
      final s = sheets['Customer Summary']!;
      final total = s[10];
      expect(text(total[1]), 'GRAND TOTAL (3 customers)');
      expect(total[5], 6); // delivery days
      expect(total[6], 5.5); // litres: 2.5 + 2 + 1
      expect(total[8], 275); // 150 + 125, unpriced left out
      expect(total[9], 50);
      expect(total[10], 225);
      expect(text(total[11]), '1 unpriced');
    });

    test('month figures match the Reports screen', () {
      final report = ReportService.build(
        year: 2026,
        month: 11,
        customers: customers,
        deliveries: deliveries,
        allInvoices: invoices,
        payments: payments,
      );
      final s = sheets['Customer Summary']!;
      Object? figure(String label) =>
          s.firstWhere((r) => r.length > 2 && text(r[1]) == label)[2];
      expect(figure('Total milk delivered (L)'), report.deliveredMl / 1000);
      expect(figure('Billed on invoices (Rs.)'), report.billedPaise / 100);
      expect(figure('Paid on invoices (Rs.)'), report.paidOnInvoicesPaise / 100);
      expect(
        figure('Payments received this month (Rs.)'),
        report.receivedPaise / 100,
      );
    });

    test('date-wise sheet lists every November delivery once', () {
      final s = sheets['Date-wise Deliveries']!;
      final rows = s.sublist(3, s.length - 1);
      expect(rows, hasLength(6));
      expect(text(rows.first[0]), '01-11-2026');
      final chetan = rows.firstWhere((r) => text(r[1]) == 'Chetan');
      expect(text(chetan[6]), 'Pending');
      expect(text(chetan[8]), 'Rate not confirmed');
      expect(s.last[5], 5.5);
    });
  });

  test('XlsxWriter keeps text safe and the ZIP checksum standard', () {
    expect(XlsxWriter.crc32('123456789'.codeUnits), 0xCBF43926);
    final sheet = XlsxSheet('A/B:C?')..add(['<b>&"', 'मोबाईल', 1, 2.5]);
    final read = ExcelImportService().decodeSheets(XlsxWriter.build([sheet]));
    expect(read.keys.single, 'A B C');
    expect(read.values.single.first, ['<b>&"', 'मोबाईल', 1, 2.5]);
  });
}
