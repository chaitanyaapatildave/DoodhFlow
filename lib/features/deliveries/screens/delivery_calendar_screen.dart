import '../../billing/screens/monthly_bill_preview_screen.dart';
import '../../extra_orders/screens/manage_extra_orders_screen.dart';
import '../../extra_orders/screens/add_extra_order_screen.dart';
import '../../holidays/screens/manage_holiday_screen.dart';
import '../../holidays/models/holiday_model.dart';
import '../../holidays/services/holiday_service.dart';
import '../../holidays/screens/add_holiday_screen.dart';
import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../customers/models/customer_model.dart';
import '../models/delivery_model.dart';
import '../services/delivery_service.dart';
import '../../../core/l10n/app_language.dart';

class DeliveryCalendarScreen extends StatefulWidget {
  final CustomerModel customer;

  const DeliveryCalendarScreen({super.key, required this.customer});

  @override
  State<DeliveryCalendarScreen> createState() => _DeliveryCalendarScreenState();
}

class _DeliveryCalendarScreenState extends State<DeliveryCalendarScreen> {
  final DeliveryService _service = DeliveryService();

  final HolidayService _holidayService = HolidayService();

  List<HolidayModel> _holidays = [];

  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);

  int _selectedDay = DateTime.now().day;

  Map<String, DeliveryModel> _records = {};

  bool _loading = true;
  String? _error;

  static const _monthNames = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  @override
  void initState() {
    super.initState();
    openLatestMonth();
  }

  /// Opens on this month, or, when it has no records, on the latest
  /// month that has some (for example history imported from Excel).
  Future<void> openLatestMonth() async {
    await loadCalendar();
    if (!mounted || _records.isNotEmpty || _error != null) return;
    try {
      final latest = await _service.latestDeliveryMonth(widget.customer.id);
      if (!mounted || latest == null || latest == _month) return;
      final now = DateTime.now();
      if (latest.isAfter(DateTime(now.year, now.month))) return;
      setState(() {
        _month = latest;
        _selectedDay = 1;
      });
      await loadCalendar();
    } catch (e) {
      debugPrint('Calendar month lookup error: $e');
    }
  }

  // LOAD MONTHLY FIREBASE RECORDS

  Future<void> loadCalendar() async {
    if (!mounted) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final records = await _service.getMonthlyDeliveries(
        customerId: widget.customer.id,
        year: _month.year,
        month: _month.month,
      );

      final holidays = await _holidayService.getMonthlyHolidays(
        customerId: widget.customer.id,
        year: _month.year,
        month: _month.month,
      );

      if (!mounted) return;

      setState(() {
        _holidays = holidays;

        _records = {for (final record in records) record.date: record};
      });
    } catch (e) {
      debugPrint('Calendar loading error: $e');

      if (mounted) {
        setState(() {
          _error = tr('Unable to load delivery calendar.');
        });
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  // MONTH NAVIGATION

  Future<void> changeMonth(int value) async {
    if (_loading) return;

    setState(() {
      _month = DateTime(_month.year, _month.month + value);

      _selectedDay = 1;
      _records = {};
    });

    await loadCalendar();
  }

  int get daysInMonth => DateTime(_month.year, _month.month + 1, 0).day;

  int get firstDayOffset => DateTime(_month.year, _month.month, 1).weekday - 1;

  DeliveryModel? recordForDay(int day) {
    final date = DateTime(_month.year, _month.month, day);

    return _records[DeliveryService.formatDate(date)];
  }

  // MONTHLY SUMMARY

  int get deliveredDays => _records.values.where((r) => r.isDelivered).length;

  int get holidayDays => List.generate(
    daysInMonth,
    (index) => index + 1,
  ).where((day) => calendarStatus(day) == 'holiday').length;

  bool isHolidayDate(int day) {
    final date = DateTime(_month.year, _month.month, day);

    return _holidays.any((holiday) => holiday.coversDate(date));
  }

  String calendarStatus(int day) {
    final record = recordForDay(day);

    if (record?.isDelivered == true) {
      return 'delivered';
    }

    if (isHolidayDate(day)) {
      return 'holiday';
    }

    return record?.status ?? 'unknown';
  }

  int get missedDays => List.generate(
    daysInMonth,
    (index) => index + 1,
  ).where((day) => calendarStatus(day) == 'missed').length;

  int get pendingDays => List.generate(
    daysInMonth,
    (index) => index + 1,
  ).where((day) => calendarStatus(day) == 'pending').length;

  double get totalMilk =>
      _records.values
          .where((r) => r.isDelivered)
          .fold<int>(0, (total, record) => total + record.deliveredQuantityMl) /
      1000;

  double get totalAmount =>
      _records.values.fold<int>(
        0,
        (total, record) => total + record.totalAmountPaise,
      ) /
      100;

  // STATUS COLORS

  Color statusColor(String status) {
    switch (status) {
      case 'delivered':
        return AppTheme.success;
      case 'holiday':
        return const Color(0xFFD97706);
      case 'missed':
        return AppTheme.error;
      case 'pending':
        return const Color(0xFFEA580C);
      default:
        return AppTheme.secondaryText;
    }
  }

  Color statusBackground(String status) {
    switch (status) {
      case 'delivered':
        return const Color(0xFFDCFCE7);
      case 'holiday':
        return const Color(0xFFFEF3C7);
      case 'missed':
        return const Color(0xFFFEE2E2);
      case 'pending':
        return const Color(0xFFFFEDD5);
      default:
        return const Color(0xFFF1F5F9);
    }
  }

  IconData statusIcon(String status) {
    switch (status) {
      case 'delivered':
        return Icons.check_circle;
      case 'holiday':
        return Icons.event_busy_outlined;
      case 'missed':
        return Icons.cancel_outlined;
      case 'pending':
        return Icons.radio_button_unchecked;
      default:
        return Icons.remove;
    }
  }

  // MAIN SCREEN

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: Text(tr('Delivery Calendar'),
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            tooltip: tr('Refresh calendar'),
            onPressed: _loading ? null : loadCalendar,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),

      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: buildCustomerHeader(),
            ),

            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: buildMonthSelector(),
            ),

            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                  ? buildError()
                  : RefreshIndicator(
                      onRefresh: loadCalendar,
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.all(16),
                        children: [
                          FilledButton.icon(
                            onPressed: () async {
                              final result = await Navigator.push<bool>(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => AddHolidayScreen(
                                    customer: widget.customer,
                                  ),
                                ),
                              );

                              if (result == true && mounted) {
                                await loadCalendar();
                              }
                            },
                            icon: const Icon(Icons.event_busy_outlined),
                            label: Text(tr('Add Holiday')),
                          ),

                          const SizedBox(height: 16),

                          OutlinedButton.icon(
                            onPressed: () async {
                              await Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => ManageHolidayScreen(
                                    customer: widget.customer,
                                  ),
                                ),
                              );

                              if (mounted) {
                                await loadCalendar();
                              }
                            },
                            icon: const Icon(Icons.calendar_month),
                            label: Text(tr('Manage Holidays')),
                          ),

                          const SizedBox(height: 12),

                          OutlinedButton.icon(
                            onPressed: widget.customer.isActive
                                ? () {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => AddExtraOrderScreen(
                                          customer: widget.customer,
                                        ),
                                      ),
                                    );
                                  }
                                : null,
                            icon: const Icon(Icons.add_shopping_cart),
                            label: Text(tr('Add Extra Order')),
                          ),

                          const SizedBox(height: 12),

                          OutlinedButton.icon(
                            onPressed: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => ManageExtraOrdersScreen(
                                    customer: widget.customer,
                                  ),
                                ),
                              );
                            },
                            icon: const Icon(Icons.shopping_bag_outlined),
                            label: Text(tr('Manage Extra Orders')),
                          ),

                          const SizedBox(height: 12),

                          FilledButton.icon(
                            onPressed: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => MonthlyBillPreviewScreen(
                                    customer: widget.customer,
                                  ),
                                ),
                              );
                            },
                            icon: const Icon(Icons.receipt_long),
                            label: Text(tr('View Monthly Bill')),
                          ),

                          const SizedBox(height: 12),

                          buildCalendar(),
                          const SizedBox(height: 16),
                          buildLegend(),
                          const SizedBox(height: 16),
                          buildSelectedDay(),
                          const SizedBox(height: 16),
                          buildMonthlySummary(),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  // CUSTOMER PROFILE

  Widget buildCustomerHeader() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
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
                  const SizedBox(height: 5),
                  Text(widget.customer.area),
                  const SizedBox(height: 5),
                  Text(tr('Current plan: {litres} L/day', {'litres': widget.customer.dailyLitres}),
                    style: const TextStyle(color: AppTheme.secondaryText),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // MONTH SELECTOR

  Widget buildMonthSelector() {
    return Card(
      child: Row(
        children: [
          IconButton(
            onPressed: _loading ? null : () => changeMonth(-1),
            icon: const Icon(Icons.chevron_left),
          ),

          Expanded(
            child: Text(
              '${_monthNames[_month.month - 1]} '
              '${_month.year}',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: AppTheme.navy,
              ),
            ),
          ),

          IconButton(
            onPressed: _loading ? null : () => changeMonth(1),
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
    );
  }

  // CALENDAR GRID

  Widget buildCalendar() {
    final totalCells = ((firstDayOffset + daysInMonth + 6) ~/ 7) * 7;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Row(
              children: [
                for (final day in [
                  'Mon',
                  'Tue',
                  'Wed',
                  'Thu',
                  'Fri',
                  'Sat',
                  'Sun',
                ])
                  Expanded(
                    child: Text(
                      day,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.secondaryText,
                      ),
                    ),
                  ),
              ],
            ),

            const SizedBox(height: 12),

            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: totalCells,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 7,
                mainAxisSpacing: 5,
                crossAxisSpacing: 5,
                childAspectRatio: 0.85,
              ),
              itemBuilder: (context, index) {
                final day = index - firstDayOffset + 1;

                if (day < 1 || day > daysInMonth) {
                  return const SizedBox.shrink();
                }

                return buildDayCell(day);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget buildDayCell(int day) {
    final status = calendarStatus(day);

    final selected = day == _selectedDay;

    return InkWell(
      borderRadius: BorderRadius.circular(10),

      onTap: () {
        setState(() => _selectedDay = day);
      },

      child: Container(
        decoration: BoxDecoration(
          color: statusBackground(status),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? AppTheme.primary : Colors.transparent,
            width: 2,
          ),
        ),

        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,

          children: [
            Text(
              '$day',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppTheme.navy,
              ),
            ),

            if (status != 'unknown')
              Icon(statusIcon(status), color: statusColor(status), size: 14),
          ],
        ),
      ),
    );
  }

  // CALENDAR LEGEND

  Widget buildLegend() {
    return Wrap(
      spacing: 14,
      runSpacing: 10,
      children: [
        legendItem('Delivered', 'delivered'),
        legendItem('Holiday', 'holiday'),
        legendItem('Missed', 'missed'),
        legendItem('Pending', 'pending'),
        legendItem('No record', 'unknown'),
      ],
    );
  }

  Widget legendItem(String title, String status) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(statusIcon(status), size: 17, color: statusColor(status)),
        const SizedBox(width: 5),
        Text(title, style: const TextStyle(fontSize: 12)),
      ],
    );
  }

  // SELECTED DATE DETAILS

  Widget buildSelectedDay() {
    final record = recordForDay(_selectedDay);

    final date = DateTime(_month.year, _month.month, _selectedDay);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              DeliveryService.formatDate(date),
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: AppTheme.navy,
              ),
            ),

            const Divider(height: 26),

            if (calendarStatus(_selectedDay) == 'holiday')
              Text(tr('Approved Holiday - No regular milk delivery.'))
            else if (record == null)
              Text(tr('No delivery record for this date.'))
            else ...[
              detailRow('Status', record.status.toUpperCase()),
              detailRow('Scheduled Milk', '${record.scheduledLitres} L'),
              detailRow('Delivered Milk', '${record.deliveredLitres} L'),
              detailRow(
                'Milk Rate',
                '\u20B9${record.rate.toStringAsFixed(2)}/L',
              ),
              detailRow(
                'Billable Amount',
                '\u20B9${record.totalAmount.toStringAsFixed(2)}',
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(color: AppTheme.secondaryText),
            ),
          ),
          Text(
            value,
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              color: AppTheme.navy,
            ),
          ),
        ],
      ),
    );
  }

  // MONTHLY SUMMARY CARD

  Widget buildMonthlySummary() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppTheme.navy,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('Monthly Summary'),
            style: TextStyle(
              color: Colors.white,
              fontSize: 19,
              fontWeight: FontWeight.bold,
            ),
          ),

          const SizedBox(height: 24),

          Row(
            children: [
              summaryItem('Delivered Days', '$deliveredDays'),
              summaryItem('Total Milk', '${totalMilk.toStringAsFixed(2)} L'),
            ],
          ),

          const SizedBox(height: 20),

          Row(
            children: [
              summaryItem('Holidays', '$holidayDays'),
              summaryItem('Missed', '$missedDays'),
              summaryItem('Pending', '$pendingDays'),
            ],
          ),

          const Divider(color: Colors.white24, height: 32),

          summaryItem(
            'Billable Amount',
            '\u20B9${totalAmount.toStringAsFixed(2)}',
          ),
        ],
      ),
    );
  }

  Widget summaryItem(String label, String value) {
    return ExpandedSummary(label: label, value: value);
  }

  Widget buildError() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.cloud_off_outlined, size: 60),
          const SizedBox(height: 16),
          Text(_error!),
          const SizedBox(height: 16),
          FilledButton(onPressed: loadCalendar, child: Text(tr('Try Again'))),
        ],
      ),
    );
  }
}

class ExpandedSummary extends StatelessWidget {
  final String label;
  final String value;

  const ExpandedSummary({super.key, required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(color: Colors.white70, fontSize: 12),
        ),
        const SizedBox(height: 6),
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }
}
