import 'dart:html' as html; // ignore: avoid_web_libraries_in_flutter
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_typeahead/flutter_typeahead.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'recipe_builder.dart';
import 'inventory_page.dart';

class MealPlannerPage extends StatefulWidget {
  const MealPlannerPage({Key? key}) : super(key: key);

  @override
  State<MealPlannerPage> createState() => _MealPlannerPageState();
}

class _MealPlannerPageState extends State<MealPlannerPage> {
  final _client = Supabase.instance.client;

  DateTime _date = DateTime.now();
  String? _planId;
  DateTimeRange? _selectedRange;

  // ✅ Dish Summary (Kitchen style): aggregated totals
  List<_DishTotal> _dishTotals = [];

  // Ingredient requirements (single day + range)
  List<_SummaryRow> _summary = [];
  List<_SummaryRow> _summaryRange = [];

  // inventory on-hand map: ingredient_uuid -> on_hand
  Map<String, double> _onHandByIngredient = {};

  double _onHandFor(String ingredientUuid) =>
      _onHandByIngredient[ingredientUuid] ?? 0.0;

  double _needToBuy(double required, double onHand) =>
      math.max(required - onHand, 0.0);

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  void initState() {
    super.initState();
    _ensurePlanForDate(_date);
  }

  // ==============================================================
  // PLAN LOAD / CREATE
  // ==============================================================
  Future<void> _ensurePlanForDate(DateTime date) async {
    final ymd = _yyyyMmDd(DateUtils.dateOnly(date));

    final existing = await _client
        .from('production_plan')
        .select('id')
        .eq('plan_date', ymd)
        .maybeSingle();

    if (existing != null && (existing['id'] ?? '').toString().isNotEmpty) {
      _planId = existing['id'].toString();
    } else {
      final inserted = await _client
          .from('production_plan')
          .insert({'plan_date': ymd})
          .select('id')
          .single();
      _planId = inserted['id'].toString();
    }

    await _refreshAll();
  }

  Future<void> _refreshAll() async {
    await _loadDishTotals(); // ✅ kitchen-style dish totals
    await _loadSummary(); // ✅ ingredients + inventory on-hand
  }

  // ==============================================================
  // DISH TOTALS (Kitchen Summary style)
  // ==============================================================
  String _dishKey(String nameOrFallback) => nameOrFallback.trim().toLowerCase();

  Future<void> _loadDishTotals() async {
    if (_planId == null) return;

    final rows = await _client
        .from('production_plan_item')
        .select('id, dish_id, servings, chef_id, dishes_new(name), chefs(name)')
        .eq('plan_id', _planId)
        .order('created_at');

    final list = List<Map<String, dynamic>>.from(rows as List);

    final Map<String, _DishAgg> agg = {};

    for (final r in list) {
      final dishId = (r['dish_id'] ?? '').toString();
      if (dishId.isEmpty) continue;

      final dish = r['dishes_new'] as Map<String, dynamic>?;
      final chef = r['chefs'] as Map<String, dynamic>?;

      final dishNameRaw = (dish?['name'] ?? '').toString().trim();
      final dishName = dishNameRaw.isEmpty ? dishId : dishNameRaw;

      final servings = (r['servings'] as num?)?.toInt() ?? 1;

      final chefName = (chef?['name'] ?? '').toString().trim();

      final key = _dishKey(dishName);

      final bucket = agg.putIfAbsent(
        key,
        () => _DishAgg(displayName: dishName, canonicalDishId: dishId),
      );

      bucket.dishIds.add(dishId);
      bucket.totalServings += servings;
      if (chefName.isNotEmpty) bucket.chefNames.add(chefName);
    }

    final totals = agg.values.map((b) {
      final chefLabel = b.chefNames.isEmpty
          ? '—'
          : (b.chefNames.length == 1 ? b.chefNames.first : 'Multiple');

      return _DishTotal(
        dishName: b.displayName,
        canonicalDishId: b.canonicalDishId,
        dishIds: b.dishIds.toList(),
        servings: b.totalServings,
        chefLabel: chefLabel,
      );
    }).toList()..sort((a, b) => a.dishName.compareTo(b.dishName));

    setState(() => _dishTotals = totals);
  }

  // ==============================================================
  // INGREDIENT SUMMARY + INVENTORY ON-HAND
  // ==============================================================
  Future<void> _loadSummary() async {
    if (_planId == null) return;

    final rows = await _client
        .from('v_plan_ingredient_totals')
        .select()
        .eq('plan_id', _planId)
        .order('ingredient_name');

    final Map<String, _SummaryRow> merged = {};

    for (final r in List<Map<String, dynamic>>.from(rows as List)) {
      final name = (r['ingredient_name'] ?? '').toString();

      // robust: some views use ingredient_id, some ingredient_uuid
      final ingredientUuid = (r['ingredient_id'] ?? r['ingredient_uuid'] ?? '')
          .toString();

      final grams = (r['total_grams'] ?? 0).toDouble();
      final costPerUnit = (r['cost_per_unit'] ?? 0).toDouble();
      final totalCost = (r['total_cost'] ?? 0).toDouble();

      if (merged.containsKey(name)) {
        merged[name] = merged[name]!.copyWith(
          totalGrams: merged[name]!.totalGrams + grams,
          totalCost: merged[name]!.totalCost + totalCost,
        );
      } else {
        merged[name] = _SummaryRow(
          ingredientId: ingredientUuid,
          ingredientName: name,
          totalGrams: grams,
          defaultUnit: (r['default_unit'] ?? 'g').toString(),
          costPerUnit: costPerUnit,
          totalCost: totalCost,
        );
      }
    }

    final summaryList = merged.values.toList()
      ..sort((a, b) => a.ingredientName.compareTo(b.ingredientName));

    setState(() => _summary = summaryList);

    await _loadOnHandForIngredients(summaryList);
  }

  Future<void> _loadOnHandForIngredients(List<_SummaryRow> summary) async {
    final ids = summary
        .map((s) => s.ingredientId)
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();

    if (ids.isEmpty) {
      setState(() => _onHandByIngredient = {});
      return;
    }

    final rows = await _client
        .from('v_inventory_on_hand')
        .select('ingredient_uuid, on_hand')
        .in_('ingredient_uuid', ids);

    final map = <String, double>{};
    for (final r in List<Map<String, dynamic>>.from(rows as List)) {
      final id = (r['ingredient_uuid'] ?? '').toString();
      final onHand = (r['on_hand'] ?? 0).toDouble();
      if (id.isNotEmpty) map[id] = onHand;
    }

    setState(() => _onHandByIngredient = map);
  }

  Future<void> _loadSummaryRange(DateTime start, DateTime end) async {
    final startStr = _yyyyMmDd(start);
    final endStr = _yyyyMmDd(end);

    final rows = await _client
        .from('v_plan_ingredient_totals_range')
        .select()
        .gte('plan_date', startStr)
        .lte('plan_date', endStr)
        .order('ingredient_name');

    final Map<String, _SummaryRow> merged = {};

    for (final r in List<Map<String, dynamic>>.from(rows as List)) {
      final name = (r['ingredient_name'] ?? '').toString();
      final grams = (r['total_grams'] ?? 0).toDouble();

      if (merged.containsKey(name)) {
        merged[name] = merged[name]!.copyWith(
          totalGrams: merged[name]!.totalGrams + grams,
        );
      } else {
        merged[name] = _SummaryRow(
          ingredientId: '',
          ingredientName: name,
          totalGrams: grams,
          defaultUnit: 'g',
          costPerUnit: 0,
          totalCost: 0,
        );
      }
    }

    setState(() => _summaryRange = merged.values.toList());
  }

  // ==============================================================
  // IMPORT FROM DIET CHART -> production_plan_item (aggregated)
  // ==============================================================
  Future<void> _loadDishesFromDietChart() async {
    if (_planId == null) return;

    final dateStr = _yyyyMmDd(_date);

    // 1) load diet rows
    final rows = await _client
        .from('diet_chart')
        .select('dish_id, servings')
        .eq('plan_date', dateStr);

    final list = List<Map<String, dynamic>>.from(rows as List);

    // 2) collect distinct dish ids
    final dishIds = list
        .map((r) => (r['dish_id'] ?? '').toString())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();

    // 3) fetch dish names in ONE query
    final idToName = <String, String>{};
    if (dishIds.isNotEmpty) {
      final dishRows = await _client
          .from('dishes_new')
          .select('id, name')
          .in_('id', dishIds);

      for (final d in List<Map<String, dynamic>>.from(dishRows as List)) {
        final id = (d['id'] ?? '').toString();
        final name = (d['name'] ?? '').toString();
        if (id.isNotEmpty && name.isNotEmpty) idToName[id] = name;
      }
    }

    // 4) aggregate by DISH NAME (Kitchen Summary style)
    final Map<String, int> totalsByName = {};
    final Map<String, String> canonicalIdByName = {}; // pick 1 id per name

    for (final r in list) {
      final dishId = (r['dish_id'] ?? '').toString();
      if (dishId.isEmpty) continue;

      final sv = (r['servings'] as num?)?.toInt() ?? 0;
      if (sv <= 0) continue;

      final name = (idToName[dishId] ?? dishId).toString().trim();
      final key = _dishKey(name);

      totalsByName[key] = (totalsByName[key] ?? 0) + sv;
      canonicalIdByName.putIfAbsent(key, () => dishId);
    }

    // 5) clear existing plan items for that date/plan
    await _client.from('production_plan_item').delete().eq('plan_id', _planId);

    // 6) insert ONE row per dish name with total servings
    final inserts = totalsByName.entries.map((e) {
      final dishId = canonicalIdByName[e.key]!;
      return {
        'plan_id': _planId,
        'meal_slot': 1,
        'dish_id': dishId,
        'servings': e.value,
        'chef_id': null,
      };
    }).toList();

    if (inserts.isNotEmpty) {
      await _client.from('production_plan_item').insert(inserts);
    }

    await _refreshAll();
    _snack('Imported kitchen totals from diet chart.');
  }

  // ==============================================================
  // INVENTORY: Record Purchase
  // ==============================================================
  Future<void> _recordPurchaseDialog() async {
    String? ingredientUuid;
    final ingredientCtrl = TextEditingController();
    final qtyCtrl = TextEditingController();
    final noteCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Record Inventory Purchase'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TypeAheadField<Map<String, dynamic>>(
              controller: ingredientCtrl,
              suggestionsCallback: (q) async {
                final query = q.trim();
                if (query.isEmpty) return [];
                final rows = await _client
                    .from('ingredients')
                    .select('uuid, alt_name, category')
                    .ilike('alt_name', '%$query%')
                    .order('alt_name')
                    .limit(12);
                return List<Map<String, dynamic>>.from(rows as List);
              },
              builder: (context, controller, focusNode) => TextField(
                controller: controller,
                focusNode: focusNode,
                decoration: const InputDecoration(
                  hintText: 'Search ingredient…',
                  prefixIcon: Icon(Icons.search),
                ),
              ),
              itemBuilder: (_, r) {
                final title = (r['alt_name'] ?? '').toString();
                final cat = (r['category'] ?? '').toString();
                return ListTile(
                  title: Text(title.isEmpty ? '(no name)' : title),
                  subtitle: cat.isEmpty ? null : Text(cat),
                );
              },
              onSelected: (r) {
                ingredientUuid = (r['uuid'] ?? '').toString();
                ingredientCtrl.text = (r['alt_name'] ?? '').toString();
              },
            ),
            const SizedBox(height: 8),
            TextField(
              controller: qtyCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Quantity (grams/ml/units as per your setup)',
                hintText: 'e.g. 5000',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: noteCtrl,
              decoration: const InputDecoration(labelText: 'Note (optional)'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (ok != true) return;

    final qty = double.tryParse(qtyCtrl.text.trim());

    if (ingredientUuid == null || ingredientUuid!.isEmpty) {
      _snack('Select an ingredient');
      return;
    }
    if (qty == null || qty <= 0) {
      _snack('Enter a valid quantity');
      return;
    }

    await _client.from('inventory_txns').insert({
      'ingredient_uuid': ingredientUuid,
      'qty': qty,
      'txn_type': 'purchase',
      'note': noteCtrl.text.trim().isEmpty ? null : noteCtrl.text.trim(),
    });

    await _loadOnHandForIngredients(_summary);
    _snack('Purchase recorded');
  }

  // ==============================================================
  // DISH ACTIONS (edit servings / delete)
  // ==============================================================
  Future<void> _deleteDishGroup(_DishTotal d) async {
    if (_planId == null) return;

    await _client
        .from('production_plan_item')
        .delete()
        .eq('plan_id', _planId)
        .in_('dish_id', d.dishIds);

    await _refreshAll();
  }

  Future<void> _editDishServingsDialog(_DishTotal d) async {
    final ctrl = TextEditingController(text: d.servings.toString());

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Edit servings — ${d.dishName}'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Total servings'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            child: const Text('Save'),
            onPressed: () async {
              final sv = int.tryParse(ctrl.text.trim());
              if (sv == null || sv <= 0) {
                _snack('Enter a valid servings number');
                return;
              }

              // ✅ Consolidate: remove all duplicates for that dish-name group
              await _client
                  .from('production_plan_item')
                  .delete()
                  .eq('plan_id', _planId)
                  .in_('dish_id', d.dishIds);

              // ✅ Insert a single clean row with the total servings
              await _client.from('production_plan_item').insert({
                'plan_id': _planId,
                'meal_slot': 1,
                'dish_id': d.canonicalDishId,
                'servings': sv,
                'chef_id': null,
              });

              await _refreshAll();
              if (ctx.mounted) Navigator.pop(ctx);
            },
          ),
        ],
      ),
    );
  }

  // ==============================================================
  // ADD DISH (manual)
  // ==============================================================
  Future<void> _addDishDialog() async {
    final dishCtrl = TextEditingController();
    final servingsCtrl = TextEditingController(text: '1');
    String? selectedDishId;

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Dish'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TypeAheadField<Map<String, dynamic>>(
              controller: dishCtrl,
              suggestionsCallback: (q) async {
                final query = q.trim();
                if (query.isEmpty) return [];
                final rows = await _client
                    .from('dishes_new')
                    .select('id, name')
                    .ilike('name', '%$query%')
                    .order('name')
                    .limit(12);
                return List<Map<String, dynamic>>.from(rows as List);
              },
              builder: (context, controller, focusNode) => TextField(
                controller: controller,
                focusNode: focusNode,
                decoration: const InputDecoration(
                  hintText: 'Search dish…',
                  prefixIcon: Icon(Icons.search),
                ),
              ),
              itemBuilder: (_, r) => ListTile(title: Text(r['name'] as String)),
              onSelected: (r) {
                selectedDishId = r['id'] as String;
                dishCtrl.text = r['name'] as String;
              },
            ),
            const SizedBox(height: 8),
            TextField(
              controller: servingsCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Servings'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            child: const Text('Add'),
            onPressed: () async {
              final sv = int.tryParse(servingsCtrl.text.trim()) ?? 1;
              if (_planId == null || selectedDishId == null) return;

              await _client.from('production_plan_item').insert({
                'plan_id': _planId,
                'meal_slot': 1,
                'dish_id': selectedDishId,
                'servings': sv,
                'chef_id': null,
              });

              await _refreshAll();
              if (ctx.mounted) Navigator.pop(ctx);
            },
          ),
        ],
      ),
    );
  }

  // ==============================================================
  // UI
  // ==============================================================
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Meal Planner'),
        actions: [
          IconButton(
            icon: const Icon(Icons.calendar_today),
            onPressed: _pickDate,
          ),
          IconButton(icon: const Icon(Icons.refresh), onPressed: _refreshAll),
          IconButton(
            icon: const Icon(Icons.download),
            tooltip: 'Import Kitchen Totals (from Diet Chart)',
            onPressed: _loadDishesFromDietChart,
          ),
          IconButton(
            icon: const Icon(Icons.picture_as_pdf),
            tooltip: 'Export Ingredient Summary PDF',
            onPressed: _exportIngredientSummaryPdf,
          ),
          IconButton(
            icon: const Icon(Icons.inventory_2),
            tooltip: 'Inventory',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const InventoryPage()),
              );
            },
          ),
        ],
      ),
      body: _planId == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'Selected Date: ${_yyyyMmDd(_date)}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 16),

                _dishSummarySection(),
                const SizedBox(height: 12),

                _summarySection(),
                const SizedBox(height: 24),

                _summaryRangeSection(),
              ],
            ),
    );
  }

  Widget _dishSummarySection() {
    final totalServings = _dishTotals.fold<int>(
      0,
      (sum, d) => sum + d.servings,
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.restaurant_menu),
                const SizedBox(width: 8),
                const Text(
                  'Dish Summary (Kitchen)',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: _addDishDialog,
                  icon: const Icon(Icons.add),
                  label: const Text('Add dish'),
                ),
              ],
            ),
            const Divider(),

            if (_dishTotals.isEmpty)
              const Text('No dishes yet. Use Import or Add dish.')
            else ...[
              for (final d in _dishTotals)
                ListTile(
                  dense: true,
                  title: Text(d.dishName),
                  subtitle: (d.chefLabel == '—')
                      ? null
                      : Text('Chef: ${d.chefLabel}'),
                  trailing: Wrap(
                    spacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '${d.servings} servings',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      TextButton(
                        child: const Text('[ EDIT ]'),
                        onPressed: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => RecipeBuilderPage(
                                initialDishId: d.canonicalDishId,
                              ),
                            ),
                          );
                          // recipe edits can change ingredient totals
                          await _loadSummary();
                        },
                      ),
                      TextButton(
                        child: const Text('[ DELETE ]'),
                        onPressed: () => _deleteDishGroup(d),
                      ),
                    ],
                  ),
                  onTap: () => _editDishServingsDialog(d),
                ),
              const Divider(),
              Text(
                'TOTAL: $totalServings servings',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _summarySection() {
    final totalCost = _summary.fold<double>(0, (sum, s) => sum + s.totalCost);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.summarize),
                const SizedBox(width: 8),
                const Text(
                  'Ingredient Summary (Single Day)',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: _recordPurchaseDialog,
                  icon: const Icon(Icons.add_shopping_cart),
                  label: const Text('Record Purchase'),
                ),
              ],
            ),
            const Divider(),
            if (_summary.isEmpty)
              const Text('No ingredients yet.')
            else
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      columns: const [
                        DataColumn(label: Text('Ingredient')),
                        DataColumn(label: Text('Required (g)')),
                        DataColumn(label: Text('On-hand (g)')),
                        DataColumn(label: Text('Need to buy (g)')),
                        DataColumn(label: Text('Cost/Unit')),
                        DataColumn(label: Text('Total Cost (Rs)')),
                      ],
                      rows: _summary.map((s) {
                        final onHand = _onHandFor(s.ingredientId);
                        final need = _needToBuy(s.totalGrams, onHand);
                        return DataRow(
                          cells: [
                            DataCell(Text(s.ingredientName)),
                            DataCell(Text(s.totalGrams.toStringAsFixed(1))),
                            DataCell(Text(onHand.toStringAsFixed(1))),
                            DataCell(Text(need.toStringAsFixed(1))),
                            DataCell(Text(s.costPerUnit.toStringAsFixed(2))),
                            DataCell(Text(s.totalCost.toStringAsFixed(2))),
                          ],
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Grand Total Cost: Rs ${totalCost.toStringAsFixed(2)}',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.deepPurple,
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _summaryRangeSection() {
    final totalGrams = _summaryRange.fold<double>(
      0,
      (sum, s) => sum + s.totalGrams,
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.date_range),
                const SizedBox(width: 8),
                const Text(
                  'Ingredient Summary (Date Range)',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const Spacer(),
                TextButton.icon(
                  icon: const Icon(Icons.filter_alt),
                  label: const Text('Select Range'),
                  onPressed: _pickDateRange,
                ),
              ],
            ),
            const Divider(),
            if (_summaryRange.isEmpty)
              const Text('Select a range to view combined totals.')
            else
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      columns: const [
                        DataColumn(label: Text('Ingredient')),
                        DataColumn(label: Text('Total (g)')),
                      ],
                      rows: _summaryRange.map((s) {
                        return DataRow(
                          cells: [
                            DataCell(Text(s.ingredientName)),
                            DataCell(Text(s.totalGrams.toStringAsFixed(1))),
                          ],
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Combined Weight: ${totalGrams.toStringAsFixed(1)} g',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.deepPurple,
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  // ==============================================================
  // UTILITIES
  // ==============================================================
  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      initialDate: _date,
    );
    if (picked != null) {
      _date = picked;
      _planId = null;
      await _ensurePlanForDate(picked);
    }
  }

  Future<void> _pickDateRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: now.subtract(const Duration(days: 365)),
      lastDate: now.add(const Duration(days: 365)),
      initialDateRange:
          _selectedRange ??
          DateTimeRange(start: now, end: now.add(const Duration(days: 1))),
    );
    if (picked != null) {
      _selectedRange = picked;
      await _loadSummaryRange(picked.start, picked.end);
    }
  }

  String _yyyyMmDd(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

// --------------------------------------------------------------
// MODELS
// --------------------------------------------------------------
class _DishAgg {
  final String displayName;
  final String canonicalDishId;
  final Set<String> dishIds = {};
  final Set<String> chefNames = {};
  int totalServings = 0;

  _DishAgg({required this.displayName, required this.canonicalDishId});
}

class _DishTotal {
  final String dishName;
  final String canonicalDishId;
  final List<String> dishIds;
  final int servings;
  final String chefLabel;

  _DishTotal({
    required this.dishName,
    required this.canonicalDishId,
    required this.dishIds,
    required this.servings,
    required this.chefLabel,
  });
}

class _SummaryRow {
  final String ingredientId; // ingredient uuid
  final String ingredientName;
  final double totalGrams;
  final String defaultUnit;
  final double costPerUnit;
  final double totalCost;

  _SummaryRow({
    required this.ingredientId,
    required this.ingredientName,
    required this.totalGrams,
    required this.defaultUnit,
    required this.costPerUnit,
    required this.totalCost,
  });

  _SummaryRow copyWith({double? totalGrams, double? totalCost}) {
    return _SummaryRow(
      ingredientId: ingredientId,
      ingredientName: ingredientName,
      totalGrams: totalGrams ?? this.totalGrams,
      defaultUnit: defaultUnit,
      costPerUnit: costPerUnit,
      totalCost: totalCost ?? this.totalCost,
    );
  }
}

// --------------------------------------------------------------
// PDF EXPORT FUNCTION
// --------------------------------------------------------------
extension _MealPlannerPdfExtension on _MealPlannerPageState {
  Future<void> _exportIngredientSummaryPdf() async {
    final pdf = pw.Document();
    final String dateStr = _yyyyMmDd(_date);

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        build: (pw.Context ctx) => [
          pw.Header(
            level: 0,
            child: pw.Text(
              "Ingredient Summary – $dateStr",
              style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold),
            ),
          ),
          pw.SizedBox(height: 12),
          if (_summary.isEmpty)
            pw.Text("No ingredients found.")
          else
            pw.Table.fromTextArray(
              headers: ["Ingredient", "Required", "On-hand", "Need to buy"],
              data: _summary.map((r) {
                final onHand = _onHandFor(r.ingredientId);
                final need = _needToBuy(r.totalGrams, onHand);
                return [
                  r.ingredientName,
                  r.totalGrams.toStringAsFixed(1),
                  onHand.toStringAsFixed(1),
                  need.toStringAsFixed(1),
                ];
              }).toList(),
            ),
          pw.SizedBox(height: 12),
          pw.Text(
            "Grand Total Cost: Rs ${_summary.fold<double>(0, (sum, r) => sum + r.totalCost).toStringAsFixed(2)}",
            style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold),
          ),
        ],
      ),
    );

    final bytes = await pdf.save();
    final blob = html.Blob([bytes], 'application/pdf');
    final url = html.Url.createObjectUrlFromBlob(blob);

    html.AnchorElement(href: url)
      ..setAttribute("download", "ingredient_summary_$dateStr.pdf")
      ..click();

    html.Url.revokeObjectUrl(url);
  }
}
