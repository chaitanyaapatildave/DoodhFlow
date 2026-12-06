import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../services/customer_service.dart';
import '../../../core/l10n/app_language.dart';

class AddCustomerScreen extends StatefulWidget {
  const AddCustomerScreen({super.key});

  @override
  State<AddCustomerScreen> createState() => _AddCustomerScreenState();
}

class _AddCustomerScreenState extends State<AddCustomerScreen> {
  final _formKey = GlobalKey<FormState>();
  final _service = CustomerService();

  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _address = TextEditingController();
  final _area = TextEditingController();
  final _quantity = TextEditingController(text: '1');
  final _rate = TextEditingController();

  List<Map<String, dynamic>> _products = [];
  List<Map<String, dynamic>> _milkmen = [];

  String? _productId;
  String? _milkmanId;
  String _language = 'mr';

  DateTime _startDate = DateTime.now();

  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    loadOptions();
  }

  Future<void> loadOptions() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final products = await _service.getProducts();
      final milkmen = await _service.getMilkmen();

      if (!mounted) return;

      setState(() {
        // New customers only get active milk products and active staff.
        _products = products
            .where(
              (p) =>
                  p['status'] != 'inactive' &&
                  (['litre', 'liter', 'l', 'L'].contains(p['unit']) ||
                      ['cow', 'buffalo'].contains(p['id'])),
            )
            .toList();

        _milkmen = milkmen.where((m) => m['status'] != 'inactive').toList();

        if (_products.isNotEmpty) {
          _productId = _products.first['id'].toString();
          updateRate(_productId!);
        }

        if (_milkmen.isNotEmpty) {
          _milkmanId = _milkmen.first['id'].toString();
        }
      });
    } catch (e) {
      debugPrint('Customer Save Error: $e');
      if (mounted) {
        setState(() {
          _error = tr('Unable to load products or delivery staff.');
        });
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  void updateRate(String id) {
    final product = _products.firstWhere((p) => p['id'].toString() == id);

    final rate = product['ratePaise'];

    _rate.text = rate is num ? (rate / 100).toStringAsFixed(2) : '';
  }

  String get dateText {
    final y = _startDate.year;
    final m = _startDate.month.toString().padLeft(2, '0');
    final d = _startDate.day.toString().padLeft(2, '0');

    return '$y-$m-$d';
  }

  double get dailyAmount {
    return (double.tryParse(_quantity.text) ?? 0) *
        (double.tryParse(_rate.text) ?? 0);
  }

  Future<void> selectDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _startDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );

    if (selected != null && mounted) {
      setState(() => _startDate = selected);
    }
  }

  Future<void> saveCustomer() async {
    if (_saving) return;
    if (!_formKey.currentState!.validate()) return;

    if (_productId == null || _milkmanId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Select milk type and delivery staff.'))),
      );
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final customers = await _service.getCustomers();

      if (customers.any((c) => c.phone.trim() == _phone.text.trim())) {
        throw StateError('Mobile number already registered.');
      }

      await _service.addCustomer(
        name: _name.text,
        phone: _phone.text,
        address: _address.text,
        area: _area.text,
        productId: _productId!,
        milkmanId: _milkmanId!,
        language: _language,
        deliveryStartDate: dateText,
        dailyQuantityMl: (double.parse(_quantity.text) * 1000).round(),
        ratePaise: (double.parse(_rate.text) * 100).round(),
      );

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Customer added successfully.'))),
      );

      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _error = e is StateError
            ? e.message
            : tr('Unable to save customer. Check permissions and internet.');
      });
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  Widget field(
    TextEditingController controller,
    String label, {
    TextInputType keyboard = TextInputType.text,
    String? Function(String?)? validator,
    int maxLines = 1,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: TextFormField(
        controller: controller,
        keyboardType: keyboard,
        maxLines: maxLines,
        enabled: !_saving,
        validator: validator,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(labelText: label),
      ),
    );
  }

  Widget heading(String title) {
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 18),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.bold,
          color: AppTheme.navy,
        ),
      ),
    );
  }

  String? validateNumber(String? value, double maximum, int multiplier) {
    final number = double.tryParse(value ?? '');

    if (number == null ||
        !number.isFinite ||
        number <= 0 ||
        number > maximum ||
        (number * multiplier).round() <= 0) {
      return tr('Enter a valid positive amount.');
    }

    return null;
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _address.dispose();
    _area.dispose();
    _quantity.dispose();
    _rate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(title: Text(tr('Add Customer'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              child: Form(
                key: _formKey,
                child: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    heading('Personal Information'),

                    field(
                      _name,
                      'Full Name *',
                      validator: (v) =>
                          (v ?? '').trim().length < 2 ||
                              (v ?? '').trim().length > 100
                          ? tr('Enter a valid name.')
                          : null,
                    ),

                    field(
                      _phone,
                      'Mobile Number *',
                      keyboard: TextInputType.phone,
                      validator: (v) =>
                          !RegExp(r'^[6-9][0-9]{9}$').hasMatch((v ?? '').trim())
                          ? tr('Enter a valid 10-digit number.')
                          : null,
                    ),

                    field(
                      _address,
                      'Address *',
                      maxLines: 3,
                      validator: (v) =>
                          (v ?? '').trim().isEmpty ||
                              (v ?? '').trim().length > 500
                          ? tr('Enter a valid address.')
                          : null,
                    ),

                    field(
                      _area,
                      'Area',
                      validator: (v) => (v ?? '').trim().length > 100
                          ? tr('Area is too long.')
                          : null,
                    ),

                    heading('Milk Subscription'),

                    DropdownButtonFormField<String>(
                      initialValue: _productId,
                      decoration: InputDecoration(labelText: tr('Milk Type')),
                      items: _products.map((p) {
                        return DropdownMenuItem<String>(
                          value: p['id'].toString(),
                          child: Text(
                            p['name']?.toString() ?? p['id'].toString(),
                          ),
                        );
                      }).toList(),
                      onChanged: _saving
                          ? null
                          : (value) {
                              if (value == null) return;

                              setState(() {
                                _productId = value;
                                updateRate(value);
                              });
                            },
                    ),

                    const SizedBox(height: 16),

                    field(
                      _quantity,
                      'Daily Quantity (Litres)',
                      keyboard: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      validator: (v) => validateNumber(v, 100, 1000),
                    ),

                    field(
                      _rate,
                      'Rate per Litre (₹)',
                      keyboard: TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      validator: (v) => validateNumber(v, 1000, 100),
                    ),

                    DropdownButtonFormField<String>(
                      initialValue: _milkmanId,
                      decoration: InputDecoration(
                        labelText: tr('Delivery Staff'),
                      ),
                      items: _milkmen.map((m) {
                        return DropdownMenuItem<String>(
                          value: m['id'].toString(),
                          child: Text(
                            m['name']?.toString() ?? m['id'].toString(),
                          ),
                        );
                      }).toList(),
                      onChanged: _saving
                          ? null
                          : (value) {
                              setState(() => _milkmanId = value);
                            },
                    ),

                    SizedBox(height: 16),

                    DropdownButtonFormField<String>(
                      initialValue: _language,
                      decoration: InputDecoration(
                        labelText: tr('Preferred Language'),
                      ),
                      items: [
                        DropdownMenuItem(value: 'mr', child: Text(tr('Marathi'))),
                        DropdownMenuItem(value: 'en', child: Text(tr('English'))),
                        DropdownMenuItem(value: 'hi', child: Text(tr('Hindi'))),
                      ],
                      onChanged: _saving
                          ? null
                          : (value) {
                              setState(() {
                                _language = value ?? 'mr';
                              });
                            },
                    ),

                    const SizedBox(height: 16),

                    OutlinedButton.icon(
                      onPressed: _saving ? null : selectDate,
                      icon: const Icon(Icons.calendar_today),
                      label: Text('Start Date: $dateText'),
                    ),

                    const SizedBox(height: 24),

                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEFF6FF),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(tr('Estimated Daily Amount')),
                          const SizedBox(height: 8),
                          Text(
                            '₹${dailyAmount.toStringAsFixed(2)}',
                            style: const TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.bold,
                              color: AppTheme.primary,
                            ),
                          ),
                        ],
                      ),
                    ),

                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          _error!,
                          style: const TextStyle(color: AppTheme.error),
                        ),
                      ),

                    const SizedBox(height: 24),

                    FilledButton.icon(
                      onPressed:
                          _saving || _products.isEmpty || _milkmen.isEmpty
                          ? null
                          : saveCustomer,
                      icon: const Icon(Icons.save_outlined),
                      label: Text(_saving ? tr('Saving...') : tr('Save Customer')),
                    ),

                    const SizedBox(height: 20),
                  ],
                ),
              ),
            ),
    );
  }
}
