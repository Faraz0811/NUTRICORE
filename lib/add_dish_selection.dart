import 'dart:async';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'add_dish.dart' show AddDishIngredientPage;

class AddDishSelectionPage extends StatefulWidget {
  const AddDishSelectionPage({Key? key}) : super(key: key);
  @override
  State<AddDishSelectionPage> createState() => _AddDishSelectionPageState();
}

class _DishVm {
  final String id;
  final String name;
  final int servings;
  final List<String> mealTypes;
  final List<String> cuisines;
  final List<String> ingredients; // names only
  final DateTime? lastServed;

  const _DishVm({
    required this.id,
    required this.name,
    required this.servings,
    required this.mealTypes,
    required this.cuisines,
    required this.ingredients,
    required this.lastServed,
  });
}

class _AddDishSelectionPageState extends State<AddDishSelectionPage> {
  final _client = Supabase.instance.client;

  final TextEditingController _searchCtrl = TextEditingController();
  Timer? _debounce;

  bool _loading = true;
  List<_DishVm> _all = <_DishVm>[];
  List<_DishVm> _filtered = <_DishVm>[];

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
      // 1) Dishes + ingredients (names) + meta
      final resp = await _client
          .from('dishes_new')
          .select('''
            id,
            name,
            total_servings,
            meal_types,
            cuisine_tags,
            dishes_recipe(
              ingredients_uuid(ingredient_name)
            )
          ''')
          .order('name', ascending: true);

      final rows = List<Map<String, dynamic>>.from(resp);
      final dishIds = <String>[];
      final base = <String, _DishVm>{};

      for (final r in rows) {
        final id = r['id'] as String;
        dishIds.add(id);
        final name = (r['name'] as String?)?.trim() ?? 'Unnamed';
        final servings = (r['total_servings'] as int?) ?? 1;

        final meal = (r['meal_types'] is List)
            ? List.from(
                r['meal_types'],
              ).whereType<String>().map((s) => s.toLowerCase()).toList()
            : <String>[];
        final cuisines = (r['cuisine_tags'] is List)
            ? List.from(r['cuisine_tags']).whereType<String>().toList()
            : <String>[];

        final dr = (r['dishes_recipe'] as List?) ?? const [];
        final ings = <String>[];
        for (final line in dr) {
          final ing = line['ingredients_uuid'] as Map<String, dynamic>?;
          final name = (ing?['ingredient_name'] as String?)?.trim();
          if (name != null && name.isNotEmpty) ings.add(name);
        }

        base[id] = _DishVm(
          id: id,
          name: name,
          servings: servings,
          mealTypes: meal,
          cuisines: cuisines,
          ingredients: ings,
          lastServed: null,
        );
      }

      // 2) Last served per dish from production_plan
      if (dishIds.isNotEmpty) {
        final plans = await _client
            .from('production_plan')
            .select('dish_id, plan_date')
            .in_('dish_id', dishIds)
            .order('plan_date', ascending: false);

        final seen = <String>{};
        for (final p in List<Map<String, dynamic>>.from(plans)) {
          final did = p['dish_id'] as String?;
          if (did == null || seen.contains(did)) continue;
          final dtStr = p['plan_date']?.toString();
          final dt = (dtStr == null) ? null : DateTime.tryParse(dtStr);
          if (dt != null && base.containsKey(did)) {
            final b = base[did]!;
            base[did] = _DishVm(
              id: b.id,
              name: b.name,
              servings: b.servings,
              mealTypes: b.mealTypes,
              cuisines: b.cuisines,
              ingredients: b.ingredients,
              lastServed: dt,
            );
            seen.add(did);
          }
        }
      }

      setState(() {
        _all = base.values.toList();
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
    final filterByType = _mealFilters.isNotEmpty;

    _filtered = _all.where((d) {
      bool ok =
          q.isEmpty ||
          d.name.toLowerCase().contains(q) ||
          d.ingredients.any((n) => n.toLowerCase().contains(q));

      if (!ok) return false;

      if (filterByType) {
        final hasAny = d.mealTypes.any((t) => _mealFilters.contains(t));
        if (!hasAny) return false;
      }
      return true;
    }).toList();

    setState(() {});
  }

  String _ingredientsPreview(List<String> ings) {
    const cap = 12;
    if (ings.isEmpty) return 'No ingredients.';
    if (ings.length <= cap) return ings.join(', ');
    final head = ings.take(cap).join(', ');
    final rest = ings.length - cap;
    return '$head +$rest more';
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
                              if (v)
                                _mealFilters.add(t);
                              else
                                _mealFilters.remove(t);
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

  Widget _buildDishCard(_DishVm d) {
    final last = d.lastServed;
    final lastStr = (last == null)
        ? 'Never'
        : '${last.toLocal().toIso8601String().split("T").first}';
    return InkWell(
      onTap: () => _openRecipeBuilder(d),
      child: Card(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Title row
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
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

              if (d.mealTypes.isNotEmpty)
                Wrap(
                  spacing: 6,
                  children: d.mealTypes
                      .map(
                        (t) => Chip(
                          label: Text(t[0].toUpperCase() + t.substring(1)),
                        ),
                      )
                      .toList(),
                ),
              if (d.cuisines.isNotEmpty) ...[
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  children: d.cuisines
                      .map((c) => Chip(label: Text(c)))
                      .toList(),
                ),
              ],

              const SizedBox(height: 8),
              Text(
                _ingredientsPreview(d.ingredients),
                style: const TextStyle(color: Colors.black87),
              ),
              const SizedBox(height: 8),
              Text(
                'Last served: $lastStr',
                style: const TextStyle(color: Colors.grey),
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
    // Reload when you return so chips/ingredients reflect latest edits
    await _load();
  }

  Future<void> _onAddDish() async {
    // If you navigate to AddDishPage here, reload on return.
    await _load();
  }
}
