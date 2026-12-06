import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../customers/models/customer_model.dart';
import '../models/holiday_model.dart';
import '../services/holiday_service.dart';
import '../../../core/l10n/app_language.dart';

class ManageHolidayScreen extends StatefulWidget {
  final CustomerModel customer;

  const ManageHolidayScreen({super.key, required this.customer});

  @override
  State<ManageHolidayScreen> createState() => _ManageHolidayScreenState();
}

class _ManageHolidayScreenState extends State<ManageHolidayScreen> {
  final HolidayService _service = HolidayService();

  List<HolidayModel> _holidays = [];

  bool _loading = true;
  bool _saving = false;

  String? _error;

  @override
  void initState() {
    super.initState();
    loadHolidays();
  }

  Future<void> loadHolidays() async {
    if (!mounted) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final holidays = await _service.getCustomerHolidays(widget.customer.id);

      if (!mounted) return;

      setState(() {
        _holidays = holidays;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _error = tr('Unable to load holidays.');
      });
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  bool canCancel(HolidayModel holiday) {
    final today = HolidayService.formatDate(DateTime.now());

    return holiday.isApproved && holiday.startDate.compareTo(today) > 0;
  }

  Future<void> cancelHoliday(HolidayModel holiday) async {
    if (_saving || !canCancel(holiday)) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(tr('Cancel Holiday?')),
          content: Text(tr('Cancel holiday from {start} to {end}?', {'start': holiday.startDate, 'end': holiday.endDate}),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(tr('No')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(tr('Yes, Cancel')),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;

    setState(() => _saving = true);

    try {
      await _service.cancelHoliday(holiday.id);

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Holiday cancelled successfully.'))),
      );

      await loadHolidays();
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e is StateError
                ? e.message.toString()
                : tr('Unable to cancel holiday.'),
          ),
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
          title: Text(tr('Manage Holidays')),
          actions: [
            IconButton(
              onPressed: _loading || _saving ? null : loadHolidays,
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
                    onPressed: loadHolidays,
                    child: Text('$_error Retry'),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: loadHolidays,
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

                      if (_holidays.isEmpty)
                        Padding(
                          padding: EdgeInsets.all(30),
                          child: Center(child: Text(tr('No holidays found.'))),
                        ),

                      ..._holidays.map(buildHolidayCard),
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  Widget buildHolidayCard(HolidayModel holiday) {
    final color = holiday.isCancelled
        ? AppTheme.error
        : holiday.isApproved
        ? AppTheme.success
        : AppTheme.secondaryText;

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
                  Icons.calendar_month_outlined,
                  color: AppTheme.primary,
                ),

                const SizedBox(width: 10),

                Expanded(
                  child: Text(
                    '${holiday.totalDays} Days Holiday',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),

                Text(
                  holiday.status.toUpperCase(),
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
              ],
            ),

            const Divider(height: 26),

            Text('From: ${holiday.startDate}'),

            const SizedBox(height: 8),

            Text('To: ${holiday.endDate}'),

            if (holiday.reason.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('Reason: ${holiday.reason}'),
            ],

            if (canCancel(holiday)) ...[
              const SizedBox(height: 16),

              SizedBox(
                width: double.infinity,

                child: OutlinedButton.icon(
                  onPressed: _saving ? null : () => cancelHoliday(holiday),

                  icon: const Icon(
                    Icons.cancel_outlined,
                    color: AppTheme.error,
                  ),

                  label: Text(tr('Cancel Holiday'),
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
