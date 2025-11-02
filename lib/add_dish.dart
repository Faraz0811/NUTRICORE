// ================================
// 📄 add_dish.dart  (Recipe Builder - Supabase, robust add path)
// - Accepts initialDishId to preselect a dish
// - Shows current ingredients for selected dish
// - Add / Edit / Delete ingredients (manual update-or-insert path)
// - Scale servings and persist quantities & default servings
// - Debug prints prefixed with [RB] to help trace actions
// ================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AddDishIngredientPage extends StatefulWidget {
  final String? initialDishId; // preselect dish if provided
  const AddDishIngredientPage({Key? key, this.initialDishId}) : super(key: key);

  @override
  State<AddDishIngredientPage> createState() => _AddDishIngredientPageState();
}

class _AddDishIngredientPageState extends State<AddDishIngredientPage> {
  final _formKey = GlobalKey<FormState>();
  final _client = Supabase.instance.client;

  // Controllers
  final _dishNameController = TextEditingController();
  final _totalServingsController = TextEditingController();
  final _qtyCtrl = TextEditingController();
  final _servingsCtrl = TextEditingController();

  // Lookups
  List<Map<String, dynamic>> _ingredients = []; // id, ingredient_name, unit
  List<Map<String, dynamic>> _dishes = []; // id, name, total_servings

  // Selections
  String? _selectedIngredientId;
  String? _selectedDishId;

  // UI state
  bool _useExistingDish = true;
  bool _loadingLookups = true;
  bool _loadingItems = false;
  bool _saving = false;

  // Current recipe items for selected dish
  // each: {ingredient_id, name, unit, qty}
  List<Map<String, dynamic>> _currentItems = [];

  int _baseServings = 1; // last-saved servings
  int? _editingIndex; // null ⇒ add mode; non-null ⇒ edit mode

  @override
  void initState() {
    super.initState();
    _loadLookups();
  }

  @override
  void dispose() {
    _dishNameController.dispose();
    _totalServingsController.dispose();
    _qtyCtrl.dispose();
    _servingsCtrl.dispose();
    super.dispose();
  }

  // ---------------- Lookups ----------------

  Future<void> _loadLookups() async {
    setState(() => _loadingLookups = true);
    try {
      final ingredientsResp = await _client
          .from('ingredients_uuid')
          .select('id, ingredient_name, unit')
          .order('ingredient_name');

      final dishesResp = await _client
          .from('dishes_new')
          .select('id, name, total_servings')
          .order('created_at', ascending: false);

      final ingredients = List<Map<String, dynamic>>.from(
        ingredientsResp as List,
      );
      final dishes = List<Map<String, dynamic>>.from(dishesResp as List);

      String? selectedId = _selectedDishId;
      if (selectedId == null && widget.initialDishId != null) {
        selectedId = widget.initialDishId;
      }
      selectedId ??= dishes.isNotEmpty ? dishes.first['id'].toString() : null;

      setState(() {
        _ingredients = ingredients;
        _dishes = dishes;
        _selectedDishId = selectedId;
      });

      if (_selectedDishId != null) {
        final dish = _dishes.firstWhere(
          (d) => d['id'].toString() == _selectedDishId,
          orElse: () => {},
        );
        _baseServings = int.tryParse('${dish['total_servings'] ?? 1}') ?? 1;
        _servingsCtrl.text = _baseServings.toString();
        await _loadRecipeItems(_selectedDishId!);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Failed to load lookups: $e')));
      }
    } finally {
      if (mounted) setState(() => _loadingLookups = false);
    }
  }

  Future<void> _loadRecipeItems(String dishId) async {
    setState(() {
      _loadingItems = true;
      _currentItems = [];
      _editingIndex = null;
      _selectedIngredientId = null;
      _qtyCtrl.clear();
    });

    try {
      final rows = await _client
          .from('dishes_recipe')
          .select('ingredient_id, quantity_required')
          .eq('dish_id', dishId);

      final list = List<Map<String, dynamic>>.from(rows as List);
      final items = <Map<String, dynamic>>[];

      for (final row in list) {
        final ingrRes = await _client
            .from('ingredients_uuid')
            .select('ingredient_name, unit')
            .eq('id', row['ingredient_id']);
        final ingr = (ingrRes is List && ingrRes.isNotEmpty)
            ? ingrRes.first
            : null;
        items.add({
          'ingredient_id': row['ingredient_id'].toString(),
          'name': ingr?['ingredient_name'] ?? 'Unknown',
          'unit': (ingr?['unit'] ?? '').toString(),
          'qty': (row['quantity_required'] as num?)?.toDouble() ?? 0.0,
        });
      }

      setState(() => _currentItems = items);
      debugPrint('[RB] Loaded ${items.length} recipe items for dish $dishId');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to load recipe items: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _loadingItems = false);
    }
  }

  // ---------------- Helpers ----------------

  String? _validateDishName(String? v) {
    if (_useExistingDish) return null;
    final t = (v ?? '').trim();
    if (t.isEmpty) return 'Enter dish name';
    if (t.length < 2) return 'Name too short';
    return null;
  }

  String? _validateServings(String? v) {
    if (_useExistingDish) return null;
    final t = (v ?? '').trim();
    if (t.isEmpty) return 'Enter servings';
    final n = int.tryParse(t);
    if (n == null || n <= 0) return 'Enter a positive number';
    return null;
  }

  String? _validateIngredient(String? v) =>
      v == null ? 'Select an ingredient' : null;

  String? _validateQuantity(String? v) {
    final t = (v ?? '').trim();
    if (t.isEmpty) return 'Enter quantity';
    final parsed = double.tryParse(t.replaceAll(',', '.'));
    if (parsed == null || parsed <= 0) return 'Enter a valid number';
    return null;
  }

  double _roundForUnit(double v, String unit) {
    final u = unit.toLowerCase();
    if (u == 'pc' || u == 'pcs' || u == 'piece' || u == 'pieces') {
      return v.roundToDouble();
    }
    return double.parse(v.toStringAsFixed(2));
  }

  Future<void> _onDishChanged(String? dishId) async {
    if (dishId == null) return;
    setState(() {
      _selectedDishId = dishId;
      _editingIndex = null;
      _selectedIngredientId = null;
      _qtyCtrl.clear();
    });

    final dish = _dishes.firstWhere(
      (d) => d['id'].toString() == dishId,
      orElse: () => {},
    );
    _baseServings = int.tryParse('${dish['total_servings'] ?? 1}') ?? 1;
    _servingsCtrl.text = _baseServings.toString();

    await _loadRecipeItems(dishId);
  }

  void _enterEditMode(int index) {
    final it = _currentItems[index];
    setState(() {
      _editingIndex = index;
      _selectedIngredientId = it['ingredient_id'].toString();
      _qtyCtrl.text = (it['qty'] as double).toString();
    });
  }

  void _exitEditMode() {
    setState(() {
      _editingIndex = null;
      _selectedIngredientId = null;
    });
    _qtyCtrl.clear();
    FocusScope.of(context).unfocus();
  }

  // ---------------- Add / Update / Delete ----------------

  Future<void> _addOrUpdateDishIngredient() async {
    if (_saving) return;
    FocusScope.of(context).unfocus();

    final ok = _formKey.currentState?.validate() ?? false;
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please fix the highlighted fields')),
      );
      return;
    }

    final dishId = _selectedDishId?.trim();
    final ingredientId = _selectedIngredientId?.trim();
    if (dishId == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Please select a dish')));
      return;
    }
    if (ingredientId == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Select an ingredient')));
      return;
    }

    final qty = double.parse(_qtyCtrl.text.trim().replaceAll(',', '.'));
    debugPrint(
      '[RB] Saving dish=$dishId ing=$ingredientId qty=$qty (editIndex=$_editingIndex)',
    );

    setState(() => _saving = true);
    try {
      // Manual "update-or-insert" (more predictable than upsert if index missing)
      final existing = await _client
          .from('dishes_recipe')
          .select('dish_id, ingredient_id')
          .eq('dish_id', dishId)
          .eq('ingredient_id', ingredientId);

      if (existing is List && existing.isNotEmpty) {
        debugPrint('[RB] Row exists -> UPDATE');
        await _client
            .from('dishes_recipe')
            .update({'quantity_required': qty})
            .eq('dish_id', dishId)
            .eq('ingredient_id', ingredientId);
      } else {
        debugPrint('[RB] Row not found -> INSERT');
        await _client.from('dishes_recipe').insert({
          'dish_id': dishId,
          'ingredient_id': ingredientId,
          'quantity_required': qty,
        });
      }

      await _loadRecipeItems(dishId);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _editingIndex == null ? 'Ingredient added' : 'Ingredient updated',
            ),
          ),
        );
      }
      _exitEditMode();
    } catch (e) {
      debugPrint('[RB] Save failed: $e');
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Save failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteIngredient(String ingredientId) async {
    if (_selectedDishId == null) return;
    try {
      await _client
          .from('dishes_recipe')
          .delete()
          .eq('dish_id', _selectedDishId)
          .eq('ingredient_id', ingredientId);
      await _loadRecipeItems(_selectedDishId!);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Ingredient deleted')));
      }
    } catch (e) {
      debugPrint('[RB] Delete failed: $e');
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Delete failed: $e')));
      }
    }
  }

  Future<void> _applyServingsScaling() async {
    if (_selectedDishId == null) return;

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
    debugPrint(
      '[RB] Scaling from $_baseServings to $target (x$ratio) for dish $_selectedDishId',
    );

    for (final it in _currentItems) {
      final newQty = _roundForUnit((it['qty'] as double) * ratio, it['unit']);
      await _client
          .from('dishes_recipe')
          .update({'quantity_required': newQty})
          .eq('dish_id', _selectedDishId)
          .eq('ingredient_id', it['ingredient_id']);
      it['qty'] = newQty;
    }

    await _client
        .from('dishes_new')
        .update({'total_servings': target})
        .eq('id', _selectedDishId);

    setState(() {
      _baseServings = target;
      _servingsCtrl.text = target.toString();
    });

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Scaled ingredients to $target servings')),
      );
    }
  }

  // ---------------- UI ----------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Recipe Builder')),
      body: _loadingLookups
          ? const Center(child: CircularProgressIndicator())
          : Padding(
              padding: const EdgeInsets.all(16.0),
              child: Form(
                key: _formKey,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                child: Column(
                  children: [
                    // Toggle: use existing vs create new
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('Use existing dish'),
                          selected: _useExistingDish,
                          onSelected: (v) =>
                              setState(() => _useExistingDish = true),
                        ),
                        ChoiceChip(
                          label: const Text('Create new dish'),
                          selected: !_useExistingDish,
                          onSelected: (v) =>
                              setState(() => _useExistingDish = false),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    if (_useExistingDish) ...[
                      DropdownButtonFormField<String>(
                        value: _selectedDishId,
                        decoration: const InputDecoration(
                          labelText: 'Select dish',
                          border: OutlineInputBorder(),
                        ),
                        items: _dishes
                            .map(
                              (dish) => DropdownMenuItem<String>(
                                value: dish['id'].toString(),
                                child: Text(
                                  '${dish['name']}'
                                  '${dish['total_servings'] != null ? ' (${dish['total_servings']} servings)' : ''}',
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: _onDishChanged,
                        validator: (v) =>
                            v == null ? 'Please select a dish' : null,
                      ),
                    ] else ...[
                      TextFormField(
                        controller: _dishNameController,
                        decoration: const InputDecoration(
                          labelText: 'Dish name',
                          border: OutlineInputBorder(),
                        ),
                        validator: _validateDishName,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _totalServingsController,
                        decoration: const InputDecoration(
                          labelText: 'Total servings',
                          border: OutlineInputBorder(),
                        ),
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        validator: _validateServings,
                      ),
                    ],

                    const SizedBox(height: 12),

                    // Servings controls for selected dish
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
                              onPressed: () {
                                final cur =
                                    int.tryParse(_servingsCtrl.text.trim()) ??
                                    _baseServings;
                                _servingsCtrl.text = (cur + 1).toString();
                              },
                            ),
                            IconButton(
                              tooltip: 'Decrease',
                              icon: const Icon(Icons.remove_circle_outline),
                              onPressed: () {
                                final cur =
                                    int.tryParse(_servingsCtrl.text.trim()) ??
                                    _baseServings;
                                _servingsCtrl.text = (cur > 1 ? cur - 1 : 1)
                                    .toString();
                              },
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
                    DropdownButtonFormField<String>(
                      value: _selectedIngredientId,
                      decoration: const InputDecoration(
                        labelText: 'Select ingredient',
                        border: OutlineInputBorder(),
                      ),
                      items: _ingredients
                          .map(
                            (ing) => DropdownMenuItem<String>(
                              value: ing['id'].toString(),
                              child: Text(
                                '${ing['ingredient_name']} (${(ing['unit'] ?? '').toString()})',
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (value) =>
                          setState(() => _selectedIngredientId = value),
                      validator: _validateIngredient,
                    ),
                    const SizedBox(height: 12),

                    // Quantity
                    TextFormField(
                      controller: _qtyCtrl,
                      decoration: InputDecoration(
                        labelText: 'Quantity required',
                        suffixText: () {
                          final id = _selectedIngredientId;
                          final ing = _ingredients
                              .where((e) => e['id'].toString() == id)
                              .cast<Map<String, dynamic>?>()
                              .firstWhere((e) => true, orElse: () => null);
                          return (ing?['unit'] ?? '')?.toString();
                        }(),
                        border: const OutlineInputBorder(),
                        helperText: 'Use . or , for decimals',
                      ),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                          RegExp(r'^\d*[,.]?\d{0,3}$'),
                        ),
                      ],
                      validator: _validateQuantity,
                    ),

                    const SizedBox(height: 12),

                    Row(
                      children: [
                        ElevatedButton.icon(
                          onPressed: _saving
                              ? null
                              : _addOrUpdateDishIngredient,
                          icon: _saving
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.add),
                          label: Text(
                            _editingIndex == null
                                ? 'Add Ingredient to Dish'
                                : 'Update Ingredient',
                          ),
                        ),
                        const SizedBox(width: 12),
                        if (_editingIndex != null)
                          TextButton(
                            onPressed: _exitEditMode,
                            child: const Text('Cancel edit'),
                          ),
                      ],
                    ),

                    const SizedBox(height: 16),

                    // Current items
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Ingredients for Selected Dish',
                        style: Theme.of(context).textTheme.titleMedium,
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
                                  title: Text(it['name'].toString()),
                                  subtitle: Text(
                                    'Qty: ${it['qty']} ${it['unit']}',
                                  ),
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
                                        onPressed: () => _deleteIngredient(
                                          it['ingredient_id'].toString(),
                                        ),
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
