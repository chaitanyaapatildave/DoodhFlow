import 'package:flutter/material.dart';
import '../../customers/screens/customer_list_screen.dart';
import '../../../app/theme/app_theme.dart';
import '../models/dashboard_summary.dart';
import '../services/owner_dashboard_service.dart';
import '../widgets/dashboard_stat_card.dart';
import '../../deliveries/screens/daily_delivery_screen.dart';
import '../../billing/screens/monthly_billing_dashboard_screen.dart';
import '../../management/screens/milkmen_screen.dart';
import '../../management/screens/products_screen.dart';
import '../../reports/screens/reports_screen.dart';
import '../../requests/screens/owner_customer_requests_hub.dart';
import '../../routes/screens/route_order_screen.dart';
import '../../settings/screens/business_settings_screen.dart';
import '../../../core/l10n/app_language.dart';
import '../../../core/session/session_profile.dart';
import '../../auth/screens/change_password_screen.dart';
import '../../auth/services/auth_service.dart';

class OwnerDashboardScreen extends StatefulWidget {
  final String userName;
  final Future<void> Function() onLogout;

  const OwnerDashboardScreen({
    super.key,
    required this.userName,
    required this.onLogout,
  });

  @override
  State<OwnerDashboardScreen> createState() => _OwnerDashboardScreenState();
}

class _OwnerDashboardScreenState extends State<OwnerDashboardScreen> {
  final OwnerDashboardService _service = OwnerDashboardService();

  DashboardSummary? _summary;

  bool _loading = true;
  bool _loggingOut = false;

  String? _error;

  @override
  void initState() {
    super.initState();
    loadDashboard();
  }

  // LOAD ACTUAL FIREBASE DATA

  Future<void> loadDashboard() async {
    if (!mounted) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final summary = await _service.getDashboardSummary();

      if (!mounted) return;

      setState(() {
        _summary = summary;
      });
    } catch (e) {
      debugPrint('Dashboard error: $e');

      if (!mounted) return;

      setState(() {
        _error = tr('Unable to load dashboard. Please try again.');
      });
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  // OPEN A SCREEN, THEN REFRESH TOTALS

  Future<void> openAndRefresh(Widget screen) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));

    // Totals change after invoices, payments or staff changes.
    if (mounted) loadDashboard();
  }

  Future<void> openBilling() =>
      openAndRefresh(const MonthlyBillingDashboardScreen());

  // LOGOUT

  Future<void> logout() async {
    if (_loggingOut) return;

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

    if (confirmed != true || !mounted) return;

    setState(() {
      _loggingOut = true;
    });

    try {
      await widget.onLogout();
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Unable to logout. Try again.'))),
      );
    } finally {
      if (mounted) {
        setState(() {
          _loggingOut = false;
        });
      }
    }
  }

  // MONEY FORMAT

  String money(double amount) {
    return '₹${amount.toStringAsFixed(2)}';
  }

  // MAIN UI

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,

      appBar: AppBar(
        title: Row(
          children: [
            Icon(Icons.water_drop_rounded, color: AppTheme.primary),
            SizedBox(width: 8),
            Text(tr('DoodhFlow'), style: TextStyle(fontWeight: FontWeight.w800)),
          ],
        ),
        actions: [
          ProfileButton(
            onChangePassword: _loggingOut
                ? null
                : () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ChangePasswordScreen(
                          changePassword: AuthService().changePassword,
                        ),
                      ),
                    ),
            onLogout: _loggingOut ? null : logout,
          ),
          IconButton(
            tooltip: tr('Refresh dashboard'),
            onPressed: _loading || _loggingOut ? null : loadDashboard,
            icon: const Icon(Icons.refresh_rounded),
          ),
          const LanguageButton(),
        ],
      ),

      body: SafeArea(child: buildBody()),
    );
  }

  // LOADING AND ERROR HANDLING

  Widget buildBody() {
    if (_loading && _summary == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 20),
            Text(tr('Loading your business data...')),
          ],
        ),
      );
    }

    if (_error != null && _summary == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.cloud_off_rounded,
                size: 64,
                color: AppTheme.secondaryText,
              ),
              const SizedBox(height: 18),
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: loadDashboard,
                icon: const Icon(Icons.refresh),
                label: Text(tr('Try Again')),
              ),
            ],
          ),
        ),
      );
    }

    final summary = _summary;

    if (summary == null) {
      return Center(child: Text(tr('No dashboard data available.')));
    }

    return RefreshIndicator(
      onRefresh: () async {
        if (!_loading) {
          await loadDashboard();
        }
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          if (_loading) const LinearProgressIndicator(),

          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(tr('Refresh failed. Showing previously loaded data.'),
                style: const TextStyle(color: AppTheme.error),
              ),
            ),

          buildWelcomeCard(summary),

          const SizedBox(height: 24),

          Text(tr('Business Overview'),
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: AppTheme.navy,
            ),
          ),

          const SizedBox(height: 6),

          Text(tr('All available records'),
            style: TextStyle(color: AppTheme.secondaryText),
          ),

          const SizedBox(height: 14),

          buildStatistics(summary),

          const SizedBox(height: 24),

          Text(tr('Financial Overview'),
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: AppTheme.navy,
            ),
          ),

          const SizedBox(height: 14),

          buildFinancialCard(summary),

          const SizedBox(height: 12),

          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: openBilling,
              icon: const Icon(Icons.receipt_long_outlined),
              label: Text(tr('Billing & Payments')),
            ),
          ),

          const SizedBox(height: 10),

          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => openAndRefresh(const ProductsScreen()),
              icon: const Icon(Icons.local_offer_outlined),
              label: Text(tr('Products & Rates')),
            ),
          ),

          const SizedBox(height: 10),

          // Customer requests and new-customer approvals, on one page.
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: const Key('openCustomerRequests'),
              onPressed: () =>
                  openAndRefresh(const OwnerCustomerRequestsHub()),
              icon: const Icon(Icons.inbox_outlined),
              label: Text(tr('Customer Requests')),
            ),
          ),

          const SizedBox(height: 10),

          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => openAndRefresh(const ReportsScreen()),
                  icon: const Icon(Icons.bar_chart),
                  label: Text(tr('Reports')),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => openAndRefresh(const RouteOrderScreen()),
                  icon: const Icon(Icons.route_outlined),
                  label: Text(tr('Delivery Routes')),
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),

          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => openAndRefresh(const BusinessSettingsScreen()),
              icon: const Icon(Icons.settings_outlined),
              label: Text(tr('Business Settings')),
            ),
          ),

          const SizedBox(height: 20),

          buildMilkCard(summary),

          const SizedBox(height: 24),

          Center(
            child: Text(tr('Powered by TechMitraCraft'),
              style: TextStyle(fontSize: 12, color: AppTheme.secondaryText),
            ),
          ),
        ],
      ),
    );
  }

  // WELCOME CARD

  Widget buildWelcomeCard(DashboardSummary summary) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF102A43), Color(0xFF155EEF)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr('Welcome, {name}', {'name': widget.userName}),
            style: const TextStyle(color: Color(0xFFDBEAFE), fontSize: 14),
          ),
          const SizedBox(height: 10),
          Text(
            summary.businessName,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 25,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Icon(
                Icons.admin_panel_settings_outlined,
                color: Colors.white,
                size: 20,
              ),
              SizedBox(width: 8),
              Text(tr('Owner Dashboard'), style: TextStyle(color: Colors.white)),
            ],
          ),
        ],
      ),
    );
  }

  // STATISTICS GRID

  Widget buildStatistics(DashboardSummary summary) {
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisSpacing: 12,
      mainAxisSpacing: 12,
      childAspectRatio: 1.05,
      children: [
        GestureDetector(
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const CustomerListScreen()),
            );
          },
          child: DashboardStatCard(
            title: tr('Total Customers'),
            value: '${summary.totalCustomers}',
            icon: Icons.people_alt_outlined,
            color: AppTheme.primary,
          ),
        ),
        GestureDetector(
          onTap: () => openAndRefresh(const MilkmenScreen()),
          child: DashboardStatCard(
            title: tr('Delivery Staff'),
            value: '${summary.totalMilkmen}',
            icon: Icons.delivery_dining_rounded,
            color: const Color(0xFF7C3AED),
          ),
        ),
        GestureDetector(
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const DailyDeliveryScreen()),
            );
          },
          child: DashboardStatCard(
            title: tr('Delivery Records'),
            value: '${summary.totalDeliveries}',
            icon: Icons.local_shipping_outlined,
            color: const Color(0xFF0891B2),
          ),
        ),
        GestureDetector(
          onTap: openBilling,
          child: DashboardStatCard(
            title: tr('Total Invoices'),
            value: '${summary.totalInvoices}',
            icon: Icons.receipt_long_outlined,
            color: const Color(0xFFEA580C),
          ),
        ),
      ],
    );
  }

  // FINANCIAL OVERVIEW

  Widget buildFinancialCard(DashboardSummary summary) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        children: [
          financialRow(
            'Total Billed',
            money(summary.totalBilled),
            Icons.account_balance_wallet_outlined,
            AppTheme.primary,
          ),
          const Divider(height: 30),
          financialRow(
            'Received Payments',
            money(summary.totalPaid),
            Icons.check_circle_outline,
            AppTheme.success,
          ),
          const Divider(height: 30),
          financialRow(
            'Outstanding Amount',
            money(summary.outstanding),
            Icons.schedule_rounded,
            const Color(0xFFEA580C),
          ),
        ],
      ),
    );
  }

  Widget financialRow(String title, String amount, IconData icon, Color color) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(icon, color: color),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 13,
                  color: AppTheme.secondaryText,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                amount,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // MILK DELIVERY CARD

  Widget buildMilkCard(DashboardSummary summary) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFFEFF6FF),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.water_drop_rounded,
            size: 42,
            color: AppTheme.primary,
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr('Total Milk Delivered'),
                  style: TextStyle(color: AppTheme.secondaryText),
                ),
                const SizedBox(height: 8),
                Text(
                  '${summary.totalMilkLitres.toStringAsFixed(2)} L',
                  style: const TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.navy,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
