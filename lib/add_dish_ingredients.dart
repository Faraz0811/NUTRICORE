import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// ---------------------------------------------------------------------------
/// Library-private models (avoid collisions with your app-wide models)
/// ---------------------------------------------------------------------------

class _Dish {
  final String id;
  final String name;
  final int servings;
  const _Dish({required this.id, required this.name, required this.servings});
  String get display => '$name (${servings.toString()} servings)';

  _Dish copyWith({int? servings}) =>
      _Dish(id: id, name: name, servings: servings ?? this.servings);
}

class _Ingredient {
  final String id;
  final String name;
  final String unit; // e.g. pcs, g, ml
  const _Ingredient({required this.id, required this.name, required this.unit});
}

class _RecipeIngredient {
  final String ingredientId;
  final String name; // cached for display
  final String unit; // cached for display
  final double qty;
  const _RecipeIngredient({
    required this.ingredientId,
    required this.name,
    required this.unit,
    required this.qty,
  });
  _RecipeIngredient copyWith({double? qty}) => _RecipeIngredient(
    ingredientId: ingredientId,
    name: name,
    unit: unit,
    qty: qty ?? this.qty,
  );
}

/// ---------------------------------------------------------------------------
/// Repository contract (private) + in-memory implementation
/// Swap with your real repository later by wiring the public page ctor.
/// ---------------------------------------------------------------------------

abstract class _RecipeRepository {
  Future<List<_Dish>> fetchDishes();
  Future<List<_Ingredient>> fetchIngredients();
  Future<List<_RecipeIngredient>> fetchRecipeItems(String dishId);
  Future<void> upsertRecipeItem(String dishId, _RecipeIngredient item);
  Future<void> deleteRecipeItem(String dishId, String ingredientId);
  Future<void> updateDishServings(String dishId, int newServings);
}

class _InMemoryRecipeRepository implements _RecipeRepository {
  final List<_Dish> _dishes = [
    const _Dish(id: 'dish_banana_bread', name: 'banana bread', servings: 15),
    const _Dish(id: 'dish_oatmeal', name: 'oatmeal bowl', servings: 1),
    const _Dish(
      id: 'dish_chicken_salad',
      name: 'grilled chicken salad',
      servings: 2,
    ),
  ];

  final List<_Ingredient> _catalog = const [
    _Ingredient(id: 'ing_banana', name: 'banana', unit: 'pcs'),
    _Ingredient(id: 'ing_flour', name: 'flour', unit: 'g'),
    _Ingredient(id: 'ing_sugar', name: 'sugar', unit: 'g'),
    _Ingredient(id: 'ing_egg', name: 'egg', unit: 'pcs'),
    _Ingredient(id: 'ing_milk', name: 'milk', unit: 'ml'),
    _Ingredient(id: 'ing_butter', name: 'butter', unit: 'g'),
    _Ingredient(id: 'ing_chicken', name: 'chicken breast', unit: 'g'),
    _Ingredient(id: 'ing_lettuce', name: 'lettuce', unit: 'g'),
  ];

  // dishId -> list of recipe ingredients
  final Map<String, List<_RecipeIngredient>> _byDish = {
    'dish_banana_bread': [
      const _RecipeIngredient(
        ingredientId: 'ing_banana',
        name: 'banana',
        unit: 'pcs',
        qty: 3,
      ),
    ],
  };

  @override
  Future<List<_Dish>> fetchDishes() async {
    await Future.delayed(const Duration(milliseconds: 120));
    return List<_Dish>.from(_dishes);
  }

  @override
  Future<List<_Ingredient>> fetchIngredients() async {
    await Future.delayed(const Duration(milliseconds: 120));
    return List<_Ingredient>.from(_catalog);
  }

  @override
  Future<List<_RecipeIngredient>> fetchRecipeItems(String dishId) async {
    await Future.delayed(const Duration(milliseconds: 80));
    final items = _byDish[dishId] ?? <_RecipeIngredient>[];
    return List<_RecipeIngredient>.from(items);
  }

  @override
  Future<void> upsertRecipeItem(String dishId, _RecipeIngredient item) async {
    await Future.delayed(const Duration(milliseconds: 60));
    final list = _byDish.putIfAbsent(dishId, () => <_RecipeIngredient>[]);
    final i = list.indexWhere((e) => e.ingredientId == item.ingredientId);
    if (i == -1) {
      list.add(item);
    } else {
      // Replace quantity by default. If you prefer SUM, change to:
      // list[i] = list[i].copyWith(qty: list[i].qty + item.qty);
      list[i] = item;
    }
  }

  @override
  Future<void> deleteRecipeItem(String dishId, String ingredientId) async {
    await Future.delayed(const Duration(milliseconds: 60));
    final list = _byDish[dishId];
    if (list == null) return;
    list.removeWhere((e) => e.ingredientId == ingredientId);
  }

  @override
  Future<void> updateDishServings(String dishId, int newServings) async {
    await Future.delayed(const Duration(milliseconds: 60));
    final idx = _dishes.indexWhere((d) => d.id == dishId);
    if (idx != -1) {
      final d = _dishes[idx];
      _dishes[idx] = d.copyWith(servings: newServings);
    }
  }
}

/// ---------------------------------------------------------------------------
/// PUBLIC WIDGET (matches your navigation call): AddDishIngredientPage
/// ---------------------------------------------------------------------------

class AddDishIngredientPage extends StatefulWidget {
  final _RecipeRepository? repo;
  const AddDishIngredientPage({Key? key, this.repo}) : super(key: key);

  @override
  State<AddDishIngredientPage> createState() => _AddDishIngredientPageState();
}

class _AddDishIngredientPageState extends State<AddDishIngredientPage> {
  late final _RecipeRepository _repo;

  final _formKey = GlobalKey<FormState>();

  List<_Dish> _dishes = [];
  List<_Ingredient> _ingredients = [];
  List<_RecipeIngredient> _currentItems = [];

  _Dish? _selectedDish;
  _Ingredient? _selectedIngredient;

  final _qtyCtrl = TextEditingController();
  final _servingsCtrl = TextEditingController();

  int _baseServings = 1; // last-saved/current servings
  int? _editingIndex; // null ⇒ add mode; non-null ⇒ edit mode

  bool _loading = true;
  bool _loadingItems = false;

  @override
  void initState() {
    super.initState();
    _repo = widget.repo ?? _InMemoryRecipeRepository();
    _bootstrap();
  }

  @override
  void dispose() {
    _qtyCtrl.dispose();
    _servingsCtrl.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    setState(() => _loading = true);
    final dishes = await _repo.fetchDishes();
    final ingredients = await _repo.fetchIngredients();
    _Dish? selected = dishes.isNotEmpty ? dishes.first : null;
    final items = selected == null
        ? <_RecipeIngredient>[]
        : await _repo.fetchRecipeItems(selected.id);

    setState(() {
      _dishes = dishes;
      _ingredients = ingredients;
      _selectedDish = selected;
      _currentItems = items;
      _baseServings = selected?.servings ?? 1;
      _servingsCtrl.text = _baseServings.toString();
      _loading = false;
    });
  }

  Future<void> _onDishChanged(_Dish? dish) async {
    if (dish == null) return;
    setState(() {
      _selectedDish = dish;
      _editingIndex = null;
      _selectedIngredient = null;
      _qtyCtrl.clear();
      _loadingItems = true;

      _baseServings = dish.servings;
      _servingsCtrl.text = dish.servings.toString();
    });
    final items = await _repo.fetchRecipeItems(dish.id);
    setState(() {
      _currentItems = items;
      _loadingItems = false;
    });
  }

  void _enterEditMode(int index) {
    final it = _currentItems[index];
    _editingIndex = index;
    _selectedIngredient = _ingredients.firstWhere(
      (ing) => ing.id == it.ingredientId,
    );
    _qtyCtrl.text = it.qty.toString();
    setState(() {});
  }

  void _clearInputsAndExitEdit() {
    _editingIndex = null;
    _selectedIngredient = null;
    _qtyCtrl.clear();
    FocusScope.of(context).unfocus();
    setState(() {});
  }

  // --- Servings scaling -------------------------------------------------------

  double _roundForUnit(double v, String unit) {
    final u = unit.toLowerCase();
    if (u == 'pc' || u == 'pcs' || u == 'piece' || u == 'pieces') {
      return v.roundToDouble();
    }
    return double.parse(v.toStringAsFixed(2));
  }

  Future<void> _applyServingsScaling() async {
    if (_selectedDish == null) return;
    final dish = _selectedDish!;
    final target = int.tryParse(_servingsCtrl.text.trim());
    if (target == null || target <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Servings must be a positive number')),
      );
      return;
    }
    if (target == _baseServings) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Servings unchanged')));
      return;
    }

    final ratio = target / _baseServings;
    debugPrint('[SERVINGS] base=$_baseServings target=$target ratio=$ratio');

    // Scale all items in memory
    final scaled = _currentItems
        .map((it) => it.copyWith(qty: _roundForUnit(it.qty * ratio, it.unit)))
        .toList();

    // Persist and update UI
    for (final it in scaled) {
      await _repo.upsertRecipeItem(dish.id, it);
    }
    await _repo.updateDishServings(dish.id, target);

    setState(() {
      _currentItems = scaled;
      final idx = _dishes.indexWhere((d) => d.id == dish.id);
      if (idx != -1) {
        _dishes[idx] = _dishes[idx].copyWith(servings: target);
        _selectedDish = _dishes[idx];
      } else {
        _selectedDish = dish.copyWith(servings: target);
      }
      _baseServings = target;
      _servingsCtrl.text = target.toString();
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Scaled ingredients to $target servings')),
    );
  }

  void _bumpServings(int delta) {
    final cur = int.tryParse(_servingsCtrl.text.trim()) ?? _baseServings;
    final next = (cur + delta).clamp(1, 9999);
    setState(() => _servingsCtrl.text = next.toString());
  }

  // --- Add / Update ingredient ------------------------------------------------

  Future<void> _onAddOrUpdate() async {
    // Always enabled: validate on press
    if (!_formKey.currentState!.validate()) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please fix the highlighted fields')),
      );
      return;
    }
    if (_selectedDish == null || _selectedIngredient == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select a dish and an ingredient')),
      );
      return;
    }

    final dish = _selectedDish!;
    final ing = _selectedIngredient!;

    // Accept both "3.5" and "3,5"
    final qtyText = _qtyCtrl.text.trim().replaceAll(',', '.');
    final qty = double.tryParse(qtyText);
    if (qty == null || qty <= 0) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Enter a valid quantity')));
      return;
    }

    debugPrint(
      '[ADD/UPDATE] dish=${dish.id} ing=${ing.id} qty=$qty editingIndex=$_editingIndex',
    );

    if (_editingIndex != null) {
      // UPDATE path
      final updated = _currentItems[_editingIndex!].copyWith(qty: qty);
      await _repo.upsertRecipeItem(dish.id, updated);
      setState(() => _currentItems[_editingIndex!] = updated);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Ingredient updated')));
    } else {
      // ADD (or replace existing by ingredientId)
      final existingIndex = _currentItems.indexWhere(
        (e) => e.ingredientId == ing.id,
      );
      final newItem = _RecipeIngredient(
        ingredientId: ing.id,
        name: ing.name,
        unit: ing.unit,
        qty: qty,
      );
      await _repo.upsertRecipeItem(dish.id, newItem);

      setState(() {
        if (existingIndex == -1) {
          _currentItems.add(newItem);
        } else {
          _currentItems[existingIndex] = newItem; // Replace qty by default
          // If you prefer SUM:
          // final summed = _currentItems[existingIndex]
          //     .copyWith(qty: _currentItems[existingIndex].qty + qty);
          // _currentItems[existingIndex] = summed;
        }
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            existingIndex == -1 ? 'Ingredient added' : 'Quantity updated',
          ),
        ),
      );
    }

    _clearInputsAndExitEdit();
  }

  // --- UI ---------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Recipe Builder')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Padding(
              padding: const EdgeInsets.all(16),
              child: Form(
                key: _formKey,
                child: Column(
                  children: [
                    // Dish selector
                    DropdownButtonFormField<_Dish>(
                      value: _selectedDish,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Select Dish',
                        border: OutlineInputBorder(),
                      ),
                      items: _dishes
                          .map(
                            (d) => DropdownMenuItem(
                              value: d,
                              child: Text(d.display),
                            ),
                          )
                          .toList(),
                      onChanged: _onDishChanged,
                      validator: (v) =>
                          v == null ? 'Please select a dish' : null,
                    ),
                    const SizedBox(height: 12),

                    // Servings controls
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _servingsCtrl,
                            decoration: InputDecoration(
                              labelText: 'Servings',
                              helperText:
                                  'Current: $_baseServings • Change and tap Update Servings',
                              border: const OutlineInputBorder(),
                            ),
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            onFieldSubmitted: (_) => _applyServingsScaling(),
                            validator: (txt) {
                              final v = int.tryParse((txt ?? '').trim());
                              if (v == null || v <= 0) {
                                return 'Enter servings (>= 1)';
                              }
                              return null;
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Column(
                          children: [
                            IconButton(
                              tooltip: 'Increase',
                              icon: const Icon(Icons.add_circle_outline),
                              onPressed: () => _bumpServings(1),
                            ),
                            IconButton(
                              tooltip: 'Decrease',
                              icon: const Icon(Icons.remove_circle_outline),
                              onPressed: () => _bumpServings(-1),
                            ),
                          ],
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          onPressed: _applyServingsScaling,
                          child: const Text('Update Servings'),
                        ),
                      ],
                    ),

                    const SizedBox(height: 16),

                    // Ingredient selector
                    DropdownButtonFormField<_Ingredient>(
                      value: _selectedIngredient,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Select Ingredient',
                        border: OutlineInputBorder(),
                      ),
                      items: _ingredients
                          .map(
                            (ing) => DropdownMenuItem(
                              value: ing,
                              child: Text('${ing.name} (${ing.unit})'),
                            ),
                          )
                          .toList(),
                      onChanged: (val) =>
                          setState(() => _selectedIngredient = val),
                      validator: (v) =>
                          v == null ? 'Please select an ingredient' : null,
                    ),
                    const SizedBox(height: 12),

                    // Quantity
                    TextFormField(
                      controller: _qtyCtrl,
                      decoration: InputDecoration(
                        labelText: 'Quantity Required',
                        suffixText: _selectedIngredient?.unit,
                        border: const OutlineInputBorder(),
                      ),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      // Allow dot or comma decimals
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                          RegExp(r'^\d*[,.]?\d{0,3}$'),
                        ),
                      ],
                      validator: (txt) {
                        if (txt == null || txt.trim().isEmpty) {
                          return 'Enter a quantity';
                        }
                        final v = double.tryParse(
                          txt.trim().replaceAll(',', '.'),
                        );
                        if (v == null || v <= 0) {
                          return 'Enter a valid number';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),

                    Row(
                      children: [
                        // Always enabled; we validate inside
                        ElevatedButton(
                          onPressed: _onAddOrUpdate,
                          child: Text(
                            _editingIndex == null
                                ? 'Add Ingredient to Recipe'
                                : 'Update Ingredient',
                          ),
                        ),
                        const SizedBox(width: 12),
                        if (_editingIndex != null)
                          TextButton(
                            onPressed: _clearInputsAndExitEdit,
                            child: const Text('Cancel edit'),
                          ),
                      ],
                    ),

                    const SizedBox(height: 24),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Ingredients for Selected Dish:',
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    const SizedBox(height: 8),

                    Expanded(
                      child: _loadingItems
                          ? const Center(child: CircularProgressIndicator())
                          : _currentItems.isEmpty
                          ? const Center(child: Text('No ingredients yet'))
                          : ListView.builder(
                              itemCount: _currentItems.length,
                              itemBuilder: (_, i) {
                                final it = _currentItems[i];
                                return ListTile(
                                  key: ValueKey(it.ingredientId), // stable key
                                  title: Text(it.name),
                                  subtitle: Text('Qty: ${it.qty} ${it.unit}'),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        tooltip: 'Edit',
                                        icon: const Icon(Icons.edit),
                                        onPressed: () => _enterEditMode(i),
                                      ),
                                      IconButton(
                                        tooltip: 'Delete',
                                        icon: const Icon(Icons.delete_outline),
                                        onPressed: () async {
                                          await _repo.deleteRecipeItem(
                                            _selectedDish!.id,
                                            it.ingredientId,
                                          );
                                          setState(() {
                                            _currentItems.removeAt(i);
                                          });
                                        },
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

/// ---------------------------------------------------------------------------
/// Backwards-compat wrapper for plural name (optional).
/// ---------------------------------------------------------------------------
class AddDishIngredientsPage extends StatelessWidget {
  const AddDishIngredientsPage({Key? key}) : super(key: key);
  @override
  Widget build(BuildContext context) => const AddDishIngredientPage();
}
