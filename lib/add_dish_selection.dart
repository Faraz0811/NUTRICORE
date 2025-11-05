import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'recipe_builder.dart'; // for RecipeBuilderPage(initialDishId: …)
import 'add_dish_page.dart'; // for creating a new dish

class AddDishSelectionPage extends StatefulWidget {
  const AddDishSelectionPage({Key? key}) : super(key: key);

  @override
  State<AddDishSelectionPage> createState() => _AddDishSelectionPageState();
}

class _AddDishSelectionPageState extends State<AddDishSelectionPage> {
  final _client = Supabase.instance.client;
  final _searchCtrl = TextEditingController();

  // simple in‑memory filter for meal types
  String _mealFilter = 'all'; // all | breakfast | lunch | dinner | snack

  bool _loading = true;
  String? _error;
  List<_DishRow> _all = [];
  List<_DishRow> _filtered = [];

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
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await _client
          .from('v_dishes_for_app')
          .select('id,name,servings,meal_types,cuisine_tags,ingredient_names')
          .order('name', ascending: true);

      final data = List<Map<String, dynamic>>.from(rows);
      _all = data.map(_DishRow.fromMap).toList();
      _applyFilters();
    } catch (e) {
      _error = 'Failed to load dishes';
      _all = [];
      _filtered = [];
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _applyFilters() {
    final q = _searchCtrl.text.trim().toLowerCase();
    List<_DishRow> list = _all;

    // meal filter
    if (_mealFilter != 'all') {
      list = list
          .where(
            (d) =>
                d.mealTypes.map((s) => s.toLowerCase()).contains(_mealFilter),
          )
          .toList();
    }

    // search across name + tags
    if (q.isNotEmpty) {
      list = list.where((d) {
        final nameHit = d.name.toLowerCase().contains(q);
        final mtHit = d.mealTypes.any((t) => t.toLowerCase().contains(q));
        final ctHit = d.cuisineTags.any((t) => t.toLowerCase().contains(q));
        final ingHit = d.ingredientNames.any(
          (t) => t.toLowerCase().contains(q),
        );
        return nameHit || mtHit || ctHit || ingHit;
      }).toList();
    }

    setState(() => _filtered = list);
  }

  void _setMealFilter(String v) {
    setState(() => _mealFilter = v);
    _applyFilters();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Dishes')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: TextField(
              controller: _searchCtrl,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search dishes or tags…',
                border: OutlineInputBorder(),
              ),
            ),
          ),
          _MealFilterRow(current: _mealFilter, onChanged: _setMealFilter),
          const SizedBox(height: 8),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Center(child: Text(_error!))
                : _filtered.isEmpty
                ? const Center(child: Text('No dishes found.'))
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.separated(
                      physics: const AlwaysScrollableScrollPhysics(),
                      itemCount: _filtered.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                      itemBuilder: (context, i) {
                        final d = _filtered[i];
                        return InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () async {
                            // open Recipe Builder focused on this dish
                            await Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) =>
                                    RecipeBuilderPage(initialDishId: d.id),
                              ),
                            );
                            _load(); // refresh on return
                          },
                          child: Card(
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          d.name,
                                          style: Theme.of(
                                            context,
                                          ).textTheme.titleMedium,
                                        ),
                                      ),
                                      Text(
                                        'Serv: ${d.servings}',
                                        style: Theme.of(
                                          context,
                                        ).textTheme.bodySmall,
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  if (d.cuisineTags.isNotEmpty) ...[
                                    _ChipWrap(
                                      d.cuisineTags.map(_titleCase).toList(),
                                      icon: Icons.restaurant_menu,
                                    ),
                                    const SizedBox(height: 6),
                                  ],
                                  if (d.mealTypes.isNotEmpty) ...[
                                    _ChipWrap(
                                      d.mealTypes.map(_titleCase).toList(),
                                      icon: Icons.schedule,
                                    ),
                                    const SizedBox(height: 6),
                                  ],
                                  if (d.ingredientNames.isNotEmpty)
                                    Text(
                                      d.ingredientNames.join(', '),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(color: Colors.black54),
                                    )
                                  else
                                    Text(
                                      'No ingredients.',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(color: Colors.black45),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (_) => const AddDishPage()));
          _load();
        },
        icon: const Icon(Icons.add),
        label: const Text('Add dish'),
      ),
    );
  }
}

class _MealFilterRow extends StatelessWidget {
  final String current;
  final ValueChanged<String> onChanged;
  const _MealFilterRow({
    required this.current,
    required this.onChanged,
    Key? key,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    Widget btn(String k, String label) {
      final selected = current == k;
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: ChoiceChip(
          selected: selected,
          label: Text(label),
          onSelected: (_) => onChanged(k),
        ),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          btn('all', 'All'),
          btn('breakfast', 'Breakfast'),
          btn('lunch', 'Lunch'),
          btn('dinner', 'Dinner'),
          btn('snack', 'Snack'),
        ],
      ),
    );
  }
}

class _ChipWrap extends StatelessWidget {
  final List<String> texts;
  final IconData? icon;
  const _ChipWrap(this.texts, {this.icon, Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: -8,
      children: [
        if (icon != null)
          Padding(
            padding: const EdgeInsets.only(right: 2),
            child: Icon(icon, size: 16, color: Colors.black54),
          ),
        ...texts.map(
          (t) => Chip(
            label: Text(t),
            visualDensity: VisualDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ),
      ],
    );
  }
}

class _DishRow {
  final String id;
  final String name;
  final int servings;
  final List<String> mealTypes;
  final List<String> cuisineTags;
  final List<String> ingredientNames;

  _DishRow({
    required this.id,
    required this.name,
    required this.servings,
    required this.mealTypes,
    required this.cuisineTags,
    required this.ingredientNames,
  });

  factory _DishRow.fromMap(Map<String, dynamic> m) {
    List<String> _stringList(dynamic v) =>
        (v is List ? v : const []).map((e) => '$e').toList();

    return _DishRow(
      id: '${m['id']}',
      name: '${m['name']}',
      servings: int.tryParse('${m['servings']}') ?? 1,
      mealTypes: _stringList(m['meal_types']),
      cuisineTags: _stringList(m['cuisine_tags']),
      ingredientNames: _stringList(m['ingredient_names']),
    );
  }
}

String _titleCase(String s) {
  if (s.isEmpty) return s;
  final lower = s.toLowerCase();
  return lower[0].toUpperCase() + lower.substring(1);
}
