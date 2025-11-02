import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Meal Planner: plan dishes per day and see ingredient totals.
/// DB tables expected:
/// - dishes_new(id uuid, name text, total_servings int)
/// - dishes_recipe(dish_id uuid, ingredient_id uuid, quantity_required numeric)
/// - ingredients_uuid(id uuid, ingredient_name text, unit text)
/// - production_plan(id uuid, plan_date timestamptz/date, dish_id uuid, servings int)
class RecipeBuilderPage extends StatefulWidget {
  const RecipeBuilderPage({Key? key}) : super(key: key);

  @override
  State<RecipeBuilderPage> createState() => _RecipeBuilderPageState();
}

class _RecipeBuilderPageState extends State<RecipeBuilderPage> {
  final SupabaseClient _sb = Supabase.instance.client;

  DateTime _day = DateTime.now();
  bool _loading = false;
  List<Map<String, dynamic>> _plans =
      []; // each: {id, dish_id, servings, dish:{name,total_servings}}

  @override
  void initState() {
    super.initState();
    _fetchPlansForDay();
  }

  // ----- Helpers -----

  String _ymd(DateTime d) =>
      "${d.year.toString().padLeft(4, '0')}-"
      "${d.month.toString().padLeft(2, '0')}-"
      "${d.day.toString().padLeft(2, '0')}";

  DateTime get _startOfDay => DateTime(_day.year, _day.month, _day.day);
  DateTime get _nextDay => _startOfDay.add(const Duration(days: 1));

  Future<void> _fetchPlansForDay() async {
    setState(() => _loading = true);
    try {
      // Work for both DATE and TIMESTAMPTZ columns
      final rows = await _sb
          .from('production_plan')
          .select(
            'id, plan_date, dish_id, servings, dishes_new(name, total_servings)',
          )
          .gte('plan_date', _startOfDay.toIso8601String())
          .lt('plan_date', _nextDay.toIso8601String())
          .order('plan_date');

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

  Future<void> _addPlanBottomSheet() async {
    // Fetch dishes for picker
    final dishes = List<Map<String, dynamic>>.from(
      await _sb
          .from('dishes_new')
          .select('id, name, total_servings')
          .order('name'),
    );

    String? dishId;
    int servings = 1;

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
              final defaultServings = () {
                if (dishId == null) return 1;
                final d = dishes.firstWhere(
                  (x) => x['id'].toString() == dishId,
                );
                return (d['total_servings'] as int?) ?? 1;
              }();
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
                      // When user chooses a dish, default servings = its default
                      servings = defaultServings;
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
                                'Default: $defaultServings (from the dish)',
                            border: const OutlineInputBorder(),
                          ),
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          onChanged: (t) =>
                              servings = int.tryParse(t.trim()) ?? 1,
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

  Future<void> _editServings(String id, int current) async {
    int value = current;
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit servings'),
        content: Row(
          children: [
            Expanded(
              child: TextFormField(
                initialValue: '$value',
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (t) => value = int.tryParse(t.trim()) ?? current,
              ),
            ),
            const SizedBox(width: 8),
            Column(
              children: [
                IconButton(
                  icon: const Icon(Icons.add),
                  onPressed: () => (ctx as Element).markNeedsBuild(),
                ),
              ],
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
                    .update({'servings': value})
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

  // Aggregate all ingredients needed for this day
  Future<void> _showTotalsForDay() async {
    try {
      // 1) Plans for the day (use our in-memory list)
      final plans = _plans;

      // 2) Gather unique dish ids
      final dishIds = plans
          .map((p) => p['dish_id'].toString())
          .toSet()
          .toList();
      if (dishIds.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('No dishes planned for this date')),
          );
        }
        return;
      }

      // 3) Load all recipes for these dishes
      final totals = <String, double>{}; // ingredient_id -> total qty
      final ingIds = <String>{};

      for (final p in plans) {
        final dishId = p['dish_id'].toString();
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
          totals[ingId] = (totals[ingId] ?? 0.0) + qty * ratio;
          ingIds.add(ingId);
        }
      }

      // 4) Resolve ingredient names & units
      final ingMeta = <String, Map<String, dynamic>>{};
      final metaRows = await _sb
          .from('ingredients_uuid')
          .select('id, ingredient_name, unit')
          .in_('id', ingIds.toList());

      for (final m in metaRows as List) {
        ingMeta[m['id'].toString()] = {
          'name': m['ingredient_name'] ?? 'Unknown',
          'unit': (m['unit'] ?? '').toString(),
        };
      }

      // 5) Build display list
      final items =
          totals.entries.map((e) {
            final meta =
                ingMeta[e.key] ?? const {'name': 'Unknown', 'unit': ''};
            final unit = (meta['unit'] ?? '').toString().toLowerCase();
            double v = e.value;
            if (unit == 'pc' ||
                unit == 'pcs' ||
                unit == 'piece' ||
                unit == 'pieces') {
              v = v.roundToDouble();
            } else {
              v = double.parse(v.toStringAsFixed(2));
            }
            return {'name': meta['name'], 'qty': v, 'unit': meta['unit']};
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
                'Ingredient totals for ${_ymd(_day)}',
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
                      return ListTile(
                        dense: true,
                        title: Text(it['name'].toString()),
                        trailing: Text('${it['qty']} ${it['unit'] ?? ''}'),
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

  // ----- UI -----

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Meal Planner'),
        actions: [
          IconButton(
            tooltip: 'View ingredient totals',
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
                  child: _plans.isEmpty
                      ? const Center(
                          child: Text('No dishes planned for this date'),
                        )
                      : ListView.builder(
                          itemCount: _plans.length,
                          itemBuilder: (_, i) {
                            final p = _plans[i];
                            final dishName =
                                p['dishes_new']?['name'] ?? 'Unknown dish';
                            final servings = (p['servings'] ?? 0).toString();
                            final defaultServings =
                                p['dishes_new']?['total_servings']
                                    ?.toString() ??
                                '-';

                            return Card(
                              margin: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              child: ListTile(
                                title: Text(dishName),
                                subtitle: Text(
                                  'Servings: $servings (default: $defaultServings)',
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: 'Edit servings',
                                      icon: const Icon(Icons.edit),
                                      onPressed: () => _editServings(
                                        p['id'].toString(),
                                        p['servings'] as int,
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'Remove',
                                      icon: const Icon(Icons.delete_outline),
                                      onPressed: () =>
                                          _deletePlan(p['id'].toString()),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
    );
  }
}
