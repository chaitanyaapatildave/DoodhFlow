import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../customers/models/customer_model.dart';

import '../models/delivery_resolution_model.dart';
import '../models/customer_rate_history_model.dart';
import '../services/delivery_resolution_service.dart';
import '../../../core/l10n/app_language.dart';

class DeliveryResolutionScreen extends StatefulWidget {
  final CustomerModel customer;
  final String deliveryDate;

  const DeliveryResolutionScreen({
    super.key,
    required this.customer,
    required this.deliveryDate,
  });

  @override
  State<DeliveryResolutionScreen> createState() =>
      _DeliveryResolutionScreenState();
}

class _DeliveryResolutionScreenState extends State<DeliveryResolutionScreen> {
  final DeliveryResolutionService _service = DeliveryResolutionService();

  final _formKey = GlobalKey<FormState>();

  final _quantityController = TextEditingController();

  final _reasonController = TextEditingController();

  DeliveryResolutionType _type = DeliveryResolutionType.delivered;

  bool _loading = false;

  bool _historyLoading = true;

  String? _historyError;

  CustomerRateHistoryModel? _history;

  Map<String, dynamic>? _prepared;

  // ==========================================
  // 1. SCREEN STATE
  // ==========================================

  bool get needsHistory => _type != DeliveryResolutionType.holiday;

  bool get canReview =>
      !_loading && (!needsHistory || (!_historyLoading && _history != null));

  bool get isDelivered => _type == DeliveryResolutionType.delivered;

  @override
  void initState() {
    super.initState();
    loadHistory();
  }

  // ==========================================
  // 2. LOAD VERIFIED HISTORICAL SETTINGS
  // ==========================================

  Future<void> loadHistory() async {
    if (_loading) return;

    setState(() {
      _historyLoading = true;
      _historyError = null;
      _history = null;
      _prepared = null;
    });

    try {
      final history = await _service.getVerifiedHistoricalSettings(
        customerId: widget.customer.id,
        deliveryDate: widget.deliveryDate,
      );

      if (!mounted) return;

      setState(() {
        _history = history;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _historyError = e is StateError
            ? e.message.toString()
            : tr('Unable to load historical settings. '
                  'Please retry.');
      });
    } finally {
      if (mounted) {
        setState(() {
          _historyLoading = false;
        });
      }
    }
  }

  // ==========================================
  // 3. DISPOSE CONTROLLERS
  // ==========================================

  @override
  void dispose() {
    _quantityController.dispose();
    _reasonController.dispose();

    super.dispose();
  }

  // ==========================================
  // 4. QUANTITY AND BILLING CALCULATION
  // ==========================================

  int? parseBaseUnit(String text, int decimals) {
    final value = text.trim();

    final pattern = RegExp('^\\d+(\\.\\d{1,$decimals})?\$');

    if (!pattern.hasMatch(value)) {
      return null;
    }

    final parts = value.split('.');

    final multiplier = decimals == 3 ? 1000 : 100;

    final whole = int.tryParse(parts.first);

    if (whole == null || whole > 100000) {
      return null;
    }

    final fraction = parts.length == 2
        ? int.parse(parts[1].padRight(decimals, '0'))
        : 0;

    return whole * multiplier + fraction;
  }

  int get quantityMl => parseBaseUnit(_quantityController.text, 3) ?? 0;

  int get ratePaise => _history?.ratePaise ?? 0;

  int get totalPaise {
    if (!isDelivered ||
        quantityMl <= 0 ||
        quantityMl > 100000 ||
        ratePaise <= 0 ||
        ratePaise > 100000) {
      return 0;
    }

    return (quantityMl * ratePaise + 500) ~/ 1000;
  }

  String money(int paise) {
    return '\u20B9${(paise / 100).toStringAsFixed(2)}';
  }

  // ==========================================
  // 5. RESET REVIEW
  // ==========================================

  void resetReview() {
    setState(() {
      _prepared = null;
    });
  }

  // ==========================================
  // 6. REVIEW DELIVERY CORRECTION
  // ==========================================

  Future<void> reviewCorrection() async {
    if (!canReview) return;

    if (!_formKey.currentState!.validate()) {
      return;
    }

    final resolution = DeliveryResolutionModel(
      customerId: widget.customer.id,
      deliveryDate: widget.deliveryDate,
      type: _type,
      quantityMl: isDelivered ? quantityMl : 0,
      ratePaise: isDelivered ? ratePaise : 0,
      reason: _reasonController.text.trim(),
    );

    if (!resolution.isValid) {
      showMessage('Invalid resolution details.', AppTheme.error);

      return;
    }

    FocusScope.of(context).unfocus();

    setState(() {
      _loading = true;
      _prepared = null;
    });

    try {
      final result = await _service.prepareResolution(resolution);

      if (!mounted) return;

      setState(() {
        _prepared = result;
      });

      showMessage('Correction prepared for review.', AppTheme.success);
    } catch (e) {
      debugPrint('Delivery resolution error: $e');

      if (!mounted) return;

      showMessage(
        e is StateError
            ? e.message.toString()
            : tr('Unable to review delivery correction.'),
        AppTheme.error,
      );
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  // ==========================================
  // 7. SHOW MESSAGE
  // ==========================================

  void showMessage(String message, Color color) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message), backgroundColor: color));
  }

  // ==========================================
  // 8. MAIN SCREEN
  // ==========================================

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_loading,
      child: Scaffold(
        backgroundColor: AppTheme.background,

        appBar: AppBar(title: Text(tr('Resolve Missing Delivery'))),

        body: SafeArea(
          child: Form(
            key: _formKey,

            child: ListView(
              padding: const EdgeInsets.all(16),

              children: [
                buildCustomerCard(),

                const SizedBox(height: 16),

                buildStatusCard(),

                if (needsHistory) ...[
                  const SizedBox(height: 16),

                  buildHistoryCard(),
                ],

                if (isDelivered && _history != null) ...[
                  const SizedBox(height: 16),

                  buildQuantityFields(),
                ],

                const SizedBox(height: 16),

                buildReasonField(),

                const SizedBox(height: 16),

                buildAmountCard(),

                const SizedBox(height: 20),

                FilledButton.icon(
                  onPressed: canReview ? reviewCorrection : null,

                  icon: _loading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.fact_check_outlined),

                  label: Text(_loading ? tr('Validating...') : tr('Review Correction')),
                ),

                if (_prepared != null) ...[
                  const SizedBox(height: 16),

                  buildReviewCard(),
                ],

                const SizedBox(height: 20),

                Text(tr('Review only. No delivery records '
                  'will be saved until secure '
                  'correction saving is enabled.'),

                  textAlign: TextAlign.center,

                  style: TextStyle(color: AppTheme.secondaryText, fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ==========================================
  // 9. CUSTOMER INFORMATION CARD
  // ==========================================

  Widget buildCustomerCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),

        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,

          children: [
            Text(
              widget.customer.name,

              style: const TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.bold,
                color: AppTheme.navy,
              ),
            ),

            const SizedBox(height: 12),

            Row(
              children: [
                const Icon(
                  Icons.calendar_today_outlined,
                  color: AppTheme.primary,
                ),

                const SizedBox(width: 10),

                Text(widget.deliveryDate),
              ],
            ),

            const SizedBox(height: 12),

            Text(tr('Missing Delivery Record'),

              style: TextStyle(
                color: AppTheme.error,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ==========================================
  // 10. DELIVERY STATUS CARD
  // ==========================================

  Widget buildStatusCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),

        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,

          children: [
            Text(tr('Actual Delivery Status'),

              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: AppTheme.navy,
              ),
            ),

            const SizedBox(height: 12),

            statusOption(
              DeliveryResolutionType.delivered,
              'Delivered',
              Icons.check_circle_outline,
              AppTheme.success,
            ),

            statusOption(
              DeliveryResolutionType.missed,
              'Missed - No Charge',
              Icons.cancel_outlined,
              AppTheme.error,
            ),

            statusOption(
              DeliveryResolutionType.holiday,
              'Verify Approved Holiday',
              Icons.event_busy_outlined,
              const Color(0xFFD97706),
            ),
          ],
        ),
      ),
    );
  }

  // ==========================================
  // 11. STATUS SELECTION
  // ==========================================

  Widget statusOption(
    DeliveryResolutionType type,
    String label,
    IconData icon,
    Color color,
  ) {
    return ListTile(
      contentPadding: EdgeInsets.zero,

      leading: Icon(icon, color: color),

      title: Text(label),

      trailing: Icon(
        _type == type
            ? Icons.radio_button_checked
            : Icons.radio_button_unchecked,

        color: _type == type ? AppTheme.primary : AppTheme.secondaryText,
      ),

      onTap: _loading
          ? null
          : () {
              setState(() {
                _type = type;
                _prepared = null;
              });
            },
    );
  }

  // ==========================================
  // 12. HISTORICAL SETTINGS CARD
  // ==========================================

  Widget buildHistoryCard() {
    final history = _history;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),

        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,

          children: [
            Text(tr('Historical Settings'),

              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),

            const SizedBox(height: 12),

            if (_historyLoading)
              Row(
                children: [
                  SizedBox(
                    width: 20,
                    height: 20,

                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),

                  SizedBox(width: 12),

                  Expanded(child: Text(tr('Verifying historical settings...'))),
                ],
              )
            else if (history == null) ...[
              Text(
                _historyError ?? tr('Verified history unavailable.'),

                style: const TextStyle(color: AppTheme.error),
              ),

              const SizedBox(height: 8),

              OutlinedButton.icon(
                onPressed: _loading ? null : loadHistory,

                icon: const Icon(Icons.refresh),

                label: Text(tr('Retry Verification')),
              ),
            ] else ...[
              Text(tr('Verified historical settings'),

                style: TextStyle(
                  color: AppTheme.success,
                  fontWeight: FontWeight.bold,
                ),
              ),

              const SizedBox(height: 8),

              Text('Effective date: '
                '${history.effectiveDate}',
              ),

              Text('Product ID: ${history.productId}'),

              Text('Milkman ID: ${history.milkmanId}'),

              Text('Scheduled quantity: '
                '${(history.dailyQuantityMl / 1000).toStringAsFixed(3)} L',
              ),

              Text('Rate: ${money(history.ratePaise)}/L'),
            ],
          ],
        ),
      ),
    );
  }

  // ==========================================
  // 13. ACTUAL QUANTITY AND READ-ONLY RATE
  // ==========================================

  Widget buildQuantityFields() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),

        child: Column(
          children: [
            TextFormField(
              controller: _quantityController,

              enabled: !_loading,

              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),

              decoration: InputDecoration(
                labelText: tr('Actual Milk Quantity (L)'),

                border: OutlineInputBorder(),

                prefixIcon: Icon(Icons.water_drop_outlined),
              ),

              onChanged: (_) => resetReview(),

              validator: (_) {
                if (quantityMl <= 0 || quantityMl > 100000) {
                  return tr('Enter 0.001 to 100 litres.');
                }

                return null;
              },
            ),

            const SizedBox(height: 16),

            InputDecorator(
              decoration: InputDecoration(
                labelText: tr('Verified Historical Rate (Rs/L)'),

                border: OutlineInputBorder(),

                prefixIcon: Icon(Icons.lock_outline),
              ),

              child: Text(money(ratePaise)),
            ),

            const SizedBox(height: 12),

            Text(tr('Enter actual delivered quantity. '
              'The historical rate cannot be edited.'),

              style: TextStyle(color: AppTheme.secondaryText, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  // ==========================================
  // 14. CORRECTION REASON
  // ==========================================

  Widget buildReasonField() {
    return TextFormField(
      controller: _reasonController,

      enabled: !_loading,

      minLines: 3,
      maxLines: 5,
      maxLength: 300,

      decoration: InputDecoration(
        labelText: tr('Correction Reason'),

        hintText: tr('Explain the missing record...'),

        border: OutlineInputBorder(),

        filled: true,

        fillColor: Colors.white,
      ),

      onChanged: (_) => resetReview(),

      validator: (value) {
        final reason = value?.trim() ?? '';

        if (reason.length < 5) {
          return tr('Enter at least 5 characters.');
        }

        if (reason.length > 300) {
          return tr('Maximum 300 characters.');
        }

        return null;
      },
    );
  }

  // ==========================================
  // 15. CALCULATED BILLING AMOUNT
  // ==========================================

  Widget buildAmountCard() {
    return Container(
      padding: const EdgeInsets.all(20),

      decoration: BoxDecoration(
        color: AppTheme.navy,

        borderRadius: BorderRadius.circular(18),
      ),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          Text(tr('Calculated Delivery Amount'),

            style: TextStyle(color: Colors.white70),
          ),

          const SizedBox(height: 10),

          Text(
            isDelivered && _history == null ? 'Unavailable' : money(totalPaise),

            style: const TextStyle(
              color: Colors.white,
              fontSize: 30,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // 16. VERIFIED CORRECTION REVIEW
  // ==========================================

  Widget buildReviewCard() {
    final result = _prepared!;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),

        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,

          children: [
            Text(tr('Correction Review'),

              style: TextStyle(
                color: AppTheme.success,
                fontSize: 19,
                fontWeight: FontWeight.bold,
              ),
            ),

            const SizedBox(height: 12),

            Text('Status: ${result['status']}'),

            Text('Date: ${result['deliveryDate']}'),

            Text('Amount: '
              '${money(result['totalPaise'] as int)}',
            ),

            const SizedBox(height: 10),

            Text('Reason: ${result['reason']}'),

            if (result['historicalRateVerified'] == true) ...[
              Text('History date: '
                '${result['historyEffectiveDate']}',
              ),

              Text('Product ID: ${result['productId']}'),

              Text('Milkman ID: ${result['milkmanId']}'),

              Text('Scheduled quantity: '
                '${result['scheduledQuantityMl']} ml',
              ),

              Text('Historical rate: '
                '${money(result['historicalRatePaise'] as int)}/L',
              ),
            ],

            const Divider(height: 28),

            Text(tr('Review validation passed. '
              'This correction has not been saved.'),

              style: TextStyle(color: AppTheme.secondaryText),
            ),

            const SizedBox(height: 12),

            SizedBox(
              width: double.infinity,

              child: FilledButton.icon(
                onPressed: null,

                icon: const Icon(Icons.save_outlined),

                label: Text(tr('Save Correction')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
