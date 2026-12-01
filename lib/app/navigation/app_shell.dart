import 'package:flutter/material.dart';

import '../../domain/enums/enums.dart';
import '../../state/controllers/app_controller.dart';
import '../../ui/screens/admin/admin_screens.dart';
import '../../ui/screens/member/member_screens.dart';
import '../../ui/screens/partner/partner_screens.dart';
import '../../ui/widgets/common.dart';
import '../theme/app_theme.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.controller});
  final AppController controller;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _memberIndex = 0;
  int _partnerIndex = 0;
  int _adminIndex = 0;
  String? _shownMessage;
  final GlobalKey<ScaffoldMessengerState> _messengerKey =
      GlobalKey<ScaffoldMessengerState>();

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    final message =
        widget.controller.lastError ?? widget.controller.lastMessage;
    if (message == null || message == _shownMessage) return;
    _shownMessage = message;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _messengerKey.currentState
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(message),
            backgroundColor: widget.controller.lastError != null
                ? AppTheme.danger
                : AppTheme.panelSoft,
          ),
        );
    });
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final role = widget.controller.state.activeRole;
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          scaffoldMessengerKey: _messengerKey,
          theme: AppTheme.dark(),
          home: Scaffold(
            appBar: AppBar(
              title: const Text('THE VOID CONNECT'),
              actions: [
                PopupMenuButton<DemoRole>(
                  tooltip: 'Demo role switcher (not authorization)',
                  onSelected: (role) => widget.controller.switchRole(role),
                  itemBuilder: (_) => DemoRole.values
                      .map((r) => PopupMenuItem(value: r, child: Text(r.name)))
                      .toList(),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: [
                        const Icon(Icons.switch_account, size: 18),
                        const SizedBox(width: 6),
                        Text(
                          role.name.toUpperCase(),
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppTheme.accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Reset demo data',
                  onPressed: () => widget.controller.resetDemo(),
                  icon: const Icon(Icons.restore),
                ),
              ],
            ),
            body: Column(
              children: [
                const DemoNotice(compact: true),
                Expanded(child: _body(role)),
              ],
            ),
            bottomNavigationBar: _navigation(role),
          ),
        );
      },
    );
  }

  Widget _body(DemoRole role) {
    final controller = widget.controller;
    switch (role) {
      case DemoRole.member:
        return IndexedStack(
          index: _memberIndex,
          children: [
            MemberHomeScreen(controller: controller),
            ExploreScreen(controller: controller),
            MembershipScreen(controller: controller),
            ActivityScreen(controller: controller),
            ProfileScreen(controller: controller),
          ],
        );
      case DemoRole.partner:
        return IndexedStack(
          index: _partnerIndex,
          children: [
            PartnerDashboardScreen(controller: controller),
            VerifyMemberScreen(controller: controller),
            QuickChargeScreen(controller: controller),
            PartnerTransactionsScreen(controller: controller),
          ],
        );
      case DemoRole.admin:
        return IndexedStack(
          index: _adminIndex,
          children: [
            AdminOverviewScreen(controller: controller),
            AdminFinancialsScreen(controller: controller),
            AdminCommissionsScreen(controller: controller),
          ],
        );
    }
  }

  Widget? _navigation(DemoRole role) {
    switch (role) {
      case DemoRole.member:
        return NavigationBar(
          selectedIndex: _memberIndex,
          onDestinationSelected: (i) => setState(() => _memberIndex = i),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              label: 'Home',
            ),
            NavigationDestination(
              icon: Icon(Icons.explore_outlined),
              label: 'Explore',
            ),
            NavigationDestination(
              icon: Icon(Icons.credit_card_outlined),
              label: 'Membership',
            ),
            NavigationDestination(icon: Icon(Icons.history), label: 'Activity'),
            NavigationDestination(
              icon: Icon(Icons.person_outline),
              label: 'Profile',
            ),
          ],
        );
      case DemoRole.partner:
        return NavigationBar(
          selectedIndex: _partnerIndex,
          onDestinationSelected: (i) => setState(() => _partnerIndex = i),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.dashboard_outlined),
              label: 'Dashboard',
            ),
            NavigationDestination(
              icon: Icon(Icons.qr_code_scanner),
              label: 'Verify',
            ),
            NavigationDestination(
              icon: Icon(Icons.point_of_sale),
              label: 'Quick Charge',
            ),
            NavigationDestination(
              icon: Icon(Icons.receipt_long),
              label: 'Transactions',
            ),
          ],
        );
      case DemoRole.admin:
        return NavigationBar(
          selectedIndex: _adminIndex,
          onDestinationSelected: (i) => setState(() => _adminIndex = i),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.insights),
              label: 'Overview',
            ),
            NavigationDestination(
              icon: Icon(Icons.account_balance),
              label: 'Financials',
            ),
            NavigationDestination(
              icon: Icon(Icons.description_outlined),
              label: 'Commissions',
            ),
          ],
        );
    }
  }
}
