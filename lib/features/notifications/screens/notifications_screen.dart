import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/l10n/app_language.dart';
import '../services/notification_service.dart';

/// Customer: messages from the dairy (bills, payments, request answers).
class NotificationsScreen extends StatefulWidget {
  final String customerId;

  const NotificationsScreen({super.key, required this.customerId});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  final _service = NotificationService();

  List<AppNotification> _items = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final items = await _service.getForCustomer(widget.customerId);
      if (!mounted) return;
      setState(() => _items = items);

      // Opening the inbox marks everything read.
      await _service.markRead(items);
    } catch (e) {
      debugPrint('Notifications error: $e');
      if (mounted) setState(() => _error = tr('Unable to load messages.'));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String when(DateTime? d) => d == null
      ? ''
      : '${d.day.toString().padLeft(2, '0')}/'
            '${d.month.toString().padLeft(2, '0')}/${d.year}';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(title: Text(tr('Messages'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text(_error!))
          : _items.isEmpty
          ? Center(
              child: Text(
                tr('No messages yet.'),
                style: const TextStyle(color: AppTheme.secondaryText),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                for (final n in _items)
                  Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      leading: Icon(
                        switch (n.type) {
                          AppNotification.invoice => Icons.receipt_long,
                          AppNotification.payment => Icons.payments,
                          _ => Icons.edit_calendar,
                        },
                        color: n.read ? AppTheme.secondaryText : AppTheme.primary,
                      ),
                      title: Text(
                        n.text,
                        style: TextStyle(
                          fontWeight: n.read ? FontWeight.normal : FontWeight.bold,
                        ),
                      ),
                      subtitle: Text(when(n.createdAt)),
                    ),
                  ),
              ],
            ),
    );
  }
}
