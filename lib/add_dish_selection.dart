import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'add_dish_page.dart';

class AddDishSelectionPage extends StatefulWidget {
  const AddDishSelectionPage({Key? key}) : super(key: key);

  @override
  State<AddDishSelectionPage> createState() => _AddDishSelectionPageState();
}

class _DishVM {
  final String id;
  final String name;
  final int servings;
  final List<String> ingredients; // for quick skim & search
  final List<String> meals; // meal_types from DB
  final List<String> cuisines; // cuisine_tags from DB
  final DateTime? lastServed; // optional

  _DishVM({
    required this.id,
    required this.name,
    required this.servings,
    required this.ingredients,
    required this.meals,
    required this.cuisines,
    required this.lastServed,
  });

  String get ingredientsLine =>
      ingredients.isEmpty ? 'No ingredients.' : ingredients.join(', ');

  String get lastServedLabel => lastServed == null
      ? 'Last served: Never'
      : 'Last served: ${lastServed!.toLocal().toString().split(' ').first}';
}

class _AddDishSelectionPageState extends State<AddDishSelectionPage> {
  final _client = Supabase.instance.client;

  final TextEditingController _searchCtrl = TextEditingController();

  List<_DishVM> _all = [];
  List<_DishVM> _visible = [];

  // Meal filter
  static const List<String> _mealTypes = [
    'Breakfast',
    'Lunch',
    'Dinner',
    'Snack',
  ];
  final Set<String> _mealFilter = <String>{}; // empty => All

  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _load();
    _searchCtrl.addListener(_applyFilters);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);

    // One nested select: dishes + recipe items + ingredient names
    final rows = await _client
        .from('dishes_new')
        .select('''
          id,
          name,
          total_servings,
          meal_types,
          cuisine_tags,
          dishes_recipe (
            ingredients_uuid ( ingredient_name )
          )
          ''')
        .order('name', ascending: true);

    final List<_DishVM> items = [];

    for (final r in List<Map<String, dynamic>>.from(rows)) {
      final id = r['id'] as String;
      final name = (r['name'] ?? '') as String;
      final servings = (r['total_servings'] as num? ?? 1).toInt();

      final meals = ((r['meal_types'] as List?)?.cast<dynamic>() ?? const [])
          .map((e) => e?.toString() ?? '')
          .where((s) => s.isNotEmpty)
          .toList();

      final cuisines =
          ((r['cuisine_tags'] as List?)?.cast<dynamic>() ?? const [])
              .map((e) => e?.toString() ?? '')
              .where((s) => s.isNotEmpty)
              .toList();

      final recipeList = (r['dishes_recipe'] as List?) ?? const [];
      final ingredients = <String>[];
      for (final rr in recipeList) {
        final iu = rr['ingredients_uuid'];
        final n = iu == null ? null : iu['ingredient_name'];
        if (n is String && n.trim().isNotEmpty) {
          ingredients.add(n.trim());
        }
      }

      // (Optional) If you later add a last-served view, map it here.
      items.add(
        _DishVM(
          id: id,
          name: name,
          servings: servings,
          ingredients: ingredients,
          meals: meals,
          cuisines: cuisines,
          lastServed: null,
        ),
      );
    }

    setState(() {
      _all = items;
      _applyFilters();
      _loading = false;
    });
  }

  void _applyFilters() {
    final q = _searchCtrl.text.trim().toLowerCase();
    final hasMealFilter = _mealFilter.isNotEmpty;

    bool matchesMeal(_DishVM d) {
      if (!hasMealFilter) return true;
      if (d.meals.isEmpty) return false;
      // Compare case-insensitively
      final dm = d.meals.map((m) => m.toLowerCase()).toSet();
      return _mealFilter.any(dm.contains);
    }

    bool matchesQuery(_DishVM d) {
      if (q.isEmpty) return true;
      if (d.name.toLowerCase().contains(q)) return true;
      for (final ing in d.ingredients) {
        if (ing.toLowerCase().contains(q)) return true;
      }
      for (final c in d.cuisines) {
        if (c.toLowerCase().contains(q)) return true;
      }
      return false;
    }

    setState(() {
      _visible = _all.where((d) => matchesMeal(d) && matchesQuery(d)).toList();
    });
  }

  void _toggleMealChip(String meal) {
    setState(() {
      final m = meal.toLowerCase();
      if (_mealFilter.contains(m)) {
        _mealFilter.remove(m);
      } else {
        _mealFilter.add(m);
      }
      _applyFilters();
    });
  }

  Future<void> _openAdd([String? editId]) async {
    final res = await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => AddDishPage(dishId: editId)),
    );
    if (res != null) {
      await _load();
    }
  }

  Widget _buildChipsRow() {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        ChoiceChip(
          label: const Text('All'),
          selected: _mealFilter.isEmpty,
          onSelected: (_) {
            setState(() {
              _mealFilter.clear();
              _applyFilters();
            });
          },
        ),
        ..._mealTypes.map((m) {
          final sel = _mealFilter.contains(m.toLowerCase());
          return FilterChip(
            label: Text(m),
            selected: sel,
            onSelected: (_) => _toggleMealChip(m),
          );
        }),
      ],
    );
  }

  Widget _buildDishCard(_DishVM d) {
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
      child: InkWell(
        onTap: () => _openAdd(d.id),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Title + servings trailing
              Row(
                children: [
                  Expanded(
                    child: Text(
                      d.name,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    'Serv: ${d.servings}',
                    style: const TextStyle(color: Colors.grey),
                  ),
                ],
              ),
              const SizedBox(height: 6),

              // Meal type chips
              if (d.meals.isNotEmpty) ...[
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: d.meals
                      .map(
                        (m) => Chip(
                          label: Text(m),
                          visualDensity: VisualDensity.compact,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                        ),
                      )
                      .toList(),
                ),
                const SizedBox(height: 6),
              ],

              // Cuisine tags
              if (d.cuisines.isNotEmpty) ...[
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: d.cuisines
                      .map(
                        (c) => Chip(
                          label: Text(c),
                          visualDensity: VisualDensity.compact,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                        ),
                      )
                      .toList(),
                ),
                const SizedBox(height: 6),
              ],

              // Ingredients (line)
              Text(
                d.ingredientsLine,
                style: const TextStyle(fontSize: 13),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 4),

              // Last served
              Text(
                d.lastServedLabel,
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = _visible;

    return Scaffold(
      appBar: AppBar(title: const Text('Dishes')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openAdd,
        icon: const Icon(Icons.add),
        label: const Text('Add dish'),
      ),
      body: Column(
        children: [
          // Search
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              controller: _searchCtrl,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search dishes or ingredients…',
                border: OutlineInputBorder(),
              ),
            ),
          ),

          // Meal filter chips
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: _buildChipsRow(),
          ),

          // List
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (_, i) => _buildDishCard(list[i]),
                  ),
          ),
        ],
      ),
    );
  }
}
