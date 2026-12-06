import 'package:doodhdiary/features/billing/models/invoice_model.dart';
import 'package:doodhdiary/features/billing/models/payment_model.dart';
import 'package:doodhdiary/features/billing/services/invoice_pdf_service.dart';
import 'package:doodhdiary/features/customers/models/customer_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('rupees uses Indian grouping', () {
    expect(InvoicePdfService.rupees(0), 'Rs. 0.00');
    expect(InvoicePdfService.rupees(99950), 'Rs. 999.50');
    expect(InvoicePdfService.rupees(123456789), 'Rs. 12,34,567.89');
    expect(InvoicePdfService.rupees(-500), '-Rs. 5.00');
  });

  test('periodLabel', () {
    expect(InvoicePdfService.periodLabel('2026-03'), 'March 2026');
    expect(InvoicePdfService.periodLabel('bad'), 'bad');
  });

  test('build produces a PDF', () async {
    const invoice = InvoiceModel(
      id: 'i1', customerId: 'c1', invoiceNumber: 'INV-202603-c1',
      period: '2026-03', status: 'finalized', paymentStatus: 'partial',
      deliveredQuantityMl: 30000, regularPaise: 180000, extraPaise: 6000,
      totalPaise: 186000, paidPaise: 100000, outstandingPaise: 86000,
    );
    final bytes = await InvoicePdfService.build(
      businessName: 'Test Dairy',
      customer: const CustomerModel(
        id: 'c1', name: 'Asha', phone: '9999999999', address: 'Addr',
        area: 'A', productId: 'cow', milkmanId: 'm1', status: 'active',
        language: 'en', deliveryStartDate: '2026-01-01',
        dailyQuantityMl: 1000, ratePaise: 6000,
      ),
      invoice: invoice,
      payments: const [
        PaymentModel(id: 'p1', customerId: 'c1', invoiceId: 'i1',
            amountPaise: 100000, method: 'cash', paidOn: '2026-04-02',
            note: '', status: 'recorded'),
      ],
    );
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    expect(InvoicePdfService.fileName(invoice), 'INV-202603-c1.pdf');
  });
}
