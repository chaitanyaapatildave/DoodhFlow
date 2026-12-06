import '../../../core/business/current_business.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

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

  static MonthlyReport build({
    required int year,
    required int month,
    required List<CustomerModel> customers,
    required List<DeliveryModel> deliveries,
    required List<InvoiceModel> allInvoices,
    required List<PaymentModel> payments,
  }) {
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
  // FIRESTORE
  // =====================================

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
