// Recipe Builder (Supabase):
// - Search pickers for Dish & Ingredient
// - Edit dish meta: meal_types (chips) + cuisine_tags (comma field)
// - Ingredient add/update stays as before

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AddDishIngredientPage extends StatefulWidget {
  const AddDishIngredientPage({Key? key, this.initialDishId}) : super(key: key);
  final String? initialDishId;
  @override
  State<AddDishIngredientPage> createState() => _AddDishIngredientPageState();
}

class _AddDishIngredientPageState extends State<AddDishIngredientPage> {
  final _formKey = GlobalKey<FormState>();
  final _client = Supabase.instance.client;

  final _dishNameController = TextEditingController();
  final _totalServingsController = TextEditingController();
  final _quantityController = TextEditingController();
  final _cuisineCtrl = TextEditingController();

  List<Map<String, dynamic>> _ingredients = [];
  List<Map<String, dynamic>> _dishes = [];
  String? _selectedIngredientId;
  String? _selectedDishId;

  static const List<String> _mealOptions = [
    'breakfast',
    'lunch',
    'dinner',
    'snack',
  ];
  final Set<String> _selectedMealTypes = <String>{};

  bool _useExistingDish = true;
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
    _cuisineCtrl.dispose();
    super.dispose();
  }

  List<String> _parseTags(String raw) => raw
      .split(RegExp(r'[,\n]'))
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toSet()
      .toList();

  Future<void> _loadLookups() async {
    setState(() => _loadingLookups = true);
    try {
      final ingredientsResp = await _client
          .from('ingredients_uuid')
          .select('id, ingredient_name')
          .order('ingredient_name', ascending: true);

      final dishesResp = await _client
          .from('dishes_new')
          .select('id, name, total_servings, meal_types, cuisine_tags')
          .order('name', ascending: true);

      _ingredients = List<Map<String, dynamic>>.from(ingredientsResp);
      _dishes = List<Map<String, dynamic>>.from(dishesResp);

      if (widget.initialDishId != null) {
        _useExistingDish = true;
        _selectedDishId = widget.initialDishId;
        _syncDishMetaFromSelection();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Failed to load lists: $e')));
      }
    } finally {
      if (mounted) setState(() => _loadingLookups = false);
    }
  }

  void _syncDishMetaFromSelection() {
    _selectedMealTypes.clear();
    _cuisineCtrl.clear();
    if (_selectedDishId == null) {
      setState(() {});
      return;
    }

    final d = _dishes.firstWhere(
      (x) => x['id'] == _selectedDishId,
      orElse: () => {},
    );
    if (d is Map) {
      final m = (d['meal_types'] is List)
          ? List.from(d['meal_types'])
          : const [];
      for (final v in m) {
        if (v is String && v.isNotEmpty)
          _selectedMealTypes.add(v.toLowerCase());
      }
      final c = (d['cuisine_tags'] is List)
          ? List.from(d['cuisine_tags'])
          : const [];
      final tags = c
          .whereType<String>()
          .where((s) => s.trim().isNotEmpty)
          .toList();
      if (tags.isNotEmpty) _cuisineCtrl.text = tags.join(', ');
    }
    setState(() {});
  }

  Future<void> _refreshDishesAndSelect(String dishId) async {
    try {
      final dishesResp = await _client
          .from('dishes_new')
          .select('id, name, total_servings, meal_types, cuisine_tags')
          .order('name', ascending: true);
      setState(() {
        _dishes = List<Map<String, dynamic>>.from(dishesResp);
        _selectedDishId = dishId;
      });
      _syncDishMetaFromSelection();
    } catch (_) {}
  }

  Future<String?> _openSearchPicker({
    required String title,
    required List<Map<String, dynamic>> source,
    required String labelField,
    required String valueField,
  }) {
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final searchCtrl = TextEditingController();
        List<Map<String, dynamic>> filtered = List.of(source);
        void apply(String q) {
          final qq = q.trim().toLowerCase();
          filtered = source.where((m) {
            final s = (m[labelField] ?? '').toString().toLowerCase();
            return s.contains(qq);
          }).toList();
        }

        return SafeArea(
          child: StatefulBuilder(
            builder: (ctx, setSt) {
              return Padding(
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
                      controller: searchCtrl,
                      autofocus: true,
                      decoration: const InputDecoration(
                        hintText: 'Type to search…',
                        prefixIcon: Icon(Icons.search),
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (v) => setSt(() => apply(v)),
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
              );
            },
          ),
        );
      },
    );
  }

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

  Future<void> _saveDishMeta() async {
    if (_selectedDishId == null) return;
    final mealTypes = _selectedMealTypes.map((e) => e.toLowerCase()).toList();
    final cuisines = _parseTags(_cuisineCtrl.text);
    try {
      await _client
          .from('dishes_new')
          .update({'meal_types': mealTypes, 'cuisine_tags': cuisines})
          .eq('id', _selectedDishId!);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Dish meta saved')));
      await _refreshDishesAndSelect(_selectedDishId!);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Save failed: $e')));
    }
  }

  Future<void> _addOrUpdateDishIngredient() async {
    if (_saving) return;
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please fix the highlighted fields')),
      );
      return;
    }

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
        final mealTypes = _selectedMealTypes
            .map((e) => e.toLowerCase())
            .toList();
        final cuisines = _parseTags(_cuisineCtrl.text);

        final existing = await _client
            .from('dishes_new')
            .select('id')
            .eq('name', name);
        if (existing is List && existing.isNotEmpty) {
          dishId = (existing.first)['id'] as String;
        } else {
          final inserted = await _client
              .from('dishes_new')
              .insert({
                'name': name,
                'total_servings': totalServings,
                'meal_types': mealTypes,
                'cuisine_tags': cuisines,
              })
              .select('id')
              .single();
          dishId = inserted['id'] as String;
          await _refreshDishesAndSelect(dishId);
        }
      }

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
                autovalidateMode: AutovalidateMode.disabled,
                child: ListView(
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('Use existing dish'),
                          selected: _useExistingDish,
                          onSelected: (_) {
                            setState(() => _useExistingDish = true);
                            _syncDishMetaFromSelection();
                          },
                        ),
                        ChoiceChip(
                          label: const Text('Create new dish'),
                          selected: !_useExistingDish,
                          onSelected: (_) =>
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
                                    (d) => DropdownMenuItem<String>(
                                      value: d['id'] as String,
                                      child: Text(
                                        '${d['name']}'
                                        '${d['total_servings'] != null ? ' (${d['total_servings']} servings)' : ''}',
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (v) {
                                setState(() => _selectedDishId = v);
                                _syncDishMetaFromSelection();
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            tooltip: 'Search dishes',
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
                                _syncDishMetaFromSelection();
                              }
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      if (_selectedDishId != null) ...[
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Meal type(s)',
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: -8,
                          children: _mealOptions.map((t) {
                            final sel = _selectedMealTypes.contains(t);
                            return FilterChip(
                              selected: sel,
                              label: Text(t[0].toUpperCase() + t.substring(1)),
                              onSelected: (v) {
                                setState(() {
                                  if (v)
                                    _selectedMealTypes.add(t);
                                  else
                                    _selectedMealTypes.remove(t);
                                });
                              },
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _cuisineCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Cuisine tags (comma separated)',
                            hintText: 'e.g. continental, pakistani, fast food',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: ElevatedButton.icon(
                            onPressed: _saveDishMeta,
                            icon: const Icon(Icons.save),
                            label: const Text('Save dish meta'),
                          ),
                        ),
                      ],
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
                      const SizedBox(height: 12),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Meal type(s)',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: -8,
                        children: _mealOptions.map((t) {
                          final sel = _selectedMealTypes.contains(t);
                          return FilterChip(
                            selected: sel,
                            label: Text(t[0].toUpperCase() + t.substring(1)),
                            onSelected: (v) {
                              setState(() {
                                if (v)
                                  _selectedMealTypes.add(t);
                                else
                                  _selectedMealTypes.remove(t);
                              });
                            },
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _cuisineCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Cuisine tags (comma separated)',
                          border: OutlineInputBorder(),
                        ),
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
                                  (ing) => DropdownMenuItem<String>(
                                    value: ing['id'] as String,
                                    child: Text(
                                      ing['ingredient_name'] as String,
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) =>
                                setState(() => _selectedIngredientId = v),
                            validator: _validateIngredient,
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: 'Search ingredients',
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
                        helperText: 'Use . or , for decimals',
                        border: OutlineInputBorder(),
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
