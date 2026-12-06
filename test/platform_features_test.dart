import 'package:doodhdiary/core/l10n/app_language.dart';
import 'package:doodhdiary/features/auth/services/auth_service.dart';
import 'package:doodhdiary/features/billing/models/invoice_model.dart';
import 'package:doodhdiary/features/billing/models/payment_model.dart';
import 'package:doodhdiary/features/customers/models/customer_model.dart';
import 'package:doodhdiary/features/deliveries/models/delivery_model.dart';
import 'package:doodhdiary/features/notifications/services/notification_service.dart';
import 'package:doodhdiary/features/reports/services/report_service.dart';
import 'package:doodhdiary/features/routes/services/route_order_service.dart';
import 'package:doodhdiary/features/settings/services/business_settings_service.dart';
import 'package:flutter_test/flutter_test.dart';

CustomerModel cust(String id, String name, String area) => CustomerModel(
  id: id, name: name, phone: '9999999999', address: 'Addr', area: area,
  productId: 'cow', milkmanId: 'm1', status: 'active', language: 'en',
  deliveryStartDate: '2026-01-01', dailyQuantityMl: 1000, ratePaise: 6000,
);

DeliveryModel del(String customerId, String date, {String status = 'delivered', int ml = 1000}) =>
    DeliveryModel.fromMap('${customerId}_$date', {
      'customerId': customerId, 'milkmanId': 'm1', 'productId': 'cow',
      'date': date, 'status': status, 'scheduledQuantityMl': 1000,
      'deliveredQuantityMl': ml, 'ratePaise': 6000,
    });

InvoiceModel inv(String customerId, String period, int total, int paid) =>
    InvoiceModel.fromMap('${customerId}_$period', {
      'customerId': customerId, 'period': period, 'status': 'finalized',
      'paymentStatus': paid >= total ? 'paid' : 'partial',
      'totalPaise': total, 'paidPaise': paid, 'outstandingPaise': total - paid,
    });

PaymentModel pay(String date, String method, int paise) => PaymentModel(
  id: date + method, customerId: 'c1', invoiceId: 'i', amountPaise: paise,
  method: method, paidOn: date, note: '', status: 'recorded',
);

void main() {
  final customers = [cust('c1', 'Asha', 'Kothrud'), cust('c2', 'Bala', 'Aundh'), cust('c3', 'Chetan', 'Kothrud')];

  group('ReportService.build', () {
    final r = ReportService.build(
      year: 2026, month: 3, customers: customers,
      deliveries: [
        del('c1', '2026-03-01'), del('c1', '2026-03-02'), del('c2', '2026-03-01', ml: 2000),
        del('c3', '2026-03-01', status: 'pending', ml: 0),
        del('c3', '2026-02-28'), // other month
      ],
      allInvoices: [
        inv('c1', '2026-03', 10000, 4000), inv('c2', '2026-03', 5000, 5000),
        inv('c3', '2026-01', 3000, 0),
      ],
      payments: [
        pay('2026-03-05', 'cash', 4000), pay('2026-03-09', 'cheque', 5000),
        pay('2026-04-01', 'cash', 999),
      ],
    );

    test('milk delivered this month only', () {
      expect(r.deliveredMl, 4000);
      expect(r.deliveredDays, 2);
      expect(r.deliveryValuePaise, 24000);
    });

    test('bills and payments', () {
      expect(r.invoiceCount, 2);
      expect(r.billedPaise, 15000);
      expect(r.outstandingOnInvoicesPaise, 6000);
      expect(r.receivedByMethod, {'cash': 4000, 'cheque': 5000});
      expect(r.receivedPaise, 9000);
    });

    test('milk by area, most first', () {
      expect(r.byArea.map((a) => a.area), ['Kothrud', 'Aundh']);
      expect(r.byArea.first.deliveredMl, 2000);
      expect(r.byArea.first.customers, 1);
    });

    test('dues across all months, largest first', () {
      expect(r.dues.map((d) => d.customer.id), ['c1', 'c3']);
      expect(r.totalDuesPaise, 9000);
    });
  });

  test('RouteOrderService.applyOrder puts saved order first', () {
    final sorted = RouteOrderService.applyOrder(customers, ['c3', 'c1']);
    expect(sorted.map((c) => c.id), ['c3', 'c1', 'c2']);

    final fallback = RouteOrderService.applyOrder(customers, []);
    expect(fallback.map((c) => c.id), ['c2', 'c1', 'c3']);
  });

  group('BusinessSettingsService.buildUpdate', () {
    test('trims and accepts valid values', () {
      final d = BusinessSettingsService.buildUpdate(
        businessName: ' Shree Dairy ', phone: '9876543210', address: ' Pune ', billNote: '',
      );
      expect(d['businessName'], 'Shree Dairy');
      expect(d['address'], 'Pune');
    });

    test('rejects bad values', () {
      expect(() => BusinessSettingsService.buildUpdate(
          businessName: 'A', phone: '', address: '', billNote: ''), throwsStateError);
      expect(() => BusinessSettingsService.buildUpdate(
          businessName: 'Dairy', phone: '123', address: '', billNote: ''), throwsStateError);
      expect(() => BusinessSettingsService.buildUpdate(
          businessName: 'Dairy', phone: '', address: 'x' * 201, billNote: ''), throwsStateError);
    });
  });

  group('AuthService.buildNewBusiness', () {
    test('builds business and owner records', () {
      final d = AuthService.buildNewBusiness(
        businessName: 'Ganesh Dairy', ownerName: 'Ganesh', phone: '9000000000',
      );
      expect(d['business']!['businessName'], 'Ganesh Dairy');
      expect(d['owner']!['role'], 'owner');
      expect(d['owner']!['isDemo'], false);
    });

    test('rejects bad input', () {
      expect(() => AuthService.buildNewBusiness(
          businessName: 'G', ownerName: 'Ganesh', phone: '9000000000'), throwsStateError);
      expect(() => AuthService.buildNewBusiness(
          businessName: 'Ganesh Dairy', ownerName: 'Ganesh', phone: '900'), throwsStateError);
    });
  });

  test('notification text follows the current language', () {
    const n = AppNotification(
      id: 'n', type: AppNotification.invoice,
      args: {'period': '2026-03', 'amount': 'Rs. 1,860.00'}, read: false,
    );

    AppLanguage.current.value = 'en';
    expect(n.text, 'Your bill for March 2026 is ready: Rs. 1,860.00.');
    AppLanguage.current.value = 'mr';
    expect(n.text, 'तुमचे मार्च 2026 चे बिल तयार आहे: Rs. 1,860.00.');
    AppLanguage.current.value = 'en';
  });
}
