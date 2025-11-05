import 'dart:math';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _DishRow {
  final String id;
  final String name;
  final int servings;
  _DishRow(this.id, this.name, this.servings);
}

class _IngRow {
  final String id;
  final String name;
  final double? qty;
  _IngRow({required this.id, required this.name, this.qty});
}

class _CatalogIng {
  final String id;
  final String name;
  _CatalogIng(this.id, this.name);
}

class RecipeBuilderPage extends StatefulWidget {
  final String? initialDishId; // pre-select when coming from Dishes page
  const RecipeBuilderPage({Key? key, this.initialDishId}) : super(key: key);

  @override
  State<RecipeBuilderPage> createState() => _RecipeBuilderPageState();
}

class _RecipeBuilderPageState extends State<RecipeBuilderPage> {
  final _client = Supabase.instance.client;

  // dishes picker
  final _dishSearchCtrl = TextEditingController();
  List<_DishRow> _dishes = [];
  _DishRow? _selectedDish;
  bool _loadingDishes = true;
  String? _loadError;

  // tags
  final List<String> _mealOptions = const [
    'breakfast',
    'lunch',
    'dinner',
    'snack',
  ];
  List<String> _selectedMeals = [];
  List<String> _cuisines = [];
  final _cuisineCtrl = TextEditingController();

  // current ingredients for dish
  List<_IngRow> _dishIngs = [];

  // add ingredient controls
  List<_CatalogIng> _catalog = [];
  final _ingSearchCtrl = TextEditingController();
  _CatalogIng? _pickedIng;
  final _qtyCtrl = TextEditingController();

  bool _savingTags = false;
  bool _upsertingIng = false;

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  @override
  void dispose() {
    _dishSearchCtrl.dispose();
    _cuisineCtrl.dispose();
    _ingSearchCtrl.dispose();
    _qtyCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    setState(() {
      _loadingDishes = true;
      _loadError = null;
    });

    try {
      // dishes
      final rows = await _client
          .from('dishes_new')
          .select('id, name, total_servings')
          .order('name');
      _dishes = List<Map<String, dynamic>>.from(rows)
          .map(
            (r) => _DishRow(
              r['id'] as String,
              (r['name'] as String?)?.trim() ?? '—',
              (r['total_servings'] as num?)?.toInt() ?? 1,
            ),
          )
          .toList();

      // ingredient catalog (for the add section); fetch once
      final ingRows = await _client
          .from('ingredients_uuid')
          .select('id, ingredient_name')
          .order('ingredient_name');
      _catalog = List<Map<String, dynamic>>.from(ingRows)
          .map(
            (r) => _CatalogIng(
              r['id'] as String,
              (r['ingredient_name'] as String?)?.trim() ?? '—',
            ),
          )
          .toList();

      // preselect if provided
      if (widget.initialDishId != null) {
        final hit = _dishes.firstWhere(
          (d) => d.id == widget.initialDishId,
          orElse: () => _dishes.isEmpty
              ? _DishRow('', '', 1)
              : _dishes.first, // harmless fallback
        );
        if (hit.id.isNotEmpty) {
          _setSelectedDish(hit);
        }
      }
      setState(() => _loadingDishes = false);
    } catch (e) {
      setState(() {
        _loadError = e.toString();
        _loadingDishes = false;
      });
    }
  }

  String _dishLabel(_DishRow d) => '${d.name} (${max(d.servings, 1)} servings)';

  Future<void> _setSelectedDish(_DishRow d) async {
    _selectedDish = d;
    _dishSearchCtrl.text = _dishLabel(d);
    await _hydrateDishData(d.id);
    if (mounted) setState(() {});
  }

  Future<void> _hydrateDishData(String dishId) async {
    // tags
    final tagRow = await _client
        .from('dishes_new')
        .select('meal_types, cuisine_tags')
        .filter('id', 'eq', dishId)
        .maybeSingle();

    final mt = (tagRow?['meal_types'] as List?) ?? const [];
    final ct = (tagRow?['cuisine_tags'] as List?) ?? const [];
    _selectedMeals = mt
        .whereType<String>()
        .map((s) => s.trim().toLowerCase())
        .toList();
    _cuisines = ct.whereType<String>().map((s) => s.trim()).toList();

    // current ingredients
    final rec = await _client
        .from('dishes_recipe')
        .select('ingredient_id, quantity')
        .filter('dish_id', 'eq', dishId);

    final ids = List<Map<String, dynamic>>.from(
      rec,
    ).map((e) => e['ingredient_id'] as String?).whereType<String>().toList();

    Map<String, String> names = {};
    if (ids.isNotEmpty) {
      final ingRows = await _client
          .from('ingredients_uuid')
          .select('id, ingredient_name')
          .in_('id', ids);
      for (final r in List<Map<String, dynamic>>.from(ingRows)) {
        names[r['id'] as String] =
            (r['ingredient_name'] as String?)?.trim() ?? '';
      }
    }

    _dishIngs = List<Map<String, dynamic>>.from(rec)
        .map((r) {
          final id = r['ingredient_id'] as String? ?? '';
          final qty = (r['quantity'] as num?)?.toDouble();
          return _IngRow(id: id, name: names[id] ?? '', qty: qty);
        })
        .where((x) => x.name.isNotEmpty)
        .toList();
  }

  Future<void> _saveTags() async {
    if (_selectedDish == null) return;
    setState(() => _savingTags = true);
    try {
      final meals = _selectedMeals.map((s) => s.trim().toLowerCase()).toList();
      final cuisines = _cuisines
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();

      await _client
          .from('dishes_new')
          .update({'meal_types': meals, 'cuisine_tags': cuisines})
          .filter('id', 'eq', _selectedDish!.id);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Saved meal types & cuisine tags')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Save failed: $e')));
    } finally {
      if (mounted) setState(() => _savingTags = false);
    }
  }

  Future<void> _addOrUpdateIngredient() async {
    if (_selectedDish == null || _pickedIng == null) return;
    final qty = double.tryParse(_qtyCtrl.text.replaceAll(',', '.'));
    if (qty == null || qty <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid quantity > 0')),
      );
      return;
    }

    setState(() => _upsertingIng = true);
    try {
      // upsert by composite key dish_id + ingredient_id
      await _client.from('dishes_recipe').upsert([
        {
          'dish_id': _selectedDish!.id,
          'ingredient_id': _pickedIng!.id,
          'quantity': qty,
        },
      ], onConflict: 'dish_id,ingredient_id');

      await _hydrateDishData(_selectedDish!.id);
      if (!mounted) return;
      _pickedIng = null;
      _ingSearchCtrl.clear();
      _qtyCtrl.clear();
      setState(() {});
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Ingredient saved to dish')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Save ingredient failed: $e')));
    } finally {
      if (mounted) setState(() => _upsertingIng = false);
    }
  }

  Future<void> _removeIngredient(_IngRow row) async {
    if (_selectedDish == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Remove ingredient?'),
        content: Text('Remove "${row.name}" from "${_selectedDish!.name}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    try {
      await _client
          .from('dishes_recipe')
          .delete()
          .filter('dish_id', 'eq', _selectedDish!.id)
          .filter('ingredient_id', 'eq', row.id);

      await _hydrateDishData(_selectedDish!.id);
      if (mounted) setState(() {});
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Delete failed: $e')));
    }
  }

  Iterable<_DishRow> _dishSuggestions(String q) {
    final s = q.trim().toLowerCase();
    if (s.isEmpty) return _dishes;
    return _dishes.where((d) => d.name.toLowerCase().contains(s));
  }

  Iterable<_CatalogIng> _ingSuggestions(String q) {
    final s = q.trim().toLowerCase();
    if (s.isEmpty) return _catalog.take(50);
    return _catalog.where((i) => i.name.toLowerCase().contains(s)).take(50);
  }

  String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Recipe Builder')),
      body: _loadingDishes
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Failed to load.\n$_loadError',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    ElevatedButton.icon(
                      onPressed: _loadAll,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // Dish picker (type-ahead)
                Text('Select dish', style: theme.textTheme.titleMedium),
                const SizedBox(height: 8),
                Autocomplete<_DishRow>(
                  displayStringForOption: (d) => _dishLabel(d),
                  initialValue: _selectedDish == null
                      ? const TextEditingValue()
                      : TextEditingValue(text: _dishLabel(_selectedDish!)),
                  optionsBuilder: (t) => _dishSuggestions(t.text),
                  fieldViewBuilder: (ctx, ctrl, focus, onFieldSubmitted) {
                    // keep the controller synced so preselect stays visible
                    _dishSearchCtrl.value = ctrl.value;
                    return TextField(
                      controller: ctrl,
                      focusNode: focus,
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Type to search dishes…',
                        border: OutlineInputBorder(),
                      ),
                    );
                  },
                  onSelected: (d) => _setSelectedDish(d),
                  optionsViewBuilder: (ctx, onSelected, options) => Material(
                    elevation: 4,
                    child: ListView.builder(
                      padding: EdgeInsets.zero,
                      shrinkWrap: true,
                      itemCount: options.length,
                      itemBuilder: (_, i) {
                        final d = options.elementAt(i);
                        return ListTile(
                          title: Text(d.name),
                          subtitle: Text('${d.servings} servings'),
                          onTap: () => onSelected(d),
                        );
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 20),

                if (_selectedDish == null)
                  const Text(
                    'Pick a dish to edit meal types & cuisine tags, and manage its ingredients.',
                    style: TextStyle(color: Colors.black54),
                  ),

                if (_selectedDish != null) ...[
                  // TAGS
                  Text('Meal types', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: _mealOptions.map((m) {
                      final sel = _selectedMeals.contains(m);
                      return FilterChip(
                        selected: sel,
                        label: Text(_cap(m)),
                        onSelected: (_) {
                          setState(() {
                            if (sel) {
                              _selectedMeals.remove(m);
                            } else {
                              _selectedMeals.add(m);
                            }
                          });
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  Text('Cuisine tags', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: -6,
                    children: [
                      for (final c in _cuisines)
                        Chip(
                          label: Text(c),
                          onDeleted: () => setState(() => _cuisines.remove(c)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _cuisineCtrl,
                          decoration: const InputDecoration(
                            hintText: 'Add a custom cuisine',
                            border: OutlineInputBorder(),
                          ),
                          onSubmitted: (_) {
                            final v = _cuisineCtrl.text.trim();
                            if (v.isEmpty) return;
                            setState(() {
                              if (!_cuisines.contains(v)) _cuisines.add(v);
                              _cuisineCtrl.clear();
                            });
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        onPressed: () {
                          final v = _cuisineCtrl.text.trim();
                          if (v.isEmpty) return;
                          setState(() {
                            if (!_cuisines.contains(v)) _cuisines.add(v);
                            _cuisineCtrl.clear();
                          });
                        },
                        child: const Icon(Icons.add),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: ElevatedButton.icon(
                      onPressed: _savingTags ? null : _saveTags,
                      icon: const Icon(Icons.save),
                      label: Text(_savingTags ? 'Saving…' : 'Save tags'),
                    ),
                  ),

                  const Divider(height: 32),

                  // INGREDIENTS
                  Text(
                    'Current ingredients',
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  if (_dishIngs.isEmpty)
                    const Text(
                      'No ingredients yet.',
                      style: TextStyle(color: Colors.black54),
                    )
                  else
                    Column(
                      children: _dishIngs.map((r) {
                        return Card(
                          child: ListTile(
                            title: Text(r.name),
                            subtitle: r.qty == null
                                ? null
                                : Text('Qty: ${r.qty}'),
                            trailing: IconButton(
                              icon: const Icon(Icons.delete, color: Colors.red),
                              onPressed: () => _removeIngredient(r),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  const SizedBox(height: 16),

                  Text(
                    'Add / update ingredient',
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Autocomplete<_CatalogIng>(
                    displayStringForOption: (o) => o.name,
                    optionsBuilder: (t) => _ingSuggestions(t.text),
                    fieldViewBuilder: (ctx, ctrl, focus, onFieldSubmitted) {
                      _ingSearchCtrl.value = ctrl.value;
                      return TextField(
                        controller: ctrl,
                        focusNode: focus,
                        decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.search),
                          hintText: 'Search ingredients…',
                          border: OutlineInputBorder(),
                        ),
                      );
                    },
                    onSelected: (o) {
                      _pickedIng = o;
                    },
                    optionsViewBuilder: (ctx, onSelected, options) => Material(
                      elevation: 4,
                      child: ListView.builder(
                        padding: EdgeInsets.zero,
                        shrinkWrap: true,
                        itemCount: options.length,
                        itemBuilder: (_, i) {
                          final o = options.elementAt(i);
                          return ListTile(
                            title: Text(o.name),
                            onTap: () => onSelected(o),
                          );
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _qtyCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Quantity',
                            helperText: 'Use . or , for decimals (e.g. 2.5)',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton.icon(
                        onPressed: _upsertingIng
                            ? null
                            : _addOrUpdateIngredient,
                        icon: const Icon(Icons.add),
                        label: Text(_upsertingIng ? 'Saving…' : 'Save to dish'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                ],
              ],
            ),
    );
  }
}
