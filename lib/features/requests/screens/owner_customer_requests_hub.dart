import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/l10n/app_language.dart';
import '../../registrations/screens/customer_approvals_screen.dart';
import 'owner_requests_screen.dart';

/// One owner page for everything customers send: holiday / extra milk
/// requests, and new customers waiting for approval. The switch at the
/// top of the page chooses which list is shown.
class OwnerCustomerRequestsHub extends StatelessWidget {
  const OwnerCustomerRequestsHub({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: AppTheme.background,
        appBar: AppBar(
          title: Text(tr('Customer Requests')),
          bottom: TabBar(
            tabs: [
              Tab(
                key: const Key('tabRequests'),
                icon: const Icon(Icons.inbox_outlined),
                text: tr('Requests'),
              ),
              Tab(
                key: const Key('tabApprovals'),
                icon: const Icon(Icons.how_to_reg_outlined),
                text: tr('New customer approvals'),
              ),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            OwnerRequestsScreen(showAppBar: false),
            CustomerApprovalsScreen(showAppBar: false),
          ],
        ),
      ),
    );
  }
}
