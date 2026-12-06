import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../models/catalog_models.dart';
import '../services/catalog_service.dart';
import '../../../core/l10n/app_language.dart';

/// Owner screen: delivery staff.
class MilkmenScreen extends StatefulWidget {
  const MilkmenScreen({super.key});

  @override
  State<MilkmenScreen> createState() => _MilkmenScreenState();
}

class _MilkmenScreenState extends State<MilkmenScreen> {
  final CatalogService _service = CatalogService();

  List<MilkmanModel> _milkmen = [];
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
      final milkmen = await _service.getMilkmen();

      if (!mounted) return;

      setState(() => _milkmen = milkmen);
    } catch (e) {
      debugPrint('Milkmen load error: $e');

      if (mounted) setState(() => _error = 'Unable to load delivery staff.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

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
      debugPrint('Milkman save error: $e');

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

  /// Name/phone form. Returns (name, phone) or null when cancelled.
  Future<(String, String)?> showDetailsDialog({
    required String title,
    String name = '',
    String phone = '',
  }) async {
    final nameController = TextEditingController(text: name);
    final phoneController = TextEditingController(text: phone);
    final formKey = GlobalKey<FormState>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: nameController,
                autofocus: true,
                decoration: InputDecoration(labelText: tr('Name')),
                validator: (v) => CatalogService.validateName(v ?? ''),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: phoneController,
                keyboardType: TextInputType.phone,
                maxLength: 10,
                decoration: InputDecoration(
                  labelText: tr('Mobile (optional)'),
                ),
                validator: (v) => CatalogService.validatePhone(v ?? ''),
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

    final result = (nameController.text.trim(), phoneController.text.trim());
    // Dialog is still animating closed; dispose afterwards.
    Future.delayed(const Duration(milliseconds: 500), nameController.dispose);
    // Dialog is still animating closed; dispose afterwards.
    Future.delayed(const Duration(milliseconds: 500), phoneController.dispose);

    return confirmed == true ? result : null;
  }

  Future<void> addMilkman() async {
    final details = await showDetailsDialog(title: tr('Add Milkman'));

    if (details == null || !mounted) return;

    await save(
      () => _service
          .addMilkman(name: details.$1, phone: details.$2)
          .then((_) {}),
      '${details.$1} added. Link a login with link-users.cjs.',
    );
  }

  Future<void> edit(MilkmanModel milkman) async {
    final details = await showDetailsDialog(
      title: tr('Edit Milkman'),
      name: milkman.name,
      phone: milkman.phone,
    );

    if (details == null || !mounted) return;

    await save(
      () => _service.updateMilkman(
        milkman: milkman,
        name: details.$1,
        phone: details.$2,
      ),
      'Saved.',
    );
  }

  Future<void> toggleActive(MilkmanModel milkman) async {
    final activate = !milkman.isActive;

    if (!activate) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Deactivate ${milkman.name}?'),
          content: Text(tr('They will no longer be able to sign in or be assigned '
            'new customers.'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr('Deactivate')),
            ),
          ],
        ),
      );

      if (confirmed != true || !mounted) return;
    }

    await save(
      () => _service.updateMilkman(milkman: milkman, active: activate),
      activate ? '${milkman.name} reactivated.' : '${milkman.name} deactivated.',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: Text(tr('Delivery Staff')),
        actions: [
          IconButton(
            onPressed: _loading ? null : load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _saving || _loading ? null : addMilkman,
        icon: const Icon(Icons.person_add_alt_1),
        label: Text(tr('Add Milkman')),
      ),
      body: SafeArea(
        child: _loading && _milkmen.isEmpty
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
                    if (_milkmen.isEmpty)
                      Padding(
                        padding: EdgeInsets.all(32),
                        child: Center(child: Text(tr('No delivery staff yet.'))),
                      ),
                    ..._milkmen.map(buildMilkman),
                  ],
                ),
              ),
      ),
    );
  }

  Widget buildMilkman(MilkmanModel milkman) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        leading: CircleAvatar(
          backgroundColor: milkman.isActive
              ? const Color(0xFFEDE9FE)
              : const Color(0xFFF1F5F9),
          child: Icon(
            Icons.delivery_dining_rounded,
            color: milkman.isActive
                ? const Color(0xFF7C3AED)
                : AppTheme.secondaryText,
          ),
        ),
        title: Text(
          milkman.name,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: milkman.isActive ? AppTheme.navy : AppTheme.secondaryText,
          ),
        ),
        subtitle: Text(
          [
            '${milkman.activeCustomers} active customers',
            if (milkman.phone.isNotEmpty) milkman.phone,
            if (!milkman.isActive) 'inactive',
          ].join('  -  '),
        ),
        trailing: PopupMenuButton<String>(
          enabled: !_saving,
          onSelected: (value) {
            if (value == 'edit') edit(milkman);
            if (value == 'toggle') toggleActive(milkman);
          },
          itemBuilder: (_) => [
            PopupMenuItem(value: 'edit', child: Text(tr('Edit'))),
            PopupMenuItem(
              value: 'toggle',
              child: Text(milkman.isActive ? tr('Deactivate') : tr('Reactivate')),
            ),
          ],
        ),
      ),
    );
  }
}
