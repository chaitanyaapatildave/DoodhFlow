import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import 'add_customer_screen.dart';
import 'excel_import_screen.dart';
import '../../../core/l10n/app_language.dart';

class CustomerRegistrationScreen extends StatelessWidget {
  const CustomerRegistrationScreen({super.key});

  Future<void> openScreen(BuildContext context, Widget screen) async {
    final result = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => screen),
    );

    if (result == true && context.mounted) {
      Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(title: Text(tr('Add Customers'))),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF102A43), Color(0xFF155EEF)],
                ),
                borderRadius: BorderRadius.circular(24),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('Grow your business'),
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                  SizedBox(height: 10),
                  Text(
                    tr('Choose how to register customers.'),
                    style: TextStyle(color: Color(0xFFDBEAFE)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            optionCard(
              title: tr('Manual Registration'),
              description: tr('Register an individual customer.'),
              icon: Icons.person_add_alt_1_rounded,
              color: AppTheme.primary,
              buttonText: tr('Add Customer'),
              onTap: () => openScreen(context, const AddCustomerScreen()),
            ),
            const SizedBox(height: 16),
            optionCard(
              title: tr('Excel Bulk Import'),
              description: tr('Upload multiple customers from an Excel file.'),
              icon: Icons.table_chart_outlined,
              color: AppTheme.success,
              buttonText: tr('Upload Excel'),
              onTap: () => openScreen(context, const ExcelImportScreen()),
            ),
          ],
        ),
      ),
    );
  }

  Widget optionCard({
    required String title,
    required String description,
    required IconData icon,
    required Color color,
    required String buttonText,
    required VoidCallback onTap,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: color, size: 32),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              style: const TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.bold,
                color: AppTheme.navy,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              description,
              style: const TextStyle(color: AppTheme.secondaryText),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: onTap,
                style: FilledButton.styleFrom(backgroundColor: color),
                child: Text(buttonText),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
