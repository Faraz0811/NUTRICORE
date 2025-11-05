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
  final _q = TextEditingController();

  List<_Dish> _rows = [];
  bool _loading = true;
  String? _err;
  String _mealFilter = 'all'; // all|breakfast|lunch|dinner|snack

  @override
  void initState() {
    super.initState();
    _load();
    _q.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _err = null;
    });
    try {
      final data = await _sb
          .from('v_dishes_for_app')
          .select('id,name,servings,meal_types,cuisine_tags,ingredient_names')
          .order('name');

      final list = (data as List)
          .map((e) => _Dish.fromMap(e as Map<String, dynamic>))
          .toList();

      if (!mounted) return;
      setState(() {
        _rows = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _err = e.toString();
      });
    }
  }

  List<_Dish> get _filtered {
    final q = _q.text.trim().toLowerCase();
    final mf = _mealFilter;

    return _rows.where((d) {
      // meal filter (still works if cuisines live in meal_types)
      final okMeal =
          mf == 'all' || d.mealTypes.any((t) => t.toLowerCase() == mf);
      if (!okMeal) return false;

      if (q.isEmpty) return true;
      final hay = <String>[
        d.name,
        ...d.tags, // union of meals + cuisines
        ...d.ingredients,
      ].join(' ').toLowerCase();
      return hay.contains(q);
    }).toList();
  }

  Future<void> _openAdd() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const AddDishPage()));
    await _load();
  }

  Future<void> _openRecipe(_Dish d) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => RecipeBuilderPage(initialDishId: d.id)),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Dishes')),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
              child: TextField(
                controller: _q,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Search dishes or tags…',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Wrap(
                spacing: 8,
                children: [
                  _chip('All', 'all'),
                  _chip('Breakfast', 'breakfast'),
                  _chip('Lunch', 'lunch'),
                  _chip('Dinner', 'dinner'),
                  _chip('Snack', 'snack'),
                ],
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _err != null
                  ? _Err(msg: _err!, onRetry: _load)
                  : _filtered.isEmpty
                  ? const Center(child: Text('No dishes found.'))
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView.builder(
                        physics: const AlwaysScrollableScrollPhysics(),
                        itemCount: _filtered.length,
                        itemBuilder: (_, i) {
                          final d = _filtered[i];
                          return _DishCard(
                            dish: d,
                            onTap: () => _openRecipe(d),
                          );
                        },
                      ),
                    ),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openAdd,
        icon: const Icon(Icons.add),
        label: const Text('Add dish'),
      ),
    );
  }

  Widget _chip(String label, String key) {
    final sel = _mealFilter == key;
    return FilterChip(
      label: Text(label),
      selected: sel,
      onSelected: (_) => setState(() => _mealFilter = key),
    );
  }
}

class _DishCard extends StatelessWidget {
  const _DishCard({Key? key, required this.dish, required this.onTap})
    : super(key: key);
  final _Dish dish;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ingLine = dish.ingredients.isEmpty
        ? 'No ingredients.'
        : dish.ingredients.join(', ').toUpperCase();
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      dish.name,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  Text(
                    'Serv: ${dish.servings}',
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: Colors.grey[700]),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (dish.tags.isNotEmpty)
                Wrap(
                  spacing: 6,
                  runSpacing: -8,
                  children: dish.tags
                      .map(
                        (t) => Chip(
                          label: Text(_cap(t)),
                          visualDensity: VisualDensity.compact,
                        ),
                      )
                      .toList(),
                ),
              const SizedBox(height: 8),
              Text(
                ingLine,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: Colors.grey[700]),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _cap(String s) {
    if (s.isEmpty) return s;
    final x = s.toLowerCase();
    return x[0].toUpperCase() + x.substring(1);
  }
}

class _Err extends StatelessWidget {
  const _Err({Key? key, required this.msg, required this.onRetry})
    : super(key: key);
  final String msg;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(24),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Text('Failed to load dishes'),
        const SizedBox(height: 8),
        Text(
          msg,
          textAlign: TextAlign.center,
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: Colors.grey[700]),
        ),
        const SizedBox(height: 16),
        ElevatedButton.icon(
          onPressed: onRetry,
          icon: const Icon(Icons.refresh),
          label: const Text('Retry'),
        ),
      ],
    ),
  );
}

class _Dish {
  final String id;
  final String name;
  final int servings;
  final List<String> mealTypes;
  final List<String> cuisines;
  final List<String> ingredients;

  _Dish({
    required this.id,
    required this.name,
    required this.servings,
    required this.mealTypes,
    required this.cuisines,
    required this.ingredients,
  });

  /// One unified tag list (meals + cuisines); safe if cuisines are empty
  List<String> get tags {
    final all = <String>{...mealTypes, ...cuisines};
    return all.toList();
  }

  factory _Dish.fromMap(Map<String, dynamic> m) => _Dish(
    id: m['id'].toString(),
    name: (m['name'] ?? '').toString(),
    servings: (m['servings'] ?? 1) as int,
    mealTypes: _list(m['meal_types']),
    cuisines: _list(m['cuisine_tags']),
    ingredients: _list(m['ingredient_names']),
  );

  static List<String> _list(dynamic v) {
    if (v == null) return const [];
    if (v is List) return v.map((e) => e.toString()).toList();
    final s = v.toString();
    final t = s.replaceAll(RegExp(r'^\{|\}$'), '');
    if (t.trim().isEmpty) return const [];
    return t.split(',').map((e) => e.trim().replaceAll('"', '')).toList();
  }
}
