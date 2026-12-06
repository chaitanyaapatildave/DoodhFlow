import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../billing/services/invoice_service.dart';
import '../models/catalog_models.dart';
import '../services/catalog_service.dart';
import '../../../core/l10n/app_language.dart';

/// Owner screen: products and their current rates.
class ProductsScreen extends StatefulWidget {
  const ProductsScreen({super.key});

  @override
  State<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends State<ProductsScreen> {
  final CatalogService _service = CatalogService();

  List<ProductModel> _products = [];
  bool _loading = true;
  bool _saving = false;
  String? _error;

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
      final products = await _service.getProducts();

      if (!mounted) return;

      setState(() => _products = products);
    } catch (e) {
      debugPrint('Products load error: $e');

      if (mounted) setState(() => _error = 'Unable to load products.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String money(int paise) => '₹${(paise / 100).toStringAsFixed(2)}';

  Future<void> save(Future<void> Function() action, String done) async {
    setState(() => _saving = true);

    try {
      await action();

      if (!mounted) return;

      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(done)));

      await load();
    } catch (e) {
      debugPrint('Product save error: $e');

      if (!mounted) return;

      final message = e is StateError
          ? e.message.toString()
          : e is FirebaseException && e.code == 'permission-denied'
          ? tr('Not allowed. Make sure the latest Firestore rules are deployed.')
          : tr('Unable to save. Please try again.');

      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> addProduct() async {
    final name = TextEditingController();
    final rate = TextEditingController();
    var unit = 'litre';
    final formKey = GlobalKey<FormState>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(tr('Add Product')),
          content: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: name,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: tr('Name'),
                    hintText: tr('e.g. Buffalo Milk, Paneer'),
                  ),
                  validator: (v) => CatalogService.validateName(v ?? ''),
                ),
                SizedBox(height: 12),
                SegmentedButton<String>(
                  segments: [
                    ButtonSegment(value: 'litre', label: Text(tr('Per litre'))),
                    ButtonSegment(value: 'kg', label: Text(tr('Per kg'))),
                  ],
                  selected: {unit},
                  onSelectionChanged: (s) =>
                      setDialogState(() => unit = s.first),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: rate,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: tr('Rate'),
                    prefixText: '₹ ',
                    suffixText: unit == 'kg' ? tr('/ kg') : tr('/ L'),
                  ),
                  validator: (v) =>
                      CatalogService.validateRate(InvoiceService.parseRupees(v ?? '')),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('Cancel')),
            ),
            FilledButton(
              onPressed: () {
                if (formKey.currentState!.validate()) {
                  Navigator.pop(context, true);
                }
              },
              child: Text(tr('Add')),
            ),
          ],
        ),
      ),
    );

    final nameText = name.text;
    final ratePaise = InvoiceService.parseRupees(rate.text);
    // Dialog is still animating closed; dispose afterwards.
    Future.delayed(const Duration(milliseconds: 500), name.dispose);
    // Dialog is still animating closed; dispose afterwards.
    Future.delayed(const Duration(milliseconds: 500), rate.dispose);

    if (confirmed != true || ratePaise == null || !mounted) return;

    await save(
      () => _service
          .addProduct(name: nameText, unit: unit, ratePaise: ratePaise)
          .then((_) {}),
      '$nameText added.',
    );
  }

  Future<void> changeRate(ProductModel product) async {
    final rate = TextEditingController(
      text: (product.ratePaise / 100).toStringAsFixed(2),
    );
    final formKey = GlobalKey<FormState>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('New rate - ${product.name}'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextFormField(
                controller: rate,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: tr('Rate from today'),
                  prefixText: '₹ ',
                  suffixText: '/ ${product.unitLabel}',
                ),
                validator: (v) => CatalogService.validateRate(
                  InvoiceService.parseRupees(v ?? ''),
                ),
              ),
              const SizedBox(height: 12),
              Text(tr('Applies to new customers and new extra orders from today. '
                'Existing customers keep their own rate; change it on the '
                'customer\'s page.'),
                style: TextStyle(color: AppTheme.secondaryText, fontSize: 12),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.pop(context, true);
              }
            },
            child: Text(tr('Save')),
          ),
        ],
      ),
    );

    final ratePaise = InvoiceService.parseRupees(rate.text);
    // Dialog is still animating closed; dispose afterwards.
    Future.delayed(const Duration(milliseconds: 500), rate.dispose);

    if (confirmed != true || ratePaise == null || !mounted) return;

    await save(
      () => _service.changeProductRate(
        productId: product.id,
        ratePaise: ratePaise,
      ),
      '${product.name} is now ${money(ratePaise)} / ${product.unitLabel}.',
    );
  }

  Future<void> rename(ProductModel product) async {
    final name = TextEditingController(text: product.name);
    final formKey = GlobalKey<FormState>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Rename Product')),
        content: Form(
          key: formKey,
          child: TextFormField(
            controller: name,
            autofocus: true,
            decoration: InputDecoration(labelText: tr('Name')),
            validator: (v) => CatalogService.validateName(v ?? ''),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.pop(context, true);
              }
            },
            child: Text(tr('Save')),
          ),
        ],
      ),
    );

    final text = name.text;
    // Dialog is still animating closed; dispose afterwards.
    Future.delayed(const Duration(milliseconds: 500), name.dispose);

    if (confirmed != true || !mounted) return;

    await save(
      () => _service.updateProduct(productId: product.id, name: text),
      'Renamed to ${text.trim()}.',
    );
  }

  Future<void> toggleActive(ProductModel product) async {
    final activate = !product.isActive;

    await save(
      () => _service.updateProduct(productId: product.id, active: activate),
      activate
          ? '${product.name} is available again.'
          : '${product.name} hidden from new customers and orders.',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: Text(tr('Products & Rates')),
        actions: [
          IconButton(
            onPressed: _loading ? null : load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _saving || _loading ? null : addProduct,
        icon: const Icon(Icons.add),
        label: Text(tr('Add Product')),
      ),
      body: SafeArea(
        child: _loading && _products.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!),
                    const SizedBox(height: 12),
                    FilledButton(onPressed: load, child: Text(tr('Retry'))),
                  ],
                ),
              )
            : RefreshIndicator(
                onRefresh: load,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                  children: [
                    if (_products.isEmpty)
                      Padding(
                        padding: EdgeInsets.all(32),
                        child: Center(child: Text(tr('No products yet.'))),
                      ),
                    ..._products.map(buildProduct),
                  ],
                ),
              ),
      ),
    );
  }

  Widget buildProduct(ProductModel product) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        leading: CircleAvatar(
          backgroundColor: product.isActive
              ? const Color(0xFFDBEAFE)
              : const Color(0xFFF1F5F9),
          child: Icon(
            product.isWeight ? Icons.scale_outlined : Icons.water_drop_outlined,
            color: product.isActive ? AppTheme.primary : AppTheme.secondaryText,
          ),
        ),
        title: Text(
          product.name,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: product.isActive ? AppTheme.navy : AppTheme.secondaryText,
          ),
        ),
        subtitle: Text(
          '${money(product.ratePaise)} / ${product.unitLabel}'
          '${product.isActive ? '' : '  -  inactive'}',
        ),
        trailing: PopupMenuButton<String>(
          enabled: !_saving,
          onSelected: (value) {
            switch (value) {
              case 'rate':
                changeRate(product);
              case 'rename':
                rename(product);
              case 'toggle':
                toggleActive(product);
            }
          },
          itemBuilder: (_) => [
            PopupMenuItem(value: 'rate', child: Text(tr('Change rate'))),
            PopupMenuItem(value: 'rename', child: Text(tr('Rename'))),
            PopupMenuItem(
              value: 'toggle',
              child: Text(product.isActive ? tr('Deactivate') : tr('Activate')),
            ),
          ],
        ),
      ),
    );
  }
}
