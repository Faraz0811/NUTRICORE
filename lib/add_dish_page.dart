import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// Your Recipe Builder screen lives in add_dish.dart
import 'add_dish.dart' show AddDishIngredientPage;

class AddDishPage extends StatefulWidget {
  const AddDishPage({Key? key, this.dishId}) : super(key: key);
  final String? dishId; // null = create, non-null = edit

  @override
  State<AddDishPage> createState() => _AddDishPageState();
}

class _AddDishPageState extends State<AddDishPage> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _servingsCtrl = TextEditingController(text: '1');
  final _customCuisineCtrl = TextEditingController();

  final _client = Supabase.instance.client;

  bool _loading = false;
  bool _saving = false;
  String? _nameErr;

  // Tag state
  static const List<String> _mealOptions = [
    'Breakfast',
    'Lunch',
    'Dinner',
    'Snack',
  ];
  static const List<String> _cuisineSuggestions = [
    'Continental',
    'Italian',
    'Chinese',
    'Thai',
    'Mexican',
    'Middle Eastern',
    'Indian',
    'Pakistani',
    'BBQ',
    'Vegan',
    'Dessert',
    'Beverage',
  ];
  final Set<String> _mealTypes = {};
  final Set<String> _cuisines = {};

  // Ingredient preview (read‑only)
  List<Map<String, dynamic>> _ingredientsPreview = [];

  @override
  void initState() {
    super.initState();
    if (widget.dishId != null) _loadDish();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _servingsCtrl.dispose();
    _customCuisineCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadDish() async {
    setState(() => _loading = true);
    try {
      final row = await _client
          .from('dishes_new')
          .select('id, name, total_servings, meal_types, cuisine_tags')
          .eq('id', widget.dishId)
          .single();

      _nameCtrl.text = (row['name'] ?? '').toString();
      _servingsCtrl.text = (row['total_servings'] ?? 1).toString();

      _mealTypes
        ..clear()
        ..addAll(List<String>.from(row['meal_types'] ?? const []));

      _cuisines
        ..clear()
        ..addAll(List<String>.from(row['cuisine_tags'] ?? const []));

      await _loadIngredientsPreview();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Failed to load dish: $e')));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadIngredientsPreview() async {
    if (widget.dishId == null) return;
    final rec = await _client
        .from('dishes_recipe')
        .select(
          'ingredient_id, quantity_required, ingredients_uuid(ingredient_name, unit)',
        )
        .eq('dish_id', widget.dishId);

    final items = List<Map<String, dynamic>>.from(rec);
    setState(() => _ingredientsPreview = items);
  }

  void _toggleMeal(String m) {
    setState(() {
      if (_mealTypes.contains(m)) {
        _mealTypes.remove(m);
      } else {
        _mealTypes.add(m);
      }
    });
  }

  void _toggleCuisine(String c) {
    setState(() {
      if (_cuisines.contains(c)) {
        _cuisines.remove(c);
      } else {
        _cuisines.add(c);
      }
    });
  }

  Future<void> _checkDuplicateName() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _nameErr = 'Dish name is required');
      return;
    }

    // Duplicate check only for CREATE to keep things simple/stable with v1 client
    if (widget.dishId == null) {
      final existing = await _client
          .from('dishes_new')
          .select('id')
          .eq('name', name);
      setState(() {
        _nameErr = (existing is List && existing.isNotEmpty)
            ? 'A dish with this name already exists'
            : null;
      });
    } else {
      setState(() => _nameErr = null);
    }
  }

  void _bumpServings(int delta) {
    final cur = int.tryParse(_servingsCtrl.text.trim()) ?? 1;
    final next = (cur + delta).clamp(1, 9999);
    setState(() => _servingsCtrl.text = next.toString());
  }

  Future<void> _save() async {
    if (_saving) return;
    if (!_formKey.currentState!.validate()) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please fix the highlighted fields')),
      );
      return;
    }

    final name = _nameCtrl.text.trim();
    final servings = int.parse(_servingsCtrl.text.trim());

    setState(() => _saving = true);
    try {
      if (widget.dishId == null) {
        // CREATE
        final inserted = await _client
            .from('dishes_new')
            .insert({
              'name': name,
              'total_servings': servings,
              'meal_types': _mealTypes.toList(),
              'cuisine_tags': _cuisines.toList(),
            })
            .select('id')
            .single();

        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Created "$name"')));
        Navigator.pop(context, inserted['id'] as String);
      } else {
        // UPDATE
        await _client
            .from('dishes_new')
            .update({
              'name': name,
              'total_servings': servings,
              'meal_types': _mealTypes.toList(),
              'cuisine_tags': _cuisines.toList(),
            })
            .eq('id', widget.dishId);

        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Details saved')));
      }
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
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.dishId == null ? 'Add Dish' : 'Edit Dish'),
      ),
      floatingActionButton: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FloatingActionButton.extended(
              heroTag: 'save-dish',
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save),
              label: Text(_saving ? 'Saving…' : 'Save'),
            ),
            const SizedBox(height: 12),
            FloatingActionButton.extended(
              heroTag: 'manage-ingredients',
              onPressed: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const AddDishIngredientPage(),
                  ),
                );
                // If ingredients changed, reflect in preview after returning
                await _loadIngredientsPreview();
              },
              icon: const Icon(Icons.assignment),
              label: const Text('Manage ingredients'),
            ),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Padding(
              padding: const EdgeInsets.all(16),
              child: Form(
                key: _formKey,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                child: ListView(
                  children: [
                    TextFormField(
                      controller: _nameCtrl,
                      decoration: InputDecoration(
                        labelText: 'Dish name',
                        border: const OutlineInputBorder(),
                        errorText: _nameErr,
                        suffixIcon: IconButton(
                          tooltip: 'Check name',
                          icon: const Icon(Icons.search),
                          onPressed: _checkDuplicateName,
                        ),
                      ),
                      validator: (v) {
                        final t = (v ?? '').trim();
                        if (t.isEmpty) return 'Dish name is required';
                        if (t.length < 2) return 'Name is too short';
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _servingsCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Default servings',
                              border: OutlineInputBorder(),
                            ),
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            validator: (v) {
                              final n = int.tryParse((v ?? '').trim());
                              if (n == null || n <= 0)
                                return 'Enter a positive number';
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
                      ],
                    ),
                    const SizedBox(height: 20),

                    Text('Meal types', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _mealOptions.map((m) {
                        final sel = _mealTypes.contains(m);
                        return FilterChip(
                          label: Text(m),
                          selected: sel,
                          onSelected: (_) => _toggleMeal(m),
                        );
                      }).toList(),
                    ),

                    const SizedBox(height: 20),
                    Text('Cuisine tags', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ..._cuisineSuggestions.map(
                          (c) => FilterChip(
                            label: Text(c),
                            selected: _cuisines.contains(c),
                            onSelected: (_) => _toggleCuisine(c),
                          ),
                        ),
                        if (_cuisines.isNotEmpty) ...[const SizedBox(width: 8)],
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _customCuisineCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Add a custom cuisine',
                              border: OutlineInputBorder(),
                            ),
                            onSubmitted: (_) {
                              final t = _customCuisineCtrl.text.trim();
                              if (t.isEmpty) return;
                              _toggleCuisine(t);
                              _customCuisineCtrl.clear();
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: 'Add',
                          icon: const Icon(Icons.add),
                          onPressed: () {
                            final t = _customCuisineCtrl.text.trim();
                            if (t.isEmpty) return;
                            _toggleCuisine(t);
                            _customCuisineCtrl.clear();
                          },
                        ),
                      ],
                    ),

                    const SizedBox(height: 24),
                    Text(
                      'Current ingredients',
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    if (widget.dishId == null)
                      const Text(
                        'Create and save the dish first, then add ingredients.',
                      )
                    else if (_ingredientsPreview.isEmpty)
                      const Text('No ingredients yet.')
                    else
                      Column(
                        children: _ingredientsPreview.map((it) {
                          final ing =
                              (it['ingredients_uuid'] ?? {})
                                  as Map<String, dynamic>;
                          final name = (ing['ingredient_name'] ?? '')
                              .toString();
                          final unit = (ing['unit'] ?? '').toString();
                          final qty = (it['quantity_required'] ?? '')
                              .toString();
                          final trailing = unit.isEmpty ? qty : '$qty $unit';
                          return ListTile(
                            dense: true,
                            title: Text(name),
                            trailing: Text(trailing),
                          );
                        }).toList(),
                      ),

                    const SizedBox(height: 100), // space above FAB column
                  ],
                ),
              ),
            ),
    );
  }
}
