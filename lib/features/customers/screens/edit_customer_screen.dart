import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../models/customer_model.dart';
import '../services/customer_service.dart';
import '../services/delivery_log_import_service.dart';
import '../../deliveries/services/delivery_service.dart';
import '../../../core/l10n/app_language.dart';

class EditCustomerScreen extends StatefulWidget {
  final CustomerModel customer;

  const EditCustomerScreen({super.key, required this.customer});

  @override
  State<EditCustomerScreen> createState() => _EditCustomerScreenState();
}

class _EditCustomerScreenState extends State<EditCustomerScreen> {
  final _formKey = GlobalKey<FormState>();
  final _service = CustomerService();

  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _address;
  late final TextEditingController _area;
  late final TextEditingController _quantity;
  late final TextEditingController _rate;

  String? _productId;
  String? _milkmanId;

  late String _language;
  late bool _active;

  List<Map<String, dynamic>> _products = [];
  List<Map<String, dynamic>> _milkmen = [];

  bool _loading = true;
  bool _saving = false;
  bool _optionsReady = false;

  String? _error;

  @override
  void initState() {
    super.initState();

    final customer = widget.customer;

    _name = TextEditingController(text: customer.name);
    _phone = TextEditingController(text: customer.phone);
    _address = TextEditingController(text: customer.address);
    _area = TextEditingController(text: customer.area);

    _quantity = TextEditingController(text: customer.dailyLitres.toString());

    _rate = TextEditingController(text: customer.rate.toStringAsFixed(2));

    _productId = customer.productId;
    _milkmanId = customer.milkmanId;

    _language = ['mr', 'en', 'hi'].contains(customer.language)
        ? customer.language
        : 'mr';

    // An imported (incomplete) customer becomes active once its missing
    // details are saved here.
    _active = customer.isActive || customer.status == 'incomplete';

    loadOptions();
  }

  // LOAD PRODUCTS AND DELIVERY STAFF

  Future<void> loadOptions() async {
    if (!mounted) return;

    setState(() {
      _loading = true;
      _optionsReady = false;
      _error = null;
    });

    try {
      final products = await _service.getProducts();
      final milkmen = await _service.getMilkmen();

      if (!mounted) return;

      setState(() {
        _products = products.where((p) {
          return ['litre', 'liter', 'l', 'L'].contains(p['unit']) ||
              ['cow', 'buffalo'].contains(p['id']);
        }).toList();

        _milkmen = milkmen;

        if (!_products.any((p) => p['id'] == _productId)) {
          _productId = null;
        }

        if (!_milkmen.any((m) => m['id'] == _milkmanId)) {
          _milkmanId = null;
        }

        _optionsReady = true;
      });
    } catch (e) {
      debugPrint('Customer options error: $e');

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

  // DAILY AMOUNT CALCULATION

  double get dailyAmount {
    final quantity = double.tryParse(_quantity.text) ?? 0;
    final rate = double.tryParse(_rate.text) ?? 0;

    if (!quantity.isFinite || !rate.isFinite) {
      return 0;
    }

    return quantity * rate;
  }

  // NUMBER VALIDATION

  String? validateNumber(String? value, double maximum, int multiplier) {
    final number = double.tryParse(value ?? '');

    if (number == null ||
        !number.isFinite ||
        number <= 0 ||
        number > maximum ||
        (number * multiplier).round() <= 0) {
      return tr('Enter a valid amount');
    }

    return null;
  }

  // PRICE IMPORTED DELIVERY HISTORY
  // Days imported from an Excel delivery log have no rate until the owner
  // confirms one for a date range here. Asked only when such days exist.

  Future<void> offerImportedPricing() async {
    final service = DeliveryLogImportService();

    List<String> dates;
    try {
      dates = await service.unpricedImportedDates(widget.customer.id);
    } catch (e) {
      debugPrint('Imported pricing lookup error: $e');
      return;
    }
    if (dates.isEmpty || !mounted) return;

    final rate = TextEditingController(text: _rate.text);
    var from = dates.first;
    var to = dates.last;

    DateTime asDate(String s) => DateTime.parse(s);
    String asText(DateTime d) => DeliveryService.formatDate(d);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) {
          final count = dates
              .where((d) => d.compareTo(from) >= 0 && d.compareTo(to) <= 0)
              .length;

          Future<void> pick(bool start) async {
            final picked = await showDatePicker(
              context: context,
              initialDate: asDate(start ? from : to),
              firstDate: asDate(dates.first),
              lastDate: asDate(dates.last),
            );
            if (picked == null) return;
            setDialog(() {
              if (start) {
                from = asText(picked);
              } else {
                to = asText(picked);
              }
            });
          }

          return AlertDialog(
            title: Text(tr('Price imported deliveries?')),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${dates.length} imported delivery days have no rate. '
                  'Confirm the rate and dates it applies to.',
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: rate,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: tr('Rate per Litre (₹)'),
                  ),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => pick(true),
                  child: Text('From: $from'),
                ),
                TextButton(
                  onPressed: () => pick(false),
                  child: Text('To: $to'),
                ),
                Text('$count days will be priced.'),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(tr('Later')),
              ),
              FilledButton(
                onPressed: count == 0 || from.compareTo(to) > 0
                    ? null
                    : () => Navigator.pop(context, true),
                child: Text(tr('Apply rate')),
              ),
            ],
          );
        },
      ),
    );

    final rupees = double.tryParse(rate.text.trim());
    rate.dispose();

    if (confirmed != true || !mounted) return;

    if (rupees == null || !rupees.isFinite || rupees <= 0 || rupees > 1000) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Enter a valid amount'))),
      );
      return;
    }

    try {
      final priced = await service.priceImported(
        customerId: widget.customer.id,
        ratePaise: (rupees * 100).round(),
        from: from,
        to: to,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$priced imported days priced.')),
      );
    } catch (e) {
      debugPrint('Imported pricing error: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e is StateError
                ? e.message
                : tr('Unable to update customer. Check permissions and internet.'),
          ),
        ),
      );
    }
  }

  // UPDATE CUSTOMER

  Future<void> saveChanges() async {
    if (_saving || _loading || !_optionsReady) return;

    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    if (_productId == null || _milkmanId == null) {
      setState(() {
        _error = tr('Select milk type and delivery staff.');
      });
      return;
    }

    FocusScope.of(context).unfocus();

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      var fromTomorrow = false;

      try {
        await submitUpdate(fromTomorrow: false);
      } on TodayDeliveryRecordedError {
        if (!mounted) return;

        final apply = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(tr('Apply from tomorrow?')),
            content: Text(tr('Today\'s milk is already delivered at the current rate and '
              'quantity. Save the new milk settings now and start using '
              'them from tomorrow?'),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(tr('Cancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(tr('From tomorrow')),
              ),
            ],
          ),
        );

        if (apply != true) return;

        fromTomorrow = true;
        await submitUpdate(fromTomorrow: true);
      }

      if (!mounted) return;

      if (_active) await offerImportedPricing();

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            fromTomorrow
                ? tr('Saved. New milk settings start tomorrow.')
                : tr('Customer updated successfully!'),
          ),
          backgroundColor: AppTheme.success,
        ),
      );

      Navigator.pop(context, true);
    } catch (e) {
      debugPrint('Customer Update Error: $e');

      if (mounted) {
        setState(() {
          _error = e is StateError
              ? e.message
              : tr('Unable to update customer. Check permissions and internet.');
        });
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  Future<void> submitUpdate({required bool fromTomorrow}) {
    return _service.updateCustomer(
      fromTomorrow: fromTomorrow,
        customerId: widget.customer.id,
        name: _name.text,
        phone: _phone.text,
        address: _address.text,
        area: _area.text,
        productId: _productId!,
        milkmanId: _milkmanId!,
        language: _language,
        status: _active ? 'active' : 'inactive',
        dailyQuantityMl: (double.parse(_quantity.text) * 1000).round(),
        ratePaise: (double.parse(_rate.text) * 100).round(),
      );
  }

  // REUSABLE INPUT FIELD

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
        enabled: !_saving,
        keyboardType: keyboard,
        maxLines: maxLines,
        validator: validator,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(labelText: label),
      ),
    );
  }

  Widget heading(String title) {
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 18),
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

  // MAIN SCREEN

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        backgroundColor: AppTheme.background,

        appBar: AppBar(title: Text(tr('Edit Customer'))),

        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : !_optionsReady
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _error ?? tr('Unable to load options.'),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: loadOptions,
                        child: Text(tr('Try Again')),
                      ),
                    ],
                  ),
                ),
              )
            : SafeArea(
                child: Form(
                  key: _formKey,

                  child: ListView(
                    padding: const EdgeInsets.all(20),

                    children: [
                      // CUSTOMER HEADER
                      Container(
                        padding: const EdgeInsets.all(24),

                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF102A43), Color(0xFF155EEF)],
                          ),
                          borderRadius: BorderRadius.circular(24),
                        ),

                        child: Column(
                          children: [
                            const CircleAvatar(
                              radius: 30,
                              backgroundColor: Colors.white,
                              child: Icon(
                                Icons.person,
                                size: 34,
                                color: AppTheme.primary,
                              ),
                            ),

                            const SizedBox(height: 14),

                            Text(
                              widget.customer.name,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 24,
                                fontWeight: FontWeight.bold,
                              ),
                            ),

                            const SizedBox(height: 8),

                            Text(
                              widget.customer.id,
                              style: const TextStyle(color: Colors.white70),
                            ),
                          ],
                        ),
                      ),

                      heading('Personal Information'),

                      field(
                        _name,
                        'Full Name',
                        validator: (v) {
                          final name = (v ?? '').trim();

                          return name.length < 2 || name.length > 100
                              ? tr('Enter a valid name')
                              : null;
                        },
                      ),

                      field(
                        _phone,
                        'Mobile Number',
                        keyboard: TextInputType.phone,
                        validator: (v) {
                          final phone = (v ?? '').trim();

                          if (phone.isEmpty && widget.customer.phone.isEmpty) {
                            return null;
                          }

                          return RegExp(r'^[6-9][0-9]{9}$').hasMatch(phone)
                              ? null
                              : tr('Enter valid mobile number');
                        },
                      ),

                      field(
                        _address,
                        'Address',
                        maxLines: 3,
                        validator: (v) {
                          final address = (v ?? '').trim();

                          return address.isEmpty || address.length > 500
                              ? tr('Enter valid address')
                              : null;
                        },
                      ),

                      field(
                        _area,
                        'Area',
                        validator: (v) => (v ?? '').trim().length > 100
                            ? tr('Area is too long')
                            : null,
                      ),

                      heading('Milk Subscription'),

                      // MILK PRODUCT
                      DropdownButtonFormField<String>(
                        initialValue: _productId,
                        isExpanded: true,

                        decoration: InputDecoration(
                          labelText: tr('Milk Type'),
                        ),

                        items: _products.map((product) {
                          return DropdownMenuItem<String>(
                            value: product['id'].toString(),
                            child: Text(
                              product['name']?.toString() ??
                                  product['id'].toString(),
                            ),
                          );
                        }).toList(),

                        validator: (v) => v == null ? 'Select milk type' : null,

                        onChanged: _saving
                            ? null
                            : (value) {
                                setState(() {
                                  _productId = value;

                                  if (value != null) {
                                    final product = _products.firstWhere(
                                      (p) => p['id'] == value,
                                    );

                                    final rate = product['ratePaise'];

                                    if (rate is num) {
                                      _rate.text = (rate / 100).toStringAsFixed(
                                        2,
                                      );
                                    }
                                  }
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

                      // DELIVERY STAFF
                      DropdownButtonFormField<String>(
                        initialValue: _milkmanId,
                        isExpanded: true,

                        decoration: InputDecoration(
                          labelText: tr('Delivery Staff'),
                        ),

                        items: _milkmen.map((milkman) {
                          return DropdownMenuItem<String>(
                            value: milkman['id'].toString(),
                            child: Text(
                              milkman['name']?.toString() ??
                                  milkman['id'].toString(),
                            ),
                          );
                        }).toList(),

                        validator: (v) => v == null ? 'Select staff' : null,

                        onChanged: _saving
                            ? null
                            : (value) {
                                setState(() {
                                  _milkmanId = value;
                                });
                              },
                      ),

                      SizedBox(height: 16),

                      // LANGUAGE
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
                                if (value != null) {
                                  setState(() {
                                    _language = value;
                                  });
                                }
                              },
                      ),

                      heading('Customer Status'),

                      // ACTIVE / INACTIVE SWITCH
                      Card(
                        child: SwitchListTile(
                          title: Text(
                            _active ? tr('Active Customer') : tr('Inactive Customer'),
                          ),

                          subtitle: Text(tr('Manage subscription status')),

                          value: _active,

                          onChanged: _saving
                              ? null
                              : (value) {
                                  setState(() {
                                    _active = value;
                                  });
                                },
                        ),
                      ),

                      const SizedBox(height: 20),

                      // DAILY AMOUNT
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

                      // UPDATE BUTTON
                      FilledButton.icon(
                        onPressed:
                            _saving || _products.isEmpty || _milkmen.isEmpty
                            ? null
                            : saveChanges,

                        icon: const Icon(Icons.save_outlined),

                        label: Text(
                          _saving ? tr('Updating...') : tr('Update Customer'),
                        ),
                      ),

                      const SizedBox(height: 20),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}
