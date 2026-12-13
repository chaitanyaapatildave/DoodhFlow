import '../../auth/screens/change_password_screen.dart';
import '../../auth/services/auth_service.dart';
import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../billing/models/billing_summary.dart';
import '../../billing/models/invoice_model.dart';
import '../../billing/models/payment_model.dart';
import '../../billing/services/billing_service.dart';
import '../../billing/services/invoice_pdf_service.dart';
import '../../billing/services/invoice_service.dart';
import '../../customers/models/customer_model.dart';
import '../../customers/services/customer_service.dart';
import '../../notifications/screens/notifications_screen.dart';
import '../../notifications/services/notification_service.dart';
import '../../requests/screens/customer_requests_screen.dart';
import '../../../core/l10n/app_language.dart';
import '../../../core/session/session_profile.dart';

/// Read-only home for a signed-in customer: this month so far, bills,
/// and payments the owner has recorded.
class CustomerHomeScreen extends StatefulWidget {
  final String customerId;
  final String userName;
  final Future<void> Function() onLogout;

  const CustomerHomeScreen({
    super.key,
    required this.customerId,
    required this.userName,
    required this.onLogout,
  });

  @override
  State<CustomerHomeScreen> createState() => _CustomerHomeScreenState();
}

class _CustomerHomeScreenState extends State<CustomerHomeScreen> {
  final CustomerService _customerService = CustomerService();
  final BillingService _billingService = BillingService();
  final InvoiceService _invoiceService = InvoiceService();

  CustomerModel? _customer;
  BillingSummary? _thisMonth;
  List<InvoiceModel> _invoices = [];
  List<PaymentModel> _payments = [];
  int _unread = 0;

  bool _loading = true;
  String? _error;

  static const _months = [
    'January', 'February', 'March', 'April', 'May', 'June', 'July',
    'August', 'September', 'October', 'November', 'December',
  ];

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    if (!mounted) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final now = DateTime.now();

      final customer = await _customerService.getCustomerById(
        widget.customerId,
      );

      if (customer == null) {
        throw StateError('Your customer account was not found.');
      }

      // First time on this phone: use the language the owner set.
      await AppLanguage.suggest(customer.language);

      final results = await Future.wait([
        _billingService.getCustomerInvoices(widget.customerId),
        _invoiceService.getCustomerPayments(widget.customerId),
        NotificationService()
            .getForCustomer(widget.customerId)
            .catchError((_) => <AppNotification>[]),
      ]);

      BillingSummary? thisMonth;

      try {
        thisMonth = await _billingService.calculateMonthlyBill(
          customerId: widget.customerId,
          year: now.year,
          month: now.month,
        );
      } on StateError {
        // Duplicate records this month; the owner has to fix them.
        thisMonth = null;
      }

      if (!mounted) return;

      setState(() {
        _customer = customer;
        _thisMonth = thisMonth;
        _invoices = results[0] as List<InvoiceModel>;
        _payments = results[1] as List<PaymentModel>;
        _unread = (results[2] as List<AppNotification>)
            .where((n) => !n.read)
            .length;
      });
    } catch (e) {
      debugPrint('Customer home error: $e');

      if (!mounted) return;

      setState(() {
        _error = e is StateError
            ? e.message.toString()
            : tr('Unable to load your account.');
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String money(int paise) => '₹${(paise / 100).toStringAsFixed(2)}';

  String litres(int ml) => '${(ml / 1000).toStringAsFixed(2)} L';

  String periodLabel(String period) {
    final parts = period.split('-');
    final month = int.tryParse(parts.length == 2 ? parts[1] : '');

    if (month == null || month < 1 || month > 12) return period;

    return '${tr(_months[month - 1])} ${parts[0]}';
  }

  int get totalOutstanding => _invoices
      .where((i) => i.isFinalized)
      .fold(0, (sum, i) => sum + i.outstandingPaise);

  Future<void> confirmLogout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Logout')),
        content: Text(tr('Are you sure you want to logout?')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Logout')),
          ),
        ],
      ),
    );

    if (confirmed == true) await widget.onLogout();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: Text(tr('My Milk Account')),
        actions: [
          ProfileButton(
            onChangePassword: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => ChangePasswordScreen(
                  changePassword: AuthService().changePassword,
                ),
              ),
            ),
            onLogout: confirmLogout,
          ),
          IconButton(
            tooltip: tr('Messages'),
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      NotificationsScreen(customerId: widget.customerId),
                ),
              );
              if (mounted) setState(() => _unread = 0);
            },
            icon: Badge(
              isLabelVisible: _unread > 0,
              label: Text('$_unread'),
              child: const Icon(Icons.notifications_outlined),
            ),
          ),
          IconButton(
            tooltip: tr('My Requests'),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) =>
                    CustomerRequestsScreen(customerId: widget.customerId),
              ),
            ),
            icon: const Icon(Icons.edit_calendar_outlined),
          ),
          IconButton(
            tooltip: tr('Refresh'),
            onPressed: _loading ? null : load,
            icon: const Icon(Icons.refresh),
          ),
          const LanguageButton(),
        ],
      ),
      body: SafeArea(
        child: _loading && _customer == null
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? buildError()
            : RefreshIndicator(
                onRefresh: load,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(16),
                  children: [
                    buildHeader(),
                    const SizedBox(height: 16),
                    buildThisMonth(),
                    const SizedBox(height: 20),
                    sectionTitle(tr('My Bills')),
                    if (_invoices.isEmpty)
                      emptyCard(tr('No bills yet.'))
                    else
                      ..._invoices.map(buildInvoice),
                    const SizedBox(height: 20),
                    sectionTitle(tr('Payments')),
                    if (_payments.isEmpty)
                      emptyCard(tr('No payments recorded yet.'))
                    else
                      ..._payments.map(buildPayment),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
      ),
    );
  }

  Widget buildHeader() {
    final customer = _customer!;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppTheme.navy,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            customer.name,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 20,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${litres(customer.dailyQuantityMl)} daily at '
            '${money(customer.ratePaise)} per litre',
            style: const TextStyle(color: Colors.white70),
          ),
          const Divider(color: Colors.white24, height: 30),
          Text(tr('Amount due'),
            style: TextStyle(color: Colors.white70),
          ),
          const SizedBox(height: 6),
          Text(
            money(totalOutstanding),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 30,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(tr('Pay the owner by cash or bank transfer.'),
            style: TextStyle(color: Colors.white70, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget buildThisMonth() {
    final summary = _thisMonth;
    final now = DateTime.now();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr('{month} so far', {'month': tr(_months[now.month - 1])}),
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
                color: AppTheme.navy,
              ),
            ),
            const SizedBox(height: 12),
            if (summary == null)
              Text(tr('This month\'s records are being reviewed by the owner.'),
                style: TextStyle(color: AppTheme.secondaryText),
              )
            else ...[
              row(tr('Days delivered'), '${summary.deliveredDays}'),
              row(tr('Holiday days'), '${summary.holidayDays}'),
              row(tr('Milk received'), litres(summary.deliveredQuantityMl)),
              row(tr('Extra orders'), money(summary.extraPaise)),
              const Divider(height: 24),
              row(tr('Estimated bill so far'), money(summary.totalPaise),
                  bold: true),
              const SizedBox(height: 4),
              Text(tr('Final bill is issued after the month ends.'),
                style: TextStyle(color: AppTheme.secondaryText, fontSize: 12),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget buildInvoice(InvoiceModel invoice) {
    final (Color color, String label) = switch (invoice.paymentStatus) {
      'paid' => (AppTheme.success, tr('PAID')),
      'partial' => (const Color(0xFFD97706), tr('PARTLY PAID')),
      'unpaid' => (AppTheme.error, tr('UNPAID')),
      _ => (AppTheme.secondaryText, invoice.paymentStatus.toUpperCase()),
    };

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    periodLabel(invoice.period),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.navy,
                    ),
                  ),
                ),
                Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              invoice.invoiceNumber,
              style: const TextStyle(
                color: AppTheme.secondaryText,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 10),
            row(tr('Milk ({qty})', {'qty': litres(invoice.deliveredQuantityMl)}),
                money(invoice.regularPaise)),
            row(tr('Extra orders'), money(invoice.extraPaise)),
            row(tr('Total'), money(invoice.totalPaise), bold: true),
            row(tr('Paid'), money(invoice.paidPaise)),
            if (invoice.outstandingPaise > 0)
              row(tr('Due'), money(invoice.outstandingPaise), bold: true),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => sharePdf(invoice),
                icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                label: Text(tr('PDF Bill')),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> sharePdf(InvoiceModel invoice) async {
    try {
      await InvoicePdfService().share(
        customer: _customer!,
        invoice: invoice,
        payments: _payments.where((p) => p.invoiceId == invoice.id).toList(),
      );
    } catch (e) {
      debugPrint('PDF error: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Could not create the PDF bill.'))),
      );
    }
  }

  Widget buildPayment(PaymentModel payment) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: const Icon(
          Icons.check_circle_outline,
          color: AppTheme.success,
        ),
        title: Text(money(payment.amountPaise)),
        subtitle: Text(
          '${PaymentModel.methodLabel(payment.method)} - ${payment.paidOn}',
        ),
      ),
    );
  }

  Widget row(String label, String value, {bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(color: AppTheme.secondaryText),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontWeight: bold ? FontWeight.bold : FontWeight.w500,
              color: AppTheme.navy,
            ),
          ),
        ],
      ),
    );
  }

  Widget sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.bold,
          color: AppTheme.navy,
        ),
      ),
    );
  }

  Widget emptyCard(String message) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Text(
          message,
          style: const TextStyle(color: AppTheme.secondaryText),
        ),
      ),
    );
  }

  Widget buildError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: AppTheme.error, size: 44),
            const SizedBox(height: 12),
            Text(_error ?? tr('Something went wrong.'), textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: load,
              icon: const Icon(Icons.refresh),
              label: Text(tr('Retry')),
            ),
          ],
        ),
      ),
    );
  }
}
