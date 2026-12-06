class InvoiceModel {
  final String id;
  final String customerId;
  final String invoiceNumber;
  final String period;
  final String status;
  final String paymentStatus;

  final int deliveredQuantityMl;
  final int regularPaise;
  final int extraPaise;
  final int totalPaise;
  final int paidPaise;
  final int outstandingPaise;

  const InvoiceModel({
    required this.id,
    required this.customerId,
    required this.invoiceNumber,
    required this.period,
    required this.status,
    required this.paymentStatus,
    required this.deliveredQuantityMl,
    required this.regularPaise,
    required this.extraPaise,
    required this.totalPaise,
    required this.paidPaise,
    required this.outstandingPaise,
  });

  double get deliveredLitres => deliveredQuantityMl / 1000;

  double get regularAmount => regularPaise / 100;

  double get extraAmount => extraPaise / 100;

  double get totalAmount => totalPaise / 100;

  double get paidAmount => paidPaise / 100;

  double get outstandingAmount => outstandingPaise / 100;

  bool get isPaid => paymentStatus == 'paid';

  bool get isPartial => paymentStatus == 'partial';

  bool get isUnpaid => paymentStatus == 'unpaid';

  bool get isFinalized => status == 'finalized';

  factory InvoiceModel.fromMap(String id, Map<String, dynamic> data) {
    return InvoiceModel(
      id: id,
      customerId: data['customerId']?.toString() ?? '',
      invoiceNumber: data['invoiceNumber']?.toString() ?? '',
      period: data['period']?.toString() ?? '',
      status: data['status']?.toString() ?? 'unknown',
      paymentStatus: data['paymentStatus']?.toString() ?? 'unknown',
      deliveredQuantityMl: _toInt(data['deliveredQuantityMl']),
      regularPaise: _toInt(data['regularPaise']),
      extraPaise: _toInt(data['extraPaise']),
      totalPaise: _toInt(data['totalPaise']),
      paidPaise: _toInt(data['paidPaise']),
      outstandingPaise: _toInt(data['outstandingPaise']),
    );
  }

  static int _toInt(dynamic value) {
    return value is num ? value.toInt() : 0;
  }
}
