import 'dart:async';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// Open Recipe Builder
import 'add_dish.dart' show AddDishIngredientPage;

class AddDishSelectionPage extends StatefulWidget {
  const AddDishSelectionPage({Key? key}) : super(key: key);
  @override
  State<AddDishSelectionPage> createState() => _AddDishSelectionPageState();
}

class _RecipeLine {
  final String ingredientName;
  final num? qty;
  const _RecipeLine({required this.ingredientName, this.qty});
}

class _DishVm {
  final String id;
  final String name;
  final int servings;
  final List<String> mealTypes;
  final List<_RecipeLine> lines;
  const _DishVm({
    required this.id,
    required this.name,
    required this.servings,
    required this.mealTypes,
    required this.lines,
  });
}

class _AddDishSelectionPageState extends State<AddDishSelectionPage> {
  final _client = Supabase.instance.client;

  final TextEditingController _searchCtrl = TextEditingController();
  Timer? _debounce;

  bool _loading = true;
  List<_DishVm> _all = <_DishVm>[];
  List<_DishVm> _filtered = <_DishVm>[];

  // NEW: meal-type filters
  static const List<String> _mealOptions = [
    'breakfast',
    'lunch',
    'dinner',
    'snack',
  ];
  final Set<String> _mealFilters = <String>{}; // empty => all

  @override
  void initState() {
    super.initState();
    _load();
    _searchCtrl.addListener(_onSearchChanged);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.removeListener(_onSearchChanged);
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final resp = await _client
          .from('dishes_new')
          .select('''
            id,
            name,
            total_servings,
            meal_types,
            dishes_recipe(
              ingredient_id,
              quantity_required,
              ingredients_uuid(ingredient_name)
            )
            ''')
          .order('name', ascending: true);

      final list = List<Map<String, dynamic>>.from(resp);
      final dishes = list.map((row) {
        final id = row['id'] as String;
        final name = (row['name'] as String?)?.trim() ?? 'Unnamed';
        final servings = (row['total_servings'] as int?) ?? 1;
        final typesRaw = (row['meal_types'] is List)
            ? List.from(row['meal_types'])
            : <dynamic>[];
        final types = typesRaw
            .whereType<String>()
            .map((s) => s.toLowerCase())
            .toList();

        final recipeRows = (row['dishes_recipe'] as List?) ?? const [];
        final lines = recipeRows.map<_RecipeLine>((r) {
          final ing = r['ingredients_uuid'] as Map<String, dynamic>?;
          final ingName =
              (ing?['ingredient_name'] as String?)?.trim() ?? 'Unknown';
          final qty = r['quantity_required'] as num?;
          return _RecipeLine(ingredientName: ingName, qty: qty);
        }).toList();

        return _DishVm(
          id: id,
          name: name,
          servings: servings,
          mealTypes: types,
          lines: lines,
        );
      }).toList();

      setState(() {
        _all = dishes;
        _applyFilter();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Failed to load dishes: $e')));
    }
  }

  void _onSearchChanged() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 120), _applyFilter);
  }

  void _applyFilter() {
    final q = _searchCtrl.text.trim().toLowerCase();
    final selectAnyType = _mealFilters.isNotEmpty;

    final res = _all.where((d) {
      // search by name or ingredient
      var ok =
          q.isEmpty ||
          d.name.toLowerCase().contains(q) ||
          d.lines.any((l) => l.ingredientName.toLowerCase().contains(q));

      if (!ok) return false;

      // filter by meal types (OR)
      if (selectAnyType) {
        final hasAny = d.mealTypes.any((t) => _mealFilters.contains(t));
        if (!hasAny) return false;
      }
      return true;
    }).toList();

    setState(() => _filtered = res);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Dishes'),
        centerTitle: true,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(106),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: TextField(
                  controller: _searchCtrl,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: 'Search dishes or ingredients…',
                    prefixIcon: const Icon(Icons.search),
                    filled: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                ),
              ),
              // NEW: meal-type filter chips
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(bottom: 8, left: 12, right: 12),
                child: Row(
                  children: [
                    FilterChip(
                      label: const Text('All'),
                      selected: _mealFilters.isEmpty,
                      onSelected: (_) {
                        _mealFilters.clear();
                        _applyFilter();
                      },
                    ),
                    const SizedBox(width: 6),
                    ..._mealOptions.map(
                      (t) => Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: FilterChip(
                          selected: _mealFilters.contains(t),
                          label: Text(t[0].toUpperCase() + t.substring(1)),
                          onSelected: (v) {
                            setState(() {
                              if (v) {
                                _mealFilters.add(t);
                              } else {
                                _mealFilters.remove(t);
                              }
                            });
                            _applyFilter();
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _filtered.isEmpty
          ? const Center(child: Text('No dishes match your search.'))
          : ListView.builder(
              itemCount: _filtered.length,
              itemBuilder: (context, i) => _buildDishCard(_filtered[i]),
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _onAddDish,
        icon: const Icon(Icons.add),
        label: const Text('Add dish'),
      ),
    );
  }

  Widget _buildDishCard(_DishVm dish) {
    return InkWell(
      onTap: () => _openRecipeBuilder(dish),
      child: Card(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                dish.name,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              Text('Default Servings: ${dish.servings}'),
              const SizedBox(height: 8),
              if (dish.mealTypes.isNotEmpty)
                Wrap(
                  spacing: 6,
                  children: dish.mealTypes
                      .map(
                        (t) => Chip(
                          label: Text(t[0].toUpperCase() + t.substring(1)),
                        ),
                      )
                      .toList(),
                ),
              const SizedBox(height: 8),
              if (dish.lines.isEmpty)
                const Text(
                  'No ingredients assigned yet.',
                  style: TextStyle(
                    fontStyle: FontStyle.italic,
                    color: Colors.grey,
                  ),
                )
              else
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: dish.lines.take(5).map((l) {
                    final qty = (l.qty == null) ? '' : ' : ${l.qty}';
                    return Text('${l.ingredientName}$qty');
                  }).toList(),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openRecipeBuilder(_DishVm dish) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AddDishIngredientPage(initialDishId: dish.id),
      ),
    );
  }

  Future<void> _onAddDish() async {
    // If you have a proper AddDishPage route, navigate there; reload on return
    // For example:
    // final createdId = await Navigator.push<String>(context, MaterialPageRoute(builder: (_) => const AddDishPage()));
    // if (createdId != null) await _load();
    await _load(); // no-op placeholder; keep compile-safe
  }
}
