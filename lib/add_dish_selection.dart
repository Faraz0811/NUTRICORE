import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'add_dish_page.dart';
import 'recipe_builder.dart';

class AddDishSelectionPage extends StatefulWidget {
  const AddDishSelectionPage({Key? key}) : super(key: key);

  @override
  State<AddDishSelectionPage> createState() => _AddDishSelectionPageState();
}

class _AddDishSelectionPageState extends State<AddDishSelectionPage> {
  final _sb = Supabase.instance.client;

  List<Map<String, dynamic>> _dishes = [];
  bool _loading = true;
  String? _error;

  // Multi-select
  bool _selectMode = false;
  final Set<String> _selected = <String>{};

  // Filters
  String? _filterChef;
  String? _filterMeal;
  String? _filterCuisine;
  String _searchQuery = '';

  static const _maxIngredientChips = 5;

  @override
  void initState() {
    super.initState();
    _loadDishes();
  }

  // --------------------- LOAD DISHES ----------------------
  Future<void> _loadDishes() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await _sb
          .from('v_dishes_for_app')
          .select(
            'id, name, total_servings, meal_types, cuisine_tags, ingredients, chef_name, '
            'cal_per_serv, protein_per_serv, carbs_per_serv, fat_per_serv, fiber_per_serv, '
            'sodium_mg_per_serv, calcium_mg_per_serv, iron_mg_per_serv',
          )
          .order('name', ascending: true);

      _dishes = List<Map<String, dynamic>>.from(rows as List);
      _selected.clear();
      _selectMode = false;
    } catch (e) {
      _error = 'Failed to load dishes: $e';
    } finally {
      setState(() => _loading = false);
    }
  }

  // --------------------- NAVIGATION ----------------------
  Future<void> _openAddDish({String? id}) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => AddDishPage(dishId: id)));
    await _loadDishes();
  }

  Future<void> _openRecipeBuilder(String dishId) async {
    await Navigator.of(context)
        .push(
          MaterialPageRoute(
            builder: (_) => RecipeBuilderPage(initialDishId: dishId),
          ),
        )
        .then((_) => _loadDishes());
  }

  // --------------------- SELECTION ----------------------
  void _toggleSelectMode([bool? on]) {
    setState(() {
      _selectMode = on ?? !_selectMode;
      if (!_selectMode) _selected.clear();
    });
  }

  void _toggleSelected(String id) {
    setState(() {
      if (_selected.contains(id)) {
        _selected.remove(id);
      } else {
        _selected.add(id);
      }
      if (_selected.isEmpty) _selectMode = false;
    });
  }

  // --------------------- FILTERING ----------------------
  void _applyFilters() => setState(() {});

  List<Map<String, dynamic>> get _filteredDishes {
    return _dishes.where((d) {
      final name = (d['name'] ?? '').toString().toLowerCase();
      final chef = (d['chef_name'] ?? '').toString().toLowerCase();

      final matchesSearch =
          _searchQuery.isEmpty ||
          name.contains(_searchQuery) ||
          chef.contains(_searchQuery);

      final matchesChef =
          _filterChef == null ||
          (_filterChef!.isEmpty) ||
          chef.contains(_filterChef!.toLowerCase());

      final meals = (d['meal_types'] as List?)?.cast<String>() ?? [];
      final cuisines = (d['cuisine_tags'] as List?)?.cast<String>() ?? [];

      final matchesMeal =
          _filterMeal == null ||
          meals.any((m) => m.toLowerCase() == _filterMeal!.toLowerCase());
      final matchesCuisine =
          _filterCuisine == null ||
          cuisines.any((c) => c.toLowerCase() == _filterCuisine!.toLowerCase());

      return matchesSearch && matchesChef && matchesMeal && matchesCuisine;
    }).toList();
  }

  // ---------------------- UI ----------------------
  @override
  Widget build(BuildContext context) {
    final showToolbar = _selectMode && _selected.isNotEmpty;
    final filtered = _filteredDishes;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _selectMode
              ? 'Selected: ${_selected.length}'
              : 'Dishes (${filtered.length})',
        ),
        actions: [
          if (!_selectMode)
            IconButton(
              tooltip: 'Select',
              icon: const Icon(Icons.checklist),
              onPressed: () => _toggleSelectMode(true),
            ),
          if (_selectMode)
            IconButton(
              tooltip: 'Cancel',
              icon: const Icon(Icons.close),
              onPressed: () => _toggleSelectMode(false),
            ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Reload',
            onPressed: _loadDishes,
          ),
        ],
      ),
      floatingActionButton: !_selectMode
          ? FloatingActionButton.extended(
              onPressed: () => _openAddDish(),
              icon: const Icon(Icons.add),
              label: const Text('Add dish'),
            )
          : null,
      body: Stack(
        children: [
          Column(
            children: [
              _buildFilterBar(),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _error != null
                    ? Center(child: Text(_error!))
                    : filtered.isEmpty
                    ? const Center(child: Text('No dishes found.'))
                    : RefreshIndicator(
                        onRefresh: _loadDishes,
                        child: ListView.separated(
                          padding: EdgeInsets.fromLTRB(
                            12,
                            8,
                            12,
                            showToolbar ? 88 : 96,
                          ),
                          itemCount: filtered.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 8),
                          itemBuilder: (_, i) => _buildDishCard(filtered[i]),
                        ),
                      ),
              ),
            ],
          ),
          if (showToolbar) _buildBulkToolbar(),
        ],
      ),
    );
  }

  // ---------------------- FILTER BAR ----------------------
  Widget _buildFilterBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        border: const Border(bottom: BorderSide(color: Colors.black12)),
      ),
      child: Column(
        children: [
          TextField(
            decoration: const InputDecoration(
              hintText: 'Search dishes or ingredients…',
              prefixIcon: Icon(Icons.search),
              isDense: true,
              filled: true,
              border: OutlineInputBorder(),
            ),
            onChanged: (v) {
              _searchQuery = v.toLowerCase();
              _applyFilters();
            },
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: [
              _buildFilterChip('Chef', _filterChef, () async {
                final chef = await _pickChef();
                if (chef != null) {
                  setState(() => _filterChef = chef['name']);
                  _applyFilters();
                }
              }),
              _buildFilterChip('Meal', _filterMeal, () async {
                final picked = await _pickMealTypes();
                if (picked != null && picked.isNotEmpty) {
                  setState(() => _filterMeal = picked.first);
                  _applyFilters();
                }
              }),
              _buildFilterChip('Cuisine', _filterCuisine, () async {
                final picked = await _pickCuisineTypes();
                if (picked != null && picked.isNotEmpty) {
                  setState(() => _filterCuisine = picked.first);
                  _applyFilters();
                }
              }),
              TextButton(
                onPressed: () {
                  setState(() {
                    _filterChef = null;
                    _filterMeal = null;
                    _filterCuisine = null;
                    _searchQuery = '';
                  });
                  _applyFilters();
                },
                child: const Text('Clear Filters'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip(String label, String? current, VoidCallback onTap) {
    return FilterChip(
      label: Text(
        current == null ? label : '$label: $current',
        style: TextStyle(
          color: current == null ? Colors.black54 : Colors.deepPurple,
        ),
      ),
      selected: current != null,
      selectedColor: Colors.deepPurple.shade50,
      onSelected: (_) => onTap(),
    );
  }

  // ---------------------- DISH CARD ----------------------
  Widget _buildDishCard(Map<String, dynamic> d) {
    final id = d['id'] as String;
    final selected = _selected.contains(id);
    final mealTypes = (d['meal_types'] as List?)?.cast<String>() ?? [];
    final cuisines = (d['cuisine_tags'] as List?)?.cast<String>() ?? [];
    final ingredients = (d['ingredients'] as List?)?.cast<String>() ?? [];
    final chefName = (d['chef_name'] ?? '').toString();

    final cal = d['cal_per_serv'];
    final prot = d['protein_per_serv'];
    final carbs = d['carbs_per_serv'];
    final fat = d['fat_per_serv'];
    final fiber = d['fiber_per_serv'];
    final sodium = d['sodium_mg_per_serv'];
    final calcium = d['calcium_mg_per_serv'];
    final iron = d['iron_mg_per_serv'];

    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      color: selected ? Colors.deepPurple.shade50 : null,
      child: InkWell(
        onLongPress: () {
          if (!_selectMode) _toggleSelectMode(true);
          _toggleSelected(id);
        },
        onTap: () {
          if (_selectMode) {
            _toggleSelected(id);
          } else {
            _openRecipeBuilder(id);
          }
        },
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (_selectMode)
                    Checkbox(
                      value: selected,
                      onChanged: (_) => _toggleSelected(id),
                    ),
                  Expanded(
                    child: Text(
                      (d['name'] ?? '').toString().toUpperCase(),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  if (chefName.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(left: 8.0),
                      child: Chip(
                        label: Text('Chef: $chefName'),
                        backgroundColor: Colors.blue.shade50,
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: -6,
                children: [
                  for (final m in mealTypes)
                    Chip(
                      label: Text(m[0].toUpperCase() + m.substring(1)),
                      backgroundColor: Colors.purple.shade50.withOpacity(0.6),
                    ),
                  for (final c in cuisines)
                    Chip(
                      label: Text(c[0].toUpperCase() + c.substring(1)),
                      backgroundColor: Colors.orange.shade50.withOpacity(0.6),
                    ),
                ],
              ),
              if (ingredients.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: -6,
                  children: [
                    for (
                      int j = 0;
                      j < ingredients.length && j < _maxIngredientChips;
                      j++
                    )
                      Chip(
                        label: Text(ingredients[j]),
                        backgroundColor: Colors.green.shade50,
                        visualDensity: VisualDensity.compact,
                      ),
                    if (ingredients.length > _maxIngredientChips)
                      Chip(
                        label: Text(
                          '+${ingredients.length - _maxIngredientChips} more',
                        ),
                        backgroundColor: Colors.grey.shade100,
                        visualDensity: VisualDensity.compact,
                      ),
                  ],
                ),
              ],
              if (cal != null) ...[
                const SizedBox(height: 6),
                Text(
                  'Per serving: ${cal.toString()} kcal | '
                  'P:${prot ?? 0}g  C:${carbs ?? 0}g  F:${fat ?? 0}g  Fib:${fiber ?? 0}g',
                  style: const TextStyle(fontSize: 13, color: Colors.black87),
                ),
                Text(
                  'Micros/serv: Na:${sodium ?? 0}mg  Ca:${calcium ?? 0}mg  Fe:${iron ?? 0}mg',
                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ],
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(
                    'Serv: ${d['total_servings'] ?? 1}',
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------- BULK TOOLBAR ----------------------
  Widget _buildBulkToolbar() {
    return Positioned(
      left: 12,
      right: 12,
      bottom: 16,
      child: Card(
        elevation: 6,
        color: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              Text(
                '${_selected.length} selected',
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  color: Colors.black54,
                ),
              ),
              TextButton.icon(
                onPressed: _assignChefToSelected,
                icon: const Icon(Icons.person),
                label: const Text('Chef'),
              ),
              TextButton.icon(
                onPressed: _assignMealTypeToSelected,
                icon: const Icon(Icons.restaurant_menu),
                label: const Text('Meal'),
              ),
              TextButton.icon(
                onPressed: _assignCuisineToSelected,
                icon: const Icon(Icons.local_offer_outlined),
                label: const Text('Cuisine'),
              ),
              TextButton.icon(
                onPressed: _addIngredientToSelected,
                icon: const Icon(Icons.local_dining),
                label: const Text('Add ingredient'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------- BULK ACTIONS ----------------------
  Future<void> _assignChefToSelected() async {
    if (_selected.isEmpty) return;
    final chef = await _pickChef();
    if (chef == null) return;

    try {
      await _sb
          .from('dishes_new')
          .update({'chef_id': chef['id']})
          .in_('id', _selected.toList());
      _toast('Assigned ${chef['name']} to ${_selected.length} dishes');
      await _loadDishes();
    } catch (e) {
      _toast('Assign chef failed: $e');
    }
  }

  Future<void> _assignMealTypeToSelected() async {
    if (_selected.isEmpty) return;
    final picked = await _pickMealTypes();
    if (picked == null) return;

    try {
      await _sb
          .from('dishes_new')
          .update({'meal_types': picked})
          .in_('id', _selected.toList());
      _toast('Set meal types for ${_selected.length} dishes');
      await _loadDishes();
    } catch (e) {
      _toast('Update meal types failed: $e');
    }
  }

  Future<void> _assignCuisineToSelected() async {
    if (_selected.isEmpty) return;
    final picked = await _pickCuisineTypes();
    if (picked == null) return;

    try {
      await _sb
          .from('dishes_new')
          .update({'cuisine_tags': picked})
          .in_('id', _selected.toList());
      _toast('Set cuisine tags for ${_selected.length} dishes');
      await _loadDishes();
    } catch (e) {
      _toast('Update cuisine tags failed: $e');
    }
  }

  Future<void> _addIngredientToSelected() async {
    if (_selected.isEmpty) return;

    final add = await _pickIngredientAndQty();
    if (add == null) return;

    try {
      final data = [
        for (final dishId in _selected)
          {
            'dish_id': dishId,
            'ingredient_id': add.ingredientId,
            'quantity': add.qtyGrams,
          },
      ];
      await _sb.from('dishes_recipe').insert(data);
      _toast('Added ${add.ingredientName} to ${_selected.length} dishes');
      await _loadDishes();
    } catch (e) {
      _toast('Add ingredient failed: $e');
    }
  }

  // ---------------------- PICKERS ----------------------
  Future<Map<String, dynamic>?> _pickChef() async {
    try {
      final chefs = await _sb.from('chefs').select('id, name').order('name');
      Map<String, dynamic>? selected;
      await showDialog(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Select Chef'),
          content: SizedBox(
            width: 360,
            height: 340,
            child: ListView(
              children: [
                for (final c in List<Map<String, dynamic>>.from(chefs as List))
                  ListTile(
                    title: Text((c['name'] ?? '') as String),
                    onTap: () {
                      selected = c;
                      Navigator.pop(context);
                    },
                  ),
              ],
            ),
          ),
        ),
      );
      return selected;
    } catch (e) {
      _toast('Load chefs failed: $e');
      return null;
    }
  }

  Future<List<String>?> _pickMealTypes() async {
    const options = ['breakfast', 'lunch', 'dinner', 'snack'];
    final Set<String> picked = {};

    await showDialog(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Select Meal Type'),
          content: Wrap(
            spacing: 8,
            children: options
                .map(
                  (m) => FilterChip(
                    label: Text(m[0].toUpperCase() + m.substring(1)),
                    selected: picked.contains(m),
                    onSelected: (sel) {
                      setState(() {
                        sel ? picked.add(m) : picked.remove(m);
                      });
                    },
                  ),
                )
                .toList(),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );
    return picked.isEmpty ? null : picked.toList();
  }

  Future<List<String>?> _pickCuisineTypes() async {
    const options = [
      'continental',
      'desi',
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
    final Set<String> picked = {};

    await showDialog(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Select Cuisine'),
          content: Wrap(
            spacing: 8,
            children: options
                .map(
                  (m) => FilterChip(
                    label: Text(m[0].toUpperCase() + m.substring(1)),
                    selected: picked.contains(m),
                    onSelected: (sel) {
                      setState(() {
                        sel ? picked.add(m) : picked.remove(m);
                      });
                    },
                  ),
                )
                .toList(),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );
    return picked.isEmpty ? null : picked.toList();
  }

  // Ingredient picker
  Future<_AddIngredientRequest?> _pickIngredientAndQty() async {
    final nameCtrl = TextEditingController();
    final qtyCtrl = TextEditingController(text: '0.30');
    String? chosenId;
    String? chosenName;
    List<Map<String, dynamic>> suggestions = [];

    Future<void> _search(String q) async {
      if (q.trim().isEmpty) {
        suggestions = [];
        return;
      }
      final rows = await _sb
          .from('v_ingredients_full')
          .select('id, ingredient_name')
          .ilike('ingredient_name', '%$q%')
          .limit(10);
      suggestions = List<Map<String, dynamic>>.from(rows as List);
    }

    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Add ingredient to selected dishes'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Search ingredient',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (v) async {
                    await _search(v);
                    setState(() {});
                  },
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 180,
                  child: ListView(
                    children: [
                      for (final s in suggestions)
                        ListTile(
                          dense: true,
                          title: Text((s['ingredient_name'] ?? '') as String),
                          onTap: () {
                            chosenId = s['id'] as String;
                            chosenName = s['ingredient_name'] as String;
                            nameCtrl.text = chosenName!;
                            suggestions = [];
                            setState(() {});
                          },
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: qtyCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Quantity (grams)',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );

    if (result != true || chosenId == null) return null;
    final qty = double.tryParse(qtyCtrl.text.trim().replaceAll(',', '.')) ?? 0;
    if (qty <= 0) return null;

    return _AddIngredientRequest(chosenId!, chosenName ?? 'Ingredient', qty);
  }

  // ---------------------- TOAST ----------------------
  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }
}

// ---------------------- HELPER MODEL (top-level) ----------------------
class _AddIngredientRequest {
  final String ingredientId;
  final String ingredientName;
  final double qtyGrams;

  const _AddIngredientRequest(
    this.ingredientId,
    this.ingredientName,
    this.qtyGrams,
  );
}
