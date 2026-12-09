import 'dart:typed_data';

import '../../../core/business/current_business.dart';
import '../../../core/utils/xlsx_writer.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../../management/models/catalog_models.dart';
import '../../management/services/catalog_service.dart';

import '../../billing/models/invoice_model.dart';
import '../../billing/models/payment_model.dart';
import '../../billing/services/billing_service.dart';
import '../../customers/models/customer_model.dart';
import '../../customers/services/customer_service.dart';
import '../../deliveries/models/delivery_model.dart';

class AreaMilk {
  final String area;
  final int customers;
  final int deliveredMl;
  final int amountPaise;

  const AreaMilk(this.area, this.customers, this.deliveredMl, this.amountPaise);
}

class DueCustomer {
  final CustomerModel customer;
  final int outstandingPaise;
  final int invoices;

  const DueCustomer(this.customer, this.outstandingPaise, this.invoices);
}

/// One customer's month in the Excel report. Amounts in paise; a null
/// bill or pending amount means it cannot be known yet (unpriced days).
class CustomerMonthRow {
  final String customerId;
  final String name;
  final String phone;
  final String milkType;
  final String milkman;
  final int deliveryDays;
  final int deliveredMl;
  final String rate;
  final int? billPaise;
  final int paidPaise;
  final int? pendingPaise;

  /// Paid, Partial, Pending or Unpriced.
  final String status;
  final String remarks;

  const CustomerMonthRow({
    required this.customerId,
    required this.name,
    required this.phone,
    required this.milkType,
    required this.milkman,
    required this.deliveryDays,
    required this.deliveredMl,
    required this.rate,
    required this.billPaise,
    required this.paidPaise,
    required this.pendingPaise,
    required this.status,
    required this.remarks,
  });
}

class MonthlyReport {
  final String period;

  /// Milk actually delivered this month (all customers).
  final int deliveredMl;
  final int deliveryValuePaise;
  final int deliveredDays;

  /// Finalized invoices for this month.
  final int invoiceCount;
  final int billedPaise;
  final int paidOnInvoicesPaise;
  final int outstandingOnInvoicesPaise;

  /// Payments received during this month, by method.
  final Map<String, int> receivedByMethod;

  final List<AreaMilk> byArea;

  /// Every customer with money due on any finalized invoice.
  final List<DueCustomer> dues;

  const MonthlyReport({
    required this.period,
    required this.deliveredMl,
    required this.deliveryValuePaise,
    required this.deliveredDays,
    required this.invoiceCount,
    required this.billedPaise,
    required this.paidOnInvoicesPaise,
    required this.outstandingOnInvoicesPaise,
    required this.receivedByMethod,
    required this.byArea,
    required this.dues,
  });

  int get receivedPaise => receivedByMethod.values.fold(0, (a, b) => a + b);

  int get totalDuesPaise => dues.fold(0, (a, d) => a + d.outstandingPaise);
}

/// Owner reports: sales, payments, dues and milk by area for one month.
class ReportService {
  static String get businessId => CurrentBusiness.id;

  CollectionReference<Map<String, dynamic>> _col(String name) =>
      FirebaseFirestore.instance
          .collection('businesses')
          .doc(businessId)
          .collection(name);

  // =====================================
  // PURE (unit-tested)
  // =====================================

  /// Deliveries of archived customers are kept but never reported.
  static List<DeliveryModel> withoutArchived(
    List<CustomerModel> customers,
    List<DeliveryModel> deliveries,
  ) {
    final archived = {
      for (final c in customers)
        if (c.isArchived) c.id,
    };
    if (archived.isEmpty) return deliveries;
    return [
      for (final d in deliveries)
        if (!archived.contains(d.customerId)) d,
    ];
  }

  static MonthlyReport build({
    required int year,
    required int month,
    required List<CustomerModel> customers,
    required List<DeliveryModel> deliveries,
    required List<InvoiceModel> allInvoices,
    required List<PaymentModel> payments,
  }) {
    deliveries = withoutArchived(customers, deliveries);
    final period = BillingService.formatPeriod(year, month);
    final byId = {for (final c in customers) c.id: c};

    // Deliveries of this month that were delivered.
    final delivered = deliveries
        .where((d) => d.date.startsWith(period) && d.isDelivered)
        .toList();

    final area = <String, (Set<String>, int, int)>{};

    for (final d in delivered) {
      final name = byId[d.customerId]?.area.trim() ?? '';
      final key = name.isEmpty ? '-' : name;
      final cur = area[key] ?? (<String>{}, 0, 0);
      cur.$1.add(d.customerId);
      area[key] = (cur.$1, cur.$2 + d.deliveredQuantityMl, cur.$3 + d.totalAmountPaise);
    }

    final byArea = [
      for (final e in area.entries)
        AreaMilk(e.key, e.value.$1.length, e.value.$2, e.value.$3),
    ]..sort((a, b) => b.deliveredMl.compareTo(a.deliveredMl));

    final finalized = allInvoices.where((i) => i.isFinalized).toList();
    final monthInvoices = finalized.where((i) => i.period == period).toList();

    final received = <String, int>{};

    for (final p in payments) {
      if (!p.paidOn.startsWith(period)) continue;
      received[p.method] = (received[p.method] ?? 0) + p.amountPaise;
    }

    final dueByCustomer = <String, (int, int)>{};

    for (final i in finalized) {
      if (i.outstandingPaise <= 0) continue;
      final cur = dueByCustomer[i.customerId] ?? (0, 0);
      dueByCustomer[i.customerId] = (cur.$1 + i.outstandingPaise, cur.$2 + 1);
    }

    final dues = [
      for (final e in dueByCustomer.entries)
        if (byId[e.key] != null) DueCustomer(byId[e.key]!, e.value.$1, e.value.$2),
    ]..sort((a, b) => b.outstandingPaise.compareTo(a.outstandingPaise));

    int sum(Iterable<int> v) => v.fold(0, (a, b) => a + b);

    return MonthlyReport(
      period: period,
      deliveredMl: sum(delivered.map((d) => d.deliveredQuantityMl)),
      deliveryValuePaise: sum(delivered.map((d) => d.totalAmountPaise)),
      deliveredDays: delivered.map((d) => d.date).toSet().length,
      invoiceCount: monthInvoices.length,
      billedPaise: sum(monthInvoices.map((i) => i.totalPaise)),
      paidOnInvoicesPaise: sum(monthInvoices.map((i) => i.paidPaise)),
      outstandingOnInvoicesPaise: sum(monthInvoices.map((i) => i.outstandingPaise)),
      receivedByMethod: received,
      byArea: byArea,
      dues: dues,
    );
  }

  // =====================================
  // EXCEL REPORT (pure, unit-tested)
  // =====================================

  static const _monthNames = [
    'January', 'February', 'March', 'April', 'May', 'June', 'July',
    'August', 'September', 'October', 'November', 'December',
  ];

  static String excelFileName(int year, int month) =>
      'DoodhFlow_Monthly_Report_${_monthNames[month - 1]}_$year.xlsx';

  /// One line per customer with milk or a bill in the month. Billing comes
  /// from the month's finalized invoice; without one, priced days give the
  /// amount still to bill and unpriced days keep it pending.
  static List<CustomerMonthRow> customerRows({
    required int year,
    required int month,
    required List<CustomerModel> customers,
    required List<DeliveryModel> deliveries,
    required List<InvoiceModel> allInvoices,
    Map<String, String> productNames = const {},
    Map<String, String> milkmanNames = const {},
  }) {
    deliveries = withoutArchived(customers, deliveries);
    final period = BillingService.formatPeriod(year, month);
    final byId = {for (final c in customers) c.id: c};

    final delivered = <String, List<DeliveryModel>>{};
    for (final d in deliveries) {
      if (!d.date.startsWith(period) || !d.isDelivered) continue;
      delivered.putIfAbsent(d.customerId, () => []).add(d);
    }

    final invoices = {
      for (final i in allInvoices)
        if (i.isFinalized && i.period == period) i.customerId: i,
    };

    final ids = {...delivered.keys, ...invoices.keys}.toList()
      ..sort((a, b) {
        final na = (byId[a]?.name ?? '').toLowerCase();
        final nb = (byId[b]?.name ?? '').toLowerCase();
        return na.compareTo(nb);
      });

    String rupees(int paise) => (paise / 100).toStringAsFixed(2);

    final rows = <CustomerMonthRow>[];
    for (final id in ids) {
      final c = byId[id];
      final days = delivered[id] ?? const <DeliveryModel>[];
      final invoice = invoices[id];

      final ml = days.fold<int>(0, (a, d) => a + d.deliveredQuantityMl);
      final unpriced = days.where((d) => d.ratePaise <= 0).length;
      final rates = {
        for (final d in days)
          if (d.ratePaise > 0) d.ratePaise,
      }.toList()
        ..sort();

      final String rate;
      if (rates.isEmpty) {
        rate = days.isEmpty ? '' : 'Not confirmed';
      } else if (rates.length == 1 && unpriced == 0) {
        rate = rupees(rates.single);
      } else {
        rate = rates.length == 1
            ? '${rupees(rates.single)} (some days unpriced)'
            : 'Variable ${rupees(rates.first)} - ${rupees(rates.last)}';
      }

      int? bill;
      int paid = 0;
      int? pending;
      String status;
      final remarks = <String>[];

      if (invoice != null) {
        bill = invoice.totalPaise;
        paid = invoice.paidPaise;
        pending = invoice.outstandingPaise;
        status = invoice.isPaid
            ? 'Paid'
            : invoice.isPartial
                ? 'Partial'
                : 'Pending';
      } else if (unpriced > 0) {
        status = 'Unpriced';
        remarks.add('$unpriced days without a confirmed rate');
      } else {
        bill = days.fold<int>(0, (a, d) => a + d.totalAmountPaise);
        pending = bill;
        status = 'Pending';
        remarks.add('Not invoiced yet');
      }

      if (c == null) {
        remarks.add('Customer record not found');
      } else if (c.status == 'incomplete') {
        remarks.add('Incomplete customer details');
      }
      if (c != null && c.phone.trim().isEmpty) remarks.add('No mobile');

      rows.add(CustomerMonthRow(
        customerId: id,
        name: c?.name ?? '',
        phone: c?.phone ?? '',
        milkType: productNames[c?.productId ?? ''] ?? '',
        milkman: milkmanNames[c?.milkmanId ?? ''] ?? '',
        deliveryDays: days.map((d) => d.date).toSet().length,
        deliveredMl: ml,
        rate: rate,
        billPaise: bill,
        paidPaise: paid,
        pendingPaise: pending,
        status: status,
        remarks: remarks.join('; '),
      ));
    }
    return rows;
  }

  /// The monthly report as an .xlsx file: customer-wise totals with a
  /// grand total, the month's figures as on the Reports screen, and the
  /// day-wise deliveries on a second sheet.
  static Uint8List buildExcel({
    required String dairyName,
    required int year,
    required int month,
    required DateTime generatedAt,
    required List<CustomerModel> customers,
    required List<DeliveryModel> deliveries,
    required List<InvoiceModel> allInvoices,
    required List<PaymentModel> payments,
    Map<String, String> productNames = const {},
    Map<String, String> milkmanNames = const {},
  }) {
    deliveries = withoutArchived(customers, deliveries);
    final rows = customerRows(
      year: year,
      month: month,
      customers: customers,
      deliveries: deliveries,
      allInvoices: allInvoices,
      productNames: productNames,
      milkmanNames: milkmanNames,
    );
    final report = build(
      year: year,
      month: month,
      customers: customers,
      deliveries: deliveries,
      allInvoices: allInvoices,
      payments: payments,
    );

    double rs(int paise) => paise / 100;
    double l(int ml) => ml / 1000;
    String two(int n) => n.toString().padLeft(2, '0');
    final generated = '${two(generatedAt.day)}-${two(generatedAt.month)}-'
        '${generatedAt.year} ${two(generatedAt.hour)}:${two(generatedAt.minute)}';

    final summary = XlsxSheet(
      'Customer Summary',
      widths: [7, 26, 14, 14, 18, 10, 12, 22, 13, 13, 13, 12, 34],
    )
      ..add(['$dairyName - Monthly Milk Report'], XlsxRowStyle.title)
      ..add(['Dairy Name', dairyName])
      ..add(['Report Month', _monthNames[month - 1]])
      ..add(['Report Year', year])
      ..add(['Generated On', generated])
      ..add([])
      ..add([
        'Sr. No.', 'Customer Name', 'Mobile Number', 'Milk Type',
        'Milkman Name', 'Total Delivery Days', 'Total Milk (L)',
        'Rate per Litre (Rs.)', 'Total Bill (Rs.)', 'Paid Amount (Rs.)',
        'Pending Amount (Rs.)', 'Payment Status', 'Remarks',
      ], XlsxRowStyle.header);

    for (int i = 0; i < rows.length; i++) {
      final r = rows[i];
      summary.add([
        i + 1,
        r.name,
        r.phone,
        r.milkType,
        r.milkman,
        r.deliveryDays,
        l(r.deliveredMl),
        r.rate,
        r.billPaise == null ? 'Pending' : rs(r.billPaise!),
        rs(r.paidPaise),
        r.pendingPaise == null ? 'Pending' : rs(r.pendingPaise!),
        r.status,
        r.remarks,
      ]);
    }

    int sum(Iterable<int> v) => v.fold(0, (a, b) => a + b);
    final unpriced = rows.where((r) => r.billPaise == null).length;

    summary
      ..add([
        '',
        'GRAND TOTAL (${rows.length} customers)',
        '',
        '',
        '',
        sum(rows.map((r) => r.deliveryDays)),
        l(sum(rows.map((r) => r.deliveredMl))),
        '',
        rs(sum(rows.map((r) => r.billPaise ?? 0))),
        rs(sum(rows.map((r) => r.paidPaise))),
        rs(sum(rows.map((r) => r.pendingPaise ?? 0))),
        unpriced > 0 ? '$unpriced unpriced' : '',
        unpriced > 0 ? 'Bill totals leave out unpriced customers' : '',
      ], XlsxRowStyle.total)
      ..add([])
      ..add(['Month figures (as on the Reports screen)'], XlsxRowStyle.title)
      ..add(['', 'Total milk delivered (L)', l(report.deliveredMl)])
      ..add(['', 'Delivery days', report.deliveredDays])
      ..add(['', 'Finalized invoices', report.invoiceCount])
      ..add(['', 'Billed on invoices (Rs.)', rs(report.billedPaise)])
      ..add(['', 'Paid on invoices (Rs.)', rs(report.paidOnInvoicesPaise)])
      ..add([
        '',
        'Outstanding on invoices (Rs.)',
        rs(report.outstandingOnInvoicesPaise),
      ])
      ..add(['', 'Payments received this month (Rs.)', rs(report.receivedPaise)]);

    final byId = {for (final c in customers) c.id: c};
    final period = BillingService.formatPeriod(year, month);
    final days = deliveries
        .where((d) => d.date.startsWith(period) && d.isDelivered)
        .toList()
      ..sort((a, b) {
        final byDate = a.date.compareTo(b.date);
        if (byDate != 0) return byDate;
        return (byId[a.customerId]?.name ?? '')
            .toLowerCase()
            .compareTo((byId[b.customerId]?.name ?? '').toLowerCase());
      });

    final daily = XlsxSheet(
      'Date-wise Deliveries',
      widths: [12, 26, 14, 18, 14, 12, 13, 13, 18],
    )
      ..add(['$dairyName - Deliveries, ${_monthNames[month - 1]} $year'],
          XlsxRowStyle.title)
      ..add([])
      ..add([
        'Date', 'Customer Name', 'Mobile Number', 'Milkman Name', 'Milk Type',
        'Quantity (L)', 'Rate (Rs.)', 'Amount (Rs.)', 'Note',
      ], XlsxRowStyle.header);

    for (final d in days) {
      final c = byId[d.customerId];
      final p = d.date.split('-');
      daily.add([
        p.length == 3 ? '${p[2]}-${p[1]}-${p[0]}' : d.date,
        c?.name ?? '',
        c?.phone ?? '',
        milkmanNames[d.milkmanId] ?? '',
        productNames[d.productId] ?? '',
        l(d.deliveredQuantityMl),
        d.ratePaise > 0 ? rs(d.ratePaise) : 'Pending',
        d.ratePaise > 0 ? rs(d.totalAmountPaise) : 'Pending',
        d.ratePaise > 0 ? '' : 'Rate not confirmed',
      ]);
    }
    daily.add([
      'TOTAL',
      '${days.length} deliveries',
      '',
      '',
      '',
      l(sum(days.map((d) => d.deliveredQuantityMl))),
      '',
      rs(sum(days.map((d) => d.totalAmountPaise))),
      '',
    ], XlsxRowStyle.total);

    return XlsxWriter.build([summary, daily]);
  }

  // =====================================
  // FIRESTORE
  // =====================================

  /// The month's Excel report with everything the app has recorded,
  /// including deliveries entered by every milkman.
  Future<Uint8List> exportExcel(int year, int month) async {
    final period = BillingService.formatPeriod(year, month);
    final catalog = CatalogService();

    final results = await Future.wait([
      CustomerService().getCustomers(),
      _col('deliveries')
          .where('date', isGreaterThanOrEqualTo: '$period-01')
          .where('date', isLessThanOrEqualTo: '$period-31')
          .get(),
      _col('invoices').get(),
      _col('payments')
          .where('paidOn', isGreaterThanOrEqualTo: '$period-01')
          .where('paidOn', isLessThanOrEqualTo: '$period-31')
          .get(),
      catalog.getProducts(),
      catalog.getMilkmen(),
      FirebaseFirestore.instance.collection('businesses').doc(businessId).get(),
    ]);

    List<T> docs<T>(Object snap, T Function(String, Map<String, dynamic>) f) =>
        (snap as QuerySnapshot<Map<String, dynamic>>)
            .docs
            .map((d) => f(d.id, d.data()))
            .toList();

    final business =
        (results[6] as DocumentSnapshot<Map<String, dynamic>>).data();
    final name = business?['businessName']?.toString().trim() ?? '';

    return buildExcel(
      dairyName: name.isEmpty ? 'DoodhFlow' : name,
      year: year,
      month: month,
      generatedAt: DateTime.now(),
      customers: results[0] as List<CustomerModel>,
      deliveries: docs(results[1], DeliveryModel.fromMap),
      allInvoices: docs(results[2], InvoiceModel.fromMap),
      payments: docs(results[3], PaymentModel.fromMap),
      productNames: {
        for (final p in results[4] as List<ProductModel>) p.id: p.name,
      },
      milkmanNames: {
        for (final m in results[5] as List<MilkmanModel>) m.id: m.name,
      },
    );
  }

  Future<MonthlyReport> load(int year, int month) async {
    final period = BillingService.formatPeriod(year, month);

    final results = await Future.wait([
      CustomerService().getCustomers(),
      _col('deliveries')
          .where('date', isGreaterThanOrEqualTo: '$period-01')
          .where('date', isLessThanOrEqualTo: '$period-31')
          .get(),
      _col('invoices').get(),
      _col('payments')
          .where('paidOn', isGreaterThanOrEqualTo: '$period-01')
          .where('paidOn', isLessThanOrEqualTo: '$period-31')
          .get(),
    ]);

    List<T> docs<T>(Object snap, T Function(String, Map<String, dynamic>) f) =>
        (snap as QuerySnapshot<Map<String, dynamic>>)
            .docs
            .map((d) => f(d.id, d.data()))
            .toList();

    return build(
      year: year,
      month: month,
      customers: results[0] as List<CustomerModel>,
      deliveries: docs(results[1], DeliveryModel.fromMap),
      allInvoices: docs(results[2], InvoiceModel.fromMap),
      payments: docs(results[3], PaymentModel.fromMap),
    );
  }
}
