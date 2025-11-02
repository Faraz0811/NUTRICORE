import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'add_dish.dart'; // for opening Recipe Builder with dish preselected

/// Meal Planner (day view), grouped by Meal 1–4 with table-like rows.
/// Tables used:
/// - dishes_new(id uuid, name text, total_servings int)
/// - dishes_recipe(dish_id uuid, ingredient_id uuid, quantity_required numeric)
/// - ingredients_uuid(id uuid, ingredient_name text, unit text)
/// - production_plan(id uuid, plan_date timestamptz/date, dish_id uuid, servings int, meal_no int)
class RecipeBuilderPage extends StatefulWidget {
  const RecipeBuilderPage({Key? key}) : super(key: key);

  @override
  State<RecipeBuilderPage> createState() => _RecipeBuilderPageState();
}

class _RecipeBuilderPageState extends State<RecipeBuilderPage> {
  final SupabaseClient _sb = Supabase.instance.client;

  DateTime _day = DateTime.now();
  bool _loading = false;

  // each plan: {id, plan_date, dish_id, servings, meal_no, dishes_new:{name,total_servings}}
  List<Map<String, dynamic>> _plans = [];

  @override
  void initState() {
    super.initState();
    _fetchPlansForDay();
  }

  // ----- Helpers -----

  String _ymd(DateTime d) =>
      "${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}";

  DateTime get _startOfDay => DateTime(_day.year, _day.month, _day.day);
  DateTime get _nextDay => _startOfDay.add(const Duration(days: 1));

  Future<void> _fetchPlansForDay() async {
    setState(() => _loading = true);
    try {
      final rows = await _sb
          .from('production_plan')
          .select(
            'id, plan_date, dish_id, servings, meal_no, dishes_new(name, total_servings)',
          )
          .gte('plan_date', _startOfDay.toIso8601String())
          .lt('plan_date', _nextDay.toIso8601String())
          .order('meal_no', ascending: true)
          .order('plan_date', ascending: true);

      setState(() {
        _plans = List<Map<String, dynamic>>.from(rows as List);
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Load plans failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // ---------- Add plan ----------
  Future<void> _addPlanBottomSheet() async {
    final dishes = List<Map<String, dynamic>>.from(
      await _sb
          .from('dishes_new')
          .select('id, name, total_servings')
          .order('name'),
    );

    String? dishId;
    int servings = 1;
    int mealNo = 1;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
            left: 16,
            right: 16,
            top: 16,
          ),
          child: StatefulBuilder(
            builder: (ctx, setSheet) {
              int defaultServings() {
                if (dishId == null) return 1;
                final d = dishes.firstWhere(
                  (x) => x['id'].toString() == dishId,
                  orElse: () => {},
                );
                final v = d['total_servings'];
                return (v is int) ? v : int.tryParse('$v') ?? 1;
              }

              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Add dish to this day',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    value: dishId,
                    decoration: const InputDecoration(
                      labelText: 'Dish',
                      border: OutlineInputBorder(),
                    ),
                    items: dishes
                        .map(
                          (d) => DropdownMenuItem<String>(
                            value: d['id'].toString(),
                            child: Text(d['name'] ?? 'Unnamed'),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => setSheet(() {
                      dishId = v;
                      servings = defaultServings();
                    }),
                    validator: (v) => v == null ? 'Choose a dish' : null,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          initialValue: '$servings',
                          key: ValueKey('servings-$dishId-$servings'),
                          decoration: InputDecoration(
                            labelText: 'Servings',
                            helperText:
                                'Default: ${defaultServings()} (from the dish)',
                            border: const OutlineInputBorder(),
                          ),
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          onChanged: (t) =>
                              servings = int.tryParse(t.trim()) ?? servings,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Column(
                        children: [
                          IconButton(
                            icon: const Icon(Icons.add_circle_outline),
                            onPressed: () => setSheet(
                              () => servings = (servings + 1).clamp(1, 9999),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.remove_circle_outline),
                            onPressed: () => setSheet(
                              () => servings = (servings - 1).clamp(1, 9999),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int>(
                    value: mealNo,
                    decoration: const InputDecoration(
                      labelText: 'Meal slot',
                      border: OutlineInputBorder(),
                    ),
                    items: const [1, 2, 3, 4]
                        .map(
                          (m) => DropdownMenuItem(
                            value: m,
                            child: Text('Meal $m'),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => setSheet(() => mealNo = v ?? 1),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: () async {
                        if (dishId == null || servings <= 0) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            const SnackBar(
                              content: Text('Choose a dish and servings'),
                            ),
                          );
                          return;
                        }
                        try {
                          await _sb.from('production_plan').insert({
                            'plan_date': _startOfDay.toIso8601String(),
                            'dish_id': dishId,
                            'servings': servings,
                            'meal_no': mealNo,
                          });
                          if (!mounted) return;
                          Navigator.pop(ctx);
                          await _fetchPlansForDay();
                        } catch (e) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            SnackBar(content: Text('Add failed: $e')),
                          );
                        }
                      },
                      icon: const Icon(Icons.check),
                      label: const Text('Add to day'),
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }

  Future<void> _deletePlan(String id) async {
    try {
      await _sb.from('production_plan').delete().eq('id', id);
      await _fetchPlansForDay();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Removed from day')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Delete failed: $e')));
      }
    }
  }

  Future<void> _editPlanDialog(Map<String, dynamic> p) async {
    final id = p['id'].toString();
    int servings = (p['servings'] as num?)?.toInt() ?? 1;
    int mealNo = (p['meal_no'] as num?)?.toInt() ?? 1;

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit plan'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              initialValue: '$servings',
              decoration: const InputDecoration(labelText: 'Servings'),
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: (t) => servings = int.tryParse(t.trim()) ?? servings,
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<int>(
              value: mealNo,
              decoration: const InputDecoration(labelText: 'Meal slot'),
              items: const [1, 2, 3, 4]
                  .map(
                    (m) => DropdownMenuItem(value: m, child: Text('Meal $m')),
                  )
                  .toList(),
              onChanged: (v) => mealNo = v ?? mealNo,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              try {
                await _sb
                    .from('production_plan')
                    .update({'servings': servings, 'meal_no': mealNo})
                    .eq('id', id);
                if (mounted) Navigator.pop(ctx);
                await _fetchPlansForDay();
              } catch (e) {
                if (mounted) {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(SnackBar(content: Text('Update failed: $e')));
                }
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  // ---------- View scaled ingredients for a single dish in the plan ----------
  Future<void> _viewDishIngredients(Map<String, dynamic> p) async {
    final dishId = p['dish_id'].toString();
    final dishName = p['dishes_new']?['name'] ?? 'Dish';
    final planServings = (p['servings'] as num?)?.toDouble() ?? 1.0;
    final defaultServings =
        (p['dishes_new']?['total_servings'] as num?)?.toDouble() ?? 1.0;
    final ratio = (defaultServings <= 0)
        ? 1.0
        : (planServings / defaultServings);

    // Fetch recipe
    final recipeRows = await _sb
        .from('dishes_recipe')
        .select('ingredient_id, quantity_required')
        .eq('dish_id', dishId);

    // Resolve ingredient names/units
    final items = <Map<String, dynamic>>[];
    for (final r in recipeRows as List) {
      final ingId = r['ingredient_id'].toString();
      final qty = (r['quantity_required'] as num?)?.toDouble() ?? 0.0;
      final metaRows = await _sb
          .from('ingredients_uuid')
          .select('ingredient_name, unit')
          .eq('id', ingId);
      final meta = (metaRows is List && metaRows.isNotEmpty)
          ? metaRows.first
          : null;
      final unit = (meta?['unit'] ?? '').toString();
      double v = qty * ratio;
      if (['pc', 'pcs', 'piece', 'pieces'].contains(unit.toLowerCase())) {
        v = v.roundToDouble();
      } else {
        v = double.parse(v.toStringAsFixed(2));
      }
      items.add({
        'name': meta?['ingredient_name'] ?? 'Unknown',
        'qty': v,
        'unit': unit,
      });
    }
    items.sort((a, b) => (a['name'] as String).compareTo(b['name'] as String));

    if (!mounted) return;
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Ingredients • $dishName ($planServings servings)',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            if (items.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('No ingredients assigned yet.'),
              )
            else
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: items.length,
                  itemBuilder: (_, i) {
                    final it = items[i];
                    return ListTile(
                      dense: true,
                      title: Text(it['name'].toString()),
                      trailing: Text('${it['qty']} ${it['unit'] ?? ''}'),
                    );
                  },
                ),
              ),
            const SizedBox(height: 12),
            Row(
              children: [
                OutlinedButton.icon(
                  onPressed: () async {
                    Navigator.pop(context);
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) =>
                            AddDishIngredientPage(initialDishId: dishId),
                      ),
                    );
                  },
                  icon: const Icon(Icons.restaurant_menu),
                  label: const Text('Open in Recipe Builder'),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Close'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ---------- Daily ingredient totals with per-dish breakdown ----------
  Future<void> _showTotalsForDay() async {
    try {
      final plans = _plans;
      if (plans.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('No dishes planned for this date')),
          );
        }
        return;
      }

      // Aggregate totals and breakdown: ingId -> total / per-dish map
      final Map<String, double> totals = {};
      final Map<String, Map<String, double>> breakdown = {};
      final Map<String, Map<String, dynamic>> ingMeta = {};
      for (final p in plans) {
        final dishId = p['dish_id'].toString();
        final dishName = p['dishes_new']?['name'] ?? 'Unknown dish';
        final planServings = (p['servings'] as num?)?.toDouble() ?? 1.0;
        final defaultServings =
            (p['dishes_new']?['total_servings'] as num?)?.toDouble() ?? 1.0;
        final ratio = (defaultServings <= 0)
            ? 1.0
            : (planServings / defaultServings);

        final recipeRows = await _sb
            .from('dishes_recipe')
            .select('ingredient_id, quantity_required')
            .eq('dish_id', dishId);

        for (final r in recipeRows as List) {
          final ingId = r['ingredient_id'].toString();
          final qty = (r['quantity_required'] as num?)?.toDouble() ?? 0.0;
          final scaled = qty * ratio;

          totals[ingId] = (totals[ingId] ?? 0.0) + scaled;
          breakdown.putIfAbsent(ingId, () => {});
          breakdown[ingId]![dishName] =
              (breakdown[ingId]![dishName] ?? 0.0) + scaled;

          if (!ingMeta.containsKey(ingId)) {
            final metaRows = await _sb
                .from('ingredients_uuid')
                .select('ingredient_name, unit')
                .eq('id', ingId);
            final meta = (metaRows is List && metaRows.isNotEmpty)
                ? metaRows.first
                : null;
            ingMeta[ingId] = {
              'name': meta?['ingredient_name'] ?? 'Unknown',
              'unit': (meta?['unit'] ?? '').toString(),
            };
          }
        }
      }

      // Build sorted list
      final items =
          totals.entries.map((e) {
            final meta = ingMeta[e.key]!;
            final unit = (meta['unit'] ?? '').toString().toLowerCase();
            double v = e.value;
            if (['pc', 'pcs', 'piece', 'pieces'].contains(unit)) {
              v = v.roundToDouble();
            } else {
              v = double.parse(v.toStringAsFixed(2));
            }
            // Per-dish breakdown items
            final parts = breakdown[e.key]!..removeWhere((_, q) => q == 0);
            final dishParts =
                parts!.entries
                    .map(
                      (d) => {
                        'dish': d.key,
                        'qty': (['pc', 'pcs', 'piece', 'pieces'].contains(unit))
                            ? d.value.roundToDouble()
                            : double.parse(d.value.toStringAsFixed(2)),
                      },
                    )
                    .toList()
                  ..sort(
                    (a, b) =>
                        (a['dish'] as String).compareTo(b['dish'] as String),
                  );

            return {
              'name': meta['name'],
              'unit': meta['unit'],
              'qty': v,
              'parts': dishParts,
            };
          }).toList()..sort(
            (a, b) => (a['name'] as String).compareTo(b['name'] as String),
          );

      if (!mounted) return;
      await showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        builder: (_) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Ingredient summary for ${_ymd(_day)}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              if (items.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No ingredients required.'),
                )
              else
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: items.length,
                    itemBuilder: (_, i) {
                      final it = items[i];
                      final parts = (it['parts'] as List)
                          .cast<Map<String, dynamic>>();
                      return ExpansionTile(
                        tilePadding: const EdgeInsets.symmetric(horizontal: 8),
                        title: Text(it['name'].toString()),
                        trailing: Text('${it['qty']} ${it['unit'] ?? ''}'),
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(
                              left: 16,
                              right: 8,
                              bottom: 8,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: parts
                                  .map(
                                    (p) => Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 2,
                                      ),
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          Text(p['dish'].toString()),
                                          Text('${p['qty']}'),
                                        ],
                                      ),
                                    ),
                                  )
                                  .toList(),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Totals failed: $e')));
      }
    }
  }

  // ---------- UI ----------

  Widget _sectionHeader(String title) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
    color: Colors.grey.shade100,
    child: Text(
      title,
      style: const TextStyle(
        fontWeight: FontWeight.bold,
        color: Colors.black87,
      ),
    ),
  );

  Widget _tableHeader() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    child: Row(
      children: const [
        Expanded(
          flex: 5,
          child: Text(
            'Dish name',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        Expanded(
          flex: 2,
          child: Text(
            'Servings',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        Expanded(
          flex: 5,
          child: Text('Actions', style: TextStyle(fontWeight: FontWeight.w600)),
        ),
      ],
    ),
  );

  Widget _planRow(Map<String, dynamic> p) {
    final dishName = p['dishes_new']?['name'] ?? 'Unknown dish';
    final servings = (p['servings'] ?? '-').toString();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: Colors.grey.shade300)),
      ),
      child: Row(
        children: [
          Expanded(flex: 5, child: Text(dishName)),
          Expanded(flex: 2, child: Text(servings)),
          Expanded(
            flex: 5,
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                OutlinedButton(
                  onPressed: () => _viewDishIngredients(p),
                  child: const Text('View ingredients'),
                ),
                OutlinedButton(
                  onPressed: () => _editPlanDialog(p),
                  child: const Text('Edit'),
                ),
                TextButton.icon(
                  onPressed: () => _deletePlan(p['id'].toString()),
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Delete'),
                  style: TextButton.styleFrom(foregroundColor: Colors.red),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _mealSection(int mealNo, List<Map<String, dynamic>> items) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionHeader('MEAL $mealNo'),
          _tableHeader(),
          if (items.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('No dishes in this meal slot'),
            )
          else
            ...items.map(_planRow),
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextButton.icon(
              onPressed: _addPlanBottomSheet,
              icon: const Icon(Icons.add),
              label: const Text('Add dish'),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Group plans by meal_no (1..4)
    final byMeal = <int, List<Map<String, dynamic>>>{
      1: [],
      2: [],
      3: [],
      4: [],
    };
    for (final p in _plans) {
      final m = (p['meal_no'] as num?)?.toInt() ?? 1;
      byMeal.putIfAbsent(m, () => []);
      byMeal[m]!.add(p);
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Meal Planner'),
        actions: [
          IconButton(
            tooltip: 'View ingredient summary',
            icon: const Icon(Icons.list_alt),
            onPressed: _showTotalsForDay,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addPlanBottomSheet,
        icon: const Icon(Icons.add),
        label: const Text('Add dish'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                // Date header
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                  child: Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.chevron_left),
                        onPressed: () {
                          setState(
                            () => _day = _day.subtract(const Duration(days: 1)),
                          );
                          _fetchPlansForDay();
                        },
                      ),
                      Expanded(
                        child: TextButton.icon(
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: context,
                              initialDate: _day,
                              firstDate: DateTime(2020),
                              lastDate: DateTime(2035),
                            );
                            if (picked != null) {
                              setState(() => _day = picked);
                              await _fetchPlansForDay();
                            }
                          },
                          icon: const Icon(Icons.calendar_today),
                          label: Text(
                            _ymd(_day),
                            style: const TextStyle(fontSize: 16),
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.chevron_right),
                        onPressed: () {
                          setState(
                            () => _day = _day.add(const Duration(days: 1)),
                          );
                          _fetchPlansForDay();
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),

                Expanded(
                  child: ListView(
                    children: [
                      _mealSection(1, byMeal[1] ?? const []),
                      _mealSection(2, byMeal[2] ?? const []),
                      _mealSection(3, byMeal[3] ?? const []),
                      _mealSection(4, byMeal[4] ?? const []),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
