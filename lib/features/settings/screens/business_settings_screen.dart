import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/l10n/app_language.dart';
import '../services/business_settings_service.dart';

/// Owner: business name, phone, address and the note printed on bills.
class BusinessSettingsScreen extends StatefulWidget {
  const BusinessSettingsScreen({super.key});

  @override
  State<BusinessSettingsScreen> createState() => _BusinessSettingsScreenState();
}

class _BusinessSettingsScreenState extends State<BusinessSettingsScreen> {
  final _service = BusinessSettingsService();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _address = TextEditingController();
  final _note = TextEditingController();

  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    for (final c in [_name, _phone, _address, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> load() async {
    try {
      final s = await _service.load();
      _name.text = s.businessName;
      _phone.text = s.phone;
      _address.text = s.address;
      _note.text = s.billNote;
    } catch (e) {
      debugPrint('Settings load error: $e');
      _error = tr('Unable to load settings.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> save() async {
    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      await _service.save(
        businessName: _name.text,
        phone: _phone.text,
        address: _address.text,
        billNote: _note.text,
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Settings saved.'))),
      );
      Navigator.pop(context);
    } on StateError catch (e) {
      setState(() => _error = tr(e.message));
    } catch (e) {
      debugPrint('Settings save error: $e');
      setState(() => _error = tr('Unable to save. Please try again.'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: Text(tr('Business Settings')),
        actions: const [LanguageButton()],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                TextField(
                  controller: _name,
                  decoration: InputDecoration(labelText: tr('Business name')),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  maxLength: 10,
                  decoration: InputDecoration(labelText: tr('Phone')),
                ),
                TextField(
                  controller: _address,
                  maxLines: 2,
                  maxLength: 200,
                  decoration: InputDecoration(labelText: tr('Address')),
                ),
                TextField(
                  controller: _note,
                  maxLines: 2,
                  maxLength: 200,
                  decoration: InputDecoration(
                    labelText: tr('Note printed on bills'),
                    hintText: tr('e.g. Bank details or thank-you message'),
                  ),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      _error!,
                      style: const TextStyle(color: AppTheme.error),
                    ),
                  ),
                FilledButton(
                  onPressed: _saving ? null : save,
                  child: Text(_saving ? tr('Saving...') : tr('Save')),
                ),
              ],
            ),
    );
  }
}
