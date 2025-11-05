import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'recipe_builder.dart';

class AddDishPage extends StatefulWidget {
  const AddDishPage({Key? key, this.dishId}) : super(key: key);
  final String? dishId;

  @override
  State<AddDishPage> createState() => _AddDishPageState();
}

class _AddDishPageState extends State<AddDishPage> {
  final _sb = Supabase.instance.client;

  final _name = TextEditingController();
  final _servCtrl = TextEditingController(text: '1');

  // selections
  final Set<String> _meals = {}; // breakfast/lunch/dinner/snack
  final Set<String> _cuisines = {}; // predefined + custom
  final _customCuisine = TextEditingController();

  bool _loading = false;

  static const _mealOptions = ['breakfast', 'lunch', 'dinner', 'snack'];

  static const _cuisineOptions = [
    'continental',
    'fast food',
    'chinese',
    'thai',
    'mexican',
    'indian',
    'pakistani',
    'middle eastern',
    'bbq',
    'vegan',
    'dessert',
    'beverage',
  ];

  @override
  void initState() {
    super.initState();
    if (widget.dishId != null) {
      _loadDish(widget.dishId!);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _servCtrl.dispose();
    _customCuisine.dispose();
    super.dispose();
  }

  Future<void> _loadDish(String id) async {
    setState(() => _loading = true);
    try {
      final rows = await _sb
          .from('dishes_new')
          .select('name,total_servings,meal_types,cuisine_tags')
          .eq('id', id)
          .limit(1);

      if (rows is List && rows.isNotEmpty) {
        final r = rows.first as Map<String, dynamic>;
        _name.text = (r['name'] ?? '').toString();
        _servCtrl.text = ((r['total_servings'] ?? 1) as int).toString();

        final meals = _asList(r['meal_types']);
        final cuisines = _asList(r['cuisine_tags']);

        _meals
          ..clear()
          ..addAll(meals.map((e) => e.toLowerCase()));
        _cuisines
          ..clear()
          ..addAll(cuisines.map((e) => e.toLowerCase()));
      }
    } catch (_) {
      // ignore and let user edit
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  static List<String> _asList(dynamic v) {
    if (v == null) return const [];
    if (v is List) return v.map((e) => e.toString()).toList();
    final s = v.toString().replaceAll(RegExp(r'^\{|\}$'), '');
    if (s.trim().isEmpty) return const [];
    return s.split(',').map((e) => e.trim().replaceAll('"', '')).toList();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final serv = int.tryParse(_servCtrl.text.trim()) ?? 1;

    // merge meals + cuisines (+ optional one-off)
    final custom = _customCuisine.text.trim().toLowerCase();
    final tags = <String>{..._meals, ..._cuisines};
    if (custom.isNotEmpty) tags.add(custom);

    if (name.isEmpty) {
      _snack('Dish name is required');
      return;
    }

    setState(() => _loading = true);
    try {
      if (widget.dishId == null) {
        // insert new
        final inserted = await _sb
            .from('dishes_new')
            .insert({
              'name': name,
              'total_servings': serv,
              'meal_types': tags.toList(),
              'cuisine_tags': tags.toList(), // mirror for now
            })
            .select('id')
            .limit(1);

        final id = (inserted as List).first['id'].toString();
        if (!mounted) return;
        _snack('Dish saved');
        // jump to Recipe Builder for ingredients/tweaks
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => RecipeBuilderPage(initialDishId: id),
          ),
        );
        if (mounted) Navigator.of(context).pop(true);
      } else {
        // update existing
        await _sb
            .from('dishes_new')
            .update({
              'name': name,
              'total_servings': serv,
              'meal_types': tags.toList(),
              'cuisine_tags': tags.toList(), // mirror for now
            })
            .eq('id', widget.dishId!);
        if (!mounted) return;
        _snack('Dish updated');
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) _snack('Save failed: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _snack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.dishId == null ? 'Add Dish' : 'Edit Dish'),
      ),
      floatingActionButton: _loading
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FloatingActionButton.extended(
                  heroTag: 'save',
                  onPressed: _save,
                  icon: const Icon(Icons.save),
                  label: const Text('Save'),
                ),
                const SizedBox(height: 12),
                if (widget.dishId != null)
                  FloatingActionButton.extended(
                    heroTag: 'manage',
                    onPressed: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) =>
                              RecipeBuilderPage(initialDishId: widget.dishId),
                        ),
                      );
                    },
                    icon: const Icon(Icons.list_alt),
                    label: const Text('Manage ingredients'),
                  ),
              ],
            ),
      body: AbsorbPointer(
        absorbing: _loading,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextField(
              controller: _name,
              decoration: const InputDecoration(
                labelText: 'Dish name',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _servCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Default servings',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 20),

            // Meal types
            Text('Meal types', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: -8,
              children: _mealOptions
                  .map(
                    (m) => FilterChip(
                      label: Text(_cap(m)),
                      selected: _meals.contains(m),
                      onSelected: (sel) {
                        setState(() {
                          if (sel) {
                            _meals.add(m);
                          } else {
                            _meals.remove(m);
                          }
                        });
                      },
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 20),

            // Cuisines (we will store together with meals)
            Text(
              'Cuisine tags (stored with meal types)',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: -8,
              children: _cuisineOptions
                  .map(
                    (c) => FilterChip(
                      label: Text(_cap(c)),
                      selected: _cuisines.contains(c),
                      onSelected: (sel) {
                        setState(() {
                          if (sel) {
                            _cuisines.add(c);
                          } else {
                            _cuisines.remove(c);
                          }
                        });
                      },
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _customCuisine,
                    decoration: const InputDecoration(
                      labelText: 'Add a custom cuisine',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: 'Add',
                  onPressed: () {
                    final v = _customCuisine.text.trim().toLowerCase();
                    if (v.isNotEmpty) {
                      setState(() {
                        _cuisines.add(v);
                        _customCuisine.clear();
                      });
                    }
                  },
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
            const SizedBox(height: 80),
          ],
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
