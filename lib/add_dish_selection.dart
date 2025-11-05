import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'add_dish.dart'
    show EditDishPage; // <- change if your edit page has a different class name

// ─────────────────────────────────────────────────────────────────────────────
// Model
// ─────────────────────────────────────────────────────────────────────────────
class _DishRow {
  final String id;
  final String name;
  final int totalServings;
  final List<String> mealTypes; // e.g. ['breakfast','lunch']
  final List<String> cuisineTags; // e.g. ['Italian','BBQ']
  List<String> previewIngredients;
  DateTime? lastServed;

  _DishRow({
    required this.id,
    required this.name,
    required this.totalServings,
    required this.mealTypes,
    required this.cuisineTags,
    this.previewIngredients = const [],
    this.lastServed,
  });

  factory _DishRow.fromMap(Map<String, dynamic> m) {
    List<String> _stringList(dynamic v) {
      if (v is List) {
        return v
            .whereType()
            .map((e) => (e as String?)?.trim() ?? '')
            .where((s) => s.isNotEmpty)
            .toList();
      }
      return const [];
    }

    return _DishRow(
      id: m['id'] as String,
      name: (m['name'] as String? ?? '').trim(),
      totalServings: (m['total_servings'] as num?)?.toInt() ?? 1,
      mealTypes: _stringList(m['meal_types'])
          .map((s) => s.toLowerCase()) // store normalized lowercase
          .toList(),
      cuisineTags: _stringList(m['cuisine_tags']),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Page
// ─────────────────────────────────────────────────────────────────────────────
class AddDishSelectionPage extends StatefulWidget {
  const AddDishSelectionPage({Key? key}) : super(key: key);

  @override
  State<AddDishSelectionPage> createState() => _AddDishSelectionPageState();
}

class _AddDishSelectionPageState extends State<AddDishSelectionPage> {
  final _client = Supabase.instance.client;

  bool _loading = true;
  String _query = '';
  String _mealFilter = 'All';

  List<_DishRow> _all = [];
  List<_DishRow> _visible = [];

  static const List<String> _mealTabs = [
    'All',
    'Breakfast',
    'Lunch',
    'Dinner',
    'Snack',
  ];

  @override
  void initState() {
    super.initState();
    _boot();
  }

  // ───────────────────────────────────────────────────────────────────────────
  // BATCHED loader (3 requests total)
  // ───────────────────────────────────────────────────────────────────────────
  Future<void> _boot() async {
    setState(() => _loading = true);
    try {
      // 1) All dishes (ordered)
      final dishesRes = await _client
          .from('dishes_new')
          .select('id, name, total_servings, meal_types, cuisine_tags')
          .order('name', ascending: true);

      final dishesMaps = List<Map<String, dynamic>>.from(dishesRes);
      final list = dishesMaps.map((m) => _DishRow.fromMap(m)).toList();

      // 2) Single fetch for all recipe item (dish_id, ingredient_id)
      final dishIds = list.map((d) => d.id).toList();
      Map<String, List<String>> dishToIngNames = {};
      if (dishIds.isNotEmpty) {
        final recRes = await _client
            .from('dishes_recipe')
            .select('dish_id, ingredient_id')
            .in_('dish_id', dishIds);
        final rec = List<Map<String, dynamic>>.from(recRes);

        // Gather all ingredient ids once
        final ingIds = rec
            .map((r) => r['ingredient_id'] as String)
            .toSet()
            .toList();

        // 3) Single fetch for all ingredient names
        Map<String, String> ingNameById = {};
        if (ingIds.isNotEmpty) {
          final ingRes = await _client
              .from('ingredients_uuid')
              .select('id, ingredient_name')
              .in_('id', ingIds);
          for (final m in List<Map<String, dynamic>>.from(ingRes)) {
            final id = m['id'] as String;
            final name = (m['ingredient_name'] as String?)?.trim();
            if (name != null && name.isNotEmpty) {
              ingNameById[id] = name;
            }
          }
        }

        // Build a compact preview (top 3 unique names) for each dish
        for (final r in rec) {
          final dId = r['dish_id'] as String;
          final iId = r['ingredient_id'] as String;
          final n = ingNameById[iId];
          if (n == null) continue;
          (dishToIngNames[dId] ??= []).add(n);
        }
        dishToIngNames.updateAll((_, names) => names.toSet().take(3).toList());
      }

      // Attach previews
      for (final d in list) {
        d.previewIngredients = dishToIngNames[d.id] ?? const [];
      }

      if (!mounted) return;
      setState(() {
        _all = list;
      });
      _refilter();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Failed to load dishes: $e')));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Filtering (search text + meal type)
  // ───────────────────────────────────────────────────────────────────────────
  void _refilter() {
    final q = _query.trim().toLowerCase();

    bool mealMatches(_DishRow d) {
      if (_mealFilter == 'All') return true;
      return d.mealTypes.contains(_mealFilter.toLowerCase());
    }

    bool textMatches(_DishRow d) {
      if (q.isEmpty) return true;
      if (d.name.toLowerCase().contains(q)) return true;
      if (d.cuisineTags.any((t) => t.toLowerCase().contains(q))) return true;
      if (d.previewIngredients.any((n) => n.toLowerCase().contains(q)))
        return true;
      return false;
    }

    final next = _all.where((d) => mealMatches(d) && textMatches(d)).toList();

    setState(() => _visible = next);
  }

  // ───────────────────────────────────────────────────────────────────────────
  // UI helpers
  // ───────────────────────────────────────────────────────────────────────────
  void _openDish(_DishRow d) async {
    final changed = await Navigator.of(
      context,
    ).push<bool>(MaterialPageRoute(builder: (_) => EditDishPage(dishId: d.id)));
    if (changed == true) {
      _boot();
    }
  }

  String _title(String s) {
    if (s.isEmpty) return s;
    return s[0].toUpperCase() + s.substring(1);
  }

  Widget _chipsWrap(List<String> items, {required Color color}) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: 6,
      runSpacing: -8,
      children: items
          .map(
            (t) => Chip(
              label: Text(_title(t)),
              visualDensity: VisualDensity.compact,
              labelStyle: const TextStyle(fontSize: 12),
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              backgroundColor: color.withOpacity(0.10),
            ),
          )
          .toList(),
    );
  }

  Widget _dishCard(_DishRow d) {
    final theme = Theme.of(context);
    final ingLine = d.previewIngredients.isEmpty
        ? 'No ingredients.'
        : d.previewIngredients.join(', ');

    final last = d.lastServed == null
        ? 'Never'
        : '${d.lastServed!.toLocal()}'.split(' ').first;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: InkWell(
        onTap: () => _openDish(d),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Title + servings
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      d.name,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    'Serv: ${d.totalServings}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.hintColor,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),

              // Ingredients preview
              Text(
                ingLine,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.hintColor,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 6),

              // Meal types chips
              _chipsWrap(
                d.mealTypes,
                color: Theme.of(context).colorScheme.primary,
              ),

              // Cuisine tags chips
              if (d.cuisineTags.isNotEmpty) ...[
                const SizedBox(height: 6),
                _chipsWrap(
                  d.cuisineTags,
                  color: Theme.of(context).colorScheme.secondary,
                ),
              ],

              const SizedBox(height: 6),
              Text(
                'Last served: $last',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.hintColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Build
  // ───────────────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Dishes'), centerTitle: true),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          // You already have a create page; update this to your create flow if needed
          // For now we just navigate to EditDishPage with a special 'new' flow not implemented.
          // You can keep your existing FAB logic instead of this block.
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Use the Add Dish screen you already wired.'),
            ),
          );
        },
        label: const Text('Add dish'),
        icon: const Icon(Icons.add),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                // Search
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                  child: TextField(
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Search dishes or ingredients...',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: (s) {
                      _query = s;
                      _refilter();
                    },
                  ),
                ),

                // Meal-type filters
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  child: Row(
                    children: _mealTabs.map((tab) {
                      final selected = _mealFilter == tab;
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(tab),
                          selected: selected,
                          onSelected: (_) {
                            setState(() => _mealFilter = tab);
                            _refilter();
                          },
                        ),
                      );
                    }).toList(),
                  ),
                ),

                const SizedBox(height: 6),

                // List
                Expanded(
                  child: _visible.isEmpty
                      ? Center(
                          child: Text(
                            _query.isEmpty && _mealFilter == 'All'
                                ? 'No dishes yet.'
                                : 'No results for your filters.',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.hintColor,
                            ),
                          ),
                        )
                      : ListView.builder(
                          itemCount: _visible.length,
                          itemBuilder: (_, i) => _dishCard(_visible[i]),
                        ),
                ),
              ],
            ),
    );
  }
}
