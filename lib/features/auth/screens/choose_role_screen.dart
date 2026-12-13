import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/l10n/app_language.dart';

/// For a login with more than one role in its dairy: pick the workspace.
/// Only roles this login actually holds (from trusted data) are shown.
class ChooseRoleScreen extends StatelessWidget {
  final String name;
  final List<String> roles;
  final ValueChanged<String> onChoose;
  final VoidCallback onLogout;

  const ChooseRoleScreen({
    super.key,
    required this.name,
    required this.roles,
    required this.onChoose,
    required this.onLogout,
  });

  static const _labels = {
    'owner': 'Owner Dashboard',
    'milkman': 'Milkman Dashboard',
    'customer': 'Customer Dashboard',
  };

  static const _icons = {
    'owner': Icons.store_outlined,
    'milkman': Icons.local_shipping_outlined,
    'customer': Icons.person_outline,
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Choose workspace')),
        actions: [
          IconButton(
            tooltip: tr('Logout'),
            icon: const Icon(Icons.logout),
            onPressed: onLogout,
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              tr('Welcome, {name}', {'name': name}),
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: AppTheme.navy,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              tr('Available workspaces'),
              style: const TextStyle(color: AppTheme.secondaryText),
            ),
            const SizedBox(height: 16),
            for (final role in roles)
              if (_labels.containsKey(role))
                Card(
                  child: ListTile(
                    key: Key('role-$role'),
                    leading: Icon(_icons[role], color: AppTheme.primary),
                    title: Text(tr(_labels[role]!)),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => onChoose(role),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}
