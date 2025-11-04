// ================================
// 📄 add_dish.dart
// Recipe Builder (Supabase): assign ingredients to a dish
// - NEW: optional initialDishId to preselect when navigated from Dishes page
// - NEW: quick search pickers for Dish and Ingredient (bottom sheet)
// - Toned-down validation (no red boxes until you press Save)
// ================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AddDishIngredientPage extends StatefulWidget {
  const AddDishIngredientPage({Key? key, this.initialDishId}) : super(key: key);

  /// If provided, page will open with this dish selected.
  final String? initialDishId;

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
          .select('id, ingredient_name')
          .order('ingredient_name', ascending: true);

      final dishesResp = await _client
          .from('dishes_new')
          .select('id, name, total_servings')
          .order('name', ascending: true);

      setState(() {
        _ingredients = List<Map<String, dynamic>>.from(ingredientsResp);
        _dishes = List<Map<String, dynamic>>.from(dishesResp);

        // If navigated with a dish id, preselect it.
        if (widget.initialDishId != null) {
          _useExistingDish = true;
          _selectedDishId = widget.initialDishId;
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
          .select('id, name, total_servings')
          .order('name');
      setState(() {
        _dishes = List<Map<String, dynamic>>.from(dishesResp);
        _selectedDishId = dishId;
        _useExistingDish = true;
      });
    } catch (_) {
      // ignore
    }
  }

  // ---------------- Quick search pickers ----------------

  Future<String?> _openSearchPicker({
    required String title,
    required List<Map<String, dynamic>> source,
    required String labelField,
    required String valueField,
  }) async {
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final ctrl = TextEditingController();
        List<Map<String, dynamic>> filtered = List.of(source);
        return StatefulBuilder(
          builder: (ctx, setSt) {
            void apply(String q) {
              final qq = q.trim().toLowerCase();
              setSt(() {
                filtered = source.where((m) {
                  final s = (m[labelField] ?? '').toString().toLowerCase();
                  return s.contains(qq);
                }).toList();
              });
            }

            return SafeArea(
              child: Padding(
                padding: EdgeInsets.only(
                  left: 16,
                  right: 16,
                  top: 12,
                  bottom: MediaQuery.of(ctx).viewInsets.bottom + 12,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title, style: Theme.of(ctx).textTheme.titleMedium),
                    const SizedBox(height: 8),
                    TextField(
                      controller: ctrl,
                      autofocus: true,
                      decoration: const InputDecoration(
                        hintText: 'Type to search…',
                        prefixIcon: Icon(Icons.search),
                        border: OutlineInputBorder(),
                      ),
                      onChanged: apply,
                    ),
                    const SizedBox(height: 12),
                    Flexible(
                      child: filtered.isEmpty
                          ? const Padding(
                              padding: EdgeInsets.all(12),
                              child: Text('No matches'),
                            )
                          : ListView.builder(
                              shrinkWrap: true,
                              itemCount: filtered.length,
                              itemBuilder: (_, i) {
                                final item = filtered[i];
                                return ListTile(
                                  title: Text(
                                    (item[labelField] ?? '').toString(),
                                  ),
                                  onTap: () => Navigator.of(
                                    ctx,
                                  ).pop(item[valueField].toString()),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  // ---------------- Validators ----------------

  String? _validateDishName(String? v) {
    if (_useExistingDish) return null;
    final t = (v ?? '').trim();
    if (t.isEmpty) return 'Enter dish name';
    if (t.length < 2) return 'Name too short';
    return null;
  }

  String? _validateServings(String? v) {
    if (_useExistingDish) return null;
    final n = int.tryParse((v ?? '').trim());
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
        final name = _dishNameController.text.trim();
        final totalServings = int.parse(_totalServingsController.text.trim());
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
      setState(() => _selectedIngredientId = null);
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
                // Don’t show red boxes until user presses Save
                autovalidateMode: AutovalidateMode.disabled,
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
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              value: _selectedDishId,
                              decoration: const InputDecoration(
                                labelText: 'Select dish',
                                border: OutlineInputBorder(),
                              ),
                              items: _dishes
                                  .map(
                                    (dish) => DropdownMenuItem<String>(
                                      value: dish['id'] as String,
                                      child: Text(
                                        '${dish['name']}'
                                        '${dish['total_servings'] != null ? ' (${dish['total_servings']} servings)' : ''}',
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (value) =>
                                  setState(() => _selectedDishId = value),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            tooltip: 'Search',
                            icon: const Icon(Icons.search),
                            onPressed: () async {
                              final picked = await _openSearchPicker(
                                title: 'Search dishes',
                                source: _dishes,
                                labelField: 'name',
                                valueField: 'id',
                              );
                              if (picked != null) {
                                setState(() => _selectedDishId = picked);
                              }
                            },
                          ),
                        ],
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
                          labelText: 'Default servings',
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

                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: _selectedIngredientId,
                            decoration: const InputDecoration(
                              labelText: 'Select ingredient',
                              border: OutlineInputBorder(),
                            ),
                            items: _ingredients
                                .map(
                                  (ingredient) => DropdownMenuItem<String>(
                                    value: ingredient['id'] as String,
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
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: 'Search',
                          icon: const Icon(Icons.search),
                          onPressed: () async {
                            final picked = await _openSearchPicker(
                              title: 'Search ingredients',
                              source: _ingredients,
                              labelField: 'ingredient_name',
                              valueField: 'id',
                            );
                            if (picked != null) {
                              setState(() => _selectedIngredientId = picked);
                            }
                          },
                        ),
                      ],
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
                          _saving ? 'Saving…' : 'Save Ingredient to Dish',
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
