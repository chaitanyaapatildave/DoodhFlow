import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../customers/models/customer_model.dart';
import '../models/extra_order_model.dart';
import '../services/extra_order_service.dart';
import '../../../core/l10n/app_language.dart';

class ManageExtraOrdersScreen extends StatefulWidget {
  final CustomerModel customer;

  const ManageExtraOrdersScreen({super.key, required this.customer});

  @override
  State<ManageExtraOrdersScreen> createState() =>
      _ManageExtraOrdersScreenState();
}

class _ManageExtraOrdersScreenState extends State<ManageExtraOrdersScreen> {
  final ExtraOrderService _service = ExtraOrderService();

  List<ExtraOrderModel> _orders = [];

  Map<String, String> _productNames = {};

  bool _loading = true;
  bool _saving = false;

  String? _error;
  String _filter = 'all';

  @override
  void initState() {
    super.initState();
    loadOrders();
  }

  Future<void> loadOrders() async {
    if (!mounted) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final orders = await _service.getCustomerOrders(widget.customer.id);

      final products = await _service.getProducts();

      if (!mounted) return;

      setState(() {
        _orders = orders;

        _productNames = {
          for (final product in products)
            product['id'].toString(): product['name']?.toString() ?? tr('Product'),
        };
      });
    } catch (e) {
      debugPrint('Order loading error: $e');

      if (mounted) {
        setState(() {
          _error = tr('Unable to load extra orders.');
        });
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  int countStatus(String status) {
    return _orders.where((order) => order.status == status).length;
  }

  List<ExtraOrderModel> get filteredOrders {
    if (_filter == 'all') return _orders;

    return _orders.where((order) => order.status == _filter).toList();
  }

  double get completedAmount {
    return _orders.fold<int>(
          0,
          (total, order) => total + order.billableAmountPaise,
        ) /
        100;
  }

  Color statusColor(String status) {
    switch (status) {
      case 'completed':
        return AppTheme.success;
      case 'cancelled':
        return AppTheme.error;
      default:
        return const Color(0xFFEA580C);
    }
  }

  bool canComplete(ExtraOrderModel order) {
    final today = ExtraOrderService.formatDate(DateTime.now());

    return order.isPending && order.deliveryDate.compareTo(today) <= 0;
  }

  String quantityLabel(ExtraOrderModel order) {
    if (order.unit == 'L' || order.quantityMl > 0) {
      return '${order.quantityLitres} L';
    }

    if (order.unit == 'kg') {
      return '${order.quantityKg} kg';
    }

    // Preserve compatibility with older demo orders.
    return '${order.quantityGrams} g (legacy)';
  }

  Future<void> changeStatus(ExtraOrderModel order, String status) async {
    if (_saving || _loading || !order.isPending) {
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(
            status == 'completed' ? tr('Complete Order?') : tr('Cancel Order?'),
          ),
          content: Text(
            status == 'completed'
                ? tr('Confirm that the product was delivered.')
                : tr('This order will not be included in billing.'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(tr('Back')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(tr('Confirm')),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;

    setState(() => _saving = true);

    try {
      await _service.updateOrderStatus(orderId: order.id, newStatus: status);

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Order $status successfully.'),
          backgroundColor: AppTheme.success,
        ),
      );

      await loadOrders();
    } catch (e) {
      debugPrint('Order status error: $e');

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e is StateError ? e.message.toString() : tr('Unable to update order.'),
          ),
          backgroundColor: AppTheme.error,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        backgroundColor: AppTheme.background,
        appBar: AppBar(
          title: Text(tr('Manage Extra Orders')),
          actions: [
            IconButton(
              onPressed: _loading || _saving ? null : loadOrders,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: SafeArea(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
              ? Center(
                  child: FilledButton(
                    onPressed: loadOrders,
                    child: Text('$_error Retry'),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: () async {
                    if (!_saving) await loadOrders();
                  },
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(16),
                    children: [
                      Text(
                        widget.customer.name,
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.navy,
                        ),
                      ),

                      const SizedBox(height: 16),

                      buildSummary(),

                      const SizedBox(height: 20),

                      Wrap(
                        spacing: 8,
                        children: [
                          filterChip(tr('All'), 'all'),
                          filterChip(tr('Pending'), 'pending'),
                          filterChip(tr('Completed'), 'completed'),
                          filterChip(tr('Cancelled'), 'cancelled'),
                        ],
                      ),

                      const SizedBox(height: 16),

                      if (filteredOrders.isEmpty)
                        Padding(
                          padding: EdgeInsets.all(32),
                          child: Center(child: Text(tr('No orders found.'))),
                        ),

                      ...filteredOrders.map(buildOrderCard),
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  Widget filterChip(String label, String value) {
    return ChoiceChip(
      label: Text(label),
      selected: _filter == value,
      onSelected: _saving
          ? null
          : (_) {
              setState(() => _filter = value);
            },
    );
  }

  Widget buildSummary() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppTheme.navy,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              summaryItem('Pending', countStatus('pending')),
              summaryItem('Completed', countStatus('completed')),
              summaryItem('Cancelled', countStatus('cancelled')),
            ],
          ),

          const Divider(color: Colors.white24, height: 32),

          Text(tr('Completed Order Value - All Time'),
            style: TextStyle(color: Colors.white70),
          ),

          const SizedBox(height: 8),

          Text(
            '\u20B9${completedAmount.toStringAsFixed(2)}',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 27,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  Widget summaryItem(String label, int count) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$count',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 23,
              fontWeight: FontWeight.bold,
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

  Widget buildOrderCard(ExtraOrderModel order) {
    final color = statusColor(order.status);

    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.shopping_bag_outlined,
                  color: AppTheme.primary,
                  size: 28,
                ),

                const SizedBox(width: 12),

                Expanded(
                  child: Text(
                    _productNames[order.productId] ?? order.productId,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.navy,
                    ),
                  ),
                ),

                Text(
                  order.status.toUpperCase(),
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
              ],
            ),

            const Divider(height: 28),

            Text('Delivery Date: ${order.deliveryDate}'),

            const SizedBox(height: 10),

            Text('Quantity: ${quantityLabel(order)}'),

            const SizedBox(height: 10),

            Text(
              'Total: \u20B9${order.totalAmount.toStringAsFixed(2)}',
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
            ),

            if (order.isPending) ...[
              const SizedBox(height: 18),

              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _saving || !canComplete(order)
                      ? null
                      : () => changeStatus(order, 'completed'),
                  icon: const Icon(Icons.check_circle_outline),
                  label: Text(tr('Mark Completed')),
                ),
              ),

              if (!canComplete(order))
                Text(tr('Completion available on delivery date.'),
                  style: TextStyle(fontSize: 12, color: AppTheme.secondaryText),
                ),

              const SizedBox(height: 8),

              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _saving
                      ? null
                      : () => changeStatus(order, 'cancelled'),
                  icon: const Icon(
                    Icons.cancel_outlined,
                    color: AppTheme.error,
                  ),
                  label: Text(tr('Cancel Order'),
                    style: TextStyle(color: AppTheme.error),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
