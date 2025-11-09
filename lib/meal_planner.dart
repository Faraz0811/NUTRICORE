import 'package:flutter/material.dart';
import 'package:flutter_typeahead/flutter_typeahead.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'recipe_builder.dart';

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

  final Map<int, List<_PlanItem>> _items = {
    1: <_PlanItem>[],
    2: <_PlanItem>[],
    3: <_PlanItem>[],
    4: <_PlanItem>[],
  };

  List<_SummaryRow> _summary = [];
  List<_SummaryRow> _summaryRange = [];

  @override
  void initState() {
    super.initState();
    _ensurePlanForDate(_date);
  }

  // --------------------------------------------------------------
  // PLAN LOAD / CREATE
  // --------------------------------------------------------------
  Future<void> _ensurePlanForDate(DateTime date) async {
    final ymd = _yyyyMmDd(DateUtils.dateOnly(date));
    final existing = await _client
        .from('production_plan')
        .select('id')
        .eq('plan_date', ymd)
        .maybeSingle();

    if (existing != null) {
      setState(() => _planId = existing['id'] as String);
    } else {
      final inserted = await _client
          .from('production_plan')
          .insert({'plan_date': ymd})
          .select('id')
          .single();
      setState(() => _planId = inserted['id'] as String);
    }

    await _loadItems();
    await _loadSummary();
  }

  // --------------------------------------------------------------
  // LOADERS
  // --------------------------------------------------------------
  Future<void> _loadItems() async {
    if (_planId == null) return;
    final rows = await _client
        .from('production_plan_item')
        .select(
          'id, meal_slot, servings, dish_id, chef_id, dishes_new(name), chefs(name)',
        )
        .eq('plan_id', _planId)
        .order('meal_slot')
        .order('created_at');

    final slots = {
      1: <_PlanItem>[],
      2: <_PlanItem>[],
      3: <_PlanItem>[],
      4: <_PlanItem>[],
    };

    for (final r in List<Map<String, dynamic>>.from(rows as List)) {
      final dish = r['dishes_new'] as Map<String, dynamic>?;
      final chef = r['chefs'] as Map<String, dynamic>?;
      slots[r['meal_slot'] as int]!.add(
        _PlanItem(
          id: r['id'] as String,
          dishId: r['dish_id'] as String,
          dishName: (dish?['name'] ?? '-') as String,
          servings: (r['servings'] ?? 1) as int,
          chefId: r['chef_id'] as String?,
          chefName: (chef?['name'] ?? '—') as String,
        ),
      );
    }

    setState(() {
      _items
        ..clear()
        ..addAll(slots);
    });
  }

  Future<void> _loadSummary() async {
    if (_planId == null) return;
    final rows = await _client
        .from('v_plan_ingredient_totals')
        .select()
        .eq('plan_id', _planId)
        .order('ingredient_name');

    final list = <_SummaryRow>[];
    for (final r in List<Map<String, dynamic>>.from(rows as List)) {
      list.add(
        _SummaryRow(
          ingredientId: r['ingredient_id'] ?? '',
          ingredientName: r['ingredient_name'] ?? '',
          totalGrams: (r['total_grams'] ?? 0).toDouble(),
          defaultUnit: r['default_unit'] ?? 'g',
        ),
      );
    }

    setState(() => _summary = list);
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

    final list = <_SummaryRow>[];
    final Map<String, double> totals = {};

    for (final r in List<Map<String, dynamic>>.from(rows as List)) {
      final name = r['ingredient_name'] as String;
      final grams = (r['total_grams'] ?? 0).toDouble();
      totals[name] = (totals[name] ?? 0) + grams;
    }

    for (final e in totals.entries) {
      list.add(
        _SummaryRow(
          ingredientId: '',
          ingredientName: e.key,
          totalGrams: e.value,
          defaultUnit: 'g',
        ),
      );
    }

    setState(() => _summaryRange = list);
  }

  // --------------------------------------------------------------
  // UI
  // --------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Meal Planner'),
        actions: [
          IconButton(
            icon: const Icon(Icons.calendar_today),
            onPressed: _pickDate,
            tooltip: 'Pick single date',
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () async {
              await _loadItems();
              await _loadSummary();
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
                _mealBlock(1, 'MEAL 1'),
                const SizedBox(height: 12),
                _mealBlock(2, 'MEAL 2'),
                const SizedBox(height: 12),
                _mealBlock(3, 'MEAL 3'),
                const SizedBox(height: 12),
                _mealBlock(4, 'MEAL 4'),
                const SizedBox(height: 24),
                _summarySection(),
                const SizedBox(height: 24),
                _summaryRangeSection(),
              ],
            ),
    );
  }

  // --------------------------------------------------------------
  // MEAL & ADD DIALOG (unchanged)
  // --------------------------------------------------------------
  Widget _mealBlock(int slot, String title) {
    final list = _items[slot]!;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                const Spacer(),
                TextButton.icon(
                  icon: const Icon(Icons.add),
                  label: const Text('Add dish'),
                  onPressed: () => _addDishDialog(slot),
                ),
              ],
            ),
            const Divider(),
            if (list.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('No dishes yet.'),
              ),
            for (final it in list) _mealRow(slot, it),
          ],
        ),
      ),
    );
  }

  Widget _mealRow(int slot, _PlanItem it) {
    return ListTile(
      dense: true,
      title: Text('${it.dishName} (${it.chefName})'),
      subtitle: Text('Servings: ${it.servings}'),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextButton(
            child: const Text('[ EDIT ]'),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => RecipeBuilderPage(initialDishId: it.dishId),
                ),
              );
            },
          ),
          const SizedBox(width: 8),
          TextButton(
            child: const Text('[ DELETE ]'),
            onPressed: () async {
              await _client
                  .from('production_plan_item')
                  .delete()
                  .eq('id', it.id);
              await _loadItems();
              await _loadSummary();
            },
          ),
        ],
      ),
      onTap: () => _editServingsDialog(it),
    );
  }

  // --------------------------------------------------------------
  // SUMMARY SECTIONS
  // --------------------------------------------------------------
  Widget _summarySection() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: const [
                Icon(Icons.summarize),
                SizedBox(width: 8),
                Text(
                  'Ingredient Summary (Single Day)',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const Divider(),
            if (_summary.isEmpty) const Text('No ingredients yet.'),
            if (_summary.isNotEmpty)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columns: const [
                    DataColumn(label: Text('Ingredient')),
                    DataColumn(label: Text('Total (g)')),
                  ],
                  rows: _summary
                      .map(
                        (s) => DataRow(
                          cells: [
                            DataCell(Text(s.ingredientName)),
                            DataCell(Text(s.totalGrams.toStringAsFixed(1))),
                          ],
                        ),
                      )
                      .toList(),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _summaryRangeSection() {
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
              const Text('Select a range to view combined totals.'),
            if (_summaryRange.isNotEmpty)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columns: const [
                    DataColumn(label: Text('Ingredient')),
                    DataColumn(label: Text('Total (g)')),
                  ],
                  rows: _summaryRange
                      .map(
                        (s) => DataRow(
                          cells: [
                            DataCell(Text(s.ingredientName)),
                            DataCell(Text(s.totalGrams.toStringAsFixed(1))),
                          ],
                        ),
                      )
                      .toList(),
                ),
              ),
          ],
        ),
      ),
    );
  }

  // --------------------------------------------------------------
  // PICKERS
  // --------------------------------------------------------------
  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      initialDate: _date,
    );
    if (picked != null) {
      setState(() {
        _date = picked;
        _planId = null;
      });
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
      setState(() => _selectedRange = picked);
      await _loadSummaryRange(picked.start, picked.end);
    }
  }

  String _yyyyMmDd(DateTime d) {
    final mm = d.month.toString().padLeft(2, '0');
    final dd = d.day.toString().padLeft(2, '0');
    return '${d.year}-$mm-$dd';
  }

  Future<void> _addDishDialog(int slot) async {
    final dishCtrl = TextEditingController();
    final servingsCtrl = TextEditingController(text: '1');
    String? selectedDishId;
    String? selectedChefId;

    final chefs = await _client.from('chefs').select('id, name').order('name');

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Dish'),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TypeAheadField<Map<String, dynamic>>(
                controller: dishCtrl,
                suggestionsCallback: (q) async {
                  if (q.trim().isEmpty) return const [];
                  final rows = await _client
                      .from('dishes_new')
                      .select('id, name')
                      .ilike('name', '%$q%')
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
                itemBuilder: (_, r) =>
                    ListTile(title: Text(r['name'] as String)),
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
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: selectedChefId,
                hint: const Text('Select Chef'),
                items: List<Map<String, dynamic>>.from(chefs as List)
                    .map(
                      (r) => DropdownMenuItem(
                        value: r['id'] as String,
                        child: Text((r['name'] ?? '') as String),
                      ),
                    )
                    .toList(),
                onChanged: (v) => selectedChefId = v,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            child: const Text('Add'),
            onPressed: () async {
              final sv = int.tryParse(servingsCtrl.text) ?? 1;
              if (_planId != null && selectedDishId != null && sv > 0) {
                await _client.from('production_plan_item').insert({
                  'plan_id': _planId,
                  'meal_slot': slot,
                  'dish_id': selectedDishId,
                  'servings': sv,
                  'chef_id': selectedChefId,
                });
                await _loadItems();
                await _loadSummary();
                if (context.mounted) Navigator.pop(ctx);
              }
            },
          ),
        ],
      ),
    );
  }

  Future<void> _editServingsDialog(_PlanItem it) async {
    final ctrl = TextEditingController(text: it.servings.toString());
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Edit Servings — ${it.dishName}'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Servings'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            child: const Text('Save'),
            onPressed: () async {
              final sv = int.tryParse(ctrl.text) ?? it.servings;
              await _client
                  .from('production_plan_item')
                  .update({'servings': sv})
                  .eq('id', it.id);
              await _loadItems();
              await _loadSummary();
              if (context.mounted) Navigator.pop(ctx);
            },
          ),
        ],
      ),
    );
  }
}

// --------------------------------------------------------------
// MODELS
// --------------------------------------------------------------
class _PlanItem {
  final String id;
  final String dishId;
  final String dishName;
  final int servings;
  final String? chefId;
  final String chefName;

  _PlanItem({
    required this.id,
    required this.dishId,
    required this.dishName,
    required this.servings,
    this.chefId,
    required this.chefName,
  });
}

class _SummaryRow {
  final String ingredientId;
  final String ingredientName;
  final double totalGrams;
  final String defaultUnit;

  _SummaryRow({
    required this.ingredientId,
    required this.ingredientName,
    required this.totalGrams,
    required this.defaultUnit,
  });
}
