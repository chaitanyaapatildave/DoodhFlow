import '../../holidays/services/holiday_service.dart';
import 'delivery_calendar_screen.dart';
import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../customers/models/customer_model.dart';
import '../models/delivery_model.dart';
import '../services/delivery_service.dart';
import '../../../core/l10n/app_language.dart';

class DailyDeliveryScreen extends StatefulWidget {
  const DailyDeliveryScreen({super.key});

  @override
  State<DailyDeliveryScreen> createState() => _DailyDeliveryScreenState();
}

class _DailyDeliveryScreenState extends State<DailyDeliveryScreen> {
  final DeliveryService _service = DeliveryService();

  final HolidayService _holidayService = HolidayService();

  Set<String> _holidayCustomerIds = {};

  DateTime _selectedDate = DateTime.now();

  List<CustomerModel> _customers = [];
  Map<String, DeliveryModel> _deliveries = {};

  bool _loading = true;
  String? _error;

  String _search = '';
  String _filter = 'all';

  @override
  void initState() {
    super.initState();
    loadDeliveries();
  }

  // LOAD FIREBASE DATA

  Future<void> loadDeliveries() async {
    if (!mounted) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final customers = await _service.getScheduledCustomers(_selectedDate);

      final deliveries = await _service.getDailyDeliveries(_selectedDate);

      final holidays = await _holidayService.getDailyHolidays(_selectedDate);

      if (!mounted) return;

      setState(() {
        _customers = customers;

        _holidayCustomerIds = holidays
            .map((holiday) => holiday.customerId)
            .toSet();

        _deliveries = {
          for (final delivery in deliveries) delivery.customerId: delivery,
        };
      });
    } catch (e) {
      debugPrint('Delivery loading error: $e');

      if (mounted) {
        setState(() {
          _error = tr('Unable to load delivery records.');
        });
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> markCustomerDelivered(CustomerModel customer) async {
    if (_loading || _deliveries.containsKey(customer.id)) {
      return;
    }

    setState(() => _loading = true);

    try {
      await _service.markDelivered(
        customerId: customer.id,
        date: _selectedDate,
      );

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${customer.name}: Delivery saved successfully'),
          backgroundColor: AppTheme.success,
        ),
      );

      await loadDeliveries();
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e is StateError ? e.message.toString() : tr('Unable to save delivery.'),
          ),
          backgroundColor: AppTheme.error,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> showDeliveryCorrection(CustomerModel customer) async {
    if (_loading) return;

    final delivery = _deliveries[customer.id];

    if (delivery == null) return;

    if (DeliveryService.formatDate(_selectedDate) !=
        DeliveryService.formatDate(DateTime.now())) {
      return;
    }

    final controller = TextEditingController(
      text:
          (delivery.isPending
                  ? delivery.scheduledLitres
                  : delivery.deliveredLitres)
              .toString(),
    );

    final formKey = GlobalKey<FormState>();

    final quantity = await showDialog<int>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(tr('Manage Delivery')),
          content: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(customer.name),

                const SizedBox(height: 16),

                TextFormField(
                  controller: controller,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: tr('Delivered Milk Quantity'),
                    suffixText: tr('L'),
                  ),
                  validator: (value) {
                    final qty = double.tryParse(value ?? '');

                    if (qty == null ||
                        !qty.isFinite ||
                        qty < 0.001 ||
                        qty > 100) {
                      return tr('Enter valid quantity');
                    }

                    return null;
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(tr('Cancel')),
            ),

            if (delivery.isDelivered)
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, 0),
                child: Text(tr('Undo Delivery'),
                  style: TextStyle(color: Colors.red),
                ),
              ),

            FilledButton(
              onPressed: () {
                if (!formKey.currentState!.validate()) {
                  return;
                }

                final ml = (double.parse(controller.text) * 1000).round();

                Navigator.pop(dialogContext, ml);
              },
              child: Text(tr('Update')),
            ),
          ],
        );
      },
    );

    // Dialog is still animating closed; dispose afterwards.
    Future.delayed(const Duration(milliseconds: 500), controller.dispose);

    if (quantity == null || !mounted) return;

    setState(() => _loading = true);

    try {
      await _service.correctDelivery(
        customerId: customer.id,
        date: _selectedDate,
        quantityMl: quantity,
      );

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            quantity == 0
                ? tr('Delivery successfully undone')
                : tr('Delivery updated successfully'),
          ),
        ),
      );

      await loadDeliveries();
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e is StateError
                ? e.message.toString()
                : tr('Unable to update delivery'),
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  // DATE SELECTION

  Future<void> selectDate() async {
    if (_loading) return;

    final date = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );

    if (date == null || !mounted) return;

    setState(() {
      _selectedDate = date;
    });

    await loadDeliveries();
  }

  Future<void> changeDate(int days) async {
    if (_loading) return;

    final date = DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day + days,
    );

    if (date.isBefore(DateTime(2020)) || date.isAfter(DateTime(2100))) {
      return;
    }

    setState(() {
      _selectedDate = date;
    });

    await loadDeliveries();
  }

  // CUSTOMER DELIVERY STATUS

  String getStatus(CustomerModel customer) {
    final delivery = _deliveries[customer.id];

    if (delivery?.isDelivered == true) {
      return 'delivered';
    }

    if (_holidayCustomerIds.contains(customer.id)) {
      return 'holiday';
    }

    return delivery?.status ?? 'pending';
  }

  int get deliveredCount =>
      _customers.where((c) => getStatus(c) == 'delivered').length;

  int get pendingCount =>
      _customers.where((c) => getStatus(c) == 'pending').length;

  int get holidayCount =>
      _customers.where((c) => getStatus(c) == 'holiday').length;

  int get missedCount =>
      _customers.where((c) => getStatus(c) == 'missed').length;

  double get progress {
    if (_customers.isEmpty) return 0;

    return deliveredCount / _customers.length;
  }

  // SEARCH AND FILTER

  List<CustomerModel> get filteredCustomers {
    final query = _search.trim().toLowerCase();

    return _customers.where((customer) {
      final matchesSearch =
          customer.name.toLowerCase().contains(query) ||
          customer.area.toLowerCase().contains(query) ||
          customer.phone.contains(query);

      final matchesFilter = _filter == 'all' || getStatus(customer) == _filter;

      return matchesSearch && matchesFilter;
    }).toList();
  }

  Color statusColor(String status) {
    switch (status) {
      case 'delivered':
        return AppTheme.success;

      case 'holiday':
        return const Color(0xFFD97706);

      case 'missed':
        return AppTheme.error;

      case 'pending':
        return const Color(0xFFEA580C);

      default:
        return AppTheme.secondaryText;
    }
  }

  IconData statusIcon(String status) {
    switch (status) {
      case 'delivered':
        return Icons.check_circle;

      case 'holiday':
        return Icons.event_busy_outlined;

      case 'missed':
        return Icons.cancel_outlined;

      case 'pending':
        return Icons.radio_button_unchecked;

      default:
        return Icons.help_outline;
    }
  }

  // MAIN SCREEN

  @override
  Widget build(BuildContext context) {
    final customers = filteredCustomers;

    return Scaffold(
      backgroundColor: AppTheme.background,

      appBar: AppBar(
        title: Text(tr('Daily Delivery'),
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          IconButton(
            tooltip: tr('Refresh deliveries'),
            onPressed: _loading ? null : loadDeliveries,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),

      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              child: buildDateSelector(),
            ),

            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                  ? buildError()
                  : RefreshIndicator(
                      onRefresh: loadDeliveries,
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),

                        padding: const EdgeInsets.all(16),

                        children: [
                          buildSummary(),

                          const SizedBox(height: 20),

                          TextField(
                            onChanged: (value) {
                              setState(() {
                                _search = value;
                              });
                            },

                            decoration: InputDecoration(
                              hintText: tr('Search customers...'),
                              prefixIcon: Icon(Icons.search),
                            ),
                          ),

                          const SizedBox(height: 14),

                          buildFilters(),

                          const SizedBox(height: 18),

                          Text(
                            '${customers.length} customers',
                            style: const TextStyle(
                              color: AppTheme.secondaryText,
                            ),
                          ),

                          const SizedBox(height: 12),

                          if (customers.isEmpty) buildEmptyState(),

                          ...customers.map(buildCustomerCard),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  // DATE SELECTOR

  Widget buildDateSelector() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Row(
          children: [
            IconButton(
              onPressed: _loading ? null : () => changeDate(-1),
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: TextButton.icon(
                onPressed: _loading ? null : selectDate,
                icon: const Icon(Icons.calendar_month_outlined),
                label: Text(DeliveryService.formatDate(_selectedDate)),
              ),
            ),
            IconButton(
              onPressed: _loading ? null : () => changeDate(1),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
      ),
    );
  }

  // DELIVERY SUMMARY

  Widget buildSummary() {
    return Container(
      padding: const EdgeInsets.all(22),

      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF102A43), Color(0xFF155EEF)],
        ),
        borderRadius: BorderRadius.circular(24),
      ),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          Text(tr('Delivery Overview'),
            style: TextStyle(color: Colors.white70, fontSize: 14),
          ),

          const SizedBox(height: 10),

          Text(
            DeliveryService.formatDate(_selectedDate),
            style: const TextStyle(
              fontSize: 25,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),

          const SizedBox(height: 24),

          Row(
            children: [
              summaryItem('Customers', _customers.length),
              summaryItem('Delivered', deliveredCount),
              summaryItem('Pending', pendingCount),
            ],
          ),

          const SizedBox(height: 20),

          Row(
            children: [
              summaryItem('Holiday', holidayCount),
              summaryItem('Missed', missedCount),
            ],
          ),

          const SizedBox(height: 24),

          LinearProgressIndicator(
            value: progress,
            minHeight: 8,
            borderRadius: BorderRadius.circular(10),
            backgroundColor: Colors.white24,
            color: const Color(0xFF86EFAC),
          ),

          const SizedBox(height: 10),

          Text(
            '${(progress * 100).toStringAsFixed(0)}% delivered',
            style: const TextStyle(color: Colors.white),
          ),
        ],
      ),
    );
  }

  Widget summaryItem(String label, int value) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          Text(
            '$value',
            style: const TextStyle(
              fontSize: 25,
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),

          Text(
            label,
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
        ],
      ),
    );
  }

  // FILTER CHIPS

  Widget buildFilters() {
    return Wrap(
      spacing: 8,
      runSpacing: 8,

      children: [
        filterChip(tr('All'), 'all'),
        filterChip(tr('Delivered'), 'delivered'),
        filterChip(tr('Pending'), 'pending'),
        filterChip(tr('Holiday'), 'holiday'),
        filterChip(tr('Missed'), 'missed'),
      ],
    );
  }

  Widget filterChip(String label, String value) {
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

  // CUSTOMER DELIVERY CARD

  Widget buildCustomerCard(CustomerModel customer) {
    final delivery = _deliveries[customer.id];
    final status = getStatus(customer);
    final color = statusColor(status);

    final scheduled = delivery?.scheduledLitres ?? customer.dailyLitres;

    final delivered = delivery?.deliveredLitres ?? 0;

    final rate = delivery?.rate ?? customer.rate;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),

      child: Padding(
        padding: const EdgeInsets.all(16),

        child: Column(
          children: [
            Row(
              children: [
                const CircleAvatar(
                  radius: 24,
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
                          fontWeight: FontWeight.w700,
                          color: AppTheme.navy,
                        ),
                      ),

                      const SizedBox(height: 5),

                      Text(
                        customer.area,
                        style: const TextStyle(color: AppTheme.secondaryText),
                      ),
                    ],
                  ),
                ),

                IconButton(
                  tooltip: status == 'delivered'
                      ? tr('Manage delivery')
                      : tr('Mark as delivered'),

                  onPressed:
                      _loading ||
                          DeliveryService.formatDate(_selectedDate) !=
                              DeliveryService.formatDate(DateTime.now())
                      ? null
                      : delivery == null && status == 'pending'
                      ? () => markCustomerDelivered(customer)
                      : status == 'delivered' || status == 'pending'
                      ? () => showDeliveryCorrection(customer)
                      : null,

                  icon: Icon(statusIcon(status), color: color, size: 30),
                ),
              ],
            ),

            const Divider(height: 28),

            if (status == 'holiday')
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.lock_outline,
                      color: Color(0xFFD97706),
                      size: 18,
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(tr('Delivery blocked - Approved Holiday'),
                        style: TextStyle(
                          color: Color(0xFF92400E),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          DeliveryCalendarScreen(customer: customer),
                    ),
                  );
                },
                icon: const Icon(Icons.calendar_month_outlined),
                label: Text(tr('View Monthly Calendar')),
              ),
            ),

            Row(
              children: [
                Expanded(child: Text('Scheduled: $scheduled L')),

                Text(
                  '₹${rate.toStringAsFixed(2)}/L',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ],
            ),

            const SizedBox(height: 10),

            Row(
              children: [
                Expanded(child: Text('Delivered: $delivered L')),

                Text(
                  status.toUpperCase(),
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ],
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
            Icons.local_shipping_outlined,
            size: 64,
            color: AppTheme.secondaryText,
          ),

          SizedBox(height: 16),

          Text(tr('No scheduled customers found')),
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
              onPressed: loadDeliveries,
              child: Text(tr('Try Again')),
            ),
          ],
        ),
      ),
    );
  }
}
