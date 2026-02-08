// ======================================================
// RECIPE BUILDER PAGE
// ------------------------------------------------------
// Lets you edit a dish: add/remove/update ingredients,
// and shows live "Nutrition + Cost per Serving" pulled
// from Supabase view `v_dish_nutrition`.
// Also lets you change total servings and optionally
// scale all ingredient quantities.
// ======================================================

import 'package:flutter/material.dart';
import 'package:flutter_typeahead/flutter_typeahead.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'recipe_steps_page.dart';

import 'recipe_matrix.dart';

class RecipeBuilderPage extends StatefulWidget {
  final String? initialDishId;
  const RecipeBuilderPage({Key? key, this.initialDishId}) : super(key: key);

  @override
  State<RecipeBuilderPage> createState() => _RecipeBuilderPageState();
}

class _RecipeBuilderPageState extends State<RecipeBuilderPage> {
  final _client = Supabase.instance.client;

  // ------------------ Dish Info ------------------
  String? _dishId;
  String _dishName = '';
  int _servings = 1; // total_servings from dishes_new

  // ------------------ UI Controllers ------------------
  final _ingCtrl = TextEditingController();
  final _qtyCtrl = TextEditingController();
  final _servingsCtrl = TextEditingController(); // <– servings editor

  // ------------------ Data ------------------
  List<Map<String, dynamic>> _ingredients = [];
  bool _loading = false;
  String? _error;

  // ======================================================
  // LIFECYCLE
  // ======================================================
  @override
  void initState() {
    super.initState();
    if (widget.initialDishId != null) {
      _selectDish(widget.initialDishId!);
    }
  }

  @override
  void dispose() {
    _ingCtrl.dispose();
    _qtyCtrl.dispose();
    _servingsCtrl.dispose();
    super.dispose();
  }

  // ======================================================
  // LOADERS
  // ======================================================
  Future<void> _selectDish(String id) async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final dish = await _client
          .from('dishes_new')
          .select('id, name, total_servings')
          .eq('id', id)
          .maybeSingle();

      if (dish == null) {
        throw 'Dish not found';
      }

      _dishId = dish['id'] as String;
      _dishName = (dish['name'] ?? 'Unnamed Dish').toString();
      _servings = (dish['total_servings'] as int?) ?? 1;
      _servingsCtrl.text = _servings.toString();

      await _loadDishIngredients();
    } catch (e) {
      _error = 'Failed to load dish: $e';
    } finally {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _loadDishIngredients() async {
    if (_dishId == null) return;

    try {
      final rows = await _client
          .from('dishes_recipe')
          .select(
            'quantity, ingredients_uuid!dishes_recipe_ingredient_id_fkey(id, ingredient_name)',
          )
          .eq('dish_id', _dishId);

      _ingredients = List<Map<String, dynamic>>.from(
        (rows as List).map((r) {
          final i = Map<String, dynamic>.from(r['ingredients_uuid'] as Map);
          return {
            'id': i['id'] as String,
            'name': (i['ingredient_name'] ?? '-') as String,
            'qty': (r['quantity'] ?? 0).toDouble(),
          };
        }),
      );

      if (!mounted) return;
      setState(() {});
    } catch (e) {
      _error = 'Failed to load ingredients: $e';
      if (!mounted) return;
      setState(() {});
    }
  }

  Future<Map<String, dynamic>?> _loadNutritionSummary() async {
    if (_dishId == null) return null;
    try {
      final res = await _client
          .from('v_dish_nutrition')
          .select(
            'cal_per_serv, protein_per_serv, carbs_per_serv, fat_per_serv, '
            'fiber_per_serv, sodium_mg_per_serv, calcium_mg_per_serv, iron_mg_per_serv, '
            'cost_per_serv, cost_total',
          )
          .eq('dish_id', _dishId)
          .maybeSingle();

      if (res == null) return null;
      return Map<String, dynamic>.from(res as Map);
    } catch (e) {
      debugPrint('⚠️ Nutrition fetch failed: $e');
      return null;
    }
  }

  // ======================================================
  // CRUD — ADD / UPDATE / DELETE INGREDIENTS
  // ======================================================
  Future<void> _saveIngredient() async {
    if (_dishId == null) {
      _toast('No dish selected');
      return;
    }

    final qty = double.tryParse(_qtyCtrl.text.trim().replaceAll(',', '.')) ?? 0;
    final ingName = _ingCtrl.text.trim();

    if (ingName.isEmpty || qty <= 0) {
      _toast('Enter ingredient and valid quantity');
      return;
    }

    try {
      final rows = await _client
          .from('ingredients_uuid')
          .select('id, ingredient_name')
          .ilike('ingredient_name', '%$ingName%')
          .limit(1);

      final list = List<Map<String, dynamic>>.from(rows as List);
      if (list.isEmpty) {
        _toast('Ingredient not found in database');
        return;
      }
      final ing = list.first;

      await _client.from('dishes_recipe').upsert({
        'dish_id': _dishId,
        'ingredient_id': ing['id'],
        'quantity': qty,
      });

      _ingCtrl.clear();
      _qtyCtrl.clear();
      await _loadDishIngredients();
      _toast('Ingredient saved');
    } catch (e) {
      _toast('Failed to add ingredient: $e');
    }
  }

  Future<void> _updateIngredientQty(String ingredientId, double qty) async {
    if (_dishId == null) return;
    try {
      await _client
          .from('dishes_recipe')
          .update({'quantity': qty})
          .eq('dish_id', _dishId)
          .eq('ingredient_id', ingredientId);

      await _loadDishIngredients();
    } catch (e) {
      _toast('Update failed: $e');
    }
  }

  Future<void> _deleteIngredient(String id) async {
    if (_dishId == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete ingredient?'),
        content: const Text('This will remove the ingredient from the dish.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    try {
      await _client
          .from('dishes_recipe')
          .delete()
          .eq('dish_id', _dishId)
          .eq('ingredient_id', id);

      await _loadDishIngredients();
      _toast('Deleted');
    } catch (e) {
      _toast('Delete failed: $e');
    }
  }

  // ======================================================
  // SERVINGS + SCALING
  // ======================================================
  Future<void> _updateServings(int newServings) async {
    if (_dishId == null) return;
    if (newServings <= 0) {
      _toast('Servings must be at least 1');
      _servingsCtrl.text = _servings.toString();
      return;
    }

    try {
      await _client
          .from('dishes_new')
          .update({'total_servings': newServings})
          .eq('id', _dishId);

      setState(() {
        _servings = newServings;
      });

      _toast('Servings updated');
    } catch (e) {
      _toast('Failed to update servings: $e');
      _servingsCtrl.text = _servings.toString();
    }
  }

  // Scales all ingredient quantities when servings change
  Future<void> _scaleIngredientsForServings(int newServings) async {
    if (_dishId == null) return;
    final oldServings = _servings;
    if (oldServings <= 0 || newServings <= 0) return;

    final factor = newServings / oldServings;

    try {
      // For each ingredient, multiply its quantity by the factor
      for (final ing in _ingredients) {
        final ingredientId = ing['id'] as String;
        final oldQty = (ing['qty'] as num).toDouble();

        final newQty = double.parse(
          (oldQty * factor).toStringAsFixed(3),
        ); // nice rounding

        await _client
            .from('dishes_recipe')
            .update({'quantity': newQty})
            .eq('dish_id', _dishId)
            .eq('ingredient_id', ingredientId);
      }

      // Reload ingredients so UI updates
      await _loadDishIngredients();
      _toast('Quantities scaled for $newServings servings');
    } catch (e) {
      _toast('Failed to scale ingredients: $e');
    }
  }

  // Handles the "Apply" action for servings
  Future<void> _applyServingsChange() async {
    if (_dishId == null) return;

    final value = _servingsCtrl.text;
    final newVal = int.tryParse(value.trim());

    if (newVal == null || newVal <= 0) {
      _toast('Enter a valid whole number');
      _servingsCtrl.text = _servings.toString();
      return;
    }

    // No change
    if (newVal == _servings) return;

    // Ask if we should scale ingredient quantities
    final scale = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Update servings'),
        content: Text(
          'Change from $_servings to $newVal servings?\n\n'
          'Do you also want to scale all ingredient quantities accordingly?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Just change servings'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Scale quantities too'),
          ),
        ],
      ),
    );

    if (!mounted) return;

    if (scale == true) {
      await _scaleIngredientsForServings(newVal);
    }

    await _updateServings(newVal);
  }

  // ======================================================
  // UI
  // ======================================================
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Recipe Builder'),
        actions: [
          IconButton(
            tooltip: 'Open Recipe Matrix',
            icon: const Icon(Icons.grid_on),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const RecipeMatrixPage()),
              );
            },
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text(_error!))
          : _dishId == null
          ? const Center(child: Text('No dish selected'))
          : RefreshIndicator(
              onRefresh: _loadDishIngredients,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text(
                    'Dish: $_dishName',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 18,
                    ),
                  ),
                  const SizedBox(height: 8),

                  // 👇 Servings editor
                  // 👇 NEW: servings editor
                  // NEW
                  Row(
                    mainAxisAlignment: MainAxisAlignment.start,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      const Text(
                        'Servings for this recipe:',
                        style: TextStyle(fontWeight: FontWeight.w500),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 70,
                        child: TextField(
                          controller: _servingsCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: false,
                            signed: false,
                          ),
                          decoration: const InputDecoration(
                            isDense: true,
                            border: OutlineInputBorder(),
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 6,
                            ),
                          ),
                          onSubmitted: (_) {
                            _applyServingsChange();
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        onPressed: _applyServingsChange,
                        child: const Text('Apply'),
                      ),
                    ],
                  ),

                  const SizedBox(height: 12),

                  // ✅ NEW: Process / Steps button
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.list_alt),
                      title: const Text('Process / Steps'),
                      subtitle: const Text(
                        'Add cooking instructions for this dish.',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () async {
                        final dishId =
                            _dishId; // (safe even though this page already ensures it's not null)
                        if (dishId == null) return;

                        await Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => RecipeStepsPage(
                              dishId: dishId,
                              dishName: _dishName,
                            ),
                          ),
                        );

                        // Nothing to reload here unless you later show step previews/counts.
                        // setState(() {}); // optional
                      },
                    ),
                  ),

                  const SizedBox(height: 12),

                  const Text(
                    'Current Ingredients',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Current Ingredients',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),

                  if (_ingredients.isEmpty)
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.all(12.0),
                        child: Text('No ingredients yet.'),
                      ),
                    )
                  else
                    for (final i in _ingredients)
                      Card(
                        child: ListTile(
                          title: Text(i['name'] as String),
                          subtitle: Text(
                            'Qty: ${i['qty']} g (for $_servings servings)',
                          ),
                          trailing: Wrap(
                            spacing: 8,
                            children: [
                              IconButton(
                                icon: const Icon(
                                  Icons.edit,
                                  color: Colors.blue,
                                ),
                                tooltip: 'Edit quantity',
                                onPressed: () async {
                                  final newQty = await _editQtyDialog(
                                    i['name'] as String,
                                    (i['qty'] as num).toDouble(),
                                  );
                                  if (newQty != null && newQty > 0.0) {
                                    await _updateIngredientQty(
                                      i['id'] as String,
                                      newQty,
                                    );
                                  }
                                },
                              ),
                              IconButton(
                                icon: const Icon(
                                  Icons.delete,
                                  color: Colors.red,
                                ),
                                tooltip: 'Delete',
                                onPressed: () =>
                                    _deleteIngredient(i['id'] as String),
                              ),
                            ],
                          ),
                        ),
                      ),

                  const SizedBox(height: 16),

                  // Nutrition + Cost Summary
                  FutureBuilder<Map<String, dynamic>?>(
                    future: _loadNutritionSummary(),
                    builder: (context, snap) {
                      if (snap.connectionState == ConnectionState.waiting) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      final n = snap.data;
                      if (n == null) {
                        return const SizedBox.shrink();
                      }

                      double _num(dynamic v) {
                        if (v == null) return 0;
                        if (v is num) return v.toDouble();
                        return double.tryParse(v.toString()) ?? 0;
                      }

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Nutrition Card
                          Card(
                            color: Colors.deepPurple.shade50,
                            child: Padding(
                              padding: const EdgeInsets.all(12.0),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Nutrition per Serving',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Calories: ${_num(n['cal_per_serv']).toStringAsFixed(1)} kcal',
                                  ),
                                  Text(
                                    'P:${_num(n['protein_per_serv'])} g   '
                                    'C:${_num(n['carbs_per_serv'])} g   '
                                    'F:${_num(n['fat_per_serv'])} g   '
                                    'Fib:${_num(n['fiber_per_serv'])} g',
                                  ),
                                  Text(
                                    'Na:${_num(n['sodium_mg_per_serv'])} mg   '
                                    'Ca:${_num(n['calcium_mg_per_serv'])} mg   '
                                    'Fe:${_num(n['iron_mg_per_serv'])} mg',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ],
                              ),
                            ),
                          ),

                          // Cost Card
                          Card(
                            color: Colors.green.shade50,
                            child: Padding(
                              padding: const EdgeInsets.all(12.0),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Cost Summary',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: Colors.green,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Cost per Serving: Rs ${_num(n['cost_per_serv']).toStringAsFixed(2)}',
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    'Total Recipe Cost: Rs ${_num(n['cost_total']).toStringAsFixed(2)}',
                                    style: const TextStyle(
                                      fontSize: 13,
                                      color: Colors.black87,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),

                  const SizedBox(height: 16),

                  const Text(
                    'Add / Update Ingredient',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),

                  TypeAheadField<Map<String, dynamic>>(
                    suggestionsCallback: (pattern) async {
                      if (pattern.trim().isEmpty) return [];
                      try {
                        final res = await _client
                            .from('ingredients_uuid')
                            .select('id, ingredient_name')
                            .ilike('ingredient_name', '%$pattern%')
                            .limit(15);
                        return List<Map<String, dynamic>>.from(res as List);
                      } catch (e) {
                        debugPrint('⚠️ Ingredient search failed: $e');
                        return [];
                      }
                    },
                    builder: (context, controller, focusNode) => TextField(
                      controller: _ingCtrl,
                      focusNode: focusNode,
                      decoration: const InputDecoration(
                        labelText: 'Search ingredient',
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.search),
                      ),
                    ),
                    itemBuilder: (context, item) => ListTile(
                      title: Text(item['ingredient_name'].toString()),
                    ),
                    onSelected: (item) {
                      setState(() {
                        _ingCtrl.text = item['ingredient_name'].toString();
                      });
                    },
                  ),

                  const SizedBox(height: 8),

                  TextField(
                    controller: _qtyCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Quantity (grams)',
                      border: OutlineInputBorder(),
                    ),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                  ),
                  const SizedBox(height: 8),

                  ElevatedButton.icon(
                    onPressed: _saveIngredient,
                    icon: const Icon(Icons.add),
                    label: const Text('Save Ingredient'),
                  ),
                ],
              ),
            ),
    );
  }

  // ======================================================
  // HELPERS
  // ======================================================
  Future<double?> _editQtyDialog(String name, double current) async {
    final ctrl = TextEditingController(text: current.toStringAsFixed(3));

    return showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Edit $name'),
        content: TextField(
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(
            decimal: true,
            signed: false,
          ),
          decoration: const InputDecoration(
            labelText: 'Quantity (grams)',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              final v = ctrl.text.trim();
              final parsed = double.tryParse(v.replaceAll(',', '.'));
              Navigator.pop(ctx, parsed);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }
}
