import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../services/milkman_service.dart';
import '../services/route_search.dart';
import '../../registrations/screens/my_registrations_screen.dart';
import '../../../core/l10n/app_language.dart';
import '../../../core/session/session_profile.dart';
import '../../auth/screens/change_password_screen.dart';
import '../../auth/services/auth_service.dart';

/// Today's delivery route for a signed-in milkman.
class MilkmanHomeScreen extends StatefulWidget {
  final String milkmanId;
  final String userName;
  final Future<void> Function() onLogout;

  const MilkmanHomeScreen({
    super.key,
    required this.milkmanId,
    required this.userName,
    required this.onLogout,
  });

  @override
  State<MilkmanHomeScreen> createState() => _MilkmanHomeScreenState();
}

class _MilkmanHomeScreenState extends State<MilkmanHomeScreen> {
  final MilkmanService _service = MilkmanService();

  RouteSummary? _route;
  bool _loading = true;
  String? _error;

  /// Customer currently being saved, to disable its buttons.
  String? _busyCustomerId;

  StopStatus? _filter;

  /// Customer search on the route (name, address, area or mobile).
  final TextEditingController _search = TextEditingController();
  String _query = '';

  StreamSubscription<RouteSummary>? _subscription;

  @override
  void initState() {
    super.initState();
    loadRoute();
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _search.dispose();
    super.dispose();
  }

  /// (Re)starts the live route. Works offline from the phone's cache.
  Future<void> loadRoute() async {
    if (!mounted) return;

    await _subscription?.cancel();

    setState(() {
      _loading = true;
      _error = null;
    });

    _subscription = _service.watchTodayRoute(widget.milkmanId).listen(
      (route) {
        if (!mounted) return;

        setState(() {
          _route = route;
          _loading = false;
        });
      },
      onError: (Object e) {
        debugPrint('Milkman route error: $e');

        if (!mounted) return;

        setState(() {
          _loading = false;
          _error = _route == null
              ? tr('Unable to load today\'s route. Connect to the internet '
                    'once so the route can be saved on this phone.')
              : null;
        });
      },
    );
  }

  /// A queued change was rejected by the server once it synced.
  void onSyncError(Object e) {
    debugPrint('Milkman sync error: $e');

    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 8),
        content: Text(
          tr('A delivery saved offline could not be synced: {error}', {'error': errorMessage(e)}),
        ),
      ),
    );
  }

  String litres(int ml) => '${(ml / 1000).toStringAsFixed(ml % 1000 == 0 ? 0 : 2)} L';

  String errorMessage(Object e) {
    if (e is StateError) return e.message.toString();

    if (e is FirebaseException && e.code == 'permission-denied') {
      return tr('Not allowed. Ask the owner to check your account.');
    }

    return tr('Something went wrong. Please try again.');
  }

  Future<void> runAction(
    String customerId,
    Future<SaveResult> Function() action,
    String done,
  ) async {
    setState(() => _busyCustomerId = customerId);

    try {
      final result = await action();

      if (!mounted) return;

      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              result == SaveResult.queuedOffline
                  ? '$done ${tr('Saved on phone - will sync when online.')}'
                  : done,
            ),
          ),
        );
    } catch (e) {
      debugPrint('Milkman action error: $e');

      if (!mounted) return;

      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(errorMessage(e))));
    } finally {
      if (mounted) setState(() => _busyCustomerId = null);
    }
  }

  Future<void> changeQuantity(RouteStop stop) async {
    final controller = TextEditingController(
      text: stop.status == StopStatus.delivered
          ? '${stop.delivery!.deliveredQuantityMl}'
          : '${stop.customer.dailyQuantityMl}',
    );

    final quantity = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Change quantity - {name}', {'name': stop.customer.name})),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: tr('Delivered quantity'),
            suffixText: 'ml',
            helperText: tr('Enter 0 to undo this delivery'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            onPressed: () {
              final value = int.tryParse(controller.text.trim());

              if (value == null || value < 0 || value > 100000) return;

              Navigator.pop(context, value);
            },
            child: Text(tr('Save')),
          ),
        ],
      ),
    );

    // Dialog is still animating closed; dispose afterwards.
    Future.delayed(const Duration(milliseconds: 500), controller.dispose);

    if (quantity == null || !mounted) return;

    await runAction(
      stop.customer.id,
      () => _service.setQuantity(stop, quantity, onSyncError: onSyncError),
      quantity == 0
          ? tr('Delivery undone for {name}.', {'name': stop.customer.name})
          : tr('Updated to {qty} for {name}.', {'qty': litres(quantity), 'name': stop.customer.name}),
    );
  }

  Future<void> confirmLogout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Logout')),
        content: Text(tr('Are you sure you want to logout?')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Logout')),
          ),
        ],
      ),
    );

    if (confirmed == true) await widget.onLogout();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: Text(tr('Today\'s Deliveries')),
        actions: [
          ProfileButton(
            onChangePassword: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => ChangePasswordScreen(
                  changePassword: AuthService().changePassword,
                ),
              ),
            ),
            onLogout: confirmLogout,
          ),
          IconButton(
            key: const Key('openAddCustomer'),
            tooltip: tr('Add Customer'),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => MyRegistrationsScreen(
                  milkmanId: widget.milkmanId,
                  milkmanName: widget.userName,
                ),
              ),
            ),
            icon: const Icon(Icons.person_add_alt_1),
          ),
          IconButton(
            tooltip: tr('Refresh'),
            onPressed: _loading ? null : loadRoute,
            icon: const Icon(Icons.refresh),
          ),
          const LanguageButton(),
        ],
      ),
      body: SafeArea(
        child: _loading && _route == null
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? buildError()
            : RefreshIndicator(onRefresh: loadRoute, child: buildRoute()),
      ),
    );
  }

  Widget buildRoute() {
    final route = _route!;

    final stops = route.stops
        .where((s) => _filter == null || s.status == _filter)
        .where((s) => RouteSearch.matches(s.customer, _query))
        .toList();

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: [
        if (route.fromCache || route.pendingSyncCount > 0)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF7ED),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFD97706)),
            ),
            child: Row(
              children: [
                Icon(
                  route.fromCache ? Icons.cloud_off : Icons.cloud_upload,
                  color: const Color(0xFFD97706),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    [
                      if (route.fromCache)
                        tr('Offline - you can keep marking deliveries.'),
                      if (route.pendingSyncCount > 0)
                        tr('{count} waiting to sync. Go online before midnight.', {'count': route.pendingSyncCount}),
                    ].join(' '),
                  ),
                ),
              ],
            ),
          ),

        buildHeader(route),

        const SizedBox(height: 16),

        TextField(
          key: const Key('routeSearch'),
          controller: _search,
          onChanged: (v) => setState(() => _query = v),
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: tr('Search customer by name, address or mobile'),
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _query.isEmpty
                ? null
                : IconButton(
                    tooltip: tr('Clear'),
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(() {
                      _search.clear();
                      _query = '';
                    }),
                  ),
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: AppTheme.border),
            ),
          ),
        ),

        const SizedBox(height: 12),

        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            filterChip(tr('All'), null, route.stops.length),
            filterChip(tr('To deliver'), StopStatus.toDeliver,
                route.count(StopStatus.toDeliver)),
            filterChip(tr('Delivered'), StopStatus.delivered,
                route.count(StopStatus.delivered)),
            filterChip(tr('Holiday'), StopStatus.holiday,
                route.count(StopStatus.holiday)),
            filterChip(tr('Undone'), StopStatus.skipped,
                route.count(StopStatus.skipped)),
          ],
        ),

        const SizedBox(height: 12),

        if (route.stops.isEmpty && route.upcoming.isEmpty)
          emptyState(tr('No customers are assigned to you yet.'))
        else if (route.stops.isEmpty)
          emptyState(tr('Nothing to deliver today.'))
        else if (stops.isEmpty)
          emptyState(
            _query.trim().isEmpty
                ? tr('Nothing in this list.')
                : tr('No customer matches "{query}".', {'query': _query.trim()}),
          )
        else
          ...stops.map(buildStop),

        // Approved customers whose delivery has not started yet.
        if (route.upcoming.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(
            tr('Starting soon'),
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: AppTheme.navy,
            ),
          ),
          const SizedBox(height: 8),
          for (final c in route.upcoming)
            if (_query.trim().isEmpty ||
                c.name.toLowerCase().contains(_query.trim().toLowerCase()))
              Card(
                key: ValueKey('upcoming-${c.id}'),
                elevation: 0,
                margin: const EdgeInsets.only(bottom: 8),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: const BorderSide(color: AppTheme.border),
                ),
                child: ListTile(
                  leading: const Icon(
                    Icons.event_available_outlined,
                    color: AppTheme.primary,
                  ),
                  title: Text(c.name),
                  subtitle: Text(tr('Starts on {date}', {
                    'date': c.deliveryStartDate,
                  })),
                ),
              ),
        ],

        const SizedBox(height: 24),
      ],
    );
  }

  Widget buildHeader(RouteSummary route) {
    final total = route.stops.length - route.count(StopStatus.holiday);
    final done = route.count(StopStatus.delivered);

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppTheme.navy,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr('Hi, {name}', {'name': widget.userName}),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 20,
              fontWeight: FontWeight.bold,
            ),
          ),

          const SizedBox(height: 14),

          Text(
            tr('{done} of {total} delivered', {'done': done, 'total': total}),
            style: const TextStyle(color: Colors.white70),
          ),

          const SizedBox(height: 8),

          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: total == 0 ? 0 : done / total,
              minHeight: 8,
              backgroundColor: Colors.white24,
              color: AppTheme.success,
            ),
          ),

          const SizedBox(height: 14),

          Row(
            children: [
              Expanded(
                child: headerStat(tr('Delivered'), litres(route.deliveredMl)),
              ),
              Expanded(
                child: headerStat(tr('Remaining'), litres(route.remainingMl)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget headerStat(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
        const SizedBox(height: 2),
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

  Widget filterChip(String label, StopStatus? status, int count) {
    return ChoiceChip(
      label: Text('$label ($count)'),
      selected: _filter == status,
      onSelected: (_) => setState(() => _filter = status),
    );
  }

  Widget buildStop(RouteStop stop) {
    final customer = stop.customer;
    final busy = _busyCustomerId == customer.id;

    final (Color color, String label) = switch (stop.status) {
      StopStatus.delivered => (AppTheme.success, tr('Delivered')),
      StopStatus.holiday => (const Color(0xFFD97706), tr('On holiday')),
      StopStatus.skipped => (AppTheme.secondaryText, tr('Undone')),
      StopStatus.toDeliver => (AppTheme.primary, tr('To deliver')),
    };

    final quantity = stop.status == StopStatus.delivered
        ? stop.delivery!.deliveredQuantityMl
        : customer.dailyQuantityMl;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    customer.name,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.navy,
                    ),
                  ),
                ),
                if (stop.pendingSync)
                  Padding(
                    padding: EdgeInsets.only(right: 6),
                    child: Tooltip(
                      message: tr('Saved on phone, waiting to sync'),
                      child: Icon(
                        Icons.cloud_upload,
                        size: 18,
                        color: Color(0xFFD97706),
                      ),
                    ),
                  ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    label,
                    style: TextStyle(
                      color: color,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 6),

            Text(
              [
                if (customer.area.isNotEmpty) customer.area,
                if (customer.address.isNotEmpty) customer.address,
              ].join(' - '),
              style: const TextStyle(color: AppTheme.secondaryText),
            ),

            const SizedBox(height: 4),

            Text(
              litres(quantity),
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                color: AppTheme.navy,
              ),
            ),

            if (stop.status != StopStatus.holiday) ...[
              const SizedBox(height: 10),
              buildActions(stop, busy),
            ],
          ],
        ),
      ),
    );
  }

  Widget buildActions(RouteStop stop, bool busy) {
    final disabled = busy || _busyCustomerId != null;

    switch (stop.status) {
      case StopStatus.toDeliver:
        return SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: disabled
                ? null
                : () => runAction(
                    stop.customer.id,
                    () => _service.markDelivered(
                      stop,
                      onSyncError: onSyncError,
                    ),
                    tr('Marked delivered for {name}.', {'name': stop.customer.name}),
                  ),
            icon: busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.check),
            label: Text(tr('Mark Delivered')),
          ),
        );

      case StopStatus.delivered:
      case StopStatus.skipped:
        return Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: disabled ? null : () => changeQuantity(stop),
                icon: const Icon(Icons.edit_outlined),
                label: Text(
                  stop.status == StopStatus.delivered
                      ? tr('Change / Undo')
                      : tr('Deliver Now'),
                ),
              ),
            ),
          ],
        );

      case StopStatus.holiday:
        return const SizedBox.shrink();
    }
  }

  Widget emptyState(String message) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Center(
        child: Text(
          message,
          style: const TextStyle(color: AppTheme.secondaryText),
        ),
      ),
    );
  }

  Widget buildError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: AppTheme.error, size: 44),
            const SizedBox(height: 12),
            Text(_error ?? tr('Something went wrong.')),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: loadRoute,
              icon: const Icon(Icons.refresh),
              label: Text(tr('Retry')),
            ),
          ],
        ),
      ),
    );
  }
}
