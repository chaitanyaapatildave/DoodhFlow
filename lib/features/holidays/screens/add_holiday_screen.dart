import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../customers/models/customer_model.dart';
import '../services/holiday_service.dart';
import '../../../core/l10n/app_language.dart';

class AddHolidayScreen extends StatefulWidget {
  final CustomerModel customer;

  const AddHolidayScreen({super.key, required this.customer});

  @override
  State<AddHolidayScreen> createState() => _AddHolidayScreenState();
}

class _AddHolidayScreenState extends State<AddHolidayScreen> {
  final HolidayService _service = HolidayService();

  final TextEditingController _reasonController = TextEditingController();

  DateTime _startDate = DateTime.now();
  DateTime _endDate = DateTime.now();

  bool _saving = false;

  int get totalDays {
    final start = DateTime.utc(
      _startDate.year,
      _startDate.month,
      _startDate.day,
    );

    final end = DateTime.utc(_endDate.year, _endDate.month, _endDate.day);

    return end.difference(start).inDays + 1;
  }

  double get pausedMilk => totalDays * widget.customer.dailyLitres;

  double get estimatedSavings => pausedMilk * widget.customer.rate;

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  Future<void> selectStartDate() async {
    final today = DateTime.now();

    final date = await showDatePicker(
      context: context,
      initialDate: _startDate.isBefore(DateUtils.dateOnly(today))
          ? today
          : _startDate,
      firstDate: DateUtils.dateOnly(today),
      lastDate: DateTime(today.year + 1, today.month, today.day),
    );

    if (date == null || !mounted) return;

    setState(() {
      _startDate = date;

      if (_endDate.isBefore(date)) {
        _endDate = date;
      }
    });
  }

  Future<void> selectEndDate() async {
    final lastDate = DateTime(
      _startDate.year,
      _startDate.month,
      _startDate.day + 30,
    );

    final date = await showDatePicker(
      context: context,
      initialDate: _endDate.isAfter(lastDate) ? _startDate : _endDate,
      firstDate: DateUtils.dateOnly(_startDate),
      lastDate: lastDate,
    );

    if (date == null || !mounted) return;

    setState(() {
      _endDate = date;
    });
  }

  Future<void> saveHoliday() async {
    if (_saving) return;

    if (!widget.customer.isActive) {
      showMessage('Customer is inactive.');
      return;
    }

    if (totalDays < 1 || totalDays > 31) {
      showMessage('Select a holiday between 1 and 31 days.');
      return;
    }

    setState(() => _saving = true);

    try {
      await _service.addHoliday(
        customerId: widget.customer.id,
        startDate: _startDate,
        endDate: _endDate,
        reason: _reasonController.text,
      );

      if (!mounted) return;

      showMessage('Holiday saved successfully.', success: true);

      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;

      debugPrint('Holiday save error: $e');

      showMessage(
        e is StateError ? e.message.toString() : tr('Unable to save holiday.'),
      );
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  void showMessage(String message, {bool success = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: success ? AppTheme.success : AppTheme.error,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        backgroundColor: AppTheme.background,

        appBar: AppBar(
          title: Text(tr('Add Holiday'),
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
        ),

        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),

            children: [
              buildCustomerCard(),

              const SizedBox(height: 20),

              buildDateCard('Holiday Start Date', _startDate, selectStartDate),

              const SizedBox(height: 12),

              buildDateCard('Holiday End Date', _endDate, selectEndDate),

              const SizedBox(height: 20),

              TextField(
                controller: _reasonController,
                enabled: !_saving,
                maxLength: 200,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: tr('Reason (Optional)'),
                  hintText: tr('Travel, vacation, etc.'),
                  prefixIcon: Icon(Icons.notes_outlined),
                ),
              ),

              const SizedBox(height: 16),

              buildHolidaySummary(),

              const SizedBox(height: 24),

              SizedBox(
                height: 54,
                child: FilledButton.icon(
                  onPressed: _saving ? null : saveHoliday,

                  icon: _saving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.event_available),

                  label: Text(_saving ? tr('Saving Holiday...') : tr('Save Holiday')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget buildCustomerCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Row(
          children: [
            const CircleAvatar(
              radius: 28,
              backgroundColor: Color(0xFFDBEAFE),
              child: Icon(
                Icons.person_outline,
                color: AppTheme.primary,
                size: 30,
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
                      fontSize: 19,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.navy,
                    ),
                  ),

                  const SizedBox(height: 6),

                  Text(widget.customer.area),

                  const SizedBox(height: 6),

                  Text(
                    '${widget.customer.dailyLitres} L/day'
                    ' • '
                    '\u20B9${widget.customer.rate.toStringAsFixed(2)}/L',
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget buildDateCard(String title, DateTime date, VoidCallback onTap) {
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.all(14),

        leading: const Icon(
          Icons.calendar_month_outlined,
          color: AppTheme.primary,
        ),

        title: Text(title),

        subtitle: Text(
          HolidayService.formatDate(date),
          style: const TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 17,
            color: AppTheme.navy,
          ),
        ),

        trailing: const Icon(Icons.chevron_right),

        onTap: _saving ? null : onTap,
      ),
    );
  }

  Widget buildHolidaySummary() {
    return Container(
      padding: const EdgeInsets.all(20),

      decoration: BoxDecoration(
        color: const Color(0xFFFEF3C7),
        borderRadius: BorderRadius.circular(18),
      ),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          Text(tr('Holiday Summary'),
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.bold,
              color: Color(0xFF92400E),
            ),
          ),

          const SizedBox(height: 16),

          summaryRow('Total Holiday Days', '$totalDays Days'),

          summaryRow(
            'Estimated Milk Paused',
            '${pausedMilk.toStringAsFixed(2)} L',
          ),

          summaryRow(
            'Estimated Charges Avoided',
            '\u20B9${estimatedSavings.toStringAsFixed(2)}',
          ),

          const SizedBox(height: 10),

          Text(tr('Estimates use the current milk plan.'),
            style: TextStyle(color: Color(0xFF92400E), fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget summaryRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),

      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(color: Color(0xFF92400E)),
            ),
          ),

          Text(
            value,
            style: const TextStyle(
              color: Color(0xFF92400E),
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}
