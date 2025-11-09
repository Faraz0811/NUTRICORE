import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AddIngredientPage extends StatefulWidget {
  const AddIngredientPage({Key? key}) : super(key: key);

  @override
  State<AddIngredientPage> createState() => _AddIngredientPageState();
}

class _AddIngredientPageState extends State<AddIngredientPage> {
  final _sb = Supabase.instance.client;

  List<Map<String, dynamic>> _all = [];
  List<Map<String, dynamic>> _filtered = [];
  bool _loading = true;
  String? _error;

  final _q = TextEditingController();
  String? _cat;
  String? _sto;

  static const _units = ['g', 'kg', 'ml', 'ltr', 'L', 'pcs'];
  static const _storageTypes = ['Dry', 'Fridge', 'Freezer'];
  static const _categories = [
    'Fruits',
    'Vegetables',
    'Grains & Legumes',
    'Dairy',
    'Meat & Poultry',
    'Fish & Seafood',
    'Oils & Fats',
    'Spices',
    'Condiments',
    'Others',
  ];

  @override
  void initState() {
    super.initState();
    _q.addListener(_applyFilters);
    _load();
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  // ---------------- Load & Filter ----------------

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await _sb
          .from('v_ingredients_full')
          .select(
            'id, ingredient_name, unit, cost_per_unit, vendor_id, vendor_ids, storage_type, category, calories, protein_g, carbs_g, fat_g, fiber_g, sodium_mg, calcium_mg, iron_mg',
          )
          .order('ingredient_name', ascending: true);

      _all = List<Map<String, dynamic>>.from(rows as List);
      _applyFilters();
    } catch (e) {
      _error = 'Load failed: $e';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _applyFilters() {
    final q = _q.text.trim().toLowerCase();
    final cat = (_cat ?? '').toLowerCase();
    final sto = (_sto ?? '').toLowerCase();

    bool matches(Map<String, dynamic> r) {
      final name = (r['ingredient_name'] ?? '').toString().toLowerCase();

      final vendors = <String>{
        if ((r['vendor_id'] ?? '').toString().trim().isNotEmpty)
          (r['vendor_id'] as String).toLowerCase(),
        ...((r['vendor_ids'] is List)
            ? (r['vendor_ids'] as List)
                  .map((e) => e?.toString().toLowerCase())
                  .whereType<String>()
            : const Iterable<String>.empty()),
      };

      final vTxt = vendors.join(', ');
      final catOk =
          cat.isEmpty || (r['category'] ?? '').toString().toLowerCase() == cat;
      final stoOk =
          sto.isEmpty ||
          (r['storage_type'] ?? '').toString().toLowerCase() == sto;

      final qOk =
          q.isEmpty ||
          name.contains(q) ||
          vTxt.contains(q); // search by name/vendors

      return catOk && stoOk && qOk;
    }

    _filtered = _all.where(matches).toList();
    if (mounted) setState(() {});
  }

  // ---------------- Delete ----------------

  Future<void> _delete(String id) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete ingredient?'),
        content: const Text(
          'This will also remove it from any linked recipes.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _sb.from('v_ingredients_full').delete().eq('id', id);
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Deleted')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Delete failed: $e')));
    }
  }

  // ---------------- UI ----------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Ingredients'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: _load,
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(56),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            child: TextField(
              controller: _q,
              decoration: InputDecoration(
                hintText: 'Search ingredients or vendors…',
                prefixIcon: const Icon(Icons.search),
                isDense: true,
                filled: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () {},
        icon: const Icon(Icons.add),
        label: const Text('Add ingredient'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: _cat,
                    isDense: true,
                    hint: const Text('Category'),
                    items: _categories
                        .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                        .toList(),
                    onChanged: (v) {
                      setState(() => _cat = v);
                      _applyFilters();
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: _sto,
                    isDense: true,
                    hint: const Text('Storage'),
                    items: _storageTypes
                        .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                        .toList(),
                    onChanged: (v) {
                      setState(() => _sto = v);
                      _applyFilters();
                    },
                  ),
                ),
                IconButton(
                  tooltip: 'Clear filters',
                  icon: const Icon(Icons.clear_all),
                  onPressed: () {
                    setState(() {
                      _cat = null;
                      _sto = null;
                      _q.clear();
                    });
                    _applyFilters();
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(_error!, textAlign: TextAlign.center),
                    ),
                  )
                : _filtered.isEmpty
                ? const Center(child: Text('No ingredients found.'))
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
                      itemCount: _filtered.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, i) {
                        final r = _filtered[i];
                        final name = (r['ingredient_name'] ?? '').toString();
                        final unit = (r['unit'] ?? '').toString();
                        final cost = r['cost_per_unit'];
                        final storage = (r['storage_type'] ?? '').toString();
                        final category = (r['category'] ?? '').toString();

                        final calories = r['calories'] ?? 0;
                        final protein = r['protein_g'] ?? 0;
                        final carbs = r['carbs_g'] ?? 0;
                        final fat = r['fat_g'] ?? 0;
                        final fiber = r['fiber_g'] ?? 0;
                        final sodium = r['sodium_mg'] ?? 0;
                        final calcium = r['calcium_mg'] ?? 0;
                        final iron = r['iron_mg'] ?? 0;

                        return Card(
                          child: ListTile(
                            title: Text(name),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Unit: ${unit.isEmpty ? '-' : unit} • Cost: ${cost ?? '-'}',
                                ),
                                Text(
                                  'Category: ${category.isEmpty ? '-' : category} • Storage: ${storage.isEmpty ? '-' : storage}',
                                ),
                                const SizedBox(height: 6),

                                // Macros styled per gram
                                Wrap(
                                  spacing: 12,
                                  runSpacing: 4,
                                  children: [
                                    _iconText(
                                      Icons.local_fire_department,
                                      'Cal: ${(calories / 100).toStringAsFixed(2)} / g',
                                      Colors.orange,
                                    ),
                                    _iconText(
                                      Icons.fitness_center,
                                      'P: ${(protein / 100).toStringAsFixed(2)} g',
                                      Colors.green,
                                    ),
                                    _iconText(
                                      Icons.bubble_chart,
                                      'C: ${(carbs / 100).toStringAsFixed(2)} g',
                                      Colors.blue,
                                    ),
                                    _iconText(
                                      Icons.water_drop,
                                      'F: ${(fat / 100).toStringAsFixed(2)} g',
                                      Colors.purple,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),

                                // Micros styled
                                Wrap(
                                  spacing: 12,
                                  runSpacing: 4,
                                  children: [
                                    _iconText(
                                      Icons.spa,
                                      'Fiber: ${(fiber / 100).toStringAsFixed(2)} g',
                                      Colors.teal,
                                    ),
                                    _iconText(
                                      Icons.kitchen,
                                      'Na: ${(sodium / 100).toStringAsFixed(2)} mg',
                                      Colors.blueGrey,
                                    ),
                                    _iconText(
                                      Icons.local_drink,
                                      'Ca: ${(calcium / 100).toStringAsFixed(2)} mg',
                                      Colors.indigo,
                                    ),
                                    _iconText(
                                      Icons.bloodtype,
                                      'Fe: ${(iron / 100).toStringAsFixed(2)} mg',
                                      Colors.redAccent,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            trailing: Wrap(
                              spacing: 4,
                              children: [
                                IconButton(
                                  tooltip: 'Edit',
                                  icon: const Icon(
                                    Icons.edit,
                                    color: Colors.blue,
                                  ),
                                  onPressed: () {},
                                ),
                                IconButton(
                                  tooltip: 'Delete',
                                  icon: const Icon(
                                    Icons.delete,
                                    color: Colors.red,
                                  ),
                                  onPressed: () => _delete(r['id'] as String),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _iconText(IconData icon, String text, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: color, size: 18),
        const SizedBox(width: 4),
        Text(
          text,
          style: TextStyle(color: color, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}
