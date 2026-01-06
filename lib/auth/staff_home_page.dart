import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../delivery_report_page.dart';
import '../kitchen_summary_page.dart';
import '../kitchen_summary_multi.dart';

class StaffHomePage extends StatefulWidget {
  final String role; // 'chef' | 'rider' | 'staff'
  final String? chefId;
  final String? riderId;

  const StaffHomePage({Key? key, required this.role, this.chefId, this.riderId})
    : super(key: key);

  @override
  State<StaffHomePage> createState() => _StaffHomePageState();
}

class _StaffHomePageState extends State<StaffHomePage> {
  final _sb = Supabase.instance.client;

  DateTime _date = DateTime.now();
  bool _loading = false;

  String _yyyyMmDd(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2023),
      lastDate: DateTime(2035),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<List<Map<String, dynamic>>> _loadActiveClientsForStaff() async {
    final role = widget.role.toLowerCase();

    final base = _sb
        .from('clients')
        .select('id, full_name, preference_notes, rider_id, is_active')
        .eq('is_active', true);

    final dynamic rows = (role == 'rider')
        ? await base.eq('rider_id', widget.riderId).order('full_name')
        : await base.order('full_name');

    final list = (rows as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

    return list;
  }

  Future<List<Map<String, dynamic>>> _loadDietRowsForDate({
    required String dateStr,
    required List<String> clientIds,
  }) async {
    if (clientIds.isEmpty) return <Map<String, dynamic>>[];

    // Try with dish_index ordering first; fallback if column doesn't exist
    try {
      final dynamic rows = await _sb
          .from('diet_chart')
          .select(
            'client_id, meal_number, dish_id, servings, preset, dish_index',
          )
          .eq('plan_date', dateStr)
          .in_('client_id', clientIds)
          .order('client_id')
          .order('meal_number')
          .order('dish_index');

      return (rows as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    } catch (_) {
      final dynamic rows = await _sb
          .from('diet_chart')
          .select('client_id, meal_number, dish_id, servings, preset')
          .eq('plan_date', dateStr)
          .in_('client_id', clientIds)
          .order('client_id')
          .order('meal_number')
          .order('dish_id');

      return (rows as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    }
  }

  Future<void> _openDeliveryReport() async {
    setState(() => _loading = true);

    try {
      final role = widget.role.toLowerCase();
      final dateStr = _yyyyMmDd(_date);

      if (role == 'rider' &&
          (widget.riderId == null || widget.riderId!.isEmpty)) {
        throw 'Rider account is missing riderId';
      }

      // 1) Active clients (rider sees only their clients)
      final clients = await _loadActiveClientsForStaff();
      final clientIds = clients.map((c) => c['id'].toString()).toList();

      // 2) Diet rows for that date
      final dietList = await _loadDietRowsForDate(
        dateStr: dateStr,
        clientIds: clientIds,
      );

      // 3) Dishes list (names for report)
      final dynamic dishesRows = await _sb
          .from('v_dishes_for_app')
          .select('id, name')
          .order('name');

      final dishesList = (dishesRows as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();

      // 4) Build EXACT object shape DeliveryReportPage reads:
      // meals[mealNum].dishes -> each dish has dishId, servings, preset
      final Map<String, Map<int, MealEdit>> mealsByClient = {};

      for (final r in dietList) {
        final cid = (r['client_id'] ?? '').toString();
        final mealNum = (r['meal_number'] as num?)?.toInt() ?? 1;
        final dishId = (r['dish_id'] ?? '').toString();
        if (cid.isEmpty || dishId.isEmpty) continue;

        final servings = (r['servings'] as num?)?.toInt() ?? 1;
        final preset = (r['preset'] ?? '').toString();

        mealsByClient.putIfAbsent(cid, () => <int, MealEdit>{});
        final meal = mealsByClient[cid]!.putIfAbsent(mealNum, () => MealEdit());
        meal.dishes.add(
          DishEdit(dishId: dishId, servings: servings, preset: preset),
        );
      }

      // include only clients that actually have meals
      final reportClients = <Map<String, dynamic>>[];
      for (final c in clients) {
        final cid = c['id'].toString();
        final meals = mealsByClient[cid];
        final hasAny =
            meals != null && meals.values.any((m) => m.dishes.isNotEmpty);
        if (hasAny) reportClients.add(c);
      }

      final reportData = reportClients.map((c) {
        final cid = c['id'].toString();
        return {
          'client': c,
          'meals': mealsByClient[cid], // Map<int, MealEdit>
          'notes': (c['preference_notes'] ?? '').toString(),
        };
      }).toList();

      if (!mounted) return;

      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => DeliveryReportPage(
            date: _date,
            data: reportData,
            dishes: dishesList,
          ),
        ),
      );
    } catch (e) {
      _toast('Delivery report failed: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _openKitchenSummary() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => KitchenSummaryPage(date: _date, totals: const {}),
      ),
    );
    _toast('Kitchen summary: (optional) we can wire totals next.');
  }

  void _openMultiDaySummary() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            KitchenSummaryMultiPage(initialStart: _date, initialEnd: _date),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final role = widget.role.toLowerCase();
    final isChef = role == 'chef';
    final isRider = role == 'rider';

    return Scaffold(
      appBar: AppBar(
        title: Text('Staff Dashboard • ${role.toUpperCase()}'),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () async => _sb.auth.signOut(),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: ListView(
          children: [
            Row(
              children: [
                const Icon(Icons.calendar_today),
                const SizedBox(width: 8),
                Text('Date: ${_yyyyMmDd(_date)}'),
                const Spacer(),
                TextButton.icon(
                  onPressed: _pickDate,
                  icon: const Icon(Icons.date_range),
                  label: const Text('Pick date'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_loading) const LinearProgressIndicator(),
            const SizedBox(height: 12),

            // ✅ Delivery report (all staff)
            ListTile(
              leading: const Icon(Icons.local_shipping_outlined),
              title: const Text('Delivery Report'),
              subtitle: Text(
                isRider ? 'Only your rider clients' : 'All active clients',
              ),
              onTap: _loading ? null : _openDeliveryReport,
            ),

            // Chef-only features
            if (isChef) ...[
              const Divider(),
              ListTile(
                leading: const Icon(Icons.restaurant_menu),
                title: const Text('Kitchen Summary'),
                subtitle: const Text('Chef only • Read-only'),
                onTap: _loading ? null : _openKitchenSummary,
              ),
              ListTile(
                leading: const Icon(Icons.date_range),
                title: const Text('Multi-day Summary'),
                subtitle: const Text('Chef only • Read-only'),
                onTap: _loading ? null : _openMultiDaySummary,
              ),
            ],

            if (isRider)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text(
                  'Riders: delivery report only.',
                  style: TextStyle(color: Colors.grey),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// Matches what DeliveryReportPage reads at runtime:
// meal.dishes (List), d.dishId, d.servings, d.preset
class MealEdit {
  final List<DishEdit> dishes;
  MealEdit({List<DishEdit>? dishes}) : dishes = dishes ?? [];
}

class DishEdit {
  final String dishId;
  final int servings;
  final String preset;

  const DishEdit({
    required this.dishId,
    required this.servings,
    required this.preset,
  });
}
