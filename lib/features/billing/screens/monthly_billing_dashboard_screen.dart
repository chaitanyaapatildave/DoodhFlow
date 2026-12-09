import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../customers/models/customer_model.dart';
import '../../customers/services/customer_service.dart';

import '../models/invoice_model.dart';
import '../services/billing_service.dart';
import 'monthly_bill_preview_screen.dart';
import '../../../core/l10n/app_language.dart';

class MonthlyBillingDashboardScreen extends StatefulWidget {
  const MonthlyBillingDashboardScreen({super.key});

  @override
  State<MonthlyBillingDashboardScreen> createState() =>
      _MonthlyBillingDashboardScreenState();
}

class _MonthlyBillingDashboardScreenState
    extends State<MonthlyBillingDashboardScreen> {
  final BillingService _billingService = BillingService();

  final CustomerService _customerService = CustomerService();

  DateTime _selectedMonth = DateTime(DateTime.now().year, DateTime.now().month);

  List<CustomerModel> _customers = [];

  Map<String, InvoiceModel> _invoices = {};

  bool _loading = true;

  String? _error;

  String _search = '';

  String _filter = 'all';

  static const _months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  @override
  void initState() {
    super.initState();
    loadBilling();
  }

  Future<void> loadBilling() async {
    if (!mounted) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final customers = await _customerService.getCustomers();

      final invoices = await _billingService.getMonthlyInvoices(
        year: _selectedMonth.year,
        month: _selectedMonth.month,
      );

      final invoiceMap = <String, InvoiceModel>{};

      for (final invoice in invoices) {
        if (invoiceMap.containsKey(invoice.customerId)) {
          throw StateError('Duplicate monthly invoices detected.');
        }

        invoiceMap[invoice.customerId] = invoice;
      }

      if (!mounted) return;

      setState(() {
        _customers = customers.where((c) => !c.isArchived).toList();
        _invoices = invoiceMap;
      });
    } catch (e) {
      debugPrint('Billing dashboard error: $e');

      if (mounted) {
        setState(() {
          _error = e is StateError
              ? e.message.toString()
              : tr('Unable to load monthly billing.');
        });
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  String money(int paise) {
    return '\u20B9${(paise / 100).toStringAsFixed(2)}';
  }

  String get monthLabel =>
      '${tr(_months[_selectedMonth.month - 1])} '
      '${_selectedMonth.year}';

  bool get canGoNext {
    final now = DateTime.now();

    return _selectedMonth.isBefore(DateTime(now.year, now.month));
  }

  void changeMonth(int offset) {
    if (_loading) return;

    if (offset > 0 && !canGoNext) return;

    setState(() {
      _selectedMonth = DateTime(
        _selectedMonth.year,
        _selectedMonth.month + offset,
      );
    });

    loadBilling();
  }

  List<InvoiceModel> get finalizedInvoices =>
      _invoices.values.where((invoice) => invoice.isFinalized).toList();

  int get totalBilled => finalizedInvoices.fold<int>(
    0,
    (total, invoice) => total + invoice.totalPaise,
  );

  int get totalPaid => finalizedInvoices.fold<int>(
    0,
    (total, invoice) => total + invoice.paidPaise,
  );

  int get totalOutstanding => finalizedInvoices.fold<int>(
    0,
    (total, invoice) => total + invoice.outstandingPaise,
  );

  int get paidCount =>
      finalizedInvoices.where((invoice) => invoice.isPaid).length;

  int get paymentPendingCount =>
      finalizedInvoices.where((invoice) => invoice.outstandingPaise > 0).length;

  String customerStatus(CustomerModel customer) {
    final invoice = _invoices[customer.id];

    if (invoice == null) {
      return 'not_generated';
    }

    if (!invoice.isFinalized) {
      return 'not_finalized';
    }

    return invoice.paymentStatus;
  }

  List<CustomerModel> get filteredCustomers {
    final query = _search.trim().toLowerCase();

    return _customers.where((customer) {
      final matchesSearch =
          customer.name.toLowerCase().contains(query) ||
          customer.phone.contains(query);

      final matchesFilter =
          _filter == 'all' || customerStatus(customer) == _filter;

      return matchesSearch && matchesFilter;
    }).toList();
  }

  Color statusColor(String status) {
    switch (status) {
      case 'paid':
        return AppTheme.success;

      case 'partial':
        return const Color(0xFFD97706);

      case 'unpaid':
        return AppTheme.error;

      default:
        return AppTheme.secondaryText;
    }
  }

  String statusLabel(String status) {
    switch (status) {
      case 'paid':
        return tr('PAID');

      case 'partial':
        return tr('PARTIAL');

      case 'unpaid':
        return tr('UNPAID');

      case 'not_generated':
        return tr('NOT GENERATED');

      case 'not_finalized':
        return tr('NOT FINALIZED');

      default:
        return tr('UNKNOWN');
    }
  }

  Future<void> openCustomerBill(CustomerModel customer) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MonthlyBillPreviewScreen(
          customer: customer,
          initialMonth: _selectedMonth,
        ),
      ),
    );

    if (mounted) {
      await loadBilling();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: Text(tr('Monthly Billing')),
        actions: [
          IconButton(
            onPressed: _loading ? null : loadBilling,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: buildMonthSelector(),
            ),

            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                  ? Center(
                      child: FilledButton(
                        onPressed: loadBilling,
                        child: Text('$_error Retry'),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: loadBilling,
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.all(16),
                        children: [
                          buildFinancialSummary(),

                          const SizedBox(height: 16),

                          buildStatistics(),

                          const SizedBox(height: 20),

                          buildSearch(),

                          const SizedBox(height: 12),

                          buildFilters(),

                          const SizedBox(height: 16),

                          Text(
                            'Customers (${filteredCustomers.length})',
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: AppTheme.navy,
                            ),
                          ),

                          const SizedBox(height: 12),

                          if (filteredCustomers.isEmpty)
                            Padding(
                              padding: EdgeInsets.all(28),
                              child: Center(child: Text(tr('No customers found.'))),
                            ),

                          ...filteredCustomers.map(buildCustomerCard),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget buildMonthSelector() {
    return Card(
      child: Row(
        children: [
          IconButton(
            onPressed: _loading ? null : () => changeMonth(-1),
            icon: const Icon(Icons.chevron_left),
          ),

          Expanded(
            child: Text(
              monthLabel,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: AppTheme.navy,
              ),
            ),
          ),

          IconButton(
            onPressed: _loading || !canGoNext ? null : () => changeMonth(1),
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
    );
  }

  Widget buildFinancialSummary() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppTheme.navy,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('Total Finalized Billing'),
            style: TextStyle(color: Colors.white70),
          ),

          const SizedBox(height: 10),

          Text(
            money(totalBilled),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 30,
              fontWeight: FontWeight.bold,
            ),
          ),

          const Divider(color: Colors.white24, height: 32),

          Row(
            children: [
              financialItem(
                'Collected',
                money(totalPaid),
                const Color(0xFF86EFAC),
              ),

              const SizedBox(width: 12),

              financialItem(
                'Outstanding',
                money(totalOutstanding),
                const Color(0xFFFCA5A5),
              ),
            ],
          ),

          const SizedBox(height: 16),

          Text(tr('Unfinalized bill previews are not included.'),
            style: TextStyle(color: Colors.white70, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget financialItem(String label, String amount, Color color) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: Colors.white70)),

          const SizedBox(height: 6),

          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              amount,
              style: TextStyle(
                color: color,
                fontSize: 21,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget buildStatistics() {
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisSpacing: 10,
      mainAxisSpacing: 10,
      childAspectRatio: 1.7,
      children: [
        statCard(tr('Customers'), _customers.length, AppTheme.primary),

        statCard(tr('Finalized Invoices'),
          finalizedInvoices.length,
          AppTheme.primary,
        ),

        statCard(tr('Paid Customers'), paidCount, AppTheme.success),

        statCard(tr('Payment Pending'),
          paymentPendingCount,
          const Color(0xFFD97706),
        ),
      ],
    );
  }

  Widget statCard(String label, int count, Color color) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$count',
              style: TextStyle(
                fontSize: 25,
                color: color,
                fontWeight: FontWeight.bold,
              ),
            ),

            Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                color: AppTheme.secondaryText,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget buildSearch() {
    return TextField(
      onChanged: (value) {
        setState(() => _search = value);
      },
      decoration: InputDecoration(
        hintText: tr('Search customer...'),
        prefixIcon: const Icon(Icons.search),
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }

  Widget buildFilters() {
    return Wrap(
      spacing: 8,
      children: [
        filterChip(tr('All'), 'all'),

        filterChip(tr('Paid'), 'paid'),

        filterChip(tr('Partial'), 'partial'),

        filterChip(tr('Unpaid'), 'unpaid'),

        filterChip(tr('Not Generated'), 'not_generated'),

        filterChip(tr('Not Finalized'), 'not_finalized'),
      ],
    );
  }

  Widget filterChip(String label, String value) {
    return ChoiceChip(
      label: Text(label),
      selected: _filter == value,
      onSelected: (_) {
        setState(() => _filter = value);
      },
    );
  }

  Widget buildCustomerCard(CustomerModel customer) {
    final invoice = _invoices[customer.id];

    final status = customerStatus(customer);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const CircleAvatar(
                  backgroundColor: Color(0xFFDBEAFE),
                  child: Icon(Icons.person_outline, color: AppTheme.primary),
                ),

                const SizedBox(width: 12),

                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        customer.name,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.navy,
                        ),
                      ),

                      Text(
                        customer.isActive
                            ? customer.area
                            : customer.isIncomplete
                                ? (customer.isBillingReady
                                    ? tr('Incomplete: billing only')
                                    : tr('Incomplete: set milk type and rate'))
                                : tr('Inactive customer'),
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppTheme.secondaryText,
                        ),
                      ),
                    ],
                  ),
                ),

                Text(
                  statusLabel(status),
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: statusColor(status),
                  ),
                ),
              ],
            ),

            const Divider(height: 28),

            if (invoice != null)
              Row(
                children: [
                  billValue('Total Bill', invoice.totalPaise, AppTheme.navy),

                  billValue('Paid', invoice.paidPaise, AppTheme.success),

                  billValue('Due', invoice.outstandingPaise, AppTheme.error),
                ],
              )
            else
              Text(tr('Invoice not generated. '
                'Open the monthly bill to view charges.'),
                style: TextStyle(color: AppTheme.secondaryText, fontSize: 13),
              ),

            const SizedBox(height: 16),

            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => openCustomerBill(customer),
                icon: const Icon(Icons.receipt_long),
                label: Text(tr('View Monthly Bill')),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget billValue(String label, int amount, Color color) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 12, color: AppTheme.secondaryText),
          ),

          const SizedBox(height: 5),

          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              money(amount),
              style: TextStyle(color: color, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }
}
