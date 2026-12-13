import 'package:flutter/material.dart';
import 'customer_registration_screen.dart';
import '../../../app/theme/app_theme.dart';
import '../models/customer_model.dart';
import '../services/customer_service.dart';
import 'edit_customer_screen.dart';
import '../../../core/l10n/app_language.dart';
import '../../auth/services/auth_rules.dart';
import '../../management/services/milkman_login_service.dart';

class CustomerListScreen extends StatefulWidget {
  const CustomerListScreen({super.key});

  @override
  State<CustomerListScreen> createState() => _CustomerListScreenState();
}

class _CustomerListScreenState extends State<CustomerListScreen> {
  final CustomerService _service = CustomerService();
  final MilkmanLoginService _logins = MilkmanLoginService();

  /// Owner gives an active customer an email login (or, if the email
  /// already has one, invites it). The customer sets their own password.
  Future<void> _customerLogin(CustomerModel customer) async {
    final controller = TextEditingController();
    String? problem;
    final email = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: Text(tr('Customer login for {name}', {'name': customer.name})),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('The customer will get an email with a link to verify '
                  'it and set their own password. You will never see their '
                  'password.')),
              const SizedBox(height: 16),
              TextField(
                key: const Key('customerLoginEmail'),
                controller: controller,
                autofocus: true,
                keyboardType: TextInputType.emailAddress,
                decoration: InputDecoration(
                  labelText: tr('Customer email'),
                  errorText: problem,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('Cancel')),
            ),
            FilledButton(
              onPressed: () {
                if (!AuthRules.validEmail(controller.text)) {
                  setDialog(() =>
                      problem = tr('Please enter a valid email address.'));
                  return;
                }
                Navigator.pop(context, controller.text.trim().toLowerCase());
              },
              child: Text(tr('Send login email')),
            ),
          ],
        ),
      ),
    );
    Future.delayed(const Duration(milliseconds: 500), controller.dispose);
    if (email == null || !mounted) return;

    String message;
    try {
      final result = await _logins.createLogin(
        milkmanId: customer.id, email: email, role: 'customer',
        name: customer.name,
      );
      message = result == LoginResult.invited
          ? tr('{email} already has a DoodhFlow login. It was invited to '
                'add this customer account.', {'email': email})
          : tr('Login created. A setup email was sent to {email}.',
                {'email': email});
    } on StateError catch (e) {
      message = tr(e.message);
    } catch (e) {
      debugPrint('Customer login error: $e');
      message = tr('Unable to save. Please try again.');
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  final TextEditingController _searchController = TextEditingController();

  List<CustomerModel> _customers = [];

  bool _loading = true;
  String? _error;
  String _filter = 'all';
  String _search = '';

  @override
  void initState() {
    super.initState();
    loadCustomers();
  }

  // LOAD FIREBASE CUSTOMERS

  Future<void> loadCustomers() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final customers = await _service.getCustomers();

      if (!mounted) return;

      setState(() {
        _customers = customers;
      });
    } catch (e) {
      debugPrint('Customer loading error: $e');

      if (!mounted) return;

      setState(() {
        _error = tr('Unable to load customers. Please try again.');
      });
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  // CUSTOMER SEARCH AND FILTER

  List<CustomerModel> get filteredCustomers {
    final query = _search.trim().toLowerCase();

    return _customers.where((customer) {
      final matchesSearch =
          customer.name.toLowerCase().contains(query) ||
          customer.phone.contains(query) ||
          customer.area.toLowerCase().contains(query);

      final matchesFilter = _filter == 'all' || customer.status == _filter;

      return matchesSearch && matchesFilter;
    }).toList();
  }

  // CUSTOMER INITIALS

  String initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));

    if (name.trim().isEmpty) return '?';

    return parts.take(2).map((part) => part[0].toUpperCase()).join();
  }

  // CUSTOMER PROFILE

  void showCustomerProfile(CustomerModel customer) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) {
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  customer.name,
                  style: const TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.navy,
                  ),
                ),

                const SizedBox(height: 8),

                const SizedBox(height: 24),

                profileRow('Mobile Number', customer.phoneLabel),

                profileRow('Address', customer.address),

                profileRow('Area', customer.area),

                profileRow('Milk Type', customer.productId),

                profileRow('Daily Quantity', customer.quantityLabel),

                profileRow('Milk Rate', customer.rateLabel),

                profileRow(
                  'Estimated Daily Amount',
                  customer.ratePaise > 0 && customer.dailyQuantityMl > 0
                      ? '₹${customer.dailyAmount.toStringAsFixed(2)}'
                      : 'Not available',
                ),

                profileRow('Delivery Staff ID', customer.milkmanId),

                profileRow('Start Date', customer.deliveryStartDate),

                profileRow('Status', customer.status),

                const SizedBox(height: 16),

                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(tr('Close')),
                  ),
                ),

                // Only on the owner's explicit choice: an import
                // duplicate is archived, never deleted or merged.
                if (customer.isIncomplete) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.archive_outlined),
                      label: Text(tr('Archive as duplicate')),
                      onPressed: () => archiveDuplicate(context, customer),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> archiveDuplicate(
    BuildContext sheetContext,
    CustomerModel customer,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Archive as duplicate?')),
        content: Text(
          '"${customer.name}" (${customer.phoneLabel}) will no longer be '
          'billed, put on routes or matched by Excel imports. Nothing is '
          'deleted: its saved deliveries stay. Only archive it if the same '
          'person is saved as another customer.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Archive')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final done = await _service.archiveIncomplete(customer.id);
    if (!mounted) return;
    if (sheetContext.mounted) Navigator.pop(sheetContext);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          done
              ? tr('Customer archived')
              : tr('Only an incomplete customer can be archived'),
        ),
      ),
    );
    await loadCustomers();
  }

  Widget profileRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(color: AppTheme.secondaryText),
            ),
          ),

          const SizedBox(width: 12),

          Expanded(
            child: Text(
              value.isEmpty ? 'Not available' : value,
              textAlign: TextAlign.end,
              style: const TextStyle(
                color: AppTheme.navy,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  // MAIN SCREEN

  @override
  Widget build(BuildContext context) {
    final customers = filteredCustomers;

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _loading
            ? null
            : () async {
                final result = await Navigator.push<bool>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const CustomerRegistrationScreen(),
                  ),
                );

                if (result == true && mounted) {
                  await loadCustomers();
                }
              },
        icon: const Icon(Icons.person_add),
        label: Text(tr('Add Customer')),
      ),
      backgroundColor: AppTheme.background,

      appBar: AppBar(
        title: Text(
          tr('Customers'),
          style: TextStyle(fontWeight: FontWeight.w800),
        ),

        actions: [
          IconButton(
            tooltip: tr('Refresh customers'),
            onPressed: _loading ? null : loadCustomers,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),

      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? buildError()
            : RefreshIndicator(
                onRefresh: loadCustomers,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(16),
                  children: [
                    buildSummary(),

                    const SizedBox(height: 20),

                    buildSearch(),

                    const SizedBox(height: 14),

                    buildFilters(),

                    const SizedBox(height: 20),

                    Text(
                      '${customers.length} customers found',
                      style: const TextStyle(
                        color: AppTheme.secondaryText,
                        fontWeight: FontWeight.w500,
                      ),
                    ),

                    const SizedBox(height: 12),

                    if (customers.isEmpty) buildEmptyState(),

                    ...customers.map(buildCustomerCard),
                  ],
                ),
              ),
      ),
    );
  }

  // CUSTOMER SUMMARY

  Widget buildSummary() {
    final active = _customers.where((c) => c.isActive).length;

    return Container(
      padding: const EdgeInsets.all(24),

      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF102A43), Color(0xFF155EEF)],
        ),
        borderRadius: BorderRadius.circular(24),
      ),

      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('Total Customers'),
                  style: TextStyle(color: Color(0xFFDBEAFE)),
                ),

                const SizedBox(height: 8),

                Text(
                  '${_customers.where((c) => !c.isArchived).length}',
                  style: const TextStyle(
                    fontSize: 38,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),

                Text(
                  '$active active customers',
                  style: const TextStyle(color: Color(0xFFDBEAFE)),
                ),
              ],
            ),
          ),

          const Icon(Icons.groups_rounded, color: Colors.white, size: 60),
        ],
      ),
    );
  }

  // SEARCH FIELD

  Widget buildSearch() {
    return TextField(
      controller: _searchController,

      onChanged: (value) {
        setState(() {
          _search = value;
        });
      },

      decoration: InputDecoration(
        hintText: tr('Search name, mobile or area'),

        prefixIcon: const Icon(Icons.search),

        suffixIcon: _search.isEmpty
            ? null
            : IconButton(
                icon: const Icon(Icons.close),
                onPressed: () {
                  _searchController.clear();

                  setState(() {
                    _search = '';
                  });
                },
              ),
      ),
    );
  }

  // FILTER BUTTONS

  Widget buildFilters() {
    return Wrap(
      spacing: 10,
      runSpacing: 8,
      children: [
        buildFilterChip('All', 'all'),
        buildFilterChip('Active', 'active'),
        buildFilterChip('Inactive', 'inactive'),
      ],
    );
  }

  Widget buildFilterChip(String label, String value) {
    return ChoiceChip(
      label: Text(label),

      selected: _filter == value,

      onSelected: (_) {
        setState(() {
          _filter = value;
        });
      },
    );
  }

  // CUSTOMER CARD

  Widget buildCustomerCard(CustomerModel customer) {
    final statusColor = customer.isActive
        ? AppTheme.success
        : AppTheme.secondaryText;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),

      child: InkWell(
        borderRadius: BorderRadius.circular(16),

        onTap: () => showCustomerProfile(customer),

        child: Padding(
          padding: const EdgeInsets.all(16),

          child: Column(
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 24,

                    backgroundColor: const Color(0xFFDBEAFE),

                    child: Text(
                      initials(customer.name),

                      style: const TextStyle(
                        color: AppTheme.primary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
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
                            fontWeight: FontWeight.w700,
                            color: AppTheme.navy,
                          ),
                        ),

                        const SizedBox(height: 5),

                        Text(
                          customer.area.isEmpty
                              ? customer.phoneLabel
                              : '${customer.phoneLabel} · ${customer.area}',

                          style: const TextStyle(
                            color: AppTheme.secondaryText,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),

                  if (customer.isActive)
                    IconButton(
                      key: Key('customerLogin-${customer.id}'),
                      tooltip: tr('Customer login'),
                      icon: const Icon(
                        Icons.alternate_email,
                        color: AppTheme.primary,
                      ),
                      onPressed: () => _customerLogin(customer),
                    ),
                  IconButton(
                    tooltip: tr('Edit Customer'),
                    icon: const Icon(
                      Icons.edit_outlined,
                      color: AppTheme.primary,
                    ),
                    onPressed: () async {
                      final result = await Navigator.push<bool>(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              EditCustomerScreen(customer: customer),
                        ),
                      );

                      if (result == true && mounted) {
                        await loadCustomers();
                      }
                    },
                  ),
                ],
              ),

              const Divider(height: 26),

              Row(
                children: [
                  const Icon(
                    Icons.water_drop_outlined,
                    color: AppTheme.primary,
                    size: 18,
                  ),

                  const SizedBox(width: 6),

                  Text(customer.quantityLabel),

                  const Spacer(),

                  Text(
                    customer.rateLabel,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: customer.ratePaise > 0
                          ? null
                          : AppTheme.secondaryText,
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 12),

              Row(
                children: [
                  Icon(Icons.circle, size: 9, color: statusColor),

                  const SizedBox(width: 6),

                  Text(
                    customer.status,
                    style: TextStyle(
                      color: statusColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),

                  const Spacer(),

                  Text(
                    customer.productId,
                    style: const TextStyle(color: AppTheme.secondaryText),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // EMPTY STATE

  Widget buildEmptyState() {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 48),

      child: Column(
        children: [
          Icon(
            Icons.person_search_outlined,
            size: 64,
            color: AppTheme.secondaryText,
          ),

          SizedBox(height: 14),

          Text(tr('No customers found')),
        ],
      ),
    );
  }

  // ERROR STATE

  Widget buildError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),

        child: Column(
          mainAxisSize: MainAxisSize.min,

          children: [
            const Icon(Icons.cloud_off_outlined, size: 64),

            const SizedBox(height: 16),

            Text(_error!, textAlign: TextAlign.center),

            const SizedBox(height: 20),

            FilledButton(
              onPressed: loadCustomers,
              child: Text(tr('Try Again')),
            ),
          ],
        ),
      ),
    );
  }
}
