import 'package:flutter/material.dart';
import '../../widgets/desktop_workspace.dart';
import '../../widgets/profile_avatar.dart';
import '../../widgets/root_back_guard.dart';
import '../../services/owner_display_settings.dart';
import '../../services/profile_store.dart';
import '../../services/supabase_pagination.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
// Optional owner helpers remain available for compatibility with older layouts.
// ignore_for_file: unused_field, unused_element, unused_element_parameter
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;

import '../purchases/add_purchase_screen.dart';

import '../payments/payment_screen.dart';

import '../customers/customers_screen.dart';
import '../customers/add_customer_screen.dart';

import '../../models/customer.dart';

import '../../models/transaction.dart';

import '../../services/customer_service.dart';

import '../../services/transaction_service.dart';
import '../../services/currency_formatter.dart';
import '../../services/payment_method_breakdown.dart';

import '../settings/settings_screen.dart';
import '../settings/profile_screen.dart';

import 'owner_reports_screen.dart';
import 'owner_dashboard.dart';

import 'owner_route_management_screen.dart';
import 'owner_notifications_screen.dart';
import '../../widgets/edit_payment_dialog.dart';
import '../../theme/sydex_theme.dart';
import '../../widgets/sydex_ui.dart';

class OwnerMainScreen extends StatefulWidget {
  final String userName;

  const OwnerMainScreen({super.key, this.userName = 'Owner'});

  @override
  State<OwnerMainScreen> createState() => _OwnerMainScreenState();
}

class _OwnerMainScreenState extends State<OwnerMainScreen> {
  int _selectedIndex = 0;
  bool _showMobileRoutes = false;
  final Set<int> _visitedDesktopPages = {0};

  bool _isInitialLoading = true;

  String get _userName => ProfileStore.name.value ?? widget.userName;

  @override
  void initState() {
    super.initState();
    ProfileStore.name.addListener(_refresh);
    OwnerDisplaySettings.values.addListener(_refresh);
    _openStartPage();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _loadData();
      }
    });
  }

  @override
  void dispose() {
    ProfileStore.name.removeListener(_refresh);
    OwnerDisplaySettings.values.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  /// Opens the page chosen in My profile, unless the owner has already moved.
  Future<void> _openStartPage() async {
    await ProfileStore.loadUser();
    final page = ProfileStore.startPage.value;
    if (!mounted || page == 0 || _selectedIndex != 0 || _showMobileRoutes) {
      return;
    }
    setState(() {
      if (page == 3) {
        if (_desktopLayout) {
          _selectedIndex = 4;
        } else {
          _showMobileRoutes = true;
        }
      } else {
        _selectedIndex = page;
      }
    });
  }

  Future<void> _loadData() async {
    if (mounted) {
      setState(() {
        _isInitialLoading = true;
      });
    }

    try {
      await CustomerService.loadCustomers();
      // Balances and transactions are independent once customers are loaded.
      // Fetch them together to reduce dashboard startup latency.
      await Future.wait([
        TransactionService.loadCustomerBalances(),
        TransactionService.loadTransactions(),
      ]);
    } finally {
      if (mounted) {
        setState(() {
          _isInitialLoading = false;
        });
      }
    }
  }

  Future<void> _openAddPurchase() async {
    final result = await Navigator.push<bool>(
      context,

      MaterialPageRoute(builder: (_) => const AddPurchaseScreen()),
    );

    if (result == true && mounted) {
      await _loadData();
    }
  }

  void _openCustomers() {
    setState(() {
      _selectedIndex = 1;
    });
  }

  void _openAddCustomer() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const AddCustomerScreen()),
    );
  }

  void _openPayments() {
    setState(() {
      _selectedIndex = 2;
    });
  }

  void _openNotifications() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const OwnerNotificationsScreen()),
    ).then((_) {
      if (mounted) setState(() {});
    });
  }

  bool _desktopLayout = false;

  void _openReports() {
    if (_desktopLayout) {
      setState(() => _selectedIndex = 3);
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const OwnerReportsScreen()),
    );
  }

  void _openPlaces() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            const OwnerRouteManagementScreen(page: OwnerRoutePage.places),
      ),
    );
  }

  void _openSalesmen() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            const OwnerRouteManagementScreen(page: OwnerRoutePage.salesmen),
      ),
    );
  }

  void _openVisitAudit() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            const OwnerRouteManagementScreen(page: OwnerRoutePage.map),
      ),
    );
  }

  Future<void> _openReceivePayment() async {
    final customer = await showModalBottomSheet<Customer>(
      context: context,

      isScrollControlled: true,

      backgroundColor: Colors.transparent,

      builder: (_) => const _PaymentCustomerPicker(),
    );

    if (customer == null || !mounted) return;

    final saved = await Navigator.push<bool>(
      context,

      MaterialPageRoute(builder: (_) => PaymentScreen(customer: customer, offerLocation: true)),
    );

    if (saved == true && mounted) {
      await _loadData();
    }
  }

  void _openSettings() {
    Navigator.push(
      context,

      MaterialPageRoute(
        builder: (_) =>
            SettingsScreen(role: 'owner', userName: _userName),
      ),
    );
  }

  Widget _desktopToolbar(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      child: Row(
        children: [
          Icon(Icons.workspaces_outline, color: colors.primary, size: 18),
          const SizedBox(width: 10),
          const Text(
            'Owner workspace',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
          const Spacer(),
          const ThemeToggleButton(),
          const SizedBox(width: 8),
          TextButton.icon(
            onPressed: _openAddCustomer,
            icon: const Icon(Icons.person_add_alt_1, size: 17),
            label: const Text('Add customer'),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: _openAddPurchase,
            icon: const Icon(Icons.add, size: 17),
            label: const Text('Add sale'),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            onPressed: _openReceivePayment,
            icon: const Icon(Icons.south_west, size: 17),
            label: const Text('Receive payment'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final baseTheme = Theme.of(context);

    // The Sydex theme already defines every surface; use it unchanged.
    final polishedTheme = baseTheme;

    final pages = [
      OwnerDashboard(
        userName: _userName,
        onRecordPurchase: _openAddPurchase,
        onAddCustomer: _openAddCustomer,
        onOpenCustomers: _openCustomers,
        onOpenPayments: _openPayments,
        onOpenNotifications: _openNotifications,
        onOpenVisitAudit: _openVisitAudit,
        onOpenRoute: _openPlaces,
        onOpenReports: _openReports,
        onReceivePayment: _openReceivePayment,
        onOpenSalesmen: _openSalesmen,
      ),

      const CustomersScreen(),

      const PaymentsScreen(),

      const OwnerReportsScreen(),

      SettingsScreen(role: 'owner', userName: _userName),
    ];

    _visitedDesktopPages.add(_selectedIndex);
    final desktopPages = <Widget>[
      OwnerDashboard(
        userName: _userName,
        onOpenPayments: _openPayments,
        onOpenNotifications: _openNotifications,
        onOpenCustomers: _openCustomers,
        onOpenVisitAudit: _openVisitAudit,
        onOpenRoute: _openPlaces,
        onAddCustomer: _openAddCustomer,
        onRecordPurchase: _openAddPurchase,
        onOpenReports: _openReports,
        onReceivePayment: _openReceivePayment,
        onOpenSalesmen: _openSalesmen,
      ),
      const CustomersScreen(),
      const PaymentsScreen(),
      const OwnerReportsScreen(),
      const OwnerRouteManagementScreen(page: OwnerRoutePage.places),
      const OwnerRouteManagementScreen(page: OwnerRoutePage.salesmen),
      const OwnerRouteManagementScreen(page: OwnerRoutePage.map),
      const OwnerNotificationsScreen(),
      SettingsScreen(role: 'owner', userName: _userName),
    ];

    return Theme(
      data: polishedTheme,
      child: RootBackGuard(
        atHome: () => _selectedIndex == 0 && !_showMobileRoutes,
        onGoHome: () => setState(() {
          _selectedIndex = 0;
          _showMobileRoutes = false;
        }),
        child: LayoutBuilder(
        builder: (context, constraints) {
          // Desktop builds should use the desktop navigation even when Windows
          // display scaling makes the logical window width fall below 1100 px.
          final isNativeDesktop = switch (defaultTargetPlatform) {
            TargetPlatform.windows ||
            TargetPlatform.macOS ||
            TargetPlatform.linux => true,
            _ => false,
          };
          // Use the same width breakpoints on desktop and mobile so a narrow
          // desktop window does not force the wide sidebar layout.
          final isDesktop =
              constraints.maxWidth >= (isNativeDesktop ? 900 : 1100);
          _desktopLayout = isDesktop;
          if (isDesktop) {
            return Scaffold(
              backgroundColor: Theme.of(context).scaffoldBackgroundColor,
              body: Row(
                children: [
                  DesktopWorkspaceSidebar(
                    userName: _userName,
                    role: 'Owner',
                    onProfile: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => ProfileScreen(
                          userName: _userName,
                          role: 'owner',
                        ),
                      ),
                    ),
                    destinations: [
                      for (final item in const <(String, IconData)>[
                        ('Overview', Icons.space_dashboard_outlined),
                        ('Customers', Icons.people_outline_rounded),
                        (
                          'Payments & ledger',
                          Icons.account_balance_wallet_outlined,
                        ),
                        ('Reports', Icons.bar_chart_rounded),
                        ('Routes & areas', Icons.route_outlined),
                        ('Team assignments', Icons.badge_outlined),
                        ('Visit audit', Icons.map_outlined),
                        ('Notifications', Icons.notifications_none_rounded),
                        ('Settings', Icons.settings_outlined),
                      ].indexed)
                        WorkspaceDestination(
                          label: item.$2.$1,
                          icon: item.$2.$2,
                          selected: _selectedIndex == item.$1,
                          secondary: item.$1 == 7 || item.$1 == 8,
                          onTap: () => setState(() => _selectedIndex = item.$1),
                        ),
                    ],
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        _desktopToolbar(context),
                        Expanded(
                          child: IndexedStack(
                            index: _selectedIndex.clamp(
                              0,
                              desktopPages.length - 1,
                            ),
                            children: [
                              for (var i = 0; i < desktopPages.length; i++)
                                _visitedDesktopPages.contains(i)
                                    ? TickerMode(
                                        enabled: _selectedIndex == i,
                                        child: WorkspacePageTransition(
                                          identity: _selectedIndex == i,
                                          child: desktopPages[i],
                                        ),
                                      )
                                    : const SizedBox.shrink(),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }
          // Phone layout: each tab draws its own header; the bottom bar
          // follows the Sydex design (Home, Customers, Payments, Routes, More).
          final navIndex = _showMobileRoutes
              ? 3
              : switch (_selectedIndex) {
                  1 => 1,
                  2 => 2,
                  4 => 4,
                  _ => 0,
                };
          return Scaffold(
            body: SafeArea(
              bottom: false,
              child: _showMobileRoutes
                  ? const OwnerRouteManagementScreen(
                      page: OwnerRoutePage.places,
                    )
                  : IndexedStack(
                      index: _selectedIndex.clamp(0, pages.length - 1),
                      children: pages,
                    ),
            ),
            bottomNavigationBar: NavigationBar(
              selectedIndex: navIndex,
              onDestinationSelected: (index) {
                setState(() {
                  _showMobileRoutes = index == 3;
                  if (index != 3) _selectedIndex = index;
                });
              },
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.home_outlined),
                  selectedIcon: Icon(Icons.home_rounded),
                  label: 'Home',
                ),
                NavigationDestination(
                  icon: Icon(Icons.people_outline_rounded),
                  selectedIcon: Icon(Icons.people_rounded),
                  label: 'Customers',
                ),
                NavigationDestination(
                  icon: Icon(Icons.payments_outlined),
                  selectedIcon: Icon(Icons.payments_rounded),
                  label: 'Payments',
                ),
                NavigationDestination(
                  icon: Icon(Icons.route_outlined),
                  selectedIcon: Icon(Icons.route_rounded),
                  label: 'Routes',
                ),
                NavigationDestination(
                  icon: Icon(Icons.grid_view_outlined),
                  selectedIcon: Icon(Icons.grid_view_rounded),
                  label: 'More',
                ),
              ],
            ),
          );
        },
        ),
      ),
    );
  }
}

class _OwnerHomeContent extends StatelessWidget {
  final String userName;

  final VoidCallback onAddPurchase;

  final VoidCallback onOpenCustomers;

  final VoidCallback onOpenPayments;

  final VoidCallback onOpenNotifications;

  final VoidCallback onOpenReports;

  final VoidCallback onOpenVisitAudit;

  final VoidCallback onReceivePayment;

  final VoidCallback onOpenSettings;

  final bool isInitialLoading;

  const _OwnerHomeContent({
    required this.userName,

    required this.onAddPurchase,

    required this.onOpenCustomers,

    required this.onOpenPayments,
    required this.onOpenNotifications,

    required this.onOpenReports,

    required this.onOpenVisitAudit,

    required this.onReceivePayment,

    required this.onOpenSettings,

    required this.isInitialLoading,
  });

  String _getGreeting() {
    final hour = DateTime.now().toLocal().hour;

    if (hour < 12) {
      return 'Good morning';
    }

    if (hour < 18) {
      return 'Good afternoon';
    }

    return 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: colors.surfaceContainerLowest,

      appBar: AppBar(
        backgroundColor: colors.surfaceContainerLowest,

        elevation: 0,

        titleSpacing: 20,

        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,

          children: [
            Text(
              _getGreeting(),

              style: TextStyle(
                fontSize: 11,

                fontWeight: FontWeight.w600,

                color: colors.onSurfaceVariant,
              ),
            ),

            const SizedBox(height: 2),

            const Text(
              'Business Overview',

              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
          ],
        ),

        actions: [
          IconButton(
            tooltip: 'Notifications',
            onPressed: onOpenNotifications,
            icon: const Icon(Icons.notifications_none_rounded),
          ),
          IconButton(
            tooltip: 'Settings',

            onPressed: onOpenSettings,

            icon: const Icon(Icons.settings_outlined),
          ),

          const SizedBox(width: 8),
        ],
      ),

      body: isInitialLoading
          ? Center(child: CircularProgressIndicator(color: colors.primary))
          : ValueListenableBuilder<int>(
              valueListenable: CustomerService.dataVersion,

              builder: (context, customerVersion, child) {
                return ValueListenableBuilder<int>(
                  valueListenable: TransactionService.dataVersion,

                  builder: (context, transactionVersion, child) {
                    return RefreshIndicator(
                      color: colors.primary,

                      backgroundColor: colors.surface,

                      onRefresh: () async {
                        await CustomerService.loadCustomers();

                        await TransactionService.loadCustomerBalances();

                        await TransactionService.loadTransactions();
                      },

                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),

                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),

                        children: [
                          const _DashboardSummary(),

                          const SizedBox(height: 18),

                          Text(
                            'Quick Actions',

                            style: TextStyle(
                              color: colors.onSurface,

                              fontSize: 16,

                              fontWeight: FontWeight.w600,
                            ),
                          ),

                          const SizedBox(height: 8),

                          Row(
                            children: [
                              Expanded(
                                child: _QuickAction(
                                  icon: Icons.people_alt_outlined,

                                  title: 'Customers',

                                  subtitle: 'Manage customers',

                                  onTap: onOpenCustomers,

                                  colors: colors,
                                ),
                              ),

                              const SizedBox(width: 12),

                              Expanded(
                                child: _QuickAction(
                                  icon: Icons.payments_outlined,

                                  title: 'Payments',

                                  subtitle: 'View collections',

                                  onTap: onOpenPayments,

                                  colors: colors,
                                ),
                              ),
                            ],
                          ),

                          const SizedBox(height: 12),

                          Row(
                            children: [
                              Expanded(
                                child: _QuickAction(
                                  icon: Icons.account_balance_wallet_outlined,

                                  title: 'Receive Payment',

                                  subtitle: 'Collect from a customer',

                                  onTap: onReceivePayment,

                                  colors: colors,
                                ),
                              ),

                              const SizedBox(width: 12),

                              Expanded(
                                child: _QuickAction(
                                  icon: Icons.bar_chart_rounded,

                                  title: 'Reports',

                                  subtitle: 'View business reports',

                                  onTap: onOpenReports,

                                  colors: colors,
                                ),
                              ),
                            ],
                          ),

                          const SizedBox(height: 12),

                          Row(
                            children: [
                              Expanded(
                                child: _QuickAction(
                                  icon: Icons.location_searching_rounded,

                                  title: 'Visit audit',

                                  subtitle: 'Verify salesman locations',

                                  onTap: onOpenVisitAudit,

                                  colors: colors,
                                ),
                              ),

                              const SizedBox(width: 12),

                              const Expanded(child: SizedBox.shrink()),
                            ],
                          ),

                          const SizedBox(height: 26),

                          Text(
                            'Today',

                            style: TextStyle(
                              color: colors.onSurface,

                              fontSize: 18,

                              fontWeight: FontWeight.w600,
                            ),
                          ),

                          const SizedBox(height: 12),

                          const _TodayCard(),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
    );
  }
}

// ============================================================

// PAYMENT CUSTOMER PICKER

// ============================================================

class _PaymentCustomerPicker extends StatefulWidget {
  const _PaymentCustomerPicker();

  @override
  State<_PaymentCustomerPicker> createState() => _PaymentCustomerPickerState();
}

class _PaymentCustomerPickerState extends State<_PaymentCustomerPicker> {
  final TextEditingController _searchController = TextEditingController();

  String _query = '';

  @override
  void initState() {
    super.initState();

    _searchController.addListener(_onSearchChanged);
  }

  @override
  void dispose() {
    _searchController
      ..removeListener(_onSearchChanged)
      ..dispose();

    super.dispose();
  }

  void _onSearchChanged() {
    if (!mounted) return;

    setState(() {
      _query = _searchController.text.trim().toLowerCase();
    });
  }

  List<Customer> _filteredCustomers() {
    final customers = CustomerService.customers;

    if (_query.isEmpty) return customers;

    return customers.where((customer) {
      return customer.businessName.toLowerCase().contains(_query) ||
          customer.location.toLowerCase().contains(_query) ||
          customer.phone.toLowerCase().contains(_query);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    final customers = _filteredCustomers();

    return SafeArea(
      child: Container(
        height: MediaQuery.of(context).size.height * 0.82,

        decoration: BoxDecoration(
          color: colors.surface,

          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),

        child: Column(
          children: [
            const SizedBox(height: 10),

            Container(
              width: 42,

              height: 4,

              decoration: BoxDecoration(
                color: colors.outlineVariant,

                borderRadius: BorderRadius.circular(10),
              ),
            ),

            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 12, 10),

              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Select Customer',

                      style: TextStyle(
                        fontSize: 20,

                        fontWeight: FontWeight.w600,

                        color: colors.onSurface,
                      ),
                    ),
                  ),

                  IconButton(
                    onPressed: () => Navigator.pop(context),

                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),

            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),

              child: TextField(
                controller: _searchController,

                textInputAction: TextInputAction.search,

                decoration: InputDecoration(
                  hintText: 'Search customer, location or phone',

                  prefixIcon: const Icon(Icons.search_rounded),

                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          onPressed: _searchController.clear,

                          icon: const Icon(Icons.clear_rounded),
                        ),

                  filled: true,

                  fillColor: colors.surfaceContainerHighest,

                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),

                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),

            Expanded(
              child: customers.isEmpty
                  ? Center(
                      child: Text(
                        _query.isEmpty
                            ? 'No customers available.'
                            : 'No matching customers.',

                        style: TextStyle(
                          color: colors.onSurfaceVariant,

                          fontSize: 14,
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),

                      itemCount: customers.length,

                      separatorBuilder: (_, _) => const SizedBox(height: 8),

                      itemBuilder: (context, index) {
                        final customer = customers[index];

                        final balance = TransactionService.getCustomerBalance(
                          customer.id,
                        );

                        return Material(
                          color: colors.surfaceContainerLowest,

                          borderRadius: BorderRadius.circular(16),

                          child: InkWell(
                            borderRadius: BorderRadius.circular(16),

                            onTap: () => Navigator.pop(context, customer),

                            child: Padding(
                              padding: const EdgeInsets.all(15),

                              child: Row(
                                children: [
                                  Container(
                                    width: 44,

                                    height: 44,

                                    decoration: BoxDecoration(
                                      color: colors.primaryContainer,

                                      borderRadius: BorderRadius.circular(13),
                                    ),

                                    child: Icon(
                                      Icons.storefront_outlined,

                                      color: Colors.white,
                                    ),
                                  ),

                                  const SizedBox(width: 12),

                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,

                                      children: [
                                        Text(
                                          customer.businessName,

                                          maxLines: 1,

                                          overflow: TextOverflow.ellipsis,

                                          style: TextStyle(
                                            color: colors.onSurface,

                                            fontSize: 14,

                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),

                                        const SizedBox(height: 4),

                                        Text(
                                          customer.location,

                                          maxLines: 1,

                                          overflow: TextOverflow.ellipsis,

                                          style: TextStyle(
                                            color: colors.onSurfaceVariant,

                                            fontSize: 11,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),

                                  const SizedBox(width: 10),

                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,

                                    children: [
                                      Text(
                                        '₹${balance.toStringAsFixed(2)}',

                                        style: TextStyle(
                                          color: colors.primary,

                                          fontSize: 13,

                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),

                                      const SizedBox(height: 3),

                                      Text(
                                        'Due',

                                        style: TextStyle(
                                          color: colors.onSurfaceVariant,

                                          fontSize: 10,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================

// DASHBOARD SUMMARY

// ============================================================

class _DashboardSummary extends StatelessWidget {
  const _DashboardSummary();

  String _formatCurrency(double amount) {
    return '₹${amount.toStringAsFixed(2)}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    final customers = CustomerService.customers;

    final outstanding = TransactionService.customerBalances.values.fold<double>(
      0.0,

      (total, balance) => total + (balance > 0 ? balance : 0),
    );

    final collected = TransactionService.getCollectedToday();

    return Column(
      children: [
        Container(
          width: double.infinity,

          padding: const EdgeInsets.all(22),

          decoration: BoxDecoration(
            color: SydexColors.hero(context),

            borderRadius: BorderRadius.circular(22),

          ),

          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,

            children: [
              Row(
                children: [
                  Container(
                    width: 42,

                    height: 42,

                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.14),

                      borderRadius: BorderRadius.circular(12),
                    ),

                    child: const Icon(
                      Icons.account_balance_wallet_outlined,

                      color: Colors.white,

                      size: 21,
                    ),
                  ),

                  const SizedBox(width: 12),

                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,

                      children: [
                        Text(
                          'Money to Receive',

                          style: TextStyle(
                            color: Colors.white,

                            fontSize: 14,

                            fontWeight: FontWeight.w700,
                          ),
                        ),

                        SizedBox(height: 3),

                        Text(
                          'Current outstanding balance',

                          style: TextStyle(
                            color: Color(0xBFFFFFFF),

                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 22),

              Text(
                _formatCurrency(outstanding),

                style: const TextStyle(
                  color: Colors.white,

                  fontSize: 33,

                  fontWeight: FontWeight.w600,

                  letterSpacing: -1,
                ),
              ),

              const SizedBox(height: 16),

              Row(
                children: [
                  _SmallWhiteStat(
                    icon: Icons.people_outline_rounded,

                    text: '${customers.length} customers',
                  ),

                  const SizedBox(width: 18),

                  _SmallWhiteStat(
                    icon: Icons.payments_outlined,

                    text: '${_formatCurrency(collected)} collected today',
                  ),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 12),

        Row(
          children: [
            Expanded(
              child: _SmallStatCard(
                icon: Icons.people_outline_rounded,

                title: 'Customers',

                value: '${customers.length}',

                colors: colors,
              ),
            ),

            const SizedBox(width: 12),

            Expanded(
              child: _SmallStatCard(
                icon: Icons.payments_outlined,

                title: 'Collected Today',

                value: _formatCurrency(collected),

                colors: colors,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// ============================================================

// PRIMARY ACTION

// ============================================================

class _PrimaryActionCard extends StatelessWidget {
  final IconData icon;

  final String title;

  final String subtitle;

  final VoidCallback onTap;

  final ColorScheme colors;

  const _PrimaryActionCard({
    required this.icon,

    required this.title,

    required this.subtitle,

    required this.onTap,

    required this.colors,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: colors.surface,

      borderRadius: BorderRadius.circular(18),

      child: InkWell(
        onTap: onTap,

        borderRadius: BorderRadius.circular(18),

        child: Container(
          padding: const EdgeInsets.all(17),

          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),

            border: Border.all(color: colors.outlineVariant),
          ),

          child: Row(
            children: [
              Container(
                width: 50,

                height: 50,

                decoration: BoxDecoration(
                  color: colors.primary,

                  borderRadius: BorderRadius.circular(15),
                ),

                child: Icon(icon, color: colors.onPrimary, size: 23),
              ),

              const SizedBox(width: 14),

              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,

                  children: [
                    Text(
                      title,

                      style: TextStyle(
                        color: colors.onSurface,

                        fontSize: 14,

                        fontWeight: FontWeight.w600,
                      ),
                    ),

                    const SizedBox(height: 4),

                    Text(
                      subtitle,

                      style: TextStyle(
                        color: colors.onSurfaceVariant,

                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),

              Icon(
                Icons.arrow_forward_ios_rounded,

                size: 15,

                color: colors.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================

// QUICK ACTION

// ============================================================

class _QuickAction extends StatelessWidget {
  final IconData icon;

  final String title;

  final String subtitle;

  final VoidCallback onTap;

  final ColorScheme colors;

  const _QuickAction({
    required this.icon,

    required this.title,

    required this.subtitle,

    required this.onTap,

    required this.colors,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: colors.surface,

      borderRadius: BorderRadius.circular(17),

      child: InkWell(
        onTap: onTap,

        borderRadius: BorderRadius.circular(17),

        child: Container(
          padding: const EdgeInsets.all(15),

          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(17),

            border: Border.all(color: colors.outlineVariant),
          ),

          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,

            children: [
              Container(
                width: 40,

                height: 40,

                decoration: BoxDecoration(
                  color: colors.primaryContainer,

                  borderRadius: BorderRadius.circular(12),
                ),

                child: Icon(icon, color: colors.onPrimaryContainer, size: 20),
              ),

              const SizedBox(height: 12),

              Text(
                title,

                style: TextStyle(
                  color: colors.onSurface,

                  fontSize: 13,

                  fontWeight: FontWeight.w700,
                ),
              ),

              const SizedBox(height: 3),

              Text(
                subtitle,

                style: TextStyle(color: colors.onSurfaceVariant, fontSize: 10),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================

// TODAY CARD

// ============================================================

class _TodayCard extends StatelessWidget {
  const _TodayCard();

  String _formatCurrency(double amount) {
    return '₹${amount.toStringAsFixed(2)}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    final collected = TransactionService.getCollectedToday();

    final payments = TransactionService.getPaymentsToday();

    return Container(
      padding: const EdgeInsets.all(18),

      decoration: BoxDecoration(
        color: colors.surface,

        borderRadius: BorderRadius.circular(18),

        border: Border.all(color: colors.outlineVariant),
      ),

      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 42,

                height: 42,

                decoration: BoxDecoration(
                  color: colors.primaryContainer,

                  borderRadius: BorderRadius.circular(12),
                ),

                child: Icon(
                  Icons.trending_up_rounded,

                  color: colors.onPrimaryContainer,

                  size: 21,
                ),
              ),

              const SizedBox(width: 12),

              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,

                  children: [
                    Text(
                      "Today's Collection",

                      style: TextStyle(
                        color: colors.onSurface,

                        fontSize: 14,

                        fontWeight: FontWeight.w700,
                      ),
                    ),

                    const SizedBox(height: 3),

                    Text(
                      'Payments received today',

                      style: TextStyle(
                        color: colors.onSurfaceVariant,

                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),

              Text(
                _formatCurrency(collected),

                style: TextStyle(
                  color: colors.primary,

                  fontSize: 16,

                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),

          const SizedBox(height: 17),

          Divider(height: 1, color: colors.outlineVariant),

          const SizedBox(height: 14),

          Row(
            children: [
              Expanded(
                child: _TodayStat(
                  icon: Icons.receipt_long_outlined,

                  label: 'Payments',

                  value: '$payments',

                  colors: colors,
                ),
              ),

              Container(width: 1, height: 30, color: colors.outlineVariant),

              Expanded(
                child: _TodayStat(
                  icon: Icons.account_balance_wallet_outlined,

                  label: 'Collected',

                  value: _formatCurrency(collected),

                  colors: colors,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ============================================================

// SMALL STAT CARD

// ============================================================

class _SmallStatCard extends StatelessWidget {
  final IconData icon;

  final String title;

  final String value;

  final ColorScheme colors;

  const _SmallStatCard({
    required this.icon,

    required this.title,

    required this.value,

    required this.colors,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(15),

      decoration: BoxDecoration(
        color: colors.surface,

        borderRadius: BorderRadius.circular(17),

        border: Border.all(color: colors.outlineVariant),
      ),

      child: Row(
        children: [
          Container(
            width: 36,

            height: 36,

            decoration: BoxDecoration(
              color: colors.primaryContainer,

              borderRadius: BorderRadius.circular(10),
            ),

            child: Icon(icon, size: 18, color: colors.onPrimaryContainer),
          ),

          const SizedBox(width: 10),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,

              children: [
                Text(
                  title,

                  maxLines: 1,

                  overflow: TextOverflow.ellipsis,

                  style: TextStyle(
                    color: colors.onSurfaceVariant,

                    fontSize: 10,
                  ),
                ),

                const SizedBox(height: 3),

                Text(
                  value,

                  maxLines: 1,

                  overflow: TextOverflow.ellipsis,

                  style: TextStyle(
                    color: colors.onSurface,

                    fontSize: 14,

                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================

// SMALL WHITE STAT

// ============================================================

class _SmallWhiteStat extends StatelessWidget {
  final IconData icon;

  final String text;

  const _SmallWhiteStat({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Flexible(
      child: Row(
        mainAxisSize: MainAxisSize.min,

        children: [
          Icon(icon, size: 14, color: Colors.white.withValues(alpha: 0.82)),

          const SizedBox(width: 5),

          Flexible(
            child: Text(
              text,

              maxLines: 1,

              overflow: TextOverflow.ellipsis,

              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.85),

                fontSize: 10,

                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================

// TODAY STAT

// ============================================================

class _TodayStat extends StatelessWidget {
  final IconData icon;

  final String label;

  final String value;

  final ColorScheme colors;

  const _TodayStat({
    required this.icon,

    required this.label,

    required this.value,

    required this.colors,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,

      children: [
        Icon(icon, size: 17, color: colors.primary),

        const SizedBox(width: 7),

        Column(
          crossAxisAlignment: CrossAxisAlignment.start,

          children: [
            Text(
              label,

              style: TextStyle(color: colors.onSurfaceVariant, fontSize: 10),
            ),

            const SizedBox(height: 2),

            Text(
              value,

              style: TextStyle(
                color: colors.onSurface,

                fontSize: 13,

                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// ============================================================

// PAYMENTS SCREEN

// ============================================================

class PaymentsScreen extends StatefulWidget {
  const PaymentsScreen({super.key});

  @override
  State<PaymentsScreen> createState() => _PaymentsScreenState();
}

class _PaymentsScreenState extends State<PaymentsScreen> {
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _ledgerHorizontalController = ScrollController();
  String _searchQuery = '';
  String _dateFilter = 'all';
  String _methodFilter = 'all';
  DateTime? _selectedDate;
  DateTimeRange? _selectedDateRange;
  List<Map<String, dynamic>> _refusedPayments = const [];
  List<Map<String, dynamic>> _returns = const [];

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_onSearchChanged);
    CustomerService.dataVersion.addListener(_onCustomersChanged);
    TransactionService.dataVersion.addListener(_loadOtherEntries);
    _loadOtherEntries();
  }

  /// Refusals and returns are not payments, so they are loaded separately.
  void _loadOtherEntries() {
    _loadRefusedPayments();
    _loadReturns();
  }

  Future<void> _loadReturns() async {
    try {
      final rows = await SupabasePagination.loadAll(
        (from, to) => Supabase.instance.client
            .from('ledger_entries')
            .select(
              'id, customer_id, user_id, amount, transaction_date, created_at, notes',
            )
            .inFilter('entry_type', ['return', 'sales_return'])
            .order('id')
            .range(from, to),
      );
      final people = await _loadPeople(rows.map((row) => row['user_id']));
      if (!mounted) return;
      setState(() {
        _returns = [
          for (final row in rows)
            {...row, 'person': people[row['user_id']?.toString()]},
        ];
      });
    } catch (error) {
      debugPrint('Could not load sales returns: $error');
    }
  }

  Future<Map<String, Map<String, dynamic>>> _loadPeople(
    Iterable<Object?> ids,
  ) async {
    final userIds = ids.nonNulls.map((id) => id.toString()).toSet().toList();
    if (userIds.isEmpty) return const {};
    try {
      return {
        for (final person
            in await Supabase.instance.client
                .from('profiles')
                .select('id, name, role')
                .inFilter('id', userIds))
          person['id'].toString(): person,
      };
    } catch (error) {
      debugPrint('Could not load who made ledger entries: $error');
      return const {};
    }
  }

  Future<void> _loadRefusedPayments() async {
    try {
      final rows = await Supabase.instance.client
          .from('salesman_customer_daily_status')
          .select(
            'id, customer_id, status_date, created_at, note, entered_by, customers(business_name, location)',
          )
          .eq('status', 'rejected')
          .order('status_date', ascending: false);
      final refused = List<Map<String, dynamic>>.from(rows);
      final people = await _loadPeople(
        refused.map((row) => row['entered_by']),
      );
      if (mounted) {
        setState(() {
          _refusedPayments = [
            for (final row in refused)
              {...row, 'person': people[row['entered_by']?.toString()]},
          ];
        });
      }
    } catch (error) {
      debugPrint('Could not load refused payment history: $error');
    }
  }

  bool _matchesDay(DateTime date) {
    final day = DateTime(date.year, date.month, date.day);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    switch (_dateFilter) {
      case 'today':
        if (day != today) return false;
      case 'week':
        final start = today.subtract(Duration(days: today.weekday - 1));
        if (day.isBefore(start) || day.isAfter(today)) return false;
      case 'month':
        if (day.year != today.year || day.month != today.month) return false;
      case 'date':
        final range = _selectedDateRange;
        if (range != null) {
          final start = DateTime(
            range.start.year,
            range.start.month,
            range.start.day,
          );
          final end = DateTime(
            range.end.year,
            range.end.month,
            range.end.day,
          );
          if (day.isBefore(start) || day.isAfter(end)) return false;
        } else if (_selectedDate != null &&
            day !=
                DateTime(
                  _selectedDate!.year,
                  _selectedDate!.month,
                  _selectedDate!.day,
                )) {
          return false;
        }
    }
    return true;
  }

  List<Map<String, dynamic>> _filteredReturns() {
    if (_methodFilter != 'all' && _methodFilter != 'return') return const [];
    if (_methodFilter == 'all' &&
        !OwnerDisplaySettings.show(OwnerDisplaySettings.returns)) {
      return const [];
    }
    return _returns.where((row) {
      final date = _returnDate(row);
      if (date == null || !_matchesDay(date)) return false;
      return _searchQuery.isEmpty ||
          _customerName(row).toLowerCase().contains(_searchQuery) ||
          'sales return'.contains(_searchQuery) ||
          (row['notes']?.toString() ?? '').toLowerCase().contains(_searchQuery);
    }).toList();
  }

  DateTime? _returnDate(Map<String, dynamic> row) =>
      DateTime.tryParse(row['transaction_date']?.toString() ?? '')?.toLocal();

  String _customerName(Map<String, dynamic> row) =>
      CustomerService.getCustomerById(
        row['customer_id']?.toString() ?? '',
      )?.businessName ??
      'Customer';

  List<Map<String, dynamic>> _filteredRefusedPayments() {
    if (_methodFilter != 'all' && _methodFilter != 'refused') return const [];
    if (_methodFilter == 'all' &&
        !OwnerDisplaySettings.show(OwnerDisplaySettings.refused)) {
      return const [];
    }
    final query = _searchQuery;
    return _refusedPayments.where((row) {
      final date = DateTime.tryParse(
        row['created_at']?.toString() ?? '${row['status_date']}T00:00:00',
      )?.toLocal();
      if (date == null) return false;
      if (!_matchesDay(date)) return false;
      final customer = row['customers'];
      final name = customer is Map
          ? customer['business_name']?.toString() ?? ''
          : '';
      final note = row['note']?.toString() ?? '';
      return query.isEmpty ||
          name.toLowerCase().contains(query) ||
          note.toLowerCase().contains(query);
    }).toList();
  }

  /// Splits "Marketing Executive • Arun" into the person and their role.
  static ({String name, String? role}) _person(String receivedBy) {
    final at = receivedBy.indexOf(' • ');
    return at < 0
        ? (name: receivedBy, role: null)
        : (name: receivedBy.substring(at + 3), role: receivedBy.substring(0, at));
  }

  ({String name, String? role}) _enteredByPerson(Map<String, dynamic> row) {
    final person = row['person'];
    final name = person is Map ? person['name']?.toString().trim() ?? '' : '';
    final role = person is Map && person['role'] == 'owner'
        ? 'Owner'
        : 'Marketing Executive';
    return name.isEmpty ? (name: role, role: null) : (name: name, role: role);
  }

  bool get _showEnteredBy =>
      OwnerDisplaySettings.show(OwnerDisplaySettings.enteredBy);
  bool get _showRole =>
      OwnerDisplaySettings.show(OwnerDisplaySettings.enteredByRole);
  bool get _showNotes => OwnerDisplaySettings.show(OwnerDisplaySettings.notes);
  bool get _showBalance =>
      OwnerDisplaySettings.show(OwnerDisplaySettings.ledgerBalance);

  Widget _enteredByCell(
    ({String name, String? role}) person,
    ColorScheme colors,
  ) => Padding(
    padding: const EdgeInsets.only(right: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(person.name, maxLines: 2, overflow: TextOverflow.ellipsis),
        if (_showRole && person.role != null)
          Text(
            person.role!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11.5, color: colors.onSurfaceVariant),
          ),
      ],
    ),
  );

  /// One table row, shared by payments and refusals so every column lines up.
  Widget _ledgerRow({
    required ColorScheme colors,
    required String date,
    required String customer,
    required ({String name, String? role}) enteredBy,
    required Widget method,
    required String notes,
    required Widget amount,
    required Widget balance,
    required Widget actions,
    Color? background,
  }) => Container(
    color: background,
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
    child: Row(
      children: [
        SizedBox(width: 96, child: Text(date, maxLines: 1)),
        Expanded(
          flex: 3,
          child: Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Text(
              customer,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ),
        if (_showEnteredBy)
          Expanded(flex: 2, child: _enteredByCell(enteredBy, colors)),
        SizedBox(width: 150, child: method),
        if (_showNotes)
          Expanded(
            flex: 2,
            child: Text(
              notes.trim().isEmpty ? '—' : notes,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
          ),
        SizedBox(width: 128, child: amount),
        if (_showBalance) SizedBox(width: 136, child: balance),
        const SizedBox(width: 4),
        SizedBox(width: 80, child: actions),
      ],
    ),
  );

  String _refusedName(Map<String, dynamic> row) {
    final customer = row['customers'];
    final name = customer is Map
        ? customer['business_name']?.toString().trim() ?? ''
        : '';
    return name.isEmpty ? 'Customer' : name;
  }

  String _refusedDate(Map<String, dynamic> row) {
    final raw = row['status_date']?.toString() ?? '';
    final parsed = DateTime.tryParse(raw);
    return parsed == null ? raw : _formatDate(parsed);
  }

  double _balanceOf(String customerId) =>
      TransactionService.getCustomerBalance(customerId);

  /// What the customer owes now, whatever the entry on that row was.
  Widget _balanceCell(String customerId, ColorScheme colors) =>
      _balanceAmountCell(_balanceOf(customerId), colors);

  /// A balance figure, with "Advance" under it when the customer is in credit.
  Widget _balanceAmountCell(double balance, ColorScheme colors) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          _money(balance.abs()),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: colors.onSurface,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        if (balance < 0)
          Text(
            'Advance',
            style: TextStyle(color: colors.onSurfaceVariant, fontSize: 11.5),
          ),
      ],
    );
  }

  String _balanceLine(String customerId) {
    final balance = _balanceOf(customerId);
    return balance < 0
        ? 'Advance ${_money(balance.abs())}'
        : 'Pending balance ${_money(balance)}';
  }

  /// The customer's balance right after this payment.
  String _remainingLine(PaymentTransaction payment) {
    final balance = payment.remainingBalance;
    return balance < 0
        ? 'Advance after payment ${_money(balance.abs())}'
        : 'Remaining balance ${_money(balance)}';
  }

  Widget _desktopRefusedRow(Map<String, dynamic> row, ColorScheme colors) =>
      _ledgerRow(
        colors: colors,
        background: SydexColors.refusedTint(context),
        date: _refusedDate(row),
        customer: _refusedName(row),
        enteredBy: _enteredByPerson(row),
        method: Text(
          'Refused',
          style: TextStyle(
            color: SydexColors.refused(context),
            fontWeight: FontWeight.w600,
          ),
        ),
        notes: row['note']?.toString() ?? '',
        amount: const Text('—', textAlign: TextAlign.right),
        balance: _balanceCell(row['customer_id']?.toString() ?? '', colors),
        actions: const SizedBox.shrink(),
      );

  Widget _desktopReturnRow(Map<String, dynamic> row, ColorScheme colors) =>
      _ledgerRow(
        colors: colors,
        date: _formatDate(_returnDate(row)!),
        customer: _customerName(row),
        enteredBy: _enteredByPerson(row),
        method: const Text(
          'Sales return',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        notes: row['notes']?.toString() ?? '',
        amount: Text(
          _money((row['amount'] as num?)?.toDouble() ?? 0),
          textAlign: TextAlign.right,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontWeight: FontWeight.w600,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
        balance: _balanceCell(row['customer_id']?.toString() ?? '', colors),
        actions: const SizedBox.shrink(),
      );

  Widget _returnTile(Map<String, dynamic> row, ColorScheme colors) => _otherTile(
    colors: colors,
    customer: _customerName(row),
    customerId: row['customer_id']?.toString() ?? '',
    amount: _money((row['amount'] as num?)?.toDouble() ?? 0),
    date: _formatDate(_returnDate(row)!),
    person: _enteredByPerson(row),
    badge: const SydexBadge('Sales return'),
    note: row['notes']?.toString().trim() ?? '',
  );

  Widget _refusedTile(Map<String, dynamic> row, ColorScheme colors) =>
      _otherTile(
        colors: colors,
        background: SydexColors.refusedTint(context),
        customer: _refusedName(row),
        customerId: row['customer_id']?.toString() ?? '',
        date: _refusedDate(row),
        person: _enteredByPerson(row),
        badge: const SydexBadge('Refused', tone: SydexTone.negative),
        note: row['note']?.toString().trim() ?? '',
      );

  /// A refusal or a return on a phone, laid out like a payment.
  Widget _otherTile({
    required ColorScheme colors,
    required String customer,
    required String customerId,
    required String date,
    required ({String name, String? role}) person,
    required Widget badge,
    required String note,
    String? amount,
    Color? background,
  }) => Container(
    width: double.infinity,
    color: background,
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                customer,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colors.onSurface,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            if (amount != null) ...[
              const SizedBox(width: 8),
              Text(
                amount,
                style: TextStyle(
                  color: colors.onSurface,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 2),
        _TileDetails(
          date: date,
          person: _showEnteredBy ? person : null,
          showRole: _showRole,
          balance: _showBalance ? _balanceLine(customerId) : null,
        ),
        const SizedBox(height: 8),
        badge,
        if (_showNotes && note.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            note,
            style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12),
          ),
        ],
      ],
    ),
  );

  Future<void> _hidePayment(PaymentTransaction payment) async {
    try {
      await Supabase.instance.client.rpc(
        'set_payment_hidden_from_ledger',
        params: {'p_payment_id': payment.id, 'p_hidden': true},
      );
    } catch (error) {
      debugPrint('Could not sync hidden payment visibility: $error');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not hide payment: $error')),
        );
      }
      return;
    }
    await TransactionService.loadTransactions();
  }

  @override
  void dispose() {
    CustomerService.dataVersion.removeListener(_onCustomersChanged);
    TransactionService.dataVersion.removeListener(_loadOtherEntries);
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    _ledgerHorizontalController.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    if (!mounted) return;
    setState(() => _searchQuery = _searchController.text.trim().toLowerCase());
  }

  void _onCustomersChanged() {
    if (!mounted) return;
    // CustomerService can notify while a ValueListenableBuilder is painting.
    // Defer the rebuild to the next frame to avoid setState-during-build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  String _formatDate(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';

  String _money(double value) => CurrencyFormatter.rupees(value.abs());

  double _amountForCurrentMethod(PaymentTransaction payment) {
    if (payment.isBounced) return 0;
    if (_methodFilter == 'all') return payment.actualAmountReceived;
    final hasSplit = PaymentMethodBreakdown.parse(
      payment.paymentMethodNote,
    ).isNotEmpty;
    return PaymentMethodBreakdown.amountFor(
      note: payment.paymentMethodNote,
      method: _methodFilter,
      fallbackAmount: hasSplit ? 0 : payment.actualAmountReceived,
    );
  }

  bool _matchesDate(PaymentTransaction payment) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final date = payment.transactionDate.toLocal();
    final day = DateTime(date.year, date.month, date.day);
    switch (_dateFilter) {
      case 'today':
        return day == today;
      case 'week':
        final start = today.subtract(Duration(days: today.weekday - 1));
        return !day.isBefore(start) && !day.isAfter(today);
      case 'month':
        return day.year == today.year && day.month == today.month;
      case 'date':
        final range = _selectedDateRange;
        if (range != null) {
          final start = DateTime(
            range.start.year,
            range.start.month,
            range.start.day,
          );
          final end = DateTime(range.end.year, range.end.month, range.end.day);
          return !day.isBefore(start) && !day.isAfter(end);
        }
        if (_selectedDate == null) return true;
        return day ==
            DateTime(
              _selectedDate!.year,
              _selectedDate!.month,
              _selectedDate!.day,
            );
      default:
        return true;
    }
  }

  List<PaymentTransaction> _filteredPayments() {
    final payments = TransactionService.transactions.where((payment) {
      if (payment.isHiddenFromLedger) return false;
      if (!_matchesDate(payment)) return false;
      if (_methodFilter != 'all') {
        final method = payment.paymentMethod.trim().toLowerCase().replaceAll(
          ' ',
          '_',
        );
        if (method != _methodFilter &&
            !PaymentMethodBreakdown.includes(
              payment.paymentMethodNote,
              _methodFilter,
            )) {
          return false;
        }
      }
      if (_searchQuery.isEmpty) return true;
      return payment.customerName.toLowerCase().contains(_searchQuery) ||
          payment.paymentMethod.toLowerCase().contains(_searchQuery) ||
          payment.notes.toLowerCase().contains(_searchQuery);
    }).toList();
    payments.sort((a, b) {
      final dateOrder = b.transactionDate.compareTo(a.transactionDate);
      if (dateOrder != 0) return dateOrder;
      return (b.createdAt ?? b.transactionDate).compareTo(
        a.createdAt ?? a.transactionDate,
      );
    });
    return payments;
  }

  Future<void> _chooseDate() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      initialEntryMode: DatePickerEntryMode.calendarOnly,
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDateRange:
          _selectedDateRange ??
          DateTimeRange(start: _selectedDate ?? now, end: _selectedDate ?? now),
      helpText: 'Filter ledger by date range',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _selectedDate = picked.start;
      _selectedDateRange = picked;
      _dateFilter = 'date';
    });
  }

  Future<void> _editPayment(PaymentTransaction payment) async {
    final result = await showEditPaymentDialog(
      context,
      amount: payment.amount,
      discount: payment.discount,
      notes: payment.notes,
      method: payment.paymentMethod,
      methodNote: payment.paymentMethodNote,
      transactionDate: payment.transactionDate,
    );
    if (result == null || !mounted) return;
    final success = await TransactionService.updatePayment(
      paymentId: payment.id,
      amount: result.amount,
      discount: result.discount,
      notes: result.notes,
      paymentMethod: result.method,
      paymentMethodNote: result.methodNote,
      transactionDate: result.transactionDate,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          success
              ? 'Payment updated.'
              : (TransactionService.errorMessage ??
                    'Could not update payment.'),
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _deletePayment(PaymentTransaction payment) async {
    final colors = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete Payment?'),
        content: Text(
          'Delete the payment of ${_money(payment.actualAmountReceived)} actually received from ${payment.customerName}?\n\nThis will restore the customer balance.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colors.error,
              foregroundColor: colors.onError,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete Payment'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final success = await TransactionService.deletePayment(payment.id);
    if (!mounted) return;
    if (success) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Payment deleted successfully.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      await TransactionService.loadTransactions();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            TransactionService.errorMessage ?? 'Could not delete the payment.',
          ),
          backgroundColor: colors.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Widget _desktopLedgerHeader(ColorScheme colors) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      color: colors.surfaceContainerHigh,
      child: Row(
        children: [
          const SizedBox(width: 96, child: Text('DATE')),
          const Expanded(flex: 3, child: Text('CUSTOMER')),
          if (_showEnteredBy)
            const Expanded(flex: 2, child: Text('ENTERED BY')),
          const SizedBox(width: 150, child: Text('METHOD')),
          if (_showNotes) const Expanded(flex: 2, child: Text('NOTES')),
          const SizedBox(
            width: 128,
            child: Text('AMOUNT', textAlign: TextAlign.right),
          ),
          if (_showBalance)
            const SizedBox(
              width: 136,
              child: Text('REMAINING BALANCE', textAlign: TextAlign.right),
            ),
          const SizedBox(
            width: 84,
            child: Text('ACTIONS', textAlign: TextAlign.right),
          ),
        ],
      ),
    );
  }

  Widget _desktopLedgerRow(PaymentTransaction payment, ColorScheme colors) {
    final splitLines = PaymentMethodBreakdown.lines(payment.paymentMethodNote);
    final method = payment.paymentMethod.trim().isEmpty
        ? '—'
        : PaymentMethodBreakdown.methodLabel(payment.paymentMethod);
    return _ledgerRow(
      colors: colors,
      date: _formatDate(payment.transactionDate.toLocal()),
      customer: payment.customerName,
      enteredBy: _person(payment.receivedBy),
      method: splitLines.isEmpty
          ? Text(method, maxLines: 1, overflow: TextOverflow.ellipsis)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final line in splitLines)
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      line,
                      maxLines: 1,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
              ],
            ),
      notes: payment.notes,
      amount: Text(
        _money(_amountForCurrentMethod(payment)),
        textAlign: TextAlign.right,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontWeight: FontWeight.w600,
          color: colors.onSurface,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      balance: _balanceAmountCell(payment.remainingBalance, colors),
      actions: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                IconButton(
                  tooltip: 'Edit payment',
                  onPressed: () => _editPayment(payment),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 32,
                    height: 32,
                  ),
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.edit_outlined, size: 18),
                ),
                IconButton(
                  tooltip: 'Delete payment',
                  onPressed: () => _deletePayment(payment),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 32,
                    height: 32,
                  ),
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    size: 18,
                    color: colors.error,
                  ),
                ),
              ],
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDesktop = MediaQuery.sizeOf(context).width >= 900;

    const dateOptions = <String, String>{
      'All dates': 'all',
      'Today': 'today',
      'This week': 'week',
      'This month': 'month',
      'Date range…': 'date',
    };
    const methodOptions = <String, String>{
      'All methods': 'all',
      'Cash': 'cash',
      'Cheque': 'cheque',
      'NEFT': 'neft',
      'GPay': 'gpay',
      'Online': 'online',
      'Refused': 'refused',
      'Sales return': 'return',
    };
    String labelFor(Map<String, String> options, String value) =>
        options.entries
            .firstWhere(
              (entry) => entry.value == value,
              orElse: () => options.entries.first,
            )
            .key;

    return Scaffold(
      backgroundColor: colors.surfaceContainerLowest,
      body: ListenableBuilder(
        listenable: Listenable.merge([
          TransactionService.dataVersion,
          OwnerDisplaySettings.values,
        ]),
        builder: (context, child) {
          final payments = _filteredPayments();
          final timeline =
              <
                  ({
                    DateTime at,
                    PaymentTransaction? payment,
                    Widget Function()? row,
                    Widget Function()? tile,
                  })
                >[
                  for (final payment in payments)
                    (
                      at: payment.transactionDate.toLocal(),
                      payment: payment,
                      row: null,
                      tile: null,
                    ),
                  for (final entry in _filteredRefusedPayments())
                    (
                      at:
                          DateTime.tryParse(
                            entry['created_at']?.toString() ??
                                '${entry['status_date']}T00:00:00',
                          )?.toLocal() ??
                          DateTime.fromMillisecondsSinceEpoch(0),
                      payment: null,
                      row: () => _desktopRefusedRow(entry, colors),
                      tile: () => _refusedTile(entry, colors),
                    ),
                  for (final entry in _filteredReturns())
                    (
                      at: _returnDate(entry)!,
                      payment: null,
                      row: () => _desktopReturnRow(entry, colors),
                      tile: () => _returnTile(entry, colors),
                    ),
                ]
                ..sort((a, b) => b.at.compareTo(a.at));
          final total = payments.fold<double>(
            0,
            (sum, payment) =>
                sum +
                (_methodFilter == 'all'
                    ? payment.actualAmountReceived
                    : PaymentMethodBreakdown.amountFor(
                        note: payment.paymentMethodNote,
                        method: _methodFilter,
                        fallbackAmount:
                            PaymentMethodBreakdown.parse(
                              payment.paymentMethodNote,
                            ).isEmpty
                            ? payment.actualAmountReceived
                            : 0,
                      )),
          );
          return RefreshIndicator(
            color: colors.primary,
            backgroundColor: colors.surface,
            onRefresh: TransactionService.loadTransactions,
            child: SydexPageList(
              maxWidth: 1320,
              top: isDesktop ? 24 : 16,
              children: [
                SydexScreenHeader(
                  eyebrow: 'Chronological record',
                  title: 'Payments',
                  actions: [
                    SydexIconButton(
                      icon: Icons.refresh_rounded,
                      tooltip: 'Refresh ledger',
                      onPressed: TransactionService.loadTransactions,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: isDesktop ? 420 : double.infinity,
                  ),
                  child: TextField(
                    controller: _searchController,
                    decoration: InputDecoration(
                      hintText: 'Customer, method, or note',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _searchQuery.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear search',
                              onPressed: _searchController.clear,
                              icon: const Icon(Icons.clear_rounded),
                            ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SydexChoiceChips(
                  options: dateOptions.keys.toList(),
                  selected: labelFor(dateOptions, _dateFilter),
                  onSelected: (label) {
                    final value = dateOptions[label]!;
                    if (value == 'date') {
                      _chooseDate();
                    } else {
                      setState(() {
                        _dateFilter = value;
                        _selectedDateRange = null;
                        _selectedDate = null;
                      });
                    }
                  },
                ),
                const SizedBox(height: 8),
                SydexChoiceChips(
                  options: methodOptions.keys.toList(),
                  selected: labelFor(methodOptions, _methodFilter),
                  onSelected: (label) =>
                      setState(() => _methodFilter = methodOptions[label]!),
                ),
                if (_dateFilter == 'date' && _selectedDateRange != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Dates: ${_formatDate(_selectedDateRange!.start)} – ${_formatDate(_selectedDateRange!.end)}',
                            style: TextStyle(color: colors.onSurfaceVariant),
                          ),
                        ),
                        TextButton(
                          onPressed: () {
                            _searchController.clear();
                            setState(() {
                              _dateFilter = 'all';
                              _methodFilter = 'all';
                              _selectedDate = null;
                              _selectedDateRange = null;
                            });
                          },
                          child: const Text('Reset'),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: SydexStatTile(
                        label: 'Total received',
                        value: _money(total),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: SydexStatTile(
                        label: 'Entries shown',
                        value: '${timeline.length}',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                if (TransactionService.isLoading &&
                    TransactionService.transactions.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 90),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (timeline.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(36),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: colors.outlineVariant),
                    ),
                    child: Column(
                      children: [
                        Icon(
                          Icons.receipt_long_outlined,
                          size: 42,
                          color: colors.onSurfaceVariant,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'No ledger entries match these filters',
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: colors.onSurface,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Try changing the date range or payment method.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  LayoutBuilder(
                    // The table needs room for every column. Narrower windows
                    // get the same list as phones instead of cut-off names.
                    builder: (context, constraints) =>
                        constraints.maxWidth >= 1040
                        ? SydexCard(
                            padding: EdgeInsets.zero,
                            child: Column(
                              children: [
                                _desktopLedgerHeader(colors),
                                for (final (i, entry) in timeline.indexed) ...[
                                  if (i > 0)
                                    Divider(
                                      height: 1,
                                      color: colors.outlineVariant,
                                    ),
                                  entry.payment != null
                                      ? _desktopLedgerRow(
                                          entry.payment!,
                                          colors,
                                        )
                                      : entry.row!(),
                                ],
                              ],
                            ),
                          )
                        : SydexCard(
                            padding: EdgeInsets.zero,
                            child: Column(
                              children: [
                                for (final (i, entry) in timeline.indexed) ...[
                                  if (i > 0)
                                    Divider(
                                      height: 1,
                                      color: colors.outlineVariant,
                                    ),
                                  entry.payment != null
                                      ? Padding(
                                          padding: const EdgeInsets.only(
                                            left: 16,
                                            right: 4,
                                          ),
                                          child: _PaymentTile(
                                            payment: entry.payment!,
                                            date: _formatDate(
                                              entry.payment!.transactionDate
                                                  .toLocal(),
                                            ),
                                            person: _showEnteredBy
                                                ? _person(
                                                    entry.payment!.receivedBy,
                                                  )
                                                : null,
                                            showRole: _showRole,
                                            balance: _showBalance
                                                ? _remainingLine(
                                                    entry.payment!,
                                                  )
                                                : null,
                                            displayedReceived:
                                                _amountForCurrentMethod(
                                                  entry.payment!,
                                                ),
                                            selectedMethod: _methodFilter,
                                            colors: colors,
                                            onEdit: () =>
                                                _editPayment(entry.payment!),
                                            onHide: () =>
                                                _hidePayment(entry.payment!),
                                            onDelete: () =>
                                                _deletePayment(entry.payment!),
                                          ),
                                        )
                                      : entry.tile!(),
                                ],
                              ],
                            ),
                          ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _LedgerSummaryItem extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final ColorScheme colors;

  const _LedgerSummaryItem({
    required this.label,
    required this.value,
    required this.icon,
    required this.colors,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: colors.primaryContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: colors.onPrimaryContainer),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  style: TextStyle(
                    color: colors.onSurface,
                    fontSize: 19,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================

// PAYMENT TILE

// ============================================================

/// Date and who entered it, each on its own line so names are never cut off.
class _TileDetails extends StatelessWidget {
  const _TileDetails({
    required this.date,
    required this.person,
    required this.showRole,
    required this.balance,
  });

  final String date;
  final ({String name, String? role})? person;
  final bool showRole;
  final String? balance;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontSize: 12,
      height: 1.4,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(date, style: style),
        if (person != null)
          Text(
            showRole && person!.role != null
                ? '${person!.name} · ${person!.role}'
                : person!.name,
            style: style,
          ),
        if (balance != null)
          Text(
            balance!,
            style: style.copyWith(
              color: Theme.of(context).colorScheme.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
      ],
    );
  }
}

class _PaymentTile extends StatelessWidget {
  final PaymentTransaction payment;

  final String date;

  final ({String name, String? role})? person;

  final bool showRole;

  final String? balance;

  final double displayedReceived;

  final String selectedMethod;

  final ColorScheme colors;

  final VoidCallback onDelete;
  final VoidCallback onEdit;
  final VoidCallback onHide;

  const _PaymentTile({
    required this.payment,

    required this.date,

    required this.person,

    required this.showRole,

    required this.balance,

    required this.displayedReceived,

    required this.selectedMethod,

    required this.colors,

    required this.onDelete,
    required this.onEdit,
    required this.onHide,
  });

  @override
  Widget build(BuildContext context) {
    final splitLines = PaymentMethodBreakdown.parseOrdered(
      payment.paymentMethodNote,
    );
    String money(double value) => CurrencyFormatter.rupees(value);
    return GestureDetector(
      onLongPress: onHide,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          payment.customerName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.onSurface,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        money(displayedReceived),
                        style: TextStyle(
                          color: colors.secondary,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  _TileDetails(
                    date: date,
                    person: person,
                    showRole: showRole,
                    balance: balance,
                  ),
                  const SizedBox(height: 8),
                  if (splitLines.length > 1)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: colors.surfaceContainer,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        children: [
                          for (final part in splitLines)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      PaymentMethodBreakdown.methodLabel(
                                        part.method,
                                      ),
                                      style: const TextStyle(fontSize: 12.5),
                                    ),
                                  ),
                                  Text(
                                    money(part.amount),
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    )
                  else
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SydexBadge(
                          PaymentMethodBreakdown.methodLabel(
                            payment.paymentMethod.isEmpty
                                ? 'cash'
                                : payment.paymentMethod,
                          ),
                        ),
                        Text(
                          payment.reference,
                          style: TextStyle(
                            color: colors.onSurfaceVariant,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  if (selectedMethod == 'all' &&
                      (payment.amount - displayedReceived).abs() >= .01) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Settlement ${money(payment.amount)}',
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                  if (payment.discount > 0) ...[
                    const SizedBox(height: 2),
                    Text(
                      'Discount given ${money(payment.discount)}',
                      style: TextStyle(color: colors.error, fontSize: 11.5),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 4),
            PopupMenuButton<String>(
              tooltip: 'Payment actions',
              onSelected: (value) {
                if (value == 'hide') onHide();
                if (value == 'delete') onDelete();
                if (value == 'edit') onEdit();
              },
              itemBuilder: (context) => const [
                PopupMenuItem<String>(value: 'edit', child: Text('Edit payment')),
                PopupMenuItem<String>(
                  value: 'hide',
                  child: Text('Hide from ledger'),
                ),
                PopupMenuItem<String>(
                  value: 'delete',
                  child: Text('Delete payment'),
                ),
              ],
              icon: Icon(
                Icons.more_vert_rounded,
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================

// EMPTY PAYMENTS

// ============================================================

class _EmptyPayments extends StatelessWidget {
  final ColorScheme colors;

  final String message;

  const _EmptyPayments({required this.colors})
    : message = 'Payments received from customers will appear here.';

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(30),

        child: Column(
          mainAxisSize: MainAxisSize.min,

          children: [
            Container(
              width: 70,

              height: 70,

              decoration: BoxDecoration(
                color: colors.primaryContainer,

                shape: BoxShape.circle,
              ),

              child: Icon(
                Icons.payments_outlined,

                color: colors.onPrimaryContainer,

                size: 30,
              ),
            ),

            const SizedBox(height: 16),

            Text(
              'No payments yet',

              style: TextStyle(
                color: colors.onSurface,

                fontSize: 17,

                fontWeight: FontWeight.w600,
              ),
            ),

            const SizedBox(height: 6),

            Text(
              message,

              textAlign: TextAlign.center,

              style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================

// REPORTS

// ============================================================

class ReportsPlaceholder extends StatelessWidget {
  const ReportsPlaceholder({super.key});

  @override
  Widget build(BuildContext context) {
    return const OwnerReportsScreen();
  }
}
