import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/l10n/app_language.dart';
import '../../customers/models/customer_model.dart';
import '../../customers/services/customer_service.dart';
import '../../management/models/catalog_models.dart';
import '../../management/services/catalog_service.dart';
import '../services/route_order_service.dart';

/// Owner: pick a milkman and drag customers into delivery order.
class RouteOrderScreen extends StatefulWidget {
  const RouteOrderScreen({super.key});

  @override
  State<RouteOrderScreen> createState() => _RouteOrderScreenState();
}

class _RouteOrderScreenState extends State<RouteOrderScreen> {
  final _routes = RouteOrderService();

  List<MilkmanModel> _milkmen = [];
  List<CustomerModel> _allCustomers = [];
  MilkmanModel? _milkman;
  List<CustomerModel> _stops = [];

  bool _loading = true;
  bool _saving = false;
  bool _changed = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final results = await Future.wait([
        CatalogService().getMilkmen(),
        CustomerService().getCustomers(),
      ]);

      _milkmen = (results[0] as List<MilkmanModel>)
          .where((m) => m.status == 'active')
          .toList();
      _allCustomers = results[1] as List<CustomerModel>;

      if (_milkmen.isNotEmpty) await select(_milkmen.first);
    } catch (e) {
      debugPrint('Route load error: $e');
      _error = tr('Unable to load routes.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> select(MilkmanModel m) async {
    final order = await _routes.getOrder(m.id);
    final mine = _allCustomers
        .where((c) => c.milkmanId == m.id && c.isActive)
        .toList();

    if (!mounted) return;

    setState(() {
      _milkman = m;
      _stops = RouteOrderService.applyOrder(mine, order);
      _changed = false;
    });
  }

  Future<void> save() async {
    setState(() => _saving = true);

    try {
      await _routes.saveOrder(_milkman!.id, [for (final c in _stops) c.id]);
      if (!mounted) return;
      setState(() => _changed = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Route order saved.'))),
      );
    } catch (e) {
      debugPrint('Route save error: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Unable to save. Please try again.'))),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(title: Text(tr('Delivery Routes'))),
      floatingActionButton: _changed
          ? FloatingActionButton.extended(
              onPressed: _saving ? null : save,
              icon: const Icon(Icons.save),
              label: Text(tr('Save Order')),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text(_error!))
          : _milkmen.isEmpty
          ? Center(child: Text(tr('No delivery staff yet.')))
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: DropdownButtonFormField<String>(
                    initialValue: _milkman?.id,
                    decoration: InputDecoration(labelText: tr('Milkman')),
                    items: [
                      for (final m in _milkmen)
                        DropdownMenuItem(value: m.id, child: Text(m.name)),
                    ],
                    onChanged: (id) {
                      if (id == null) return;
                      select(_milkmen.firstWhere((m) => m.id == id));
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    tr('Hold and drag a customer to change the delivery order.'),
                    style: const TextStyle(color: AppTheme.secondaryText),
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: _stops.isEmpty
                      ? Center(child: Text(tr('No customers found.')))
                      : ReorderableListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
                          itemCount: _stops.length,
                          onReorder: (from, to) {
                            setState(() {
                              if (to > from) to -= 1;
                              _stops.insert(to, _stops.removeAt(from));
                              _changed = true;
                            });
                          },
                          itemBuilder: (context, i) {
                            final c = _stops[i];
                            return Card(
                              key: ValueKey(c.id),
                              margin: const EdgeInsets.only(bottom: 8),
                              child: ListTile(
                                leading: CircleAvatar(child: Text('${i + 1}')),
                                title: Text(c.name),
                                subtitle: Text('${c.area} - ${c.address}'),
                                trailing: const Icon(Icons.drag_handle),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
    );
  }
}
