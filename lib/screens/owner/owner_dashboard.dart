import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../models/customer.dart';
import '../../models/transaction.dart';
import '../../services/customer_service.dart';
import '../../services/salesman_visit_service.dart';
import '../../services/transaction_service.dart';
import '../../services/currency_formatter.dart';
import '../../services/supabase_pagination.dart';
import '../../services/notification_read_store.dart';
import '../../widgets/horizon_motion.dart';
import '../../theme/horizon_tokens.dart';

/// Owner overview built around the supplied Horizon desktop reference.
/// All financial/customer figures are read from the existing services.
class OwnerDashboard extends StatefulWidget {
  const OwnerDashboard({
    super.key,
    this.onOpenPayments,
    this.onOpenNotifications,
    this.onOpenCustomers,
    this.onOpenVisitAudit,
    this.onOpenRoute,
    this.onAddCustomer,
    this.onRecordPurchase,
    this.userName = 'Owner',
  });

  final String userName;
  final VoidCallback? onOpenPayments;
  final VoidCallback? onOpenNotifications;
  final VoidCallback? onOpenCustomers;
  final VoidCallback? onOpenVisitAudit;
  final VoidCallback? onOpenRoute;
  final VoidCallback? onAddCustomer;
  final VoidCallback? onRecordPurchase;

  @override
  State<OwnerDashboard> createState() => _OwnerDashboardState();
}

class _OwnerDashboardState extends State<OwnerDashboard> {
  String _period = 'Today';
  DateTimeRange? _customPeriod;
  bool _refreshing = false;
  List<SalesmanDailyActivity> _todaySalesmanActivity = const [];
  Map<String, _SalesmanTodayPayments> _todaySalesmanPayments = {};
  List<Map<String, dynamic>> _ledgerEntries = const [];
  String? _visitLoadError;
  Set<String> _seenNotificationIds = <String>{};
  RealtimeChannel? _visitStatusChannel;

  Color get _ink => Theme.of(context).colorScheme.onSurface;
  Color get _navy => Theme.of(context).colorScheme.onSurface;
  Color get _green => Theme.of(context).colorScheme.primary;
  Color get _line => Theme.of(context).colorScheme.outlineVariant;
  Color get _muted => Theme.of(context).colorScheme.onSurfaceVariant;
  Color get _surface => Theme.of(context).colorScheme.surface;
  Color get _pageBackground => Theme.of(context).scaffoldBackgroundColor;
  static const _red = HorizonTokens.danger;
  static const _orange = HorizonTokens.warning;
  static const _blue = Color(0xFF2F8F57);

  int get _newSalesmanPaymentCount => _todaySalesmanPayments.values
      .expand((entry) => entry.paymentIds)
      .where((id) => !_seenNotificationIds.contains(id))
      .length;

  @override
  void initState() {
    super.initState();
    CustomerService.dataVersion.addListener(_refresh);
    TransactionService.dataVersion.addListener(_refresh);
    _visitStatusChannel = Supabase.instance.client
        .channel('owner-dashboard-visit-statuses')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'salesman_customer_daily_status',
          callback: (_) => unawaited(_load()),
        )
        .subscribe();
    _load();
    NotificationReadStore.load().then((ids) {
      if (mounted) setState(() => _seenNotificationIds = ids);
    });
  }

  @override
  void dispose() {
    CustomerService.dataVersion.removeListener(_refresh);
    TransactionService.dataVersion.removeListener(_refresh);
    final channel = _visitStatusChannel;
    if (channel != null) {
      unawaited(Supabase.instance.client.removeChannel(channel));
    }
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    try {
      await CustomerService.loadCustomers();
      await TransactionService.loadCustomerBalances();
      await TransactionService.loadTransactions();
      try {
        final rows = await SupabasePagination.loadAll(
          (from, to) => Supabase.instance.client
              .from('ledger_entries')
              .select('id, customer_id, entry_type, amount, transaction_date')
              .order('id')
              .range(from, to),
        );
        _ledgerEntries = List<Map<String, dynamic>>.from(rows);
      } catch (error) {
        debugPrint('Could not load entries for dashboard calculations: $error');
        _ledgerEntries = const [];
      }
      try {
        _todaySalesmanActivity =
            await SalesmanVisitService.loadTodaySalesmanActivity();
        final now = DateTime.now();
        final start = DateTime(now.year, now.month, now.day);
        final end = start.add(const Duration(days: 1));
        final rows = await Supabase.instance.client
            .from('payments')
            .select(
              'user_id, customer_id, amount_received, is_bounced, customers(business_name)',
            )
            .gte('transaction_date', start.toUtc().toIso8601String())
            .lt('transaction_date', end.toUtc().toIso8601String());
        final grouped = <String, _SalesmanTodayPayments>{};
        for (final row in rows) {
          if (row['is_bounced'] == true) continue;
          final userId = row['user_id']?.toString();
          if (userId == null || userId.isEmpty) continue;
          final entry = grouped.putIfAbsent(userId, _SalesmanTodayPayments.new);
          final paymentId = row['id']?.toString();
          if (paymentId != null && paymentId.isNotEmpty) {
            entry.paymentIds.add(paymentId);
          }
          final customerId = row['customer_id']?.toString();
          entry.received += (row['amount_received'] as num?)?.toDouble() ?? 0;
          if (customerId != null && customerId.isNotEmpty) {
            entry.receivedByCustomer[customerId] =
                (entry.receivedByCustomer[customerId] ?? 0) +
                ((row['amount_received'] as num?)?.toDouble() ?? 0);
          }
          final customerName = row['customers'] is Map
              ? row['customers']['business_name']?.toString()
              : null;
          if (customerName != null && customerName.isNotEmpty) {
            if (customerId != null && customerId.isNotEmpty) {
              entry.customerNames[customerId] = customerName;
            }
            entry.paidCustomers.add(customerName);
          }
        }
        _todaySalesmanPayments = grouped;
        _visitLoadError = null;
      } catch (error) {
        // A missing optional visit table must not prevent the financial dashboard
        // from loading. Do not substitute sample visit data.
        _visitLoadError = error.toString();
        _todaySalesmanActivity = const [];
        _todaySalesmanPayments = {};
      }
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  String _money(num value, {bool decimals = false}) => CurrencyFormatter.format(
    value,
    currencyCode: 'INR',
    decimals: decimals ? 2 : 0,
  );

  String _greeting() {
    final hour = DateTime.now().toLocal().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 18) return 'Good afternoon';
    return 'Good evening';
  }

  bool _sameDay(DateTime a, DateTime b) {
    final local = a.toLocal();
    return local.year == b.year && local.month == b.month && local.day == b.day;
  }

  List<PaymentTransaction> get _transactions => TransactionService.transactions;

  DateTimeRange _selectedRange() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    switch (_period) {
      case '7 days':
      case 'This week':
        return DateTimeRange(
          start: today.subtract(const Duration(days: 6)),
          end: today.add(const Duration(days: 1)),
        );
      case '30 days':
      case 'This month':
        return DateTimeRange(
          start: today.subtract(const Duration(days: 29)),
          end: today.add(const Duration(days: 1)),
        );
      case 'Custom':
        return _customPeriod ??
            DateTimeRange(
              start: today,
              end: today.add(const Duration(days: 1)),
            );
      default:
        return DateTimeRange(
          start: today,
          end: today.add(const Duration(days: 1)),
        );
    }
  }

  List<PaymentTransaction> _periodTransactions() {
    final range = _selectedRange();
    return _transactions.where((transaction) {
      final date = transaction.transactionDate.toLocal();
      return !transaction.isBounced &&
          !date.isBefore(range.start) &&
          date.isBefore(range.end);
    }).toList();
  }

  List<Map<String, dynamic>> _periodLedgerEntries() {
    final range = _selectedRange();
    return _ledgerEntries
        .where((entry) {
          final date = DateTime.tryParse(
            entry['transaction_date']?.toString() ?? '',
          )?.toLocal();
          return date != null &&
              !date.isBefore(range.start) &&
              date.isBefore(range.end);
        })
        .toList(growable: false);
  }

  int get _locationCount => CustomerService.customers
      .map((c) => c.location.trim().toLowerCase())
      .where((location) => location.isNotEmpty)
      .toSet()
      .length;

  Map<String, double> _locationDues(List<Customer> customers) {
    final totals = <String, double>{};
    for (final customer in customers) {
      final name = customer.location.trim().isEmpty
          ? 'Unassigned'
          : customer.location.trim();
      totals[name] =
          (totals[name] ?? 0) +
          math.max(0, TransactionService.getCustomerBalance(customer.id));
    }
    return Map.fromEntries(
      totals.entries.where((e) => e.value > 0).toList()
        ..sort((a, b) => b.value.compareTo(a.value)),
    );
  }

  List<_DayTotals> _chartDays() {
    final now = DateTime.now();
    // Render every calendar day in the current month so the overview remains
    // a stable monthly graph even when there are no collections yet.
    final count = DateTime(now.year, now.month + 1, 0).day;
    final start = DateTime(now.year, now.month);
    final result = <_DayTotals>[];
    for (var i = 0; i < count; i++) {
      final day = start.add(Duration(days: i));
      final received = _transactions
          .where((t) => !t.isBounced && _sameDay(t.transactionDate, day))
          .fold<double>(0, (sum, t) => sum + t.actualAmountReceived);
      final balancesAtEndOfDay = <String, double>{
        for (final customer in CustomerService.customers)
          customer.id: customer.openingBalance,
      };
      for (final entry in _ledgerEntries) {
        final entryDate = DateTime.tryParse(
          entry['transaction_date']?.toString() ?? '',
        )?.toLocal();
        if (entryDate == null ||
            DateTime(
              entryDate.year,
              entryDate.month,
              entryDate.day,
            ).isAfter(day)) {
          continue;
        }
        final customerId = entry['customer_id']?.toString();
        if (customerId == null || !balancesAtEndOfDay.containsKey(customerId)) {
          continue;
        }
        final type = entry['entry_type']?.toString().toLowerCase();
        final amount = (entry['amount'] as num?)?.toDouble() ?? 0;
        if (type == 'purchase' || type == 'sale' || type == 'bounced_check') {
          balancesAtEndOfDay[customerId] =
              balancesAtEndOfDay[customerId]! + amount;
        } else if (type == 'payment' ||
            type == 'return' ||
            type == 'sales_return') {
          balancesAtEndOfDay[customerId] =
              balancesAtEndOfDay[customerId]! - amount;
        }
      }
      final pending = balancesAtEndOfDay.values.fold<double>(
        0,
        (sum, balance) => sum + math.max(0, balance).toDouble(),
      );
      result.add(_DayTotals(day, received, pending));
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final customers = CustomerService.customers;
    final receivable = TransactionService.getTotalMoneyToReceive(customers);
    final overdue = _overdueAmount(customers);
    final recentPayments =
        _transactions.where((t) => t.actualAmountReceived > 0).toList()..sort(
          (a, b) => (b.createdAt ?? b.transactionDate).compareTo(
            a.createdAt ?? a.transactionDate,
          ),
        );
    final recent = recentPayments.take(5).toList();
    final locations = _locationDues(customers);
    final days = _chartDays();
    final periodTransactions = _periodTransactions();
    final periodReceived = periodTransactions.fold<double>(
      0,
      (total, transaction) => total + transaction.actualAmountReceived,
    );
    final periodPurchases = _periodLedgerEntries()
        .where((entry) => entry['entry_type']?.toString() == 'purchase')
        .fold<double>(
          0,
          (total, entry) =>
              total + ((entry['amount'] as num?)?.toDouble() ?? 0),
        );
    return Container(
      color: _pageBackground,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 900;
          final medium = constraints.maxWidth >= 650;
          final pad = wide ? 24.0 : 16.0;
          if (!medium) {
            return _buildMobileDashboard(
              customers: customers,
              receivable: receivable,
              overdue: overdue,
              recent: recent,
              locations: locations,
              days: days,
              periodReceived: periodReceived,
              periodPurchases: periodPurchases,
              paymentCount: periodTransactions.length,
            );
          }
          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(pad, wide ? 18 : 16, pad, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                InkWell(
                  onTap: widget.onOpenCustomers,
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    height: 46,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    decoration: BoxDecoration(
                      color: _surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: _line),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.search_rounded, color: _muted, size: 20),
                        const SizedBox(width: 10),
                        Text(
                          'Search customers or locations',
                          style: TextStyle(color: _muted, fontSize: 13.5),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 28),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${_greeting()}, ${widget.userName}',
                            style: TextStyle(
                              color: _ink,
                              fontSize: wide ? 28 : 23,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -.8,
                              height: 1.15,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Here’s your business overview for today.',
                            style: TextStyle(color: _muted, fontSize: 11.5),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      height: 40,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: _surface,
                        border: Border.all(color: _line),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: _period,
                          isDense: true,
                          icon: const Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 16,
                          ),
                          style: TextStyle(
                            color: _ink,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'Today',
                              child: Text('Today'),
                            ),
                            DropdownMenuItem(
                              value: '7 days',
                              child: Text('7 days'),
                            ),
                            DropdownMenuItem(
                              value: '30 days',
                              child: Text('30 days'),
                            ),
                            DropdownMenuItem(
                              value: 'Custom',
                              child: Text('Custom'),
                            ),
                            DropdownMenuItem(
                              value: 'This week',
                              child: Text('This week'),
                            ),
                            DropdownMenuItem(
                              value: 'This month',
                              child: Text('This month'),
                            ),
                          ],
                          onChanged: (value) {
                            if (value == 'Custom') {
                              showDateRangePicker(
                                context: context,
                                firstDate: DateTime(2020),
                                lastDate: DateTime.now().add(
                                  const Duration(days: 365),
                                ),
                                initialDateRange: _customPeriod,
                              ).then((range) {
                                if (!mounted || range == null) return;
                                setState(() {
                                  _customPeriod = range;
                                  _period = 'Custom';
                                });
                              });
                            } else if (value != null) {
                              setState(() => _period = value);
                            }
                          },
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        IconButton(
                          tooltip: 'Notifications',
                          onPressed: widget.onOpenNotifications,
                          icon: _refreshing
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : Icon(
                                  Icons.notifications_none_rounded,
                                  color: _navy,
                                  size: 21,
                                ),
                        ),
                        if (_newSalesmanPaymentCount > 0)
                          Positioned(
                            right: 5,
                            top: 2,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: _red,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '$_newSalesmanPaymentCount',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                if (wide)
                  SizedBox(
                    height: 196,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          flex: 5,
                          child: _OwnerReceivableHero(
                            value: _money(receivable),
                            customers: customers.length,
                            overdue: _money(overdue),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          flex: 7,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(
                                child: _MetricCard(
                                  title: 'Today’s collections',
                                  value: _money(periodReceived),
                                  foot: '${periodTransactions.length} payments',
                                  icon: Icons.south_west_rounded,
                                  color: _ink,
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: _MetricCard(
                                  title: 'New purchases',
                                  value: _money(periodPurchases),
                                  foot: 'In selected period',
                                  icon: Icons.shopping_bag_outlined,
                                  color: _ink,
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: _MetricCard(
                                  title: 'Active customers',
                                  value: '${customers.length}',
                                  foot: 'Across $_locationCount locations',
                                  icon: Icons.groups_2_outlined,
                                  color: _ink,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  )
                else ...[
                  _OwnerReceivableHero(
                    value: _money(receivable),
                    customers: customers.length,
                    overdue: _money(overdue),
                  ),
                  const SizedBox(height: 10),
                  GridView.count(
                    crossAxisCount: medium ? 3 : 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    childAspectRatio: 1.45,
                    children: [
                      _MetricCard(
                        title: 'Collections',
                        value: _money(periodReceived),
                        foot: '${periodTransactions.length} payments',
                        icon: Icons.south_west_rounded,
                        color: _ink,
                      ),
                      _MetricCard(
                        title: 'New purchases',
                        value: _money(periodPurchases),
                        foot: 'In selected period',
                        icon: Icons.shopping_bag_outlined,
                        color: _ink,
                      ),
                      _MetricCard(
                        title: 'Active customers',
                        value: '${customers.length}',
                        foot: 'Across $_locationCount locations',
                        icon: Icons.groups_2_outlined,
                        color: _ink,
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 20),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    _quickAction(
                      Icons.person_add_alt_1_rounded,
                      'Add customer',
                      widget.onAddCustomer,
                    ),
                    _quickAction(
                      Icons.shopping_cart_outlined,
                      'Record purchase',
                      widget.onRecordPurchase,
                    ),
                    _quickAction(
                      Icons.route_rounded,
                      'Create route',
                      widget.onOpenRoute,
                    ),
                    _quickAction(
                      Icons.receipt_long_rounded,
                      'View ledger',
                      widget.onOpenPayments,
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                if (wide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 6,
                        child: _panel(child: _paymentsChart(days)),
                      ),
                      const SizedBox(width: 20),
                      Expanded(
                        flex: 4,
                        child: _panel(child: _recentPayments(recent)),
                      ),
                    ],
                  )
                else ...[
                  _panel(child: _paymentsChart(days)),
                  const SizedBox(height: 12),
                  _panel(child: _recentPayments(recent)),
                ],
                const SizedBox(height: 20),
                if (wide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 6,
                        child: _panel(
                          child: _salesmanActivity(
                            _todaySalesmanActivity,
                            customers,
                          ),
                        ),
                      ),
                      const SizedBox(width: 20),
                      Expanded(
                        flex: 4,
                        child: _panel(child: _locationWiseDues(locations)),
                      ),
                    ],
                  )
                else ...[
                  _panel(
                    child: _salesmanActivity(_todaySalesmanActivity, customers),
                  ),
                  const SizedBox(height: 12),
                  _panel(child: _locationWiseDues(locations)),
                ],
                if (_visitLoadError != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Salesman activity is unavailable until visit tracking is configured.',
                    style: TextStyle(color: _muted, fontSize: 12.5),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildMobileDashboard({
    required List<Customer> customers,
    required double receivable,
    required double overdue,
    required List<PaymentTransaction> recent,
    required Map<String, double> locations,
    required List<_DayTotals> days,
    required double periodReceived,
    required double periodPurchases,
    required int paymentCount,
  }) {
    return RefreshIndicator(
      onRefresh: _load,
      color: _green,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: _green,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.account_balance_wallet_rounded,
                  color: Colors.white,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Sydex',
                      style: TextStyle(
                        color: _ink,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      'Business overview',
                      style: TextStyle(color: _muted, fontSize: 11),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Search customers',
                onPressed: widget.onOpenCustomers,
                icon: Icon(Icons.search_rounded, color: _ink),
              ),
              IconButton(
                tooltip: 'Notifications',
                onPressed: widget.onOpenNotifications,
                icon: Icon(Icons.notifications_none_rounded, color: _ink),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _OwnerReceivableHero(
            value: _money(receivable),
            customers: customers.length,
            overdue: _money(overdue),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _mobileMetric(
                  'Collected today',
                  _money(periodReceived),
                  Icons.south_west_rounded,
                  _ink,
                  _surface,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _mobileMetric(
                  'New purchases',
                  _money(periodPurchases),
                  Icons.shopping_bag_outlined,
                  _ink,
                  _surface,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            'Quick actions',
            style: TextStyle(
              color: _ink,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _mobileAction(
                Icons.person_add_alt_1_rounded,
                'Customer',
                widget.onAddCustomer,
              ),
              _mobileAction(
                Icons.payments_outlined,
                'Payment',
                widget.onOpenPayments,
              ),
              _mobileAction(
                Icons.shopping_cart_outlined,
                'Purchase',
                widget.onRecordPurchase,
              ),
              _mobileAction(Icons.route_rounded, 'Route', widget.onOpenRoute),
            ],
          ),
          const SizedBox(height: 20),
          _panel(child: _paymentsChart(days)),
          const SizedBox(height: 14),
          _panel(child: _recentPayments(recent)),
          const SizedBox(height: 14),
          _panel(child: _salesmanActivity(_todaySalesmanActivity, customers)),
          const SizedBox(height: 14),
          _panel(
            child: _locationWiseDues(
              Map<String, double>.fromEntries(locations.entries.take(3)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _mobileMetric(
    String label,
    String value,
    IconData icon,
    Color color,
    Color bg,
  ) => Container(
    height: 104,
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: _line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: _muted,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            Icon(icon, color: _muted, size: 16),
          ],
        ),
        const Spacer(),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: TextStyle(
              color: _ink,
              fontSize: 22,
              fontWeight: FontWeight.w600,
              letterSpacing: -.6,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _mobileAction(IconData icon, String label, VoidCallback? onTap) =>
      SizedBox(
        width: 70,
        child: HorizonPressable(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Column(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: _surface,
                  border: Border.all(color: _line),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(icon, color: _ink, size: 21),
              ),
              const SizedBox(height: 8),
              Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: _ink,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      );

  Widget _mobileSectionHeader(
    String title,
    String action, {
    VoidCallback? onTap,
  }) => Row(
    children: [
      Expanded(
        child: Text(
          title,
          style: TextStyle(
            color: _ink,
            fontSize: 17,
            fontWeight: FontWeight.w700,
            letterSpacing: -.3,
          ),
        ),
      ),
      GestureDetector(
        onTap: onTap,
        child: Text(
          action,
          style: TextStyle(
            color: onTap == null ? _muted : _green,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ],
  );

  double _overdueAmount(List<Customer> customers) {
    final today = DateTime.now();
    final latestByCustomer = <String, DateTime>{};
    for (final entry in _ledgerEntries) {
      final id = entry['customer_id']?.toString();
      final date = DateTime.tryParse(
        entry['transaction_date']?.toString() ?? '',
      )?.toLocal();
      if (id == null || date == null) continue;
      final current = latestByCustomer[id];
      if (current == null || date.isAfter(current)) latestByCustomer[id] = date;
    }
    return customers.fold<double>(0, (total, customer) {
      final balance = TransactionService.getCustomerBalance(customer.id);
      final last = latestByCustomer[customer.id];
      final overdue =
          balance > 0 &&
          last != null &&
          DateTime(
            last.year,
            last.month,
            last.day,
          ).isBefore(DateTime(today.year, today.month, today.day));
      return total + (overdue ? balance : 0);
    });
  }

  Widget _panel({required Widget child}) => Container(
    decoration: BoxDecoration(
      color: _surface,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: _line),
    ),
    padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
    child: child,
  );

  Widget _quickAction(IconData icon, String label, VoidCallback? onPressed) {
    return HorizonPressable(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        height: 46,
        child: IgnorePointer(
          child: OutlinedButton.icon(
            onPressed: onPressed,
            icon: Icon(icon, size: 18, color: _ink),
            label: Text(label),
            style: OutlinedButton.styleFrom(
              foregroundColor: _ink,
              backgroundColor: _surface,
              side: BorderSide(color: _line),
              minimumSize: const Size(0, 46),
              textStyle: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
              shape: const StadiumBorder(),
              padding: const EdgeInsets.symmetric(horizontal: 18),
            ),
          ),
        ),
      ),
    );
  }

  Widget _panelHeader(
    String title, {
    String action = '',
    VoidCallback? onAction,
  }) => Row(
    children: [
      Expanded(
        child: Text(
          title,
          style: TextStyle(
            color: _ink,
            fontWeight: FontWeight.w700,
            fontSize: 16,
            letterSpacing: -.3,
          ),
        ),
      ),
      if (action.isNotEmpty)
        TextButton(
          onPressed: onAction,
          style: TextButton.styleFrom(
            padding: EdgeInsets.zero,
            minimumSize: const Size(30, 24),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: Text(
            action,
            style: TextStyle(
              color: _green,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
    ],
  );

  Widget _paymentsChart(List<_DayTotals> days) {
    final receivedTotal = days.fold<double>(
      0,
      (total, day) => total + day.received,
    );
    final outstanding = days.isEmpty ? 0.0 : days.last.pending;
    final maxReceived = days.fold<double>(
      1,
      (max, day) => math.max(max, day.received).toDouble(),
    );
    final labelIndexes = <int>{
      if (days.isNotEmpty) 0,
      if (days.length > 2) days.length ~/ 2,
      if (days.length > 1) days.length - 1,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _panelHeader(
          'Payments overview',
          action: 'View all',
          onAction: widget.onOpenPayments,
        ),
        const SizedBox(height: 4),
        Text(
          'Daily collections, ${days.isEmpty ? '' : '${_month(days.first.date.month)} ${days.first.date.year}'}',
          style: TextStyle(color: _muted, fontSize: 12.5),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: _chartMetric(
                icon: Icons.south_west_rounded,
                label: 'Collected',
                value: _money(receivedTotal),
                color: _green,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _chartMetric(
                icon: Icons.account_balance_wallet_outlined,
                label: 'Outstanding',
                value: _money(outstanding),
                color: _muted,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        SizedBox(
          height: 176,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: 34,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 22),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        _axis(maxReceived),
                        style: TextStyle(fontSize: 12, color: _muted),
                      ),
                      Text(
                        _axis(maxReceived * .5),
                        style: TextStyle(fontSize: 12, color: _muted),
                      ),
                      Text('0', style: TextStyle(fontSize: 12, color: _muted)),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  children: [
                    Expanded(
                      child: RepaintBoundary(
                        child: SizedBox.expand(
                          child: CustomPaint(
                            painter: _DailyCollectionLinePainter(
                              values: days
                                  .map((day) => day.received)
                                  .toList(growable: false),
                              lineColor: _green,
                              gridColor: _line,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 7),
                    SizedBox(
                      height: 15,
                      child: Row(
                        children: List.generate(
                          days.length,
                          (index) => Expanded(
                            child: Center(
                              child: Text(
                                labelIndexes.contains(index)
                                    ? days[index].date.day.toString()
                                    : '',
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.visible,
                                style: TextStyle(fontSize: 12, color: _muted),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _chartMetric({
    required IconData icon,
    required String label,
    required String value,
    required Color color,
  }) => Container(
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: _line),
    ),
    child: Row(
      children: [
        Icon(icon, size: 17, color: color),
        const SizedBox(width: 7),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(color: _muted, fontSize: 12.5)),
              const SizedBox(height: 2),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: _ink,
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -.4,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  String _axis(double value) {
    if (value >= 100000) return '${(value / 1000).round()}K';
    if (value >= 1000) return '${(value / 1000).toStringAsFixed(0)}K';
    return value.round().toString();
  }

  Widget _recentPayments(List<PaymentTransaction> recent) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _panelHeader(
        'Recent payments',
        action: 'View all',
        onAction: widget.onOpenPayments,
      ),
      const SizedBox(height: 7),
      if (recent.isEmpty) ...[
        SizedBox(
          height: 110,
          child: Center(
            child: Text(
              'No payments recorded yet',
              style: TextStyle(color: _muted, fontSize: 11),
            ),
          ),
        ),
      ] else
        ...recent.map(
          (t) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 16,
                  backgroundColor:
                      Theme.of(context).brightness == Brightness.dark
                      ? Theme.of(context).colorScheme.surfaceContainerHigh
                      : Theme.of(context).colorScheme.surfaceContainer,
                  child: Text(
                    t.customerName.isEmpty
                        ? '?'
                        : t.customerName[0].toUpperCase(),
                    style: TextStyle(
                      color: _ink,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    t.customerName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: _ink,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '+${_money(t.actualAmountReceived)}',
                  style: TextStyle(
                    color: _ink,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  t.isBounced
                      ? Icons.error_outline_rounded
                      : Icons.verified_rounded,
                  size: 13,
                  color: t.isBounced ? _red : _green,
                ),
                const SizedBox(width: 7),
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 64),
                  child: Text(
                    _relativeTime(t.transactionDate),
                    textAlign: TextAlign.right,
                    softWrap: false,
                    style: TextStyle(color: _muted, fontSize: 12.5),
                  ),
                ),
              ],
            ),
          ),
        ),
    ],
  );

  Widget _salesmanActivity(
    List<SalesmanDailyActivity> activities,
    List<Customer> customers,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _panelHeader(
          'Today’s field activity',
          action: 'View map',
          onAction: widget.onOpenVisitAudit,
        ),
        const SizedBox(height: 12),
        if (activities.isEmpty)
          Text(
            'No salesman accounts found.',
            style: TextStyle(color: _muted, fontSize: 12.5),
          )
        else
          ...activities.indexed.expand((entry) {
            final index = entry.$1;
            final activity = entry.$2;
            final routeLocations = activity.routeLocations;
            final locationSet = routeLocations
                .map((location) => location.trim().toLowerCase())
                .toSet();
            final assignedIds = activity.assignedCustomerIds.isNotEmpty
                ? activity.assignedCustomerIds
                : customers
                      .where(
                        (customer) => locationSet.contains(
                          customer.location.trim().toLowerCase(),
                        ),
                      )
                      .map((customer) => customer.id)
                      .toSet();
            final assignedCustomers = customers
                .where((customer) => assignedIds.contains(customer.id))
                .toList();
            final planned = assignedCustomers.length;
            final visited = activity.visitedCustomerCount;
            final todayPayments =
                _todaySalesmanPayments[activity.salesmanId] ??
                _SalesmanTodayPayments();
            // Payment activity must be limited to this salesman’s current
            // assignment. Historical payments from other routes should not
            // inflate today’s route-level paid indicator.
            final routePayments = todayPayments.forCustomers(assignedIds);
            final pending = assignedCustomers.fold<double>(
              0,
              (total, customer) =>
                  total +
                  math.max(
                    0,
                    TransactionService.getCustomerBalance(customer.id),
                  ),
            );
            final progress = planned == 0
                ? 0.0
                : (visited / planned).clamp(0.0, 1.0).toDouble();
            final routeLabel = routeLocations.isEmpty
                ? 'No route assigned'
                : [
                    if (activity.routeName?.trim().isNotEmpty == true)
                      activity.routeName!.trim(),
                    routeLocations.join(' → '),
                  ].join(' · ');
            return [
              if (index > 0) Divider(height: 18, color: _line),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    radius: 16,
                    backgroundColor:
                        Theme.of(context).brightness == Brightness.dark
                        ? Theme.of(context).colorScheme.surfaceContainerHigh
                        : Theme.of(context).colorScheme.surfaceContainer,
                    child: Text(
                      activity.salesmanName.trim().isEmpty
                          ? 'S'
                          : activity.salesmanName.trim()[0].toUpperCase(),
                      style: TextStyle(
                        color: _green,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          activity.salesmanName,
                          style: TextStyle(
                            color: _ink,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          routeLabel,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: _muted, fontSize: 12.5),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          planned == 0
                              ? '$visited visits recorded today'
                              : '$visited/$planned customers visited today',
                          style: TextStyle(color: _muted, fontSize: 12.5),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          'Received ${_money(routePayments.received)} today, ${_money(pending)} still to collect',
                          style: TextStyle(color: _muted, fontSize: 12.5),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 5,
                          runSpacing: 4,
                          children: [
                            _activityChip(
                              'Paid ${routePayments.paidCustomers.length}',
                              _green,
                            ),
                            _activityChip(
                              'Pending ${math.max(0, planned - visited)}',
                              _orange,
                            ),
                            _activityChip(
                              'Refused ${activity.refusedCustomerCount}',
                              _red,
                            ),
                          ],
                        ),
                        if (planned > visited) ...[
                          const SizedBox(height: 3),
                          Text(
                            '${planned - visited} customer${planned - visited == 1 ? '' : 's'} not visited yet',
                            style: TextStyle(color: _orange, fontSize: 12.5),
                          ),
                        ],
                        if (visited > 0 && routePayments.received == 0) ...[
                          const SizedBox(height: 3),
                          Text(
                            'Visits recorded with no collection yet',
                            style: TextStyle(color: _muted, fontSize: 12.5),
                          ),
                        ],
                        if (routePayments.paidCustomers.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            'Paid: ${routePayments.paidCustomers.join(', ')}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: _green, fontSize: 12.5),
                          ),
                        ],
                        const SizedBox(height: 5),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 6,
                            backgroundColor:
                                Theme.of(context).brightness == Brightness.dark
                                ? Theme.of(
                                    context,
                                  ).colorScheme.surfaceContainerHighest
                                : Theme.of(
                                    context,
                                  ).colorScheme.surfaceContainerHighest,
                            valueColor: AlwaysStoppedAnimation(_green),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${(progress * 100).round()}%',
                    style: TextStyle(
                      color: _ink,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ];
          }),
      ],
    );
  }

  Widget _activityChip(String label, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      border: Border.all(color: _line),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            color: _ink,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );

  Widget _locationWiseDues(Map<String, double> locations) {
    final entries = locations.entries.take(4).toList();
    final maxDue = entries.isEmpty ? 1.0 : entries.first.value;
    final colors = [_green, _green, _green, _green];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _panelHeader(
          'Dues by location',
          action: 'View all',
          onAction: widget.onOpenCustomers,
        ),
        const SizedBox(height: 8),
        if (entries.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Text(
              'No outstanding balances by location.',
              style: TextStyle(color: _muted, fontSize: 12.5),
            ),
          )
        else
          ...List.generate(entries.length, (i) {
            final e = entries[i];
            final color = colors[i % colors.length];
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      e.key,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: _ink, fontSize: 14),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 90,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: (e.value / maxDue).clamp(0.0, 1.0).toDouble(),
                        minHeight: 6,
                        backgroundColor: Theme.of(
                          context,
                        ).colorScheme.surfaceContainerHighest,
                        valueColor: AlwaysStoppedAnimation(
                          color.withValues(alpha: 1 - i * .18),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _money(e.value),
                    style: TextStyle(
                      color: _ink,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }

  String _relativeTime(DateTime date) {
    final difference = DateTime.now().difference(date);

    if (difference.isNegative || difference.inMinutes < 1) {
      return 'Just now';
    }

    if (difference.inMinutes < 60) {
      return '${difference.inMinutes} min ago';
    }

    if (difference.inHours < 24) {
      return '${difference.inHours} hour${difference.inHours == 1 ? '' : 's'} ago';
    }

    if (difference.inDays == 1) {
      return 'Yesterday';
    }

    return '${date.day} ${_month(date.month)}';
  }

  String _month(int month) => const [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ][month - 1];
}

class _OwnerReceivableHero extends StatelessWidget {
  const _OwnerReceivableHero({
    required this.value,
    required this.customers,
    required this.overdue,
  });

  final String value;
  final int customers;
  final String overdue;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // A solid, deep panel reads as more considered than a gradient wash.
    final panel = isDark
        ? HorizonTokens.darkSurfaceRaised
        : Color.lerp(scheme.primary, Colors.black, .12)!;
    const ink = Color(0xFFF2F5F2);
    const soft = Color(0xB3F2F5F2);
    const brass = HorizonTokens.brassSoft;
    return Container(
      padding: const EdgeInsets.fromLTRB(26, 24, 26, 22),
      decoration: BoxDecoration(
        color: panel,
        borderRadius: BorderRadius.circular(HorizonTokens.radiusLarge),
        border: isDark ? Border.all(color: HorizonTokens.darkBorder) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            children: [
              Container(width: 18, height: 2, color: brass),
              const SizedBox(width: 10),
              const Text(
                'Total receivable',
                style: TextStyle(
                  color: soft,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  letterSpacing: .1,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              style: const TextStyle(
                color: ink,
                fontSize: 44,
                height: 1,
                fontWeight: FontWeight.w600,
                letterSpacing: -1.8,
              ),
            ),
          ),
          const SizedBox(height: 18),
          Container(height: 1, color: const Color(0x1FFFFFFF)),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Across $customers customers',
                  style: const TextStyle(color: soft, fontSize: 13),
                ),
              ),
              Text(
                'Overdue $overdue',
                style: TextStyle(
                  color: brass,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.title,
    required this.value,
    required this.foot,
    required this.icon,
    required this.color,
  });
  final String title;
  final String value;
  final String foot;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(HorizonTokens.radiusCard),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Icon(icon, color: scheme.onSurfaceVariant, size: 18),
            ],
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                color: scheme.onSurface,
                fontSize: 28,
                fontWeight: FontWeight.w600,
                letterSpacing: -1,
              ),
            ),
          ),
          Text(
            foot,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _SalesmanTodayPayments {
  double received = 0;
  final Set<String> paymentIds = <String>{};
  final Set<String> paidCustomers = <String>{};
  final Map<String, double> receivedByCustomer = <String, double>{};
  final Map<String, String> customerNames = <String, String>{};

  _SalesmanTodayPayments forCustomers(Set<String> customerIds) {
    final filtered = _SalesmanTodayPayments();
    for (final id in customerIds) {
      final amount = receivedByCustomer[id];
      if (amount != null) filtered.received += amount;
      final name = customerNames[id];
      if (name != null) filtered.paidCustomers.add(name);
    }
    return filtered;
  }
}

class _DayTotals {
  const _DayTotals(this.date, this.received, this.pending);
  final DateTime date;
  final double received;
  final double pending;
}

class _DailyCollectionLinePainter extends CustomPainter {
  const _DailyCollectionLinePainter({
    required this.values,
    required this.lineColor,
    required this.gridColor,
  });

  final List<double> values;
  final Color lineColor;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty || size.isEmpty) return;
    final gridPaint = Paint()
      ..color = gridColor.withValues(alpha: .8)
      ..strokeWidth = 1;
    for (var i = 0; i < 4; i++) {
      final y = size.height * i / 3;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final maxValue = values.fold<double>(1, math.max);
    final step = values.length == 1 ? 0.0 : size.width / (values.length - 1);
    final points = List<Offset>.generate(values.length, (index) {
      final progress = (values[index] / maxValue).clamp(0.0, 1.0);
      return Offset(index * step, size.height - progress * size.height);
    });
    final linePath = Path()..moveTo(points.first.dx, points.first.dy);
    for (var index = 1; index < points.length; index++) {
      final previous = points[index - 1];
      final point = points[index];
      final midpoint = (previous.dx + point.dx) / 2;
      linePath.cubicTo(
        midpoint,
        previous.dy,
        midpoint,
        point.dy,
        point.dx,
        point.dy,
      );
    }

    final fillPath = Path.from(linePath)
      ..lineTo(points.last.dx, size.height)
      ..lineTo(points.first.dx, size.height)
      ..close();
    canvas.drawPath(
      fillPath,
      Paint()
        ..color = lineColor.withValues(alpha: .07)
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      linePath,
      Paint()
        ..color = lineColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawCircle(points.last, 3.5, Paint()..color = lineColor);
  }

  @override
  bool shouldRepaint(covariant _DailyCollectionLinePainter oldDelegate) =>
      oldDelegate.values != values ||
      oldDelegate.lineColor != lineColor ||
      oldDelegate.gridColor != gridColor;
}
