import '../../../core/l10n/app_language.dart';

/// A payment recorded manually by the owner against an invoice
/// (cash, bank transfer, cheque or other). No online/UPI collection.
class PaymentModel {
  final String id;
  final String customerId;
  final String invoiceId;
  final int amountPaise;
  final String method;
  final String paidOn;
  final String note;
  final String status;

  const PaymentModel({
    required this.id,
    required this.customerId,
    required this.invoiceId,
    required this.amountPaise,
    required this.method,
    required this.paidOn,
    required this.note,
    required this.status,
  });

  static const List<String> methods = [
    'cash',
    'bank_transfer',
    'cheque',
    'other',
  ];

  static String methodLabel(String method) {
    switch (method) {
      case 'cash':
        return tr('Cash');
      case 'bank_transfer':
        return tr('Bank Transfer');
      case 'cheque':
        return tr('Cheque');
      case 'other':
        return tr('Other');
      default:
        return method;
    }
  }

  double get amount => amountPaise / 100;

  factory PaymentModel.fromMap(String id, Map<String, dynamic> data) {
    return PaymentModel(
      id: id,
      customerId: data['customerId']?.toString() ?? '',
      invoiceId: data['invoiceId']?.toString() ?? '',
      amountPaise: data['amountPaise'] is num
          ? (data['amountPaise'] as num).toInt()
          : 0,
      method: data['method']?.toString() ?? 'other',
      paidOn: data['paidOn']?.toString() ?? '',
      note: data['note']?.toString() ?? '',
      status: data['status']?.toString() ?? 'unknown',
    );
  }
}
