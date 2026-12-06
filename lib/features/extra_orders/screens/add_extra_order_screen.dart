import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../customers/models/customer_model.dart';
import '../services/extra_order_service.dart';
import '../../../core/l10n/app_language.dart';

class AddExtraOrderScreen extends StatefulWidget {
  final CustomerModel customer;

  const AddExtraOrderScreen({super.key, required this.customer});

  @override
  State<AddExtraOrderScreen> createState() => _AddExtraOrderScreenState();
}

class _AddExtraOrderScreenState extends State<AddExtraOrderScreen> {
  final ExtraOrderService _service = ExtraOrderService();

  final TextEditingController _quantityController = TextEditingController(
    text: '1',
  );

  List<Map<String, dynamic>> _products = [];

  String? _productId;

  DateTime _deliveryDate = DateUtils.dateOnly(DateTime.now());

  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    loadProducts();
  }

  @override
  void dispose() {
    _quantityController.dispose();
    super.dispose();
  }

  // NORMALIZE PRODUCT UNIT

  String normalizeUnit(dynamic value) {
    final unit = value?.toString().trim().toLowerCase() ?? '';

    if (['l', 'litre', 'liter', 'litres', 'liters'].contains(unit)) {
      return 'L';
    }

    if (['kg', 'kilogram', 'kilograms'].contains(unit)) {
      return 'kg';
    }

    return 'unknown';
  }

  // FETCH PRODUCTS FROM FIREBASE

  Future<void> loadProducts() async {
    if (!mounted) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final products = await _service.getProducts();

      debugPrint('Firebase products: $products');

      final available = products.where((product) {
        final rate = product['ratePaise'];

        return normalizeUnit(product['unit']) != 'unknown' &&
            rate is int &&
            rate > 0 &&
            rate <= 100000 &&
            product['status'] != 'inactive' &&
            product['isActive'] != false;
      }).toList();

      if (!mounted) return;

      setState(() {
        _products = available;

        _productId = available.isNotEmpty
            ? available.first['id'].toString()
            : null;

        if (available.isEmpty) {
          _error = tr('No supported products available.');
        }
      });
    } catch (e) {
      debugPrint('Product loading error: $e');

      if (!mounted) return;

      setState(() {
        _error = tr('Unable to load products.');
      });
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Map<String, dynamic>? get selectedProduct {
    for (final product in _products) {
      if (product['id'] == _productId) {
        return product;
      }
    }

    return null;
  }

  String get unit => normalizeUnit(selectedProduct?['unit']);

  int get ratePaise {
    final rate = selectedProduct?['ratePaise'];

    return rate is int ? rate : 0;
  }

  double get quantity {
    final value = double.tryParse(_quantityController.text.trim());

    if (value == null || !value.isFinite || value < 0.001 || value > 100) {
      return 0;
    }

    return value;
  }

  int get quantityInBaseUnit => (quantity * 1000).round();

  int get totalPaise {
    if (quantityInBaseUnit <= 0 || ratePaise <= 0) {
      return 0;
    }

    return ExtraOrderService.calculateTotalPaise(
      quantity: quantityInBaseUnit,
      ratePaise: ratePaise,
    );
  }

  // QUANTITY CONTROLS

  void changeQuantity(double amount) {
    final updated = quantity + amount;

    if (updated < 0.001 || updated > 100) {
      return;
    }

    setState(() {
      _quantityController.text = updated.toStringAsFixed(3);
    });
  }

  // SELECT DELIVERY DATE

  Future<void> selectDeliveryDate() async {
    final today = DateUtils.dateOnly(DateTime.now());

    final date = await showDatePicker(
      context: context,
      initialDate: _deliveryDate.isBefore(today) ? today : _deliveryDate,
      firstDate: today,
      lastDate: today.add(const Duration(days: 365)),
    );

    if (date == null || !mounted) return;

    setState(() => _deliveryDate = date);
  }

  Future<void> saveExtraOrder() async {
    if (_saving || _loading) return;

    final productId = _productId;

    if (productId == null || quantityInBaseUnit <= 0 || ratePaise <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Enter valid order details.'))),
      );
      return;
    }

    setState(() => _saving = true);

    try {
      await _service.addExtraOrder(
        customerId: widget.customer.id,
        productId: productId,
        deliveryDate: _deliveryDate,
        quantity: quantityInBaseUnit,
        expectedRatePaise: ratePaise,
      );

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('Extra order saved successfully.')),
          backgroundColor: AppTheme.success,
        ),
      );

      Navigator.pop(context, true);
    } catch (e) {
      debugPrint('Extra order save error: $e');

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e is StateError
                ? e.message.toString()
                : tr('Unable to save extra order.'),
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

  // SCREEN UI

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,

      appBar: AppBar(
        title: Text(tr('Add Extra Order'),
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            onPressed: _loading ? null : loadProducts,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),

      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? buildError()
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  buildCustomerCard(),

                  const SizedBox(height: 20),

                  buildProductSelector(),

                  const SizedBox(height: 20),

                  buildQuantitySelector(),

                  const SizedBox(height: 20),

                  buildDateSelector(),

                  const SizedBox(height: 20),

                  buildOrderSummary(),

                  const SizedBox(height: 24),

                  SizedBox(
                    height: 54,
                    child: FilledButton(
                      onPressed: _saving || quantity <= 0
                          ? null
                          : saveExtraOrder,
                      child: Text(
                        _saving ? tr('Saving Order...') : tr('Save Extra Order'),
                      ),
                    ),
                  ),

                  const SizedBox(height: 10),

                  Text(tr('Only completed orders are included in billing.'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppTheme.secondaryText,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  // CUSTOMER CARD

  Widget buildCustomerCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Row(
          children: [
            const CircleAvatar(
              radius: 26,
              backgroundColor: Color(0xFFDBEAFE),
              child: Icon(
                Icons.person_outline,
                color: AppTheme.primary,
                size: 28,
              ),
            ),

            const SizedBox(width: 14),

            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.customer.name,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.navy,
                    ),
                  ),

                  const SizedBox(height: 6),

                  Text(widget.customer.area),

                  const SizedBox(height: 6),

                  Text(tr('Regular Plan: {litres} L/day', {'litres': widget.customer.dailyLitres}),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // PRODUCT DROPDOWN

  Widget buildProductSelector() {
    return DropdownButtonFormField<String>(
      initialValue: _productId,
      isExpanded: true,

      decoration: InputDecoration(
        labelText: tr('Select Product'),
        prefixIcon: Icon(Icons.shopping_bag_outlined),
      ),

      items: _products.map((product) {
        final name = product['name']?.toString() ?? tr('Product');

        final id = product['id'].toString();

        return DropdownMenuItem<String>(value: id, child: Text(name));
      }).toList(),

      onChanged: (value) {
        setState(() => _productId = value);
      },
    );
  }

  // QUANTITY CARD

  Widget buildQuantitySelector() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),

        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,

          children: [
            Text(tr('Extra Quantity'),
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),

            const SizedBox(height: 16),

            Row(
              children: [
                IconButton.filledTonal(
                  onPressed: () => changeQuantity(-0.25),
                  icon: const Icon(Icons.remove),
                ),

                const SizedBox(width: 12),

                Expanded(
                  child: TextField(
                    controller: _quantityController,

                    textAlign: TextAlign.center,

                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),

                    decoration: InputDecoration(
                      suffixText: unit,
                      border: const OutlineInputBorder(),
                    ),

                    onChanged: (_) {
                      setState(() {});
                    },
                  ),
                ),

                const SizedBox(width: 12),

                IconButton.filledTonal(
                  onPressed: () => changeQuantity(0.25),
                  icon: const Icon(Icons.add),
                ),
              ],
            ),

            if (quantity == 0)
              Padding(
                padding: EdgeInsets.only(top: 10),
                child: Text(tr('Enter a quantity between 0.001 and 100.'),
                  style: TextStyle(color: AppTheme.error, fontSize: 12),
                ),
              ),
          ],
        ),
      ),
    );
  }

  // DATE CARD

  Widget buildDateSelector() {
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.all(16),

        leading: const Icon(
          Icons.calendar_month_outlined,
          color: AppTheme.primary,
        ),

        title: Text(tr('Delivery Date')),

        subtitle: Text(
          ExtraOrderService.formatDate(_deliveryDate),
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
        ),

        trailing: const Icon(Icons.chevron_right),

        onTap: selectDeliveryDate,
      ),
    );
  }

  // ORDER SUMMARY

  Widget buildOrderSummary() {
    return Container(
      padding: const EdgeInsets.all(20),

      decoration: BoxDecoration(
        color: AppTheme.navy,
        borderRadius: BorderRadius.circular(20),
      ),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          Text(tr('Order Summary'),
            style: TextStyle(
              color: Colors.white,
              fontSize: 19,
              fontWeight: FontWeight.bold,
            ),
          ),

          const SizedBox(height: 20),

          summaryRow('Product', selectedProduct?['name']?.toString() ?? '-'),

          summaryRow('Quantity', '${quantity.toStringAsFixed(3)} $unit'),

          summaryRow(
            'Rate',
            '\u20B9${(ratePaise / 100).toStringAsFixed(2)}/$unit',
          ),

          const Divider(color: Colors.white24, height: 30),

          summaryRow(
            'Total Amount',
            '\u20B9${(totalPaise / 100).toStringAsFixed(2)}',
          ),
        ],
      ),
    );
  }

  Widget summaryRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),

      child: Row(
        children: [
          Expanded(
            child: Text(label, style: const TextStyle(color: Colors.white70)),
          ),

          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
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
            const Icon(Icons.cloud_off_outlined, size: 60),

            const SizedBox(height: 16),

            Text(_error!),

            const SizedBox(height: 16),

            FilledButton(
              onPressed: loadProducts,
              child: Text(tr('Try Again')),
            ),
          ],
        ),
      ),
    );
  }
}
