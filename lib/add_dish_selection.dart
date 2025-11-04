import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'add_dish_page.dart';

class AddDishSelectionPage extends StatefulWidget {
  const AddDishSelectionPage({Key? key}) : super(key: key);

  @override
  State<AddDishSelectionPage> createState() => _AddDishSelectionPageState();
}

class _AddDishSelectionPageState extends State<AddDishSelectionPage> {
  final _client = Supabase.instance.client;

  final TextEditingController _searchCtrl = TextEditingController();
  String _search = '';
  String _mealFilter = 'All'; // All | Breakfast | Lunch | Dinner | Snack

  List<Map<String, dynamic>> _dishes = [];
  bool _loading = false;

  static const _mealOptions = ['All', 'Breakfast', 'Lunch', 'Dinner', 'Snack'];

  @override
  void initState() {
    super.initState();
    _fetch();
    _searchCtrl.addListener(() {
      setState(() => _search = _searchCtrl.text.trim().toLowerCase());
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<String> _asStrList(dynamic v) {
    if (v == null) return const [];
    if (v is List) return v.map((e) => e.toString()).toList();
    return const [];
  }

  Future<void> _fetch() async {
    setState(() => _loading = true);

    final resp = await _client
        .from('dishes_new')
        .select('id, name, total_servings, meal_types, cuisine_tags')
        .order('name', ascending: true);

    final dishes = List<Map<String, dynamic>>.from(resp);

    // attach lightweight ingredient summary (comma‑separated names)
    for (final dish in dishes) {
      final rec = await _client
          .from('dishes_recipe')
          .select('ingredients_uuid(ingredient_name)')
          .eq('dish_id', dish['id']);
      final items = List<Map<String, dynamic>>.from(rec);
      final names = <String>[];
      for (final it in items) {
        final ing = (it['ingredients_uuid'] ?? {}) as Map<String, dynamic>;
        final n = (ing['ingredient_name'] ?? '').toString();
        if (n.isNotEmpty) names.add(n);
      }
      dish['ingredients_join'] = names.join(', ');
    }

    setState(() {
      _dishes = dishes;
      _loading = false;
    });
  }

  List<Map<String, dynamic>> get _filtered {
    final q = _search;
    final mf = _mealFilter;

    return _dishes.where((d) {
      final name = (d['name'] ?? '').toString().toLowerCase();
      final ingJoin = (d['ingredients_join'] ?? '').toString().toLowerCase();
      final meals = _asStrList(d['meal_types']);

      final matchesMeal = (mf == 'All') || meals.contains(mf);
      final matchesSearch =
          q.isEmpty || name.contains(q) || ingJoin.contains(q);
      return matchesMeal && matchesSearch;
    }).toList();
  }

  Widget _mealChips(List<String> meals) {
    if (meals.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: 6,
      runSpacing: -8,
      children: meals
          .map(
            (m) => Chip(label: Text(m), visualDensity: VisualDensity.compact),
          )
          .toList(),
    );
  }

  Widget _cuisineChips(List<String> cuisines) {
    if (cuisines.isEmpty) return const SizedBox.shrink();
    final display = cuisines.take(3).toList();
    final overflow = cuisines.length - display.length;
    return Wrap(
      spacing: 6,
      runSpacing: -8,
      children: [
        ...display.map(
          (c) => InputChip(
            label: Text(c),
            visualDensity: VisualDensity.compact,
            onPressed: () {},
          ),
        ),
        if (overflow > 0)
          Chip(label: Text('+$overflow'), visualDensity: VisualDensity.compact),
      ],
    );
  }

  Widget _buildDishCard(Map<String, dynamic> dish) {
    final ingredients = (dish['ingredients_join'] ?? '').toString();
    final meals = _asStrList(dish['meal_types']);
    final cuisines = _asStrList(dish['cuisine_tags']);

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () async {
          final id = dish['id'].toString();
          await Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (_) => AddDishPage(dishId: id)));
          _fetch();
        },
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      dish['name'] ?? 'Unnamed Dish',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  Text(
                    'Serv: ${dish['total_servings'] ?? '-'}',
                    style: const TextStyle(color: Colors.grey),
                  ),
                ],
              ),
              const SizedBox(height: 6),

              if (ingredients.isNotEmpty)
                Text(ingredients, maxLines: 2, overflow: TextOverflow.ellipsis),

              const SizedBox(height: 8),
              _mealChips(meals),
              const SizedBox(height: 4),
              _cuisineChips(cuisines),
            ],
          ),
        ),
      ),
    );
  }

  Widget _mealFilterBar() {
    return Wrap(
      spacing: 8,
      children: _mealOptions.map((m) {
        final sel = _mealFilter == m;
        return ChoiceChip(
          label: Text(m),
          selected: sel,
          onSelected: (_) => setState(() => _mealFilter = m),
        );
      }).toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = _filtered;

    return Scaffold(
      appBar: AppBar(title: const Text('Dishes'), centerTitle: true),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: TextField(
                    controller: _searchCtrl,
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      hintText: 'Search dishes or ingredients…',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: _mealFilterBar(),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: list.isEmpty
                      ? const Center(child: Text('No dishes found'))
                      : ListView.builder(
                          itemCount: list.length,
                          itemBuilder: (_, i) => _buildDishCard(list[i]),
                        ),
                ),
              ],
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (_) => const AddDishPage()));
          _fetch();
        },
        icon: const Icon(Icons.add),
        label: const Text('Add dish'),
      ),
    );
  }
}
