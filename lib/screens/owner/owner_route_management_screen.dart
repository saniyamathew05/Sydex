import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:file_selector/file_selector.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../models/customer.dart';
import '../../services/currency_formatter.dart';
import '../../services/customer_service.dart';
import '../../services/salesman_visit_service.dart';
import '../../services/transaction_service.dart';
import '../customers/customer_details_screen.dart';

/// Owner tools for reusable named routes and per-day location assignments.
/// Requires the SQL migration in owner_route_management_schema.sql.
enum OwnerRoutePage { places, salesmen, map }

class OwnerRouteManagementScreen extends StatefulWidget {
  final OwnerRoutePage page;
  const OwnerRouteManagementScreen({
    super.key,
    this.page = OwnerRoutePage.places,
  });

  @override
  State<OwnerRouteManagementScreen> createState() =>
      _OwnerRouteManagementScreenState();
}

class _OwnerRouteManagementScreenState
    extends State<OwnerRouteManagementScreen> {
  final _client = Supabase.instance.client;
  final _routeNameController = TextEditingController();
  RealtimeChannel? _visitStatusChannel;
  bool _refreshingVisitStatuses = false;
  bool _loading = true;
  bool _saving = false;
  String? _error;
  String? _companyId;
  List<Map<String, dynamic>> _routes = [];
  List<Map<String, dynamic>> _salesmen = [];
  final Map<String, List<String>> _todayAssignments = {};
  final Map<String, List<String>> _todayCustomerAssignments = {};

  /// Routes the owner queued for each salesman, oldest first. They start one
  /// by one when the current route is finished.
  final Map<String, List<Map<String, dynamic>>> _queuedRoutesBySalesman = {};
  Map<String, Map<String, String>> _todayCustomerStatusesBySalesman = {};
  final Map<String, String> _customerFiltersBySalesman = {};
  final Map<String, String> _customerSearchBySalesman = {};
  String _salesmanFilterId = '';
  String? _selectedRouteId;
  final Set<String> _selectedSalesmanIds = {};
  Set<String> _selectedCustomerIds = {};
  List<Map<String, dynamic>> _mapVisits = [];
  bool _mapVisitsLoading = false;
  bool _mapVisitsRefreshPending = false;

  Map<String, dynamic>? get _selectedRoute {
    for (final route in _routes) {
      if (route['id'].toString() == _selectedRouteId) return route;
    }
    return null;
  }

  DateTime _routeUpdatedAt(Map<String, dynamic> route) =>
      DateTime.tryParse(route['updated_at']?.toString() ?? '')?.toLocal() ??
      DateTime.fromMillisecondsSinceEpoch(0);

  /// Routes with the most recently added or edited first.
  List<Map<String, dynamic>> get _routesNewestFirst =>
      [..._routes]
        ..sort((a, b) => _routeUpdatedAt(b).compareTo(_routeUpdatedAt(a)));

  Set<String> _routeCustomerIds(Map<String, dynamic>? route) => route == null
      ? <String>{}
      : Set<String>.from(
          ((route['customer_ids'] as List?) ?? const []).map(
            (value) => value.toString(),
          ),
        );

  /// Opens a saved route and shows exactly the customers saved under it.
  /// A brand-new route with no customers keeps any picks already made.
  void _openRoute(String? id) {
    setState(() {
      _selectedRouteId = id;
      _selectedSalesmanIds.clear();
      final saved = _routeCustomerIds(_selectedRoute);
      if (saved.isNotEmpty) _selectedCustomerIds = saved;
    });
  }

  List<String> _locationsForSelectedCustomers() {
    final byId = {
      for (final customer in CustomerService.customers) customer.id: customer,
    };
    final locations = <String>[];
    final seen = <String>{};
    for (final id in _selectedCustomerIds) {
      final location = byId[id]?.location.trim() ?? '';
      if (location.isNotEmpty && seen.add(location.toLowerCase())) {
        locations.add(location);
      }
    }
    return locations;
  }

  List<String> _otherSalesmenAssignedToCustomer(
    String customerId, {
    String excludingSalesmanId = '',
  }) {
    return _salesmen
        .where((salesman) {
          final salesmanId = (salesman['id'] ?? '').toString();
          return salesmanId.isNotEmpty &&
              salesmanId != excludingSalesmanId &&
              (_todayCustomerAssignments[salesmanId] ?? const <String>[])
                  .contains(customerId);
        })
        .map((salesman) => (salesman['name'] ?? 'Salesman').toString())
        .toList();
  }

  @override
  void initState() {
    super.initState();
    _load();
    if (widget.page == OwnerRoutePage.map) {
      Future.microtask(_loadMapVisits);
    }
  }

  @override
  void dispose() {
    final visitStatusChannel = _visitStatusChannel;
    if (visitStatusChannel != null) {
      unawaited(_client.removeChannel(visitStatusChannel));
    }
    _routeNameController.dispose();
    super.dispose();
  }

  void _subscribeToVisitStatuses(String companyId) {
    if (widget.page != OwnerRoutePage.salesmen &&
        widget.page != OwnerRoutePage.map) {
      return;
    }
    if (_visitStatusChannel != null && _companyId == companyId) return;

    final previousChannel = _visitStatusChannel;
    _visitStatusChannel = null;
    if (previousChannel != null) {
      unawaited(_client.removeChannel(previousChannel));
    }

    _visitStatusChannel = _client
        .channel('owner-visit-statuses-$companyId')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'salesman_customer_daily_status',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'company_id',
            value: companyId,
          ),
          callback: (_) {
            if (widget.page == OwnerRoutePage.map) {
              unawaited(_loadMapVisits());
            } else {
              unawaited(_refreshVisitStatuses());
            }
          },
        )
        .subscribe();
  }

  Future<void> _refreshVisitStatuses() async {
    if (_refreshingVisitStatuses) return;
    _refreshingVisitStatuses = true;
    try {
      final companyId = _companyId;
      if (companyId == null) return;
      final statuses =
          await SalesmanVisitService.loadTodayStatusesForOwnerBySalesman(
            companyId: companyId,
          );
      if (mounted) {
        setState(() => _todayCustomerStatusesBySalesman = statuses);
      }
    } catch (error) {
      debugPrint('Could not refresh owner visit statuses: $error');
    } finally {
      _refreshingVisitStatuses = false;
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await CustomerService.loadCustomers();
      await TransactionService.loadCustomerBalances();
      final companyId = await _requireCompanyId();
      final now = DateTime.now();
      final todayKey =
          '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      List<Map<String, dynamic>> routeRows;
      try {
        final rows = await _client
            .from('salesman_route_templates')
            .select(
              'id, route_name, locations, customer_ids, updated_at, company_id',
            )
            .eq('company_id', companyId)
            .order('route_name');
        routeRows = List<Map<String, dynamic>>.from(rows);
      } catch (error) {
        // Keep existing routes usable until the optional customer_ids migration
        // has been applied in Supabase.
        debugPrint('Customer-level route column unavailable: $error');
        final rows = await _client
            .from('salesman_route_templates')
            .select('id, route_name, locations, updated_at, company_id')
            .eq('company_id', companyId)
            .order('route_name');
        routeRows = List<Map<String, dynamic>>.from(rows);
      }
      final results = await Future.wait<dynamic>([
        Future.value(routeRows),
        _client.from('profiles').select('id, name, role').order('name'),
        _client
            .from('salesman_daily_route_selections')
            .select(
              'salesman_id, locations, customer_ids, route_date, company_id',
            )
            .eq('company_id', companyId)
            .lte('route_date', todayKey)
            .order('route_date', ascending: false),
        SalesmanVisitService.loadTodayStatusesForOwnerBySalesman(
          companyId: companyId,
        ),
      ]);
      final allProfiles = List<Map<String, dynamic>>.from(results[1] as List);
      final assignmentRows = List<Map<String, dynamic>>.from(
        results[2] as List,
      );
      final todayStatuses = Map<String, Map<String, String>>.from(
        results[3] as Map<String, Map<String, String>>,
      );
      final assignments = <String, List<String>>{};
      final customerAssignments = <String, List<String>>{};
      for (final row in assignmentRows) {
        final id = (row['salesman_id'] ?? '').toString();
        final rawLocations = row['locations'];
        if (id.isNotEmpty && !assignments.containsKey(id)) {
          // The latest dated row is the active assignment. Empty rows are
          // owner-created removal markers that keep older routes inactive.
          if (rawLocations is List) {
            assignments[id] = rawLocations.map((e) => e.toString()).toList();
          } else {
            assignments[id] = <String>[];
          }
        }
        final rawCustomerIds = row['customer_ids'];
        List<String> parsedCustomerIds = const <String>[];
        if (rawCustomerIds is List) {
          parsedCustomerIds = rawCustomerIds.map((e) => e.toString()).toList();
        } else if (rawCustomerIds is String &&
            rawCustomerIds.trim().isNotEmpty) {
          try {
            final decoded = jsonDecode(rawCustomerIds);
            if (decoded is List) {
              parsedCustomerIds = decoded.map((e) => e.toString()).toList();
            }
          } catch (_) {
            // Keep the location assignment fallback for malformed legacy data.
          }
        }
        if (id.isNotEmpty && !customerAssignments.containsKey(id)) {
          customerAssignments[id] = parsedCustomerIds;
        }
      }
      final salesmen = allProfiles
          .where(
            (p) => (p['role'] ?? '').toString().toLowerCase() == 'salesman',
          )
          .toList();
      final queued = await _loadQueuedRoutes(companyId);
      if (!mounted) return;
      setState(() {
        _queuedRoutesBySalesman
          ..clear()
          ..addAll(queued);
        _companyId = companyId;
        _routes = List<Map<String, dynamic>>.from(results[0] as List);
        _salesmen = salesmen;
        _todayAssignments
          ..clear()
          ..addAll(assignments);
        _todayCustomerAssignments
          ..clear()
          ..addAll(customerAssignments);
        _todayCustomerStatusesBySalesman = todayStatuses;
        final knownIds = _routes.map((r) => r['id'].toString()).toSet();
        if (!knownIds.contains(_selectedRouteId)) _selectedRouteId = null;
        _selectedRouteId ??= _routes.isEmpty
            ? null
            : _routesNewestFirst.first['id'].toString();
        final availableSalesmanIds = _salesmen
            .map((salesman) => salesman['id'].toString())
            .toSet();
        if (!availableSalesmanIds.contains(_salesmanFilterId)) {
          _salesmanFilterId = '';
        }
        _selectedSalesmanIds.removeWhere(
          (id) => !availableSalesmanIds.contains(id),
        );
        _selectedCustomerIds = _selectedRoute == null
            ? <String>{}
            : Set<String>.from(
                ((_selectedRoute!['customer_ids'] as List?) ?? const []).map(
                  (e) => e.toString(),
                ),
              );
        _loading = false;
      });
      _subscribeToVisitStatuses(companyId);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error =
            'Could not load routes. Check your connection and route setup.';
      });
      debugPrint('Owner route management load failed: $error');
    }
  }

  Future<String> _requireCompanyId() async {
    final cached = _companyId;
    if (cached != null && cached.isNotEmpty) return cached;
    final userId = _client.auth.currentUser?.id;
    if (userId == null) throw StateError('Please sign in again.');
    final profile = await _client
        .from('profiles')
        .select('company_id')
        .eq('id', userId)
        .maybeSingle();
    final companyId = profile?['company_id']?.toString();
    if (companyId == null || companyId.isEmpty) {
      throw StateError('This owner account is not linked to a company.');
    }
    _companyId = companyId;
    return companyId;
  }

  Future<void> _loadMapVisits() async {
    if (!mounted) return;
    if (_mapVisitsLoading) {
      _mapVisitsRefreshPending = true;
      return;
    }
    setState(() => _mapVisitsLoading = true);
    try {
      final userId = _client.auth.currentUser?.id;
      if (userId == null) throw StateError('Please sign in again.');
      final profile = await _client
          .from('profiles')
          .select('company_id')
          .eq('id', userId)
          .maybeSingle();
      final companyId = profile?['company_id']?.toString();
      if (companyId == null || companyId.isEmpty) {
        throw StateError('This account is not linked to a company.');
      }

      final customers = List<Map<String, dynamic>>.from(
        await _client
            .from('customers')
            .select('id, business_name, location, latitude, longitude')
            .eq('company_id', companyId)
            .eq('is_active', true)
            .not('latitude', 'is', null)
            .not('longitude', 'is', null)
            .order('business_name')
            .limit(2000),
      );
      final customerIds = customers
          .map((row) => row['id']?.toString())
          .whereType<String>()
          .toList();
      final now = DateTime.now();
      final todayKey =
          '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final statuses = customerIds.isEmpty
          ? <Map<String, dynamic>>[]
          : List<Map<String, dynamic>>.from(
              await _client
                  .from('salesman_customer_daily_status')
                  .select('customer_id, status')
                  .eq('status_date', todayKey)
                  .inFilter('customer_id', customerIds),
            );
      final statusByCustomer = {
        for (final row in statuses)
          row['customer_id'].toString(): row['status']?.toString() ?? '',
      };
      final points = <Map<String, dynamic>>[];
      for (final customer in customers) {
        final lat = double.tryParse(customer['latitude']?.toString() ?? '');
        final lng = double.tryParse(customer['longitude']?.toString() ?? '');
        if (lat == null ||
            lng == null ||
            lat < -90 ||
            lat > 90 ||
            lng < -180 ||
            lng > 180) {
          continue;
        }
        points.add({
          ...customer,
          'latitude': lat,
          'longitude': lng,
          'status': statusByCustomer[customer['id'].toString()] ?? '',
        });
      }
      if (!mounted) return;
      setState(() {
        _mapVisits = points;
      });
    } catch (error) {
      debugPrint('Load visit map points failed: $error');
    } finally {
      if (mounted) {
        setState(() => _mapVisitsLoading = false);
        if (_mapVisitsRefreshPending) {
          _mapVisitsRefreshPending = false;
          unawaited(_loadMapVisits());
        }
      }
    }
  }

  Future<void> _createRoute() async {
    final name = _routeNameController.text.trim();
    if (name.isEmpty) {
      _message('Enter a route name first.');
      return;
    }
    setState(() => _saving = true);
    try {
      final companyId = await _requireCompanyId();
      final row = await _client
          .from('salesman_route_templates')
          .insert({
            'company_id': companyId,
            'route_name': name,
            'locations': <String>[],
          })
          .select('id, route_name, locations, updated_at, company_id')
          .single();
      if (!mounted) return;
      setState(() {
        _routes.add({
          ...Map<String, dynamic>.from(row),
          'customer_ids': <String>[],
          'updated_at':
              row['updated_at'] ?? DateTime.now().toUtc().toIso8601String(),
        });
        _routes.sort(
          (a, b) => a['route_name'].toString().toLowerCase().compareTo(
            b['route_name'].toString().toLowerCase(),
          ),
        );
        _selectedRouteId = row['id'].toString();
        _selectedCustomerIds = <String>{};
        _routeNameController.clear();
      });
      _message('Route created. Select its locations below.');
    } catch (error) {
      debugPrint('Create route failed: $error');
      _message(
        'Could not create that route. Check whether the name already exists.',
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _renameRoute() async {
    final route = _selectedRoute;
    if (route == null) return;
    final controller = TextEditingController(
      text: route['route_name'].toString(),
    );
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Rename route'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Route name'),
          onSubmitted: (value) => Navigator.pop(dialogContext, value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('Save name'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null ||
        name.trim().isEmpty ||
        name.trim() == route['route_name'])
      return;
    setState(() => _saving = true);
    try {
      await _client
          .from('salesman_route_templates')
          .update({
            'route_name': name.trim(),
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', route['id'].toString());
      if (!mounted) return;
      setState(() {
        final index = _routes.indexWhere(
          (r) => r['id'].toString() == route['id'].toString(),
        );
        if (index >= 0) {
          _routes[index] = {..._routes[index], 'route_name': name.trim()};
          _routes.sort(
            (a, b) => a['route_name'].toString().toLowerCase().compareTo(
              b['route_name'].toString().toLowerCase(),
            ),
          );
        }
      });
      _message('Route renamed to ${name.trim()}.');
    } catch (error) {
      debugPrint('Rename route failed: $error');
      _message(
        'Could not rename route. Make sure the name is not already in use.',
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _saveTemplateLocations() async {
    final route = _selectedRoute;
    if (route == null) return;
    setState(() => _saving = true);
    try {
      if (_selectedCustomerIds.isEmpty) {
        _message('Select at least one customer first.');
        return;
      }
      final locations = _locationsForSelectedCustomers();
      await _client
          .from('salesman_route_templates')
          .update({
            'locations': locations,
            'customer_ids': _selectedCustomerIds.toList(),
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', route['id'].toString());
      if (!mounted) return;
      setState(() {
        final index = _routes.indexWhere(
          (r) => r['id'].toString() == route['id'].toString(),
        );
        if (index >= 0)
          _routes[index] = {
            ..._routes[index],
            'locations': locations,
            'customer_ids': _selectedCustomerIds.toList(),
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          };
      });
      _message('Default locations saved for ${route['route_name']}.');
    } catch (error) {
      debugPrint('Save route locations failed: $error');
      _message('Could not save these locations. Please try again.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _selectRouteCustomers() async {
    final eligible =
        CustomerService.customers
            .where(
              (customer) =>
                  // A route should only be assigned from customers who
                  // currently owe money. A customer whose balance reaches
                  // zero after today's payment remains visible to the
                  // salesman through today's visit/status record. Existing
                  // assignments to other salesmen do not exclude a customer.
                  TransactionService.getCustomerBalance(customer.id) > 0,
            )
            .toList()
          ..sort(
            (a, b) => a.businessName.toLowerCase().compareTo(
              b.businessName.toLowerCase(),
            ),
          );
    // Start with the current route selection so individual customer choices
    // can be added to customers already included through locations.
    final selected = Set<String>.from(_selectedCustomerIds);
    var searchQuery = '';
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final filteredEligible = eligible.where((customer) {
            final query = searchQuery.trim().toLowerCase();
            if (query.isEmpty) return true;
            return customer.businessName.toLowerCase().contains(query) ||
                customer.location.toLowerCase().contains(query) ||
                customer.phone.toLowerCase().contains(query);
          }).toList();
          return AlertDialog(
            title: Text(
              selected.isEmpty
                  ? 'Choose customers to visit'
                  : '${selected.length} customers selected',
            ),
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 24,
              vertical: 24,
            ),
            content: SizedBox(
              width: MediaQuery.sizeOf(context).width * 0.82,
              height: MediaQuery.sizeOf(context).height * 0.68,
              child: Column(
                children: [
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Select only the customers this route should include. '
                      'Only customers you select here will be assigned and shown to salesmen. '
                      'A customer may be assigned to more than one salesman.',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    decoration: const InputDecoration(
                      labelText: 'Search customers',
                      hintText: 'Search by name, location, or phone',
                      prefixIcon: Icon(Icons.search),
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (value) =>
                        setDialogState(() => searchQuery = value),
                  ),
                  const SizedBox(height: 10),
                  if (eligible.isEmpty)
                    const Expanded(
                      child: Center(
                        child: Text(
                          'No customers with a pending balance found.',
                        ),
                      ),
                    )
                  else if (filteredEligible.isEmpty)
                    const Expanded(
                      child: Center(
                        child: Text('No matching customers found.'),
                      ),
                    )
                  else
                    Expanded(
                      child: ListView(
                        children: filteredEligible.map((customer) {
                          final otherSalesmen =
                              _otherSalesmenAssignedToCustomer(customer.id);
                          return CheckboxListTile(
                            value: selected.contains(customer.id),
                            title: Text(customer.businessName),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(customer.location),
                                const SizedBox(height: 2),
                                Text(
                                  CurrencyFormatter.customerBalance(
                                    TransactionService.getCustomerBalance(
                                      customer.id,
                                    ),
                                  ),
                                  style: TextStyle(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                if (otherSalesmen.isNotEmpty)
                                  Text(
                                    'Also assigned to: ${otherSalesmen.join(', ')}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context).textTheme.bodySmall
                                        ?.copyWith(
                                          color: Theme.of(
                                            context,
                                          ).colorScheme.secondary,
                                          fontWeight: FontWeight.w600,
                                        ),
                                  ),
                              ],
                            ),
                            onChanged: (checked) => setDialogState(() {
                              if (checked == true) {
                                selected.add(customer.id);
                              } else {
                                selected.remove(customer.id);
                              }
                            }),
                          );
                        }).toList(),
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: eligible.isEmpty
                    ? null
                    : () => setDialogState(() => selected.clear()),
                child: const Text('Clear selected'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  setState(() => _selectedCustomerIds = selected);
                  Navigator.pop(dialogContext);
                },
                child: const Text('Save selection'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _selectRouteLocations() async {
    final eligible = CustomerService.customers
        .where(
          (customer) =>
              TransactionService.getCustomerBalance(customer.id) > 0 &&
              customer.location.trim().isNotEmpty,
        )
        .toList();
    final customersByLocation = <String, List<Customer>>{};
    for (final customer in eligible) {
      final location = customer.location.trim();
      customersByLocation.putIfAbsent(location, () => []).add(customer);
    }
    final locations = customersByLocation.keys.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    // Location additions are intentionally fresh. Existing selected customers
    // may represent only part of a location, so preselecting that location
    // would accidentally add every customer in it.
    final selectedLocations = <String>{};
    var searchQuery = '';

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final query = searchQuery.trim().toLowerCase();
          final filteredLocations = locations
              .where((location) => location.toLowerCase().contains(query))
              .toList();
          return AlertDialog(
            title: Text(
              selectedLocations.isEmpty
                  ? 'Choose route locations'
                  : '${selectedLocations.length} locations selected',
            ),
            insetPadding: const EdgeInsets.all(16),
            content: SizedBox(
              width: math.min(560, MediaQuery.sizeOf(context).width - 48),
              height: math.min(520, MediaQuery.sizeOf(context).height * .62),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'All customers with a pending balance in the selected locations will be added to this route.',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'Search locations',
                      prefixIcon: Icon(Icons.search),
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (value) =>
                        setDialogState(() => searchQuery = value),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: locations.isEmpty
                        ? const Center(
                            child: Text(
                              'No customer locations with pending balances found.',
                            ),
                          )
                        : filteredLocations.isEmpty
                        ? const Center(
                            child: Text('No matching locations found.'),
                          )
                        : ListView.builder(
                            itemCount: filteredLocations.length,
                            itemBuilder: (context, index) {
                              final location = filteredLocations[index];
                              final count =
                                  customersByLocation[location]!.length;
                              return CheckboxListTile(
                                value: selectedLocations.contains(location),
                                contentPadding: EdgeInsets.zero,
                                title: Text(location),
                                subtitle: Text(
                                  '$count customer${count == 1 ? '' : 's'} with a pending balance',
                                ),
                                onChanged: (checked) => setDialogState(() {
                                  if (checked == true) {
                                    selectedLocations.add(location);
                                  } else {
                                    selectedLocations.remove(location);
                                  }
                                }),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: selectedLocations.isEmpty
                    ? null
                    : () => setDialogState(selectedLocations.clear),
                child: const Text('Clear'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  final selectedIds = <String>{
                    for (final location in selectedLocations)
                      ...customersByLocation[location]!.map(
                        (customer) => customer.id,
                      ),
                  };
                  // Location selection is additive: owners can include all
                  // customers in selected areas, then add specific customers
                  // from any other area through the customer picker.
                  setState(
                    () => _selectedCustomerIds = {
                      ..._selectedCustomerIds,
                      ...selectedIds,
                    },
                  );
                  Navigator.pop(dialogContext);
                },
                child: const Text('Use locations'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _assignForToday() async {
    final route = _selectedRoute;
    final salesmanIds = _selectedSalesmanIds.toList();
    if (route == null || salesmanIds.isEmpty) {
      _message('Create a route and select at least one salesman first.');
      return;
    }
    if (_selectedCustomerIds.isEmpty) {
      _message('Select at least one customer first.');
      return;
    }
    setState(() => _saving = true);
    try {
      final companyId = await _requireCompanyId();
      final locations = _locationsForSelectedCustomers();
      // The latest dated assignment remains active until the owner removes it.
      // Keep the saved named route in sync so salesmen can display its name.
      await _client
          .from('salesman_route_templates')
          .update({
            'company_id': companyId,
            'locations': locations,
            'customer_ids': _selectedCustomerIds.toList(),
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', route['id'].toString());
      final assignmentStates = await Future.wait(
        salesmanIds.map(
          (salesmanId) async => MapEntry(
            salesmanId,
            (await _client.rpc(
              'queue_or_assign_salesman_route',
              params: {
                'p_salesman_id': salesmanId,
                'p_locations': locations,
                'p_customer_ids': _selectedCustomerIds.toList(),
              },
            )).toString(),
          ),
        ),
      );
      final activeSalesmanIds = assignmentStates
          .where((entry) => entry.value == 'active')
          .map((entry) => entry.key)
          .toSet();
      final queuedCount = assignmentStates
          .where((entry) => entry.value == 'queued')
          .length;

      if (!mounted) return;
      setState(() {
        final routeIndex = _routes.indexWhere(
          (item) => item['id'].toString() == route['id'].toString(),
        );
        if (routeIndex >= 0) {
          _routes[routeIndex] = {
            ..._routes[routeIndex],
            'locations': locations,
            'customer_ids': _selectedCustomerIds.toList(),
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          };
        }
        for (final salesmanId in activeSalesmanIds) {
          _todayAssignments[salesmanId] = locations;
          _todayCustomerAssignments[salesmanId] = List<String>.from(
            _selectedCustomerIds,
          );
        }
      });
      final activeCount = activeSalesmanIds.length;
      _message(
        [
          if (activeCount > 0)
            'Route activated for $activeCount salesman${activeCount == 1 ? '' : 's'}',
          if (queuedCount > 0)
            'queued for $queuedCount salesman${queuedCount == 1 ? '' : 's'} until their current route is finished',
        ].join('; '),
      );
      await _load();
    } catch (error) {
      debugPrint('Assign daily route failed: $error');
      _message(
        'Could not assign today’s route. Please check the route database setup.',
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<Map<String, List<Map<String, dynamic>>>> _loadQueuedRoutes(
    String companyId,
  ) async {
    final result = <String, List<Map<String, dynamic>>>{};
    try {
      final rows = await _client
          .from('salesman_route_queue')
          .select('id, salesman_id, locations, customer_ids, created_at')
          .eq('company_id', companyId)
          .order('created_at')
          .order('id');
      for (final raw in List<Map<String, dynamic>>.from(rows)) {
        final row = Map<String, dynamic>.from(raw);
        row['customer_ids'] = _customerIdsFrom(row['customer_ids']);
        final salesmanId = (row['salesman_id'] ?? '').toString();
        if (salesmanId.isEmpty) continue;
        result.putIfAbsent(salesmanId, () => []).add(row);
      }
    } catch (error) {
      // Queued routes are extra information; the page still works without.
      debugPrint('Could not load queued routes: $error');
    }
    return result;
  }

  List<String> _customerIdsFrom(dynamic value) {
    if (value is List) return value.map((e) => e.toString()).toList();
    if (value is String && value.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(value);
        if (decoded is List) return decoded.map((e) => e.toString()).toList();
      } catch (_) {}
    }
    return <String>[];
  }

  /// The saved route whose customers match, so a queued route can be shown
  /// by name ("Harbour line") instead of as a bare list.
  String? _routeNameForCustomers(List<String> customerIds) {
    final wanted = customerIds.toSet();
    if (wanted.isEmpty) return null;
    for (final route in _routes) {
      final ids = _customerIdsFrom(route['customer_ids']).toSet();
      if (ids.isNotEmpty &&
          ids.length == wanted.length &&
          ids.containsAll(wanted)) {
        return route['route_name']?.toString();
      }
    }
    return null;
  }

  List<String> _locationsForCustomerIds(Iterable<String> ids) {
    final wanted = ids.toSet();
    final locations = <String>{};
    for (final customer in CustomerService.customers) {
      if (wanted.contains(customer.id) && customer.location.trim().isNotEmpty) {
        locations.add(customer.location.trim());
      }
    }
    final list = locations.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return list;
  }

  /// Owner finishes a salesman's current route, for example when the
  /// salesman forgot to press Finish route. The next queued route starts.
  Future<void> _removeTodayAssignment({
    required String salesmanId,
    required String salesmanName,
  }) async {
    final queue = _queuedRoutesBySalesman[salesmanId] ?? const [];
    String nextLine;
    if (queue.isEmpty) {
      nextLine = '$salesmanName will have no route until you assign a new one.';
    } else {
      final next = queue.first;
      final ids = _customerIdsFrom(next['customer_ids']);
      final name = _routeNameForCustomers(ids) ?? 'The next queued route';
      nextLine =
          '$name (${ids.length} customer${ids.length == 1 ? '' : 's'}) will start for $salesmanName straight away.';
    }
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.flag_outlined, size: 32),
        title: const Text('Finish this route?'),
        content: Text(
          'Are you sure you want to finish $salesmanName’s current route?\n\n'
          'Visits and payments already recorded stay saved.\n\n$nextLine',
          style: const TextStyle(fontSize: 16, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('No, keep it'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Yes, finish route'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    setState(() => _saving = true);
    try {
      final activation = await _client.rpc(
        'activate_next_salesman_route',
        params: {'p_salesman_id': salesmanId, 'p_allow_owner': true},
      );
      if (!mounted) return;
      await _load();
      _message(
        activation.toString() == 'next_route_activated'
            ? 'Route finished for $salesmanName. Their next queued route has started.'
            : 'Route finished for $salesmanName.',
      );
    } catch (error) {
      debugPrint('Finish salesman route failed: $error');
      _message('Could not finish this route. Please try again.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Change which customers are on a queued route before it starts.
  Future<void> _editQueuedRoute({
    required String salesmanName,
    required Map<String, dynamic> queued,
  }) async {
    final selected = _customerIdsFrom(queued['customer_ids']).toSet();
    final routeName =
        _routeNameForCustomers(selected.toList()) ?? 'Queued route';
    var query = '';
    final customers = [...CustomerService.customers]
      ..sort(
        (a, b) => a.businessName.toLowerCase().compareTo(
          b.businessName.toLowerCase(),
        ),
      );
    final result = await showDialog<Set<String>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final shown = customers.where((customer) {
            final q = query.trim().toLowerCase();
            return q.isEmpty ||
                customer.businessName.toLowerCase().contains(q) ||
                customer.location.toLowerCase().contains(q);
          }).toList();
          return AlertDialog(
            title: Text('Edit $routeName'),
            content: SizedBox(
              width: 480,
              height: 460,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'For $salesmanName. Tick the customers to visit on this route.',
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    decoration: const InputDecoration(
                      labelText: 'Search customers',
                      prefixIcon: Icon(Icons.search_rounded),
                    ),
                    onChanged: (value) => setDialogState(() => query = value),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${selected.length} selected',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Expanded(
                    child: ListView.builder(
                      itemCount: shown.length,
                      itemBuilder: (context, index) {
                        final customer = shown[index];
                        return CheckboxListTile(
                          value: selected.contains(customer.id),
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          title: Text(customer.businessName),
                          subtitle: Text(customer.location),
                          onChanged: (value) => setDialogState(() {
                            if (value == true) {
                              selected.add(customer.id);
                            } else {
                              selected.remove(customer.id);
                            }
                          }),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: selected.isEmpty
                    ? null
                    : () => Navigator.pop(dialogContext, selected),
                child: const Text('Save changes'),
              ),
            ],
          );
        },
      ),
    );
    if (result == null || result.isEmpty || !mounted) return;

    // Keep the original visit order for customers that stay on the route,
    // then add newly ticked customers at the end.
    final original = _customerIdsFrom(queued['customer_ids']);
    final ordered = [
      ...original.where(result.contains),
      ...result.where((id) => !original.contains(id)),
    ];
    setState(() => _saving = true);
    try {
      await _client.rpc(
        'update_queued_salesman_route',
        params: {
          'p_queue_id': queued['id'].toString(),
          'p_locations': _locationsForCustomerIds(ordered),
          'p_customer_ids': ordered,
        },
      );
      if (!mounted) return;
      await _load();
      _message('Queued route updated for $salesmanName.');
    } catch (error) {
      debugPrint('Update queued route failed: $error');
      _message(
        'Could not update this queued route. It may have already started.',
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _removeQueuedRoute({
    required String salesmanName,
    required Map<String, dynamic> queued,
  }) async {
    final ids = _customerIdsFrom(queued['customer_ids']);
    final name = _routeNameForCustomers(ids) ?? 'this queued route';
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove queued route?'),
        content: Text(
          'Remove $name for $salesmanName? It has not started yet, so no visits are affected.',
          style: const TextStyle(fontSize: 16, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('No, keep it'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Yes, remove'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    setState(() => _saving = true);
    try {
      await _client.rpc(
        'remove_queued_salesman_route',
        params: {'p_queue_id': queued['id'].toString()},
      );
      if (!mounted) return;
      await _load();
      _message('Queued route removed for $salesmanName.');
    } catch (error) {
      debugPrint('Remove queued route failed: $error');
      _message('Could not remove this queued route. Please try again.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _queuedRoutesSection({
    required String salesmanId,
    required String salesmanName,
  }) {
    final queue = _queuedRoutesBySalesman[salesmanId] ?? const [];
    if (queue.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final names = {
      for (final customer in CustomerService.customers)
        customer.id: customer.businessName,
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Divider(height: 24),
          Row(
            children: [
              Icon(Icons.schedule_rounded, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Queued next (${queue.length})',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'These start one by one when the current route is finished. You can change them until then.',
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 14),
          ),
          for (var i = 0; i < queue.length; i++)
            Builder(
              builder: (context) {
                final queued = queue[i];
                final ids = _customerIdsFrom(queued['customer_ids']);
                final routeName =
                    _routeNameForCustomers(ids) ?? 'Queued route ${i + 1}';
                final customerNames = ids
                    .map((id) => names[id])
                    .whereType<String>()
                    .toList();
                return Container(
                  margin: const EdgeInsets.only(top: 12),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: scheme.outlineVariant),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        i == 0 ? 'Next: $routeName' : '${i + 1}. $routeName',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${ids.length} customer${ids.length == 1 ? '' : 's'}',
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                      if (customerNames.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final name in customerNames)
                              Chip(
                                label: Text(name),
                                visualDensity: VisualDensity.compact,
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.tonalIcon(
                            onPressed: _saving
                                ? null
                                : () => _editQueuedRoute(
                                    salesmanName: salesmanName,
                                    queued: queued,
                                  ),
                            icon: const Icon(Icons.edit_outlined),
                            label: const Text('Edit customers'),
                          ),
                          TextButton.icon(
                            onPressed: _saving
                                ? null
                                : () => _removeQueuedRoute(
                                    salesmanName: salesmanName,
                                    queued: queued,
                                  ),
                            icon: const Icon(Icons.delete_outline_rounded),
                            label: const Text('Remove'),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  Future<void> _addCustomersToSalesman({
    required String salesmanId,
    required String salesmanName,
  }) async {
    final assignedIds = List<String>.from(
      _todayCustomerAssignments[salesmanId] ?? const <String>[],
    );
    if (assignedIds.isEmpty) {
      _message('Assign a route to this salesman before adding customers.');
      return;
    }

    final activeSalesmen = _salesmen
        .where(
          (salesman) =>
              (_todayCustomerAssignments[(salesman['id'] ?? '').toString()] ??
                      const <String>[])
                  .isNotEmpty,
        )
        .toList();
    final selectedIds = <String>[];
    final selectedSalesmanIds = <String>{salesmanId};
    var searchQuery = '';
    var insertBeforeCustomerId = '';
    final screenSize = MediaQuery.sizeOf(context);
    final customerById = {
      for (final customer in CustomerService.customers) customer.id: customer,
    };
    final assignmentRequest = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final query = searchQuery.trim().toLowerCase();
          final selectedAssignments = selectedSalesmanIds
              .map((id) => _todayCustomerAssignments[id] ?? const <String>[])
              .toList();
          final availableCustomers =
              CustomerService.customers.where((customer) {
                final hasBalance =
                    TransactionService.getCustomerBalance(customer.id) > 0;
                final needsAssignment = selectedAssignments.any(
                  (ids) => !ids.contains(customer.id),
                );
                final matchesSearch =
                    query.isEmpty ||
                    customer.businessName.toLowerCase().contains(query) ||
                    customer.location.toLowerCase().contains(query) ||
                    customer.phone.toLowerCase().contains(query);
                return hasBalance && needsAssignment && matchesSearch;
              }).toList()..sort(
                (a, b) => a.businessName.toLowerCase().compareTo(
                  b.businessName.toLowerCase(),
                ),
              );
          return AlertDialog(
            title: const Text('Add customers to salesman routes'),
            content: SizedBox(
              width: screenSize.width > 700 ? 520 : screenSize.width * .82,
              height: screenSize.height * .72,
              child: Column(
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      'Select one or more salesmen, then choose customers. The chosen position applies to $salesmanName’s route; customers are appended to the other selected routes. Existing visit history stays unchanged.',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Salesmen',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      TextButton(
                        onPressed: () => setDialogState(() {
                          selectedSalesmanIds
                            ..clear()
                            ..addAll(
                              activeSalesmen.map(
                                (salesman) => (salesman['id'] ?? '').toString(),
                              ),
                            );
                        }),
                        child: const Text('Select all'),
                      ),
                    ],
                  ),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 104),
                    child: SingleChildScrollView(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: activeSalesmen.map((salesman) {
                          final id = (salesman['id'] ?? '').toString();
                          return FilterChip(
                            label: Text(
                              (salesman['name'] ?? 'Salesman').toString(),
                            ),
                            selected: selectedSalesmanIds.contains(id),
                            onSelected: (selected) => setDialogState(() {
                              if (selected) {
                                selectedSalesmanIds.add(id);
                              } else if (id != salesmanId) {
                                selectedSalesmanIds.remove(id);
                              }
                            }),
                          );
                        }).toList(),
                      ),
                    ),
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      selectedSalesmanIds.isEmpty
                          ? 'Select at least one salesman.'
                          : 'Selected: ${selectedSalesmanIds.map((id) => activeSalesmen.firstWhere((salesman) => (salesman['id'] ?? '').toString() == id, orElse: () => {'name': 'Salesman'})['name']).join(', ')}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: insertBeforeCustomerId,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: 'Position on $salesmanName’s route',
                    ),
                    items: [
                      DropdownMenuItem<String>(
                        value: '',
                        child: Text('At end (${assignedIds.length + 1})'),
                      ),
                      ...assignedIds.asMap().entries.map((entry) {
                        final customerName =
                            customerById[entry.value]?.businessName ??
                            'Assigned customer';
                        return DropdownMenuItem<String>(
                          value: entry.value,
                          child: Text(
                            '${entry.key + 1}. $customerName',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        );
                      }),
                    ],
                    onChanged: (value) => setDialogState(
                      () => insertBeforeCustomerId = value ?? '',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    decoration: const InputDecoration(
                      labelText: 'Search customers',
                      prefixIcon: Icon(Icons.search_rounded),
                    ),
                    onChanged: (value) =>
                        setDialogState(() => searchQuery = value),
                  ),
                  const SizedBox(height: 8),
                  if (selectedIds.isNotEmpty) ...[
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        'New customer order: ${selectedIds.map((id) => customerById[id]?.businessName ?? 'Customer').join(' → ')}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  Expanded(
                    child: selectedSalesmanIds.isEmpty
                        ? const Center(
                            child: Text('Select a salesman to see customers.'),
                          )
                        : availableCustomers.isEmpty
                        ? const Center(
                            child: Text(
                              'No additional customers with a pending balance are available for these salesmen.',
                            ),
                          )
                        : ListView.builder(
                            itemCount: availableCustomers.length,
                            itemBuilder: (context, index) {
                              final customer = availableCustomers[index];
                              final selected = selectedIds.contains(
                                customer.id,
                              );
                              final alreadyAssignedTo = selectedSalesmanIds
                                  .where(
                                    (id) =>
                                        (_todayCustomerAssignments[id] ??
                                                const <String>[])
                                            .contains(customer.id),
                                  )
                                  .map(
                                    (id) => activeSalesmen
                                        .firstWhere(
                                          (salesman) =>
                                              (salesman['id'] ?? '')
                                                  .toString() ==
                                              id,
                                          orElse: () => {'name': 'Salesman'},
                                        )['name']
                                        .toString(),
                                  )
                                  .toList();
                              final willBeAddedTo = selectedSalesmanIds
                                  .where(
                                    (id) =>
                                        !(_todayCustomerAssignments[id] ??
                                                const <String>[])
                                            .contains(customer.id),
                                  )
                                  .map(
                                    (id) => activeSalesmen
                                        .firstWhere(
                                          (salesman) =>
                                              (salesman['id'] ?? '')
                                                  .toString() ==
                                              id,
                                          orElse: () => {'name': 'Salesman'},
                                        )['name']
                                        .toString(),
                                  )
                                  .toList();
                              return CheckboxListTile(
                                value: selected,
                                title: Text(
                                  customer.businessName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text(
                                  '${customer.location} · ${CurrencyFormatter.customerBalance(TransactionService.getCustomerBalance(customer.id))}\n${alreadyAssignedTo.isEmpty ? '' : 'Already on: ${alreadyAssignedTo.join(', ')} · '}${willBeAddedTo.isEmpty ? 'Already on all selected routes' : 'Will add to: ${willBeAddedTo.join(', ')}'}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                onChanged: (checked) => setDialogState(() {
                                  if (checked == true) {
                                    if (!selectedIds.contains(customer.id)) {
                                      selectedIds.add(customer.id);
                                    }
                                  } else {
                                    selectedIds.remove(customer.id);
                                  }
                                }),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: selectedIds.isEmpty || selectedSalesmanIds.isEmpty
                    ? null
                    : () => Navigator.pop<Map<String, dynamic>>(dialogContext, {
                        'customerIds': List<String>.from(selectedIds),
                        'salesmanIds': selectedSalesmanIds.toList(),
                        'insertBeforeCustomerId': insertBeforeCustomerId,
                      }),
                child: Text(
                  selectedIds.isEmpty
                      ? 'Choose customers'
                      : 'Add ${selectedIds.length} customer${selectedIds.length == 1 ? '' : 's'} to ${selectedSalesmanIds.length} salesman${selectedSalesmanIds.length == 1 ? '' : 's'}',
                ),
              ),
            ],
          );
        },
      ),
    );
    if (assignmentRequest == null || !mounted) return;
    final customersToAdd = List<String>.from(
      assignmentRequest['customerIds'] as List,
    );
    final recipientIds = List<String>.from(
      assignmentRequest['salesmanIds'] as List,
    );
    final requestedPosition =
        (assignmentRequest['insertBeforeCustomerId'] ?? '').toString();
    if (customersToAdd.isEmpty || recipientIds.isEmpty) return;

    setState(() => _saving = true);
    try {
      final companyId = await _requireCompanyId();
      final now = DateTime.now();
      final dateKey =
          '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      List<String> decodeStringList(dynamic value) {
        if (value is List) return value.map((item) => item.toString()).toList();
        if (value is String && value.trim().isNotEmpty) {
          try {
            final decoded = jsonDecode(value);
            if (decoded is List) {
              return decoded.map((item) => item.toString()).toList();
            }
          } catch (_) {}
        }
        return <String>[];
      }

      final currentRows = await Future.wait(
        recipientIds.map(
          (recipientId) => _client
              .from('salesman_daily_route_selections')
              .select('salesman_id, locations, customer_ids')
              .eq('company_id', companyId)
              .eq('salesman_id', recipientId)
              .eq('route_date', dateKey)
              .maybeSingle(),
        ),
      );
      final assignments = <Map<String, dynamic>>[];
      final nextCustomersBySalesman = <String, List<String>>{};
      final nextLocationsBySalesman = <String, List<String>>{};
      var totalAdded = 0;

      for (var index = 0; index < recipientIds.length; index++) {
        final recipientId = recipientIds[index];
        final currentRow = currentRows[index];
        if (currentRow == null) {
          throw StateError(
            'A selected salesman no longer has an active route today.',
          );
        }

        final savedIds = decodeStringList(currentRow['customer_ids']);
        final nextIds = savedIds.isEmpty
            ? List<String>.from(
                _todayCustomerAssignments[recipientId] ?? const <String>[],
              )
            : savedIds;
        final nextIdSet = nextIds.toSet();
        final newIds = customersToAdd
            .where((id) => nextIdSet.add(id))
            .toList(growable: false);
        if (newIds.isEmpty) continue;

        final isPositionSalesman = recipientId == salesmanId;
        final selectedPosition =
            isPositionSalesman && requestedPosition.isNotEmpty
            ? nextIds.indexOf(requestedPosition)
            : -1;
        final insertionIndex = selectedPosition < 0
            ? nextIds.length
            : selectedPosition;
        nextIds.insertAll(insertionIndex, newIds);

        final previousLocations = decodeStringList(currentRow['locations']);
        final nextLocations = <String>[];
        final locationKeys = <String>{};
        for (final id in nextIds) {
          final location = customerById[id]?.location.trim() ?? '';
          if (location.isNotEmpty && locationKeys.add(location.toLowerCase())) {
            nextLocations.add(location);
          }
        }
        for (final location in previousLocations) {
          final cleaned = location.trim();
          if (cleaned.isNotEmpty && locationKeys.add(cleaned.toLowerCase())) {
            nextLocations.add(cleaned);
          }
        }

        assignments.add({
          'company_id': companyId,
          'salesman_id': recipientId,
          'route_date': dateKey,
          'locations': nextLocations,
          'customer_ids': nextIds,
        });
        nextCustomersBySalesman[recipientId] = nextIds;
        nextLocationsBySalesman[recipientId] = nextLocations;
        totalAdded += newIds.length;
      }

      if (assignments.isEmpty) {
        _message(
          'Those customers are already assigned to all selected salesmen.',
        );
        return;
      }
      await _client
          .from('salesman_daily_route_selections')
          .upsert(assignments, onConflict: 'salesman_id,route_date');
      if (!mounted) return;
      setState(() {
        _todayAssignments.addAll(nextLocationsBySalesman);
        _todayCustomerAssignments.addAll(nextCustomersBySalesman);
      });
      _message(
        'Added $totalAdded customer assignment${totalAdded == 1 ? '' : 's'} across ${assignments.length} salesman route${assignments.length == 1 ? '' : 's'}. Visit history was preserved.',
      );
    } catch (error) {
      debugPrint('Add customers to salesman route failed: $error');
      _message('Could not add customers to this route. Please try again.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _removeCustomerFromSalesmanRoute({
    required String salesmanId,
    required String salesmanName,
    required Customer customer,
  }) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove customer from route?'),
        content: Text(
          'Remove ${customer.businessName} from $salesmanName’s active route? The customer, payments, and visit history will remain unchanged.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Remove from route'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    setState(() => _saving = true);
    try {
      final companyId = await _requireCompanyId();
      final now = DateTime.now();
      final dateKey =
          '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final currentRow = await _client
          .from('salesman_daily_route_selections')
          .select('locations, customer_ids')
          .eq('company_id', companyId)
          .eq('salesman_id', salesmanId)
          .eq('route_date', dateKey)
          .maybeSingle();
      if (currentRow == null) {
        throw StateError('This salesman no longer has an active route today.');
      }

      List<String> decodeStringList(dynamic value) {
        if (value is List) return value.map((item) => item.toString()).toList();
        if (value is String && value.trim().isNotEmpty) {
          try {
            final decoded = jsonDecode(value);
            if (decoded is List) {
              return decoded.map((item) => item.toString()).toList();
            }
          } catch (_) {}
        }
        return <String>[];
      }

      final savedIds = decodeStringList(currentRow['customer_ids']);
      final currentIds = savedIds.isEmpty
          ? List<String>.from(
              _todayCustomerAssignments[salesmanId] ?? const <String>[],
            )
          : savedIds;
      if (!currentIds.contains(customer.id)) {
        _message('This customer is already removed from the route.');
        return;
      }
      final nextIds = currentIds
          .where((id) => id != customer.id)
          .toList(growable: false);
      final customerById = {
        for (final item in CustomerService.customers) item.id: item,
      };
      final nextLocations = <String>[];
      final locationKeys = <String>{};
      for (final id in nextIds) {
        final location = customerById[id]?.location.trim() ?? '';
        if (location.isNotEmpty && locationKeys.add(location.toLowerCase())) {
          nextLocations.add(location);
        }
      }

      await _client.from('salesman_daily_route_selections').upsert({
        'company_id': companyId,
        'salesman_id': salesmanId,
        'route_date': dateKey,
        'locations': nextLocations,
        'customer_ids': nextIds,
      }, onConflict: 'salesman_id,route_date');
      if (!mounted) return;
      setState(() {
        _todayAssignments[salesmanId] = nextLocations;
        _todayCustomerAssignments[salesmanId] = nextIds;
      });
      _message(
        '${customer.businessName} was removed from $salesmanName’s route.',
      );
    } catch (error) {
      debugPrint('Remove customer from salesman route failed: $error');
      _message(
        'Could not remove this customer from the route. Please try again.',
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _printAssignedCustomers({
    required String salesmanName,
    required String routeName,
    required List<Customer> customers,
  }) async {
    final document = pw.Document();
    document.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        build: (_) => [
          pw.Text(
            'Assigned customers',
            style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          pw.Text('Salesman: $salesmanName'),
          if (routeName.isNotEmpty) pw.Text('Route: $routeName'),
          pw.SizedBox(height: 14),
          pw.Table.fromTextArray(
            headers: const ['#', 'Customer', 'Location', 'Phone'],
            data: [
              for (var i = 0; i < customers.length; i++)
                [
                  '${i + 1}',
                  customers[i].businessName,
                  customers[i].location,
                  customers[i].phone,
                ],
            ],
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
            cellStyle: const pw.TextStyle(fontSize: 9),
            cellPadding: const pw.EdgeInsets.all(5),
          ),
        ],
      ),
    );
    final bytes = await document.save();
    if (Platform.isAndroid || Platform.isIOS) {
      await Printing.sharePdf(bytes: bytes, filename: 'assigned_route.pdf');
      return;
    }
    if (Platform.isMacOS) {
      final safeName = salesmanName
          .replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '_')
          .replaceAll(RegExp(r'^_+|_+$'), '');
      final location = await getSaveLocation(
        suggestedName: '${safeName.isEmpty ? 'salesman' : safeName}_route.pdf',
        acceptedTypeGroups: const [
          XTypeGroup(label: 'PDF Document', extensions: ['pdf']),
        ],
      );
      if (location != null) {
        await XFile.fromData(
          bytes,
          name: 'assigned_route.pdf',
          mimeType: 'application/pdf',
        ).saveTo(location.path);
      }
      return;
    }
    try {
      await Printing.layoutPdf(onLayout: (_) async => bytes);
    } catch (error) {
      // Some Windows/macOS builds do not expose a printer service. Fall back
      // to saving the generated PDF so the route list is still usable.
      debugPrint('Printing unavailable, saving route list instead: $error');
      final safeName = salesmanName
          .replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '_')
          .replaceAll(RegExp(r'^_+|_+$'), '');
      final location = await getSaveLocation(
        suggestedName: '${safeName.isEmpty ? 'salesman' : safeName}_route.pdf',
        acceptedTypeGroups: const [
          XTypeGroup(label: 'PDF Document', extensions: ['pdf']),
        ],
      );
      if (location != null) {
        await XFile.fromData(
          bytes,
          name: 'assigned_route.pdf',
          mimeType: 'application/pdf',
        ).saveTo(location.path);
      }
    }
  }

  Future<void> _deleteRoute() async {
    final route = _selectedRoute;
    if (route == null) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete route?'),
        content: Text(
          'Delete the saved route “${route['route_name']}”? Past daily assignments will not be changed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      await _client
          .from('salesman_route_templates')
          .delete()
          .eq('id', route['id'].toString());
      if (!mounted) return;
      setState(() {
        _routes.removeWhere(
          (r) => r['id'].toString() == route['id'].toString(),
        );
        _selectedRouteId = _routes.isEmpty
            ? null
            : _routes.first['id'].toString();
      });
      _message('Route deleted.');
    } catch (error) {
      debugPrint('Delete route failed: $error');
      _message('Could not delete this route. Please try again.');
    }
  }

  void _message(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: colors.surfaceContainerLowest,
      appBar: AppBar(
        title: Text(switch (widget.page) {
          OwnerRoutePage.places => 'Places & Routes',
          OwnerRoutePage.salesmen => 'Salesmen & Assigned Routes',
          OwnerRoutePage.map => 'Route Map View',
        }),
        actions: [
          IconButton(
            onPressed: _load,
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _load,
                      child: const Text('Try again'),
                    ),
                  ],
                ),
              ),
            )
          : widget.page == OwnerRoutePage.places
          ? ListView(
              padding: EdgeInsets.all(
                MediaQuery.sizeOf(context).width < 600 ? 12 : 20,
              ),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Create a reusable route',
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 12),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final compact = constraints.maxWidth < 420;
                            final routeNameField = TextField(
                              controller: _routeNameController,
                              textInputAction: TextInputAction.done,
                              onSubmitted: (_) {
                                if (!_saving) _createRoute();
                              },
                              decoration: const InputDecoration(
                                labelText: 'Route name',
                                hintText: 'e.g. ABC Route',
                              ),
                            );
                            final createButton = FilledButton.icon(
                              onPressed: _saving ? null : _createRoute,
                              icon: const Icon(Icons.add_road_rounded),
                              label: const Text('Create route'),
                            );
                            if (compact) {
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  routeNameField,
                                  const SizedBox(height: 10),
                                  createButton,
                                ],
                              );
                            }
                            return Row(
                              children: [
                                Expanded(child: routeNameField),
                                const SizedBox(width: 10),
                                createButton,
                              ],
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),
                if (_routes.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  _buildSavedRoutesOverview(),
                ],
                const SizedBox(height: 14),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Set up who to visit',
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'First choose the areas, then choose whether to visit everyone there or only selected customers.',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 14),
                        if (_routes.isEmpty)
                          const Text('Create your first route to get started.')
                        else
                          DropdownButtonFormField<String>(
                            value: _selectedRouteId,
                            decoration: const InputDecoration(
                              labelText: 'Saved route',
                            ),
                            items: _routesNewestFirst
                                .map(
                                  (route) => DropdownMenuItem<String>(
                                    value: route['id'].toString(),
                                    child: Text(
                                      route['route_name'].toString(),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: _openRoute,
                          ),
                        const SizedBox(height: 18),
                        Text(
                          'Choose customers for this route',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Select the customers to visit. Only these selected customers will appear for the owner and salesman.',
                        ),
                        const SizedBox(height: 12),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.people_alt_outlined),
                          title: Text(
                            _selectedCustomerIds.isEmpty
                                ? 'No customers selected'
                                : '${_selectedCustomerIds.length} customers selected',
                          ),
                          subtitle: const Text(
                            'Build the route by mixing full locations with individual customers.',
                          ),
                        ),
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: _selectedRoute == null
                                  ? null
                                  : _selectRouteCustomers,
                              icon: const Icon(Icons.people_alt_outlined),
                              label: const Text('Add customers'),
                            ),
                            OutlinedButton.icon(
                              // Location selection can be prepared before a
                              // named route is selected; the chosen customer
                              // IDs are applied to the route on save.
                              onPressed: _saving ? null : _selectRouteLocations,
                              icon: const Icon(Icons.location_on_outlined),
                              label: const Text('Add locations'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          children: [
                            FilledButton.icon(
                              onPressed:
                                  _saving ||
                                      _selectedRoute == null ||
                                      _selectedCustomerIds.isEmpty
                                  ? null
                                  : _saveTemplateLocations,
                              icon: const Icon(Icons.save_outlined),
                              label: Text('Save customer selection'),
                            ),
                            OutlinedButton.icon(
                              onPressed: _saving || _selectedRoute == null
                                  ? null
                                  : _renameRoute,
                              icon: const Icon(Icons.edit_outlined),
                              label: const Text('Rename route'),
                            ),
                            OutlinedButton.icon(
                              onPressed: _saving || _selectedRoute == null
                                  ? null
                                  : _deleteRoute,
                              icon: const Icon(Icons.delete_outline),
                              label: const Text('Delete route'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        Divider(
                          color: Theme.of(context).colorScheme.outlineVariant,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Assign route to salesmen',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Select one or more salesmen. The route stays assigned until you remove it from Salesmen & Assigned Routes. Assignments use the selected customers above, and the same customer can be assigned to multiple salesmen.',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 8),
                        ..._salesmen.map((salesman) {
                          final salesmanId = salesman['id'].toString();
                          final currentLocations =
                              _todayAssignments[salesmanId];
                          final subtitle = currentLocations == null
                              ? 'No active route assignment'
                              : currentLocations.isEmpty
                              ? 'No active route assignment'
                              : 'Location order: ${currentLocations.join(' → ')}';
                          return CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            value: _selectedSalesmanIds.contains(salesmanId),
                            title: Text(
                              (salesman['name'] ?? 'Salesman').toString(),
                            ),
                            subtitle: Text(subtitle),
                            onChanged: (selected) {
                              setState(() {
                                if (selected == true) {
                                  _selectedSalesmanIds.add(salesmanId);
                                } else {
                                  _selectedSalesmanIds.remove(salesmanId);
                                }
                              });
                            },
                          );
                        }),
                        const SizedBox(height: 8),
                        FilledButton.icon(
                          onPressed:
                              _saving ||
                                  _selectedRoute == null ||
                                  _selectedSalesmanIds.isEmpty ||
                                  _selectedCustomerIds.isEmpty
                              ? null
                              : _assignForToday,
                          icon: const Icon(Icons.route_outlined),
                          label: const Text(
                            'Assign route to selected salesmen',
                          ),
                        ),
                        if (_salesmen.isEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              'No salesman accounts were found. Add a user with the Salesman role first.',
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            )
          : widget.page == OwnerRoutePage.salesmen
          ? _buildSalesmenPage()
          : _buildMapPage(),
    );
  }

  static const _monthNames = [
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
  ];

  String _updatedLabel(Map<String, dynamic> route) {
    final at = _routeUpdatedAt(route);
    if (at.millisecondsSinceEpoch == 0) return '';
    final now = DateTime.now();
    final day = DateTime(at.year, at.month, at.day);
    final today = DateTime(now.year, now.month, now.day);
    if (day == today) return 'Updated today';
    if (day == today.subtract(const Duration(days: 1))) {
      return 'Updated yesterday';
    }
    return 'Updated ${at.day} ${_monthNames[at.month - 1]}';
  }

  /// Every saved route, newest first, with the customers selected under it.
  Widget _buildSavedRoutesOverview() {
    final scheme = Theme.of(context).colorScheme;
    final names = {
      for (final customer in CustomerService.customers)
        customer.id: customer.businessName,
    };
    final routes = _routesNewestFirst;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Your routes',
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              'Newest first. Tap a route to see or change its customers.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < routes.length; i++) ...[
              if (i > 0) const Divider(height: 1),
              Builder(
                builder: (context) {
                  final route = routes[i];
                  final id = route['id'].toString();
                  final selected = id == _selectedRouteId;
                  final ids = ((route['customer_ids'] as List?) ?? const [])
                      .map((e) => e.toString())
                      .toList();
                  final customerNames = ids
                      .map((cid) => names[cid])
                      .whereType<String>()
                      .toList();
                  final updated = _updatedLabel(route);
                  return Material(
                    color: selected
                        ? scheme.primaryContainer
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => _openRoute(id),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 14,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    route['route_name'].toString(),
                                    style: const TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                if (i == 0)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: scheme.primary,
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                    child: Text(
                                      'Newest',
                                      style: TextStyle(
                                        color: scheme.onPrimary,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              [
                                ids.isEmpty
                                    ? 'No customers selected yet'
                                    : '${ids.length} customer${ids.length == 1 ? '' : 's'}',
                                if (updated.isNotEmpty) updated,
                              ].join(', '),
                              style: TextStyle(
                                fontSize: 14,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            if (customerNames.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  for (final name in customerNames.take(8))
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 6,
                                      ),
                                      decoration: BoxDecoration(
                                        color: scheme.surface,
                                        border: Border.all(
                                          color: scheme.outlineVariant,
                                        ),
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                      child: Text(
                                        name,
                                        style: const TextStyle(fontSize: 14),
                                      ),
                                    ),
                                  if (customerNames.length > 8)
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 6,
                                      ),
                                      child: Text(
                                        '+${customerNames.length - 8} more',
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          color: scheme.primary,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSalesmenPage() {
    return ListView(
      padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 600 ? 12 : 20),
      children: [
        const Text(
          'Salesmen and their assigned routes',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        const Text(
          'Each route stays active until it is finished, by the salesman or by you. New routes wait in a queue until then. Open Places & Routes to create or edit a named route and assign it.',
        ),
        const SizedBox(height: 12),
        if (_salesmen.isEmpty)
          const Text('No salesman accounts were found.')
        else ...[
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: InputDecorator(
                decoration: const InputDecoration(labelText: 'Salesman'),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: _salesmanFilterId,
                    isExpanded: true,
                    isDense: true,
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('All salesmen'),
                      ),
                      ..._salesmen.map(
                        (salesman) => DropdownMenuItem(
                          value: salesman['id'].toString(),
                          child: Text(
                            (salesman['name'] ?? 'Salesman').toString(),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                    onChanged: (value) => setState(() {
                      _salesmanFilterId = value ?? '';
                    }),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          ..._salesmen
              .where((salesman) {
                return _salesmanFilterId.isEmpty ||
                    salesman['id'].toString() == _salesmanFilterId;
              })
              .map((salesman) {
                final salesmanId = (salesman['id'] ?? '').toString();
                final assignedLocations =
                    _todayAssignments[salesmanId] ?? const <String>[];
                final normalizedAssigned = [...assignedLocations]
                  ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
                String? assignedRouteName;
                for (final route in _routes) {
                  final templateLocations =
                      (route['locations'] as List? ?? const [])
                          .map((e) => e.toString())
                          .toList()
                        ..sort(
                          (a, b) => a.toLowerCase().compareTo(b.toLowerCase()),
                        );
                  if (templateLocations.length == normalizedAssigned.length &&
                      List.generate(
                        templateLocations.length,
                        (i) => templateLocations[i] == normalizedAssigned[i],
                      ).every((same) => same)) {
                    assignedRouteName = route['route_name'].toString();
                    break;
                  }
                }
                final assignedIds =
                    _todayCustomerAssignments[salesmanId] ?? const <String>[];
                final customerSerialNumbers = {
                  for (var index = 0; index < assignedIds.length; index++)
                    assignedIds[index]: index + 1,
                };
                final subtitle = assignedIds.isEmpty
                    ? 'No active route assignment'
                    : '${assignedRouteName == null ? 'Assigned customers' : 'Route: $assignedRouteName'}\n${assignedIds.length} selected customers';
                // Customer IDs are the single source of truth for assignments.
                final routeCustomers = CustomerService.customers.where((
                  customer,
                ) {
                  if (assignedIds.isNotEmpty) {
                    return assignedIds.contains(customer.id);
                  }
                  return false;
                }).toList();
                if (assignedIds.isNotEmpty) {
                  final order = {
                    for (var i = 0; i < assignedIds.length; i++)
                      assignedIds[i]: i,
                  };
                  routeCustomers.sort(
                    (a, b) => (order[a.id] ?? 999999).compareTo(
                      order[b.id] ?? 999999,
                    ),
                  );
                }
                final customerFilter =
                    _customerFiltersBySalesman[salesmanId] ?? 'All';
                bool matchesFilter(Customer customer, String filter) {
                  final status =
                      _todayCustomerStatusesBySalesman[salesmanId]?[customer
                          .id];
                  final visited = status == 'paid' || status == 'rejected';
                  return switch (filter) {
                    'Pending' => !visited,
                    'Visited' => visited,
                    _ => true,
                  };
                }

                final query = _customerSearchBySalesman[salesmanId] ?? '';
                final searchedCustomers = routeCustomers.where((customer) {
                  return query.isEmpty ||
                      customer.businessName.toLowerCase().contains(query) ||
                      customer.location.toLowerCase().contains(query);
                }).toList();
                final visibleCustomers = searchedCustomers
                    .where(
                      (customer) => matchesFilter(customer, customerFilter),
                    )
                    .toList();
                return Card(
                  key: ValueKey(salesmanId),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ListTile(
                        leading: const CircleAvatar(
                          child: Icon(Icons.person_outline),
                        ),
                        title: Text(
                          (salesman['name'] ?? 'Salesman').toString(),
                        ),
                        subtitle: Text(subtitle),
                        trailing: assignedIds.isEmpty
                            ? null
                            : Wrap(
                                spacing: 2,
                                children: [
                                  IconButton(
                                    tooltip:
                                        'Add customers to this and other salesman routes',
                                    onPressed: _saving
                                        ? null
                                        : () => _addCustomersToSalesman(
                                            salesmanId: salesmanId,
                                            salesmanName:
                                                (salesman['name'] ?? 'Salesman')
                                                    .toString(),
                                          ),
                                    icon: const Icon(
                                      Icons.person_add_alt_1_outlined,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Print assigned customers',
                                    onPressed: () => _printAssignedCustomers(
                                      salesmanName:
                                          (salesman['name'] ?? 'Salesman')
                                              .toString(),
                                      routeName: assignedRouteName ?? '',
                                      customers: routeCustomers,
                                    ),
                                    icon: const Icon(Icons.print_outlined),
                                  ),
                                ],
                              ),
                      ),
                      if (assignedIds.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: OutlinedButton.icon(
                              onPressed: _saving
                                  ? null
                                  : () => _removeTodayAssignment(
                                      salesmanId: salesmanId,
                                      salesmanName:
                                          (salesman['name'] ?? 'Salesman')
                                              .toString(),
                                    ),
                              icon: const Icon(Icons.flag_outlined),
                              label: const Text('Finish route'),
                            ),
                          ),
                        ),
                      if (assignedIds.isEmpty)
                        const ListTile(
                          dense: true,
                          leading: Icon(Icons.info_outline_rounded),
                          title: Text(
                            'No assigned route to show customers from.',
                          ),
                        )
                      else if (routeCustomers.isEmpty)
                        const ListTile(
                          dense: true,
                          leading: Icon(Icons.people_outline_rounded),
                          title: Text(
                            'No customers found on this assigned route.',
                          ),
                        )
                      else ...[
                        ListTile(
                          dense: true,
                          leading: const Icon(Icons.people_outline_rounded),
                          title: Text(
                            "Today's customers (${routeCustomers.length})",
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                          child: TextFormField(
                            key: ValueKey('customer-search-$salesmanId'),
                            initialValue: query,
                            textInputAction: TextInputAction.search,
                            decoration: const InputDecoration(
                              hintText: 'Search customer name or location',
                              prefixIcon: Icon(Icons.search_rounded),
                            ),
                            onChanged: (value) => setState(() {
                              _customerSearchBySalesman[salesmanId] = value
                                  .trim()
                                  .toLowerCase();
                            }),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: ['All', 'Pending', 'Visited'].map((
                              filter,
                            ) {
                              final count = searchedCustomers
                                  .where(
                                    (customer) =>
                                        matchesFilter(customer, filter),
                                  )
                                  .length;
                              return ChoiceChip(
                                label: Text('$filter ($count)'),
                                selected: customerFilter == filter,
                                onSelected: (_) => setState(() {
                                  _customerFiltersBySalesman[salesmanId] =
                                      filter;
                                }),
                              );
                            }).toList(),
                          ),
                        ),
                        if (visibleCustomers.isEmpty)
                          const ListTile(
                            title: Text(
                              'No customers match this search and filter.',
                            ),
                          ),
                        ...visibleCustomers.map((customer) {
                          final serialNumber =
                              customerSerialNumbers[customer.id];
                          final otherSalesmen =
                              _otherSalesmenAssignedToCustomer(
                                customer.id,
                                excludingSalesmanId: salesmanId,
                              );
                          final status =
                              _todayCustomerStatusesBySalesman[salesmanId]?[customer
                                  .id];
                          final statusLabel = switch (status) {
                            'paid' => 'Visited',
                            'rejected' => 'Refused today',
                            _ => 'Pending',
                          };
                          final statusColor = switch (statusLabel) {
                            'Visited' => const Color(0xFF27845B),
                            'Refused today' => const Color(0xFFD64A55),
                            _ => const Color(0xFFD58B28),
                          };
                          final initials = customer.businessName
                              .trim()
                              .split(RegExp(r'\s+'))
                              .where((part) => part.isNotEmpty)
                              .take(2)
                              .map((part) => part[0].toUpperCase())
                              .join();
                          return ListTile(
                            contentPadding: const EdgeInsetsDirectional.only(
                              start: 56,
                              end: 16,
                            ),
                            leading: CircleAvatar(
                              child: Text(initials.isEmpty ? '?' : initials),
                            ),
                            title: Row(
                              children: [
                                if (serialNumber != null) ...[
                                  Text(
                                    '$serialNumber.',
                                    style: TextStyle(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onSurfaceVariant,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                ],
                                Expanded(
                                  child: Text(
                                    customer.businessName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  customer.location +
                                      (customer.phone.trim().isEmpty
                                          ? ''
                                          : ' • ${customer.phone}'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  CurrencyFormatter.customerBalance(
                                    TransactionService.getCustomerBalance(
                                      customer.id,
                                    ),
                                  ),
                                  style: TextStyle(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.primary,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (otherSalesmen.isNotEmpty)
                                  Text(
                                    'Also assigned to: ${otherSalesmen.join(', ')}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context).textTheme.bodySmall
                                        ?.copyWith(
                                          color: Theme.of(
                                            context,
                                          ).colorScheme.secondary,
                                          fontWeight: FontWeight.w600,
                                        ),
                                  ),
                              ],
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: statusColor.withValues(alpha: 0.09),
                                    borderRadius: BorderRadius.circular(7),
                                  ),
                                  child: Text(
                                    statusLabel,
                                    style: TextStyle(
                                      color: statusColor,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Remove customer from this route',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: _saving
                                      ? null
                                      : () => _removeCustomerFromSalesmanRoute(
                                          salesmanId: salesmanId,
                                          salesmanName:
                                              (salesman['name'] ?? 'Salesman')
                                                  .toString(),
                                          customer: customer,
                                        ),
                                  icon: Icon(
                                    Icons.person_remove_alt_1_outlined,
                                    color: Theme.of(context).colorScheme.error,
                                    size: 20,
                                  ),
                                ),
                              ],
                            ),
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) =>
                                    CustomerDetailsScreen(customer: customer),
                              ),
                            ),
                          );
                        }),
                      ],
                      _queuedRoutesSection(
                        salesmanId: salesmanId,
                        salesmanName: (salesman['name'] ?? 'Salesman')
                            .toString(),
                      ),
                    ],
                  ),
                );
              }),
        ],
      ],
    );
  }

  Widget _buildMapPage() {
    final points = _mapVisits
        .map(
          (visit) =>
              LatLng(visit['latitude'] as double, visit['longitude'] as double),
        )
        .toList();
    // Keep the empty state location-neutral; use the first real customer pin
    // whenever coordinates are available.
    final center = points.isEmpty ? const LatLng(0, 0) : points.first;
    return Padding(
      padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 600 ? 12 : 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Visit Map',
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                ),
              ),
              Text('${_mapVisits.length} customers on map'),
              IconButton(
                tooltip: 'Refresh map',
                onPressed: _loadMapVisits,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: FlutterMap(
                options: MapOptions(
                  initialCenter: center,
                  initialZoom: points.isEmpty ? 2 : 11,
                ),
                children: [
                  TileLayer(
                    urlTemplate:
                        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'com.horizon.horizon',
                  ),
                  if (points.isNotEmpty)
                    MarkerLayer(
                      markers: _mapVisits.map((visit) {
                        final rejected = visit['status'] == 'rejected';
                        return Marker(
                          point: LatLng(
                            visit['latitude'] as double,
                            visit['longitude'] as double,
                          ),
                          width: 42,
                          height: 52,
                          child: Tooltip(
                            message:
                                '${visit['business_name']} · ${visit['location']}${visit['status'] == '' ? '' : ' · ${rejected ? 'Refused today' : 'Visited today'}'}',
                            child: Icon(
                              Icons.location_on,
                              size: 42,
                              color: rejected
                                  ? Colors.red
                                  : Colors.green.shade700,
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  RichAttributionWidget(
                    attributions: [
                      TextSourceAttribution('© OpenStreetMap contributors'),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (_mapVisitsLoading) const LinearProgressIndicator(),
          const SizedBox(height: 8),
          Text(
            points.isEmpty
                ? 'No customer coordinates are saved yet. When a salesman records a visit with location access, that position becomes the customer’s map location.'
                : 'Showing each customer at their latest recorded visit location. Green means visited today; red means refused today.',
          ),
        ],
      ),
    );
  }
}
