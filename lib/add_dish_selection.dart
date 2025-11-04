import 'dart:async';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// Navigate to the Recipe Builder (supabase version living in add_dish.dart)
import 'add_dish.dart' show AddDishIngredientPage;

class AddDishSelectionPage extends StatefulWidget {
  const AddDishSelectionPage({Key? key}) : super(key: key);

  @override
  State<AddDishSelectionPage> createState() => _AddDishSelectionPageState();
}

/* ---------- Simple view models for the page ---------- */

class _RecipeLine {
  final String ingredientName;
  final num? qty;
  const _RecipeLine({required this.ingredientName, this.qty});
}

class _DishVm {
  final String id;
  final String name;
  final int servings;
  final List<_RecipeLine> lines;
  const _DishVm({
    required this.id,
    required this.name,
    required this.servings,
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

  /* ---------- Data load (single query with nested relations) ---------- */
  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      // One round trip: dishes with their recipe rows + ingredient names.
      final resp = await _client
          .from('dishes_new')
          .select('''
            id,
            name,
            total_servings,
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

        final recipeRows = (row['dishes_recipe'] as List?) ?? const [];
        final lines = recipeRows.map<_RecipeLine>((r) {
          final ing = r['ingredients_uuid'] as Map<String, dynamic>?;
          final ingName =
              (ing?['ingredient_name'] as String?)?.trim() ?? 'Unknown';
          final qty = r['quantity_required'] as num?;
          return _RecipeLine(ingredientName: ingName, qty: qty);
        }).toList();

        return _DishVm(id: id, name: name, servings: servings, lines: lines);
      }).toList();

      setState(() {
        _all = dishes;
        _applyFilter(); // initialize _filtered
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

  /* ---------- Search (local, debounced) ---------- */

  void _onSearchChanged() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 120), _applyFilter);
  }

  void _applyFilter() {
    final q = _searchCtrl.text.trim().toLowerCase();
    if (q.isEmpty) {
      setState(() => _filtered = List<_DishVm>.from(_all));
      return;
    }

    // Match on dish name or any ingredient name.
    final res = _all.where((d) {
      if (d.name.toLowerCase().contains(q)) return true;
      for (final line in d.lines) {
        if (line.ingredientName.toLowerCase().contains(q)) return true;
      }
      return false;
    }).toList();

    setState(() => _filtered = res);
  }

  /* ---------- UI ---------- */

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Dishes'),
        centerTitle: true,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(56),
          child: Padding(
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
              Text('Total Servings: ${dish.servings}'),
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
    // If you have a proper AddDishPage, navigate there.
    // After returning, reload list so the new dish appears.
    final created = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const _AddDishPlaceholder()),
    );
    if (created != null) await _load();
  }
}

/* placeholder only – replace with your real AddDishPage if you want */
class _AddDishPlaceholder extends StatelessWidget {
  const _AddDishPlaceholder({Key? key}) : super(key: key);
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Add Dish')),
      body: const Center(child: Text('Hook up your real AddDishPage here.')),
    );
  }
}
