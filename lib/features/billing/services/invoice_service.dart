import '../../../core/business/current_business.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../customers/models/customer_model.dart';
import '../../deliveries/services/delivery_service.dart';

import '../models/billing_validation_model.dart';
import '../models/invoice_model.dart';
import '../models/payment_model.dart';

import '../../notifications/services/notification_service.dart';
import 'billing_service.dart';
import 'invoice_pdf_service.dart';
import 'billing_validation_service.dart';

/// Result of applying a payment to an invoice.
class PaymentApplication {
  final int paidPaise;
  final int outstandingPaise;
  final String paymentStatus;

  const PaymentApplication({
    required this.paidPaise,
    required this.outstandingPaise,
    required this.paymentStatus,
  });
}

/// Generates monthly invoices and records manual (non-UPI) payments.
///
/// The Firestore security rules re-check every write: only the owner can
/// write, an invoice can be created once per customer per completed month,
/// and a payment must update its invoice's totals in the same transaction.
class InvoiceService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  final BillingValidationService _validationService =
      BillingValidationService();

  static String get businessId => CurrentBusiness.id;

  static const GetOptions _serverOptions = GetOptions(source: Source.server);

  DocumentReference<Map<String, dynamic>> get _business =>
      _db.collection('businesses').doc(businessId);

  CollectionReference<Map<String, dynamic>> get _invoices =>
      _business.collection('invoices');

  CollectionReference<Map<String, dynamic>> get _payments =>
      _business.collection('payments');

  String _requireUid() {
    final uid = FirebaseAuth.instance.currentUser?.uid;

    if (uid == null) {
      throw StateError('Please sign in again.');
    }

    return uid;
  }

  // =====================================
  // PURE HELPERS (unit-tested)
  // =====================================

  static String invoiceNumber({
    required String customerId,
    required int year,
    required int month,
  }) {
    final period = BillingService.formatPeriod(year, month);

    return 'INV-${period.replaceAll('-', '')}-$customerId';
  }

  /// Invoice fields (without timestamps / author) for a validated month.
  /// Throws if validation did not pass.
  static Map<String, dynamic> buildInvoiceData({
    required BillingValidationResult validation,
    required int year,
    required int month,
  }) {
    if (!validation.canGenerateInvoice) {
      throw StateError(
        'This bill has unresolved issues. Fix them before generating.',
      );
    }

    final period = BillingService.formatPeriod(year, month);

    if (validation.period != period) {
      throw StateError('Validation is for a different month.');
    }

    final total = validation.regularPaise + validation.extraPaise;

    if (total != validation.totalPaise) {
      throw StateError('Validated amounts do not add up.');
    }

    return {
      'businessId': businessId,
      'customerId': validation.customerId,
      'invoiceNumber': invoiceNumber(
        customerId: validation.customerId,
        year: year,
        month: month,
      ),
      'period': period,
      'status': 'finalized',
      'paymentStatus': total == 0 ? 'paid' : 'unpaid',
      'deliveredQuantityMl': validation.deliveredQuantityMl,
      'regularPaise': validation.regularPaise,
      'extraPaise': validation.extraPaise,
      'totalPaise': total,
      'paidPaise': 0,
      'outstandingPaise': total,
    };
  }

  /// New invoice totals after a payment of [amountPaise].
  static PaymentApplication applyPayment({
    required InvoiceModel invoice,
    required int amountPaise,
  }) {
    if (!invoice.isFinalized) {
      throw StateError('Payments can only be recorded on finalized invoices.');
    }

    if (amountPaise <= 0) {
      throw ArgumentError('Payment amount must be more than zero.');
    }

    if (amountPaise > invoice.outstandingPaise) {
      throw ArgumentError('Payment is more than the outstanding amount.');
    }

    final paid = invoice.paidPaise + amountPaise;
    final outstanding = invoice.outstandingPaise - amountPaise;

    if (paid + outstanding != invoice.totalPaise) {
      throw StateError('Invoice totals are inconsistent. Contact support.');
    }

    return PaymentApplication(
      paidPaise: paid,
      outstandingPaise: outstanding,
      paymentStatus: outstanding == 0 ? 'paid' : 'partial',
    );
  }

  /// Parses a rupee amount like "450", "450.5" or "1,200.75" into paise.
  /// Returns null if the text is not a valid positive amount.
  static int? parseRupees(String text) {
    final cleaned = text.replaceAll(',', '').replaceAll('₹', '').trim();

    final match = RegExp(r'^(\d{1,7})(?:\.(\d{1,2}))?$').firstMatch(cleaned);

    if (match == null) return null;

    final rupees = int.parse(match.group(1)!);
    final fraction = (match.group(2) ?? '').padRight(2, '0');

    final paise = rupees * 100 + int.parse(fraction);

    return paise > 0 ? paise : null;
  }

  // =====================================
  // INVOICE GENERATION
  // =====================================

  /// Re-validates the month and creates its invoice. Fails if an invoice
  /// already exists or if any validation issue is unresolved.
  Future<InvoiceModel> generateInvoice({
    required CustomerModel customer,
    required int year,
    required int month,
  }) async {
    final uid = _requireUid();

    final validation = await _validationService.validateMonthlyBill(
      customer: customer,
      year: year,
      month: month,
    );

    final data = buildInvoiceData(
      validation: validation,
      year: year,
      month: month,
    );

    final id = BillingService.invoiceId(
      customerId: customer.id,
      year: year,
      month: month,
    );

    final ref = _invoices.doc(id);

    await _db.runTransaction((transaction) async {
      final existing = await transaction.get(ref);

      if (existing.exists) {
        throw StateError('An invoice already exists for this month.');
      }

      transaction.set(ref, {
        ...data,
        'createdBy': uid,
        'createdAt': FieldValue.serverTimestamp(),
      });
    });

    await NotificationService().send(
      customerId: customer.id,
      type: AppNotification.invoice,
      args: {
        'period': data['period'] as String,
        'amount': InvoicePdfService.rupees(data['totalPaise'] as int),
      },
    );

    return InvoiceModel.fromMap(id, data);
  }

  // =====================================
  // PAYMENTS
  // =====================================

  /// Records a manual payment and updates the invoice in one transaction.
  Future<void> recordPayment({
    required String invoiceId,
    required int amountPaise,
    required String method,
    required DateTime paidOn,
    String note = '',
  }) async {
    final uid = _requireUid();

    if (!PaymentModel.methods.contains(method)) {
      throw ArgumentError('Choose a payment method.');
    }

    final day = DateTime(paidOn.year, paidOn.month, paidOn.day);
    final now = DateTime.now();

    if (day.isAfter(DateTime(now.year, now.month, now.day))) {
      throw ArgumentError('Payment date cannot be in the future.');
    }

    final trimmedNote = note.trim();

    if (trimmedNote.length > 200) {
      throw ArgumentError('Note must be 200 characters or fewer.');
    }

    final invoiceRef = _invoices.doc(invoiceId);
    final paymentRef = _payments.doc();

    String? customerId;

    await _db.runTransaction((transaction) async {
      final snapshot = await transaction.get(invoiceRef);
      final data = snapshot.data();

      if (!snapshot.exists || data == null) {
        throw StateError('Invoice not found.');
      }

      final invoice = InvoiceModel.fromMap(snapshot.id, data);
      customerId = invoice.customerId;

      final result = applyPayment(invoice: invoice, amountPaise: amountPaise);

      transaction.set(paymentRef, {
        'businessId': businessId,
        'customerId': invoice.customerId,
        'invoiceId': invoice.id,
        'amountPaise': amountPaise,
        'method': method,
        'paidOn': DeliveryService.formatDate(day),
        'note': trimmedNote,
        'status': 'recorded',
        'recordedBy': uid,
        'createdAt': FieldValue.serverTimestamp(),
      });

      transaction.update(invoiceRef, {
        'paidPaise': result.paidPaise,
        'outstandingPaise': result.outstandingPaise,
        'paymentStatus': result.paymentStatus,
        'lastPaymentId': paymentRef.id,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });

    if (customerId != null) {
      await NotificationService().send(
        customerId: customerId!,
        type: AppNotification.payment,
        args: {'amount': InvoicePdfService.rupees(amountPaise)},
      );
    }
  }

  Future<List<PaymentModel>> getCustomerPayments(String customerId) async {
    final snapshot = await _payments
        .where('customerId', isEqualTo: customerId)
        .get(_serverOptions);

    final payments = snapshot.docs
        .map((doc) => PaymentModel.fromMap(doc.id, doc.data()))
        .toList();

    payments.sort((a, b) => b.paidOn.compareTo(a.paidOn));

    return payments;
  }

  Future<List<PaymentModel>> getInvoicePayments(String invoiceId) async {
    final snapshot = await _payments
        .where('invoiceId', isEqualTo: invoiceId)
        .get(_serverOptions);

    final payments = snapshot.docs
        .map((doc) => PaymentModel.fromMap(doc.id, doc.data()))
        .toList();

    payments.sort((a, b) => b.paidOn.compareTo(a.paidOn));

    return payments;
  }
}
