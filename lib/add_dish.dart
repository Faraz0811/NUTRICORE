// ================================
// 📄 add_dish.dart  (Recipe Builder - Supabase)
// Now accepts initialDishId so Dishes ➜ Recipe Builder preselects a dish
// ================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AddDishIngredientPage extends StatefulWidget {
  /// If provided, this dish is preselected when the page opens.
  final String? initialDishId;

  const AddDishIngredientPage({Key? key, this.initialDishId}) : super(key: key);

  @override
  State<AddDishIngredientPage> createState() => _AddDishIngredientPageState();
}

class _AddDishIngredientPageState extends State<AddDishIngredientPage> {
  final _formKey = GlobalKey<FormState>();

  final _dishNameController = TextEditingController();
  final _totalServingsController = TextEditingController();
  final _quantityController = TextEditingController();

  final _client = Supabase.instance.client;

  // Lookups
  List<Map<String, dynamic>> _ingredients = [];
  List<Map<String, dynamic>> _dishes = [];

  // Selections
  String? _selectedIngredientId;
  String? _selectedDishId;

  // UI state
  bool _useExistingDish = true; // toggle existing vs new dish
  bool _loadingLookups = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _loadLookups();
  }

  @override
  void dispose() {
    _dishNameController.dispose();
    _totalServingsController.dispose();
    _quantityController.dispose();
    super.dispose();
  }

  // ---------------- Lookups ----------------

  Future<void> _loadLookups() async {
    setState(() => _loadingLookups = true);
    try {
      final ingredientsResp = await _client
          .from('ingredients_uuid')
          .select('id, ingredient_name');

      final dishesResp = await _client
          .from('dishes_new')
          .select('id, name, total_servings');

      setState(() {
        _ingredients = List<Map<String, dynamic>>.from(ingredientsResp);
        _dishes = List<Map<String, dynamic>>.from(dishesResp);

        // ✅ Preselect a dish when navigated from Dishes list
        if (widget.initialDishId != null &&
            _dishes.any((d) => d['id'].toString() == widget.initialDishId)) {
          _selectedDishId = widget.initialDishId;
          _useExistingDish = true;
        }
      });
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

  Future<void> _refreshDishesAndSelect(String dishId) async {
    try {
      final dishesResp = await _client
          .from('dishes_new')
          .select('id, name, total_servings');
      setState(() {
        _dishes = List<Map<String, dynamic>>.from(dishesResp);
        _selectedDishId = dishId;
        _useExistingDish = true; // switch UI to "existing" after creation
      });
    } catch (_) {
      // ignore; will still work, just won’t refresh label immediately
    }
  }

  // ---------------- Helpers ----------------

  String? _validateDishName(String? v) {
    if (_useExistingDish) return null; // not required in existing mode
    final t = (v ?? '').trim();
    if (t.isEmpty) return 'Enter dish name';
    if (t.length < 2) return 'Name too short';
    return null;
  }

  String? _validateServings(String? v) {
    if (_useExistingDish) return null; // not required in existing mode
    final t = (v ?? '').trim();
    if (t.isEmpty) return 'Enter servings';
    final n = int.tryParse(t);
    if (n == null || n <= 0) return 'Enter a positive number';
    return null;
  }

  String? _validateIngredient(String? v) {
    if (v == null) return 'Select an ingredient';
    return null;
  }

  String? _validateQuantity(String? v) {
    final t = (v ?? '').trim();
    if (t.isEmpty) return 'Enter quantity';
    final parsed = double.tryParse(t.replaceAll(',', '.'));
    if (parsed == null || parsed <= 0) return 'Enter a valid number';
    return null;
  }

  // ---------------- Save/Add logic ----------------

  Future<void> _addOrUpdateDishIngredient() async {
    if (_saving) return;
    FocusScope.of(context).unfocus();

    // Validate visible inputs
    final ok = _formKey.currentState?.validate() ?? false;
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please fix the highlighted fields')),
      );
      return;
    }

    // Ingredient & quantity are always required
    final ingredientId = _selectedIngredientId;
    if (ingredientId == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Select an ingredient')));
      return;
    }
    final qty = double.parse(
      _quantityController.text.trim().replaceAll(',', '.'),
    );

    setState(() => _saving = true);
    try {
      // 1) Resolve dish id
      String dishId;
      if (_useExistingDish) {
        final d = _selectedDishId;
        if (d == null) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('Please select a dish')));
          return;
        }
        dishId = d;
      } else {
        // Create (or reuse if the same name already exists)
        final name = _dishNameController.text.trim();
        final totalServings = int.parse(_totalServingsController.text.trim());

        // Try exact match; if you need case-insensitive, add an ILIKE here.
        final existing = await _client
            .from('dishes_new')
            .select('id')
            .eq('name', name);

        if (existing is List && existing.isNotEmpty) {
          dishId = (existing.first)['id'] as String;
        } else {
          final inserted = await _client
              .from('dishes_new')
              .insert({'name': name, 'total_servings': totalServings})
              .select('id')
              .single();
          dishId = inserted['id'] as String;

          // Refresh list & select the newly created dish for subsequent adds
          await _refreshDishesAndSelect(dishId);
        }
      }

      // 2) Upsert ingredient into dishes_recipe
      final existingIngredient = await _client
          .from('dishes_recipe')
          .select('dish_id, ingredient_id')
          .eq('dish_id', dishId)
          .eq('ingredient_id', ingredientId);

      if (existingIngredient is List && existingIngredient.isNotEmpty) {
        // Update quantity
        await _client
            .from('dishes_recipe')
            .update({'quantity_required': qty})
            .eq('dish_id', dishId)
            .eq('ingredient_id', ingredientId);

        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('Quantity updated')));
        }
      } else {
        // Insert new row
        await _client.from('dishes_recipe').insert({
          'dish_id': dishId,
          'ingredient_id': ingredientId,
          'quantity_required': qty,
        });
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('Ingredient added')));
        }
      }

      // 3) Quick cleanup: keep the dish, clear ingredient & qty only
      setState(() {
        _selectedIngredientId = null;
      });
      _quantityController.clear();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Save failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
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
                child: ListView(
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
                        onChanged: (value) =>
                            setState(() => _selectedDishId = value),
                        validator: (v) {
                          if (!_useExistingDish && v == null) {
                            return 'Select a dish';
                          }
                          return null;
                        },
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

                    const SizedBox(height: 16),

                    DropdownButtonFormField<String>(
                      value: _selectedIngredientId,
                      decoration: const InputDecoration(
                        labelText: 'Select ingredient',
                        border: OutlineInputBorder(),
                      ),
                      items: _ingredients
                          .map(
                            (ingredient) => DropdownMenuItem<String>(
                              value: ingredient['id'].toString(),
                              child: Text(
                                ingredient['ingredient_name'] as String,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (value) =>
                          setState(() => _selectedIngredientId = value),
                      validator: _validateIngredient,
                    ),
                    const SizedBox(height: 12),

                    TextFormField(
                      controller: _quantityController,
                      decoration: const InputDecoration(
                        labelText: 'Quantity required',
                        border: OutlineInputBorder(),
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
                    const SizedBox(height: 20),

                    SizedBox(
                      height: 48,
                      child: ElevatedButton.icon(
                        onPressed: _saving ? null : _addOrUpdateDishIngredient,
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
                          _saving ? 'Saving...' : 'Save Ingredient to Dish',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}
