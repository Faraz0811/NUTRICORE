import 'package:flutter/material.dart';
import 'package:flutter_typeahead/flutter_typeahead.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:nutricore1/utils/unit_converter.dart';

class RecipeBuilderPage extends StatefulWidget {
  final String? initialDishId;
  const RecipeBuilderPage({Key? key, this.initialDishId}) : super(key: key);

  @override
  State<RecipeBuilderPage> createState() => _RecipeBuilderPageState();
}

class _RecipeBuilderPageState extends State<RecipeBuilderPage> {
  final _client = Supabase.instance.client;

  String? _dishId;
  String _dishName = '';
  int _servings = 1;
  final int _baseServings = 1; // baseline per serving

  final List<String> _mealTypeChoices = const [
    'breakfast',
    'lunch',
    'dinner',
    'snack',
  ];
  final List<String> _cuisineChoices = const [
    'desi',
    'continental',
    'fast food',
    'chinese',
    'thai',
    'mexican',
    'middle eastern',
    'indian',
    'pakistani',
    'italian',
    'vegan',
    'dessert',
    'beverage',
  ];

  final Set<String> _selectedTags = {};
  final List<_DishIngredient> _dishIngs = [];

  final TextEditingController _ingSearch = TextEditingController();
  final TextEditingController _qtyCtrl = TextEditingController();
  final TextEditingController _servingsCtrl = TextEditingController(text: '1');
  final FocusNode _qtyFocus = FocusNode();
  String? _selectedIngId;

  @override
  void initState() {
    super.initState();
    if (widget.initialDishId != null) {
      _selectDish(widget.initialDishId!);
    }
  }

  @override
  void dispose() {
    _ingSearch.dispose();
    _qtyCtrl.dispose();
    _qtyFocus.dispose();
    _servingsCtrl.dispose();
    super.dispose();
  }

  // --------------------------------------------------------
  // LOAD DISH + INGREDIENTS
  // --------------------------------------------------------

  Future<void> _selectDish(String id) async {
    try {
      final dish = await _client
          .from('dishes_new')
          .select('id,name,total_servings,meal_types,cuisine_tags')
          .eq('id', id)
          .single();

      setState(() {
        _dishId = dish['id'] as String;
        _dishName = (dish['name'] ?? '') as String;
        _servings = (dish['total_servings'] ?? 1) as int;
        _servingsCtrl.text = _servings.toString();
        _selectedTags
          ..clear()
          ..addAll(List<String>.from(dish['meal_types'] ?? []))
          ..addAll(List<String>.from(dish['cuisine_tags'] ?? []));
      });

      await _loadDishIngredients();
    } catch (e) {
      _toast('Failed to load dish: $e');
    }
  }

  Future<void> _loadDishIngredients() async {
    if (_dishId == null) return;
    try {
      final rows = await _client
          .from('dishes_recipe')
          .select('quantity,ingredients_uuid(uuid,ingredient_name)')
          .eq('dish_id', _dishId)
          .order(
            'ingredient_name',
            ascending: true,
            foreignTable: 'ingredients_uuid',
          );

      final list = <_DishIngredient>[];
      for (final r in rows) {
        final i = r['ingredients_uuid'] as Map<String, dynamic>;
        list.add(
          _DishIngredient(
            ingredientId: i['uuid'] as String,
            name: (i['ingredient_name'] ?? '-') as String,
            qty: (r['quantity'] ?? 0).toDouble(),
          ),
        );
      }
      setState(() {
        _dishIngs
          ..clear()
          ..addAll(list);
      });
    } catch (e) {
      _toast('Failed to load ingredients: $e');
    }
  }

  // --------------------------------------------------------
  // ADD / UPDATE INGREDIENT
  // --------------------------------------------------------

  Future<void> _saveIngredient({bool editing = false}) async {
    if (_dishId == null) {
      _toast('Please select a dish first.');
      return;
    }

    final name = _ingSearch.text.trim();
    final qtyInput = double.tryParse(_qtyCtrl.text.trim().replaceAll(',', '.'));
    if (name.isEmpty || qtyInput == null || qtyInput <= 0) {
      _toast('Enter ingredient name and quantity.');
      return;
    }

    try {
      String? ingId = _selectedIngId;
      if (ingId == null) {
        // ✅ Search in v_ingredients_full
        final match = await _client
            .from('v_ingredients_full')
            .select('id, ingredient_name')
            .ilike('ingredient_name', '%$name%')
            .order('ingredient_name')
            .limit(1);
        if (match.isEmpty) {
          _toast('No ingredient found named "$name"');
          return;
        }
        ingId = match.first['id'] as String;
      }

      // Convert to grams for consistent storage
      final unit = 'g';
      final grams = await toGrams(
        unit: unit,
        qty: qtyInput,
        ingredientId: ingId,
        sb: Supabase.instance.client,
      );

      // Store per-serving quantity
      final perServing = grams / _servings;

      await _client.from('dishes_recipe').upsert({
        'dish_id': _dishId,
        'ingredient_id': ingId,
        'quantity': perServing,
      }, onConflict: 'dish_id,ingredient_id');

      _selectedIngId = null;
      _ingSearch.clear();
      _qtyCtrl.clear();
      await _loadDishIngredients();
      _toast(editing ? 'Ingredient updated' : 'Added to dish');
    } catch (e) {
      _toast('Save failed: $e');
    }
  }

  // --------------------------------------------------------
  // DELETE INGREDIENT
  // --------------------------------------------------------

  Future<void> _deleteIngredient(String ingredientId) async {
    if (_dishId == null) return;
    try {
      await _client
          .from('dishes_recipe')
          .delete()
          .eq('dish_id', _dishId)
          .eq('ingredient_id', ingredientId);
      await _loadDishIngredients();
    } catch (e) {
      _toast('Delete failed: $e');
    }
  }

  // --------------------------------------------------------
  // UI BUILD
  // --------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Recipe Builder'),
        actions: [
          IconButton(
            icon: const Icon(Icons.restaurant_menu),
            tooltip: 'Select Dish',
            onPressed: _openDishSelector,
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: ListView(
          children: [
            _dishId == null
                ? const Text('No dish selected')
                : Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Dish: $_dishName',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 120,
                        child: TextField(
                          controller: _servingsCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Servings',
                            isDense: true,
                          ),
                          onSubmitted: (_) => _adjustServings(),
                        ),
                      ),
                    ],
                  ),
            const SizedBox(height: 12),
            _tagsSection(),
            const SizedBox(height: 12),
            _currentIngredients(),
            const SizedBox(height: 16),
            _addIngredientSection(),
          ],
        ),
      ),
    );
  }

  // --------------------------------------------------------
  // SCALING
  // --------------------------------------------------------

  Future<void> _adjustServings() async {
    final newServ = int.tryParse(_servingsCtrl.text) ?? 1;
    if (newServ <= 0 || newServ == _servings) return;
    setState(() => _servings = newServ);
    _toast('Scaled to $newServ servings');
  }

  double _scaledQty(double perServingQty) =>
      perServingQty * _servings / _baseServings;

  // --------------------------------------------------------
  // DISH SELECTOR
  // --------------------------------------------------------

  Future<void> _openDishSelector() async {
    try {
      final dishes = await _client
          .from('dishes_new')
          .select('id,name')
          .order('name');
      if (!mounted) return;
      showDialog(
        context: context,
        builder: (ctx) {
          List<Map<String, dynamic>> filtered = List.from(dishes);
          final searchCtrl = TextEditingController();

          void filterList(String query) {
            setState(() {
              filtered = dishes
                  .where(
                    (d) => d['name'].toString().toLowerCase().contains(
                      query.toLowerCase(),
                    ),
                  )
                  .toList();
            });
          }

          return StatefulBuilder(
            builder: (context, setState) => AlertDialog(
              title: const Text('Select Dish'),
              content: SizedBox(
                width: 300,
                height: 450,
                child: Column(
                  children: [
                    TextField(
                      controller: searchCtrl,
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Search dish...',
                        isDense: true,
                      ),
                      onChanged: filterList,
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: ListView(
                        children: [
                          for (final dish in filtered)
                            ListTile(
                              title: Text(dish['name']),
                              onTap: () {
                                Navigator.pop(ctx);
                                _selectDish(dish['id']);
                              },
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    } catch (e) {
      _toast('Failed to load dishes: $e');
    }
  }

  // --------------------------------------------------------
  // TAGS
  // --------------------------------------------------------

  Widget _tagsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Meal types'),
        Wrap(
          spacing: 8,
          children: _mealTypeChoices.map((t) {
            return FilterChip(
              label: Text(t[0].toUpperCase() + t.substring(1)),
              selected: _selectedTags.contains(t),
              onSelected: (v) => setState(() {
                v ? _selectedTags.add(t) : _selectedTags.remove(t);
              }),
            );
          }).toList(),
        ),
        const SizedBox(height: 10),
        const Text('Cuisine tags'),
        Wrap(
          spacing: 8,
          children: _cuisineChoices.map((t) {
            return FilterChip(
              label: Text(t[0].toUpperCase() + t.substring(1)),
              selected: _selectedTags.contains(t),
              onSelected: (v) => setState(() {
                v ? _selectedTags.add(t) : _selectedTags.remove(t);
              }),
            );
          }).toList(),
        ),
        const SizedBox(height: 10),
        ElevatedButton.icon(
          icon: const Icon(Icons.save),
          label: const Text('Save tags'),
          onPressed: _saveTags,
        ),
      ],
    );
  }

  // --------------------------------------------------------
  // CURRENT INGREDIENTS
  // --------------------------------------------------------

  Widget _currentIngredients() {
    if (_dishIngs.isEmpty) {
      return const Text('No ingredients yet.');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Current ingredients', style: TextStyle(fontSize: 16)),
        const SizedBox(height: 8),
        ..._dishIngs.map(
          (di) => Card(
            child: ListTile(
              title: Text(di.name),
              subtitle: Text(
                'Qty: ${_scaledQty(di.qty).toStringAsFixed(2)} g (per $_servings servings)',
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(Icons.edit, color: Colors.blue),
                    onPressed: () {
                      setState(() {
                        _ingSearch.text = di.name;
                        _qtyCtrl.text = di.qty.toString();
                        _selectedIngId = di.ingredientId;
                      });
                      FocusScope.of(context).requestFocus(_qtyFocus);
                    },
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete, color: Colors.red),
                    onPressed: () => _deleteIngredient(di.ingredientId),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  // --------------------------------------------------------
  // ADD INGREDIENT FORM
  // --------------------------------------------------------

  Widget _addIngredientSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Add / update ingredient'),
        const SizedBox(height: 6),
        TypeAheadField<_IngOption>(
          controller: _ingSearch,
          suggestionsCallback: (pattern) async {
            final q = pattern.trim();
            if (q.isEmpty) return const <_IngOption>[];
            final rows = await _client
                .from('v_ingredients_full')
                .select('id, ingredient_name')
                .ilike('ingredient_name', '%$q%')
                .order('ingredient_name')
                .limit(12);
            return List<Map<String, dynamic>>.from(rows as List).map((r) {
              return _IngOption(
                r['id'] as String,
                (r['ingredient_name'] ?? '') as String,
              );
            }).toList();
          },
          builder: (context, controller, focusNode) {
            return TextField(
              controller: controller,
              focusNode: focusNode,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.search),
                hintText: 'Search ingredients…',
              ),
            );
          },
          itemBuilder: (context, opt) => ListTile(title: Text(opt.name)),
          onSelected: (opt) {
            setState(() {
              _selectedIngId = opt.id;
              _ingSearch.text = opt.name;
            });
            FocusScope.of(context).requestFocus(_qtyFocus);
          },
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _qtyCtrl,
          focusNode: _qtyFocus,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            labelText: 'Quantity (grams)',
            helperText: 'Use . or , for decimals (e.g. 2.5)',
          ),
          onSubmitted: (_) => _saveIngredient(),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerRight,
          child: ElevatedButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('Save to dish'),
            onPressed: () => _saveIngredient(),
          ),
        ),
      ],
    );
  }

  // --------------------------------------------------------
  // HELPERS
  // --------------------------------------------------------

  Future<void> _saveTags() async {
    if (_dishId == null) return;
    try {
      final meals = _selectedTags
          .where((t) => _mealTypeChoices.contains(t))
          .toList();
      final cuisines = _selectedTags
          .where((t) => !_mealTypeChoices.contains(t))
          .toList();

      await _client
          .from('dishes_new')
          .update({'meal_types': meals, 'cuisine_tags': cuisines})
          .eq('id', _dishId);
      _toast('Tags saved');
      await _selectDish(_dishId!);
    } catch (e) {
      _toast('Failed to save tags: $e');
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }
}

// ------------------------------------------------------------------
// MODELS
// ------------------------------------------------------------------

class _DishIngredient {
  final String ingredientId;
  final String name;
  double qty;
  _DishIngredient({
    required this.ingredientId,
    required this.name,
    required this.qty,
  });
}

class _IngOption {
  final String id;
  final String name;
  const _IngOption(this.id, this.name);
}
