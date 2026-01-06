// ======================================================
// CALORIE COUNTER + CLIENT PREFERENCES TEST PAGE (v1)
// ------------------------------------------------------
// This is a sandbox page to test:
//  ✔ Dish selection with popup search
//  ✔ Per-serving nutrition totals (calories, macros)
//  ✔ Client preferences engine: liked / disliked dishes,
//    avoided ingredients, avoided categories & cuisines
//  ✔ Alerts on dish selection (RED/YELLOW/PURPLE/GREEN)
//  ✔ Preferences summary button + popup
// ======================================================

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class CalorieCounterPage extends StatefulWidget {
  const CalorieCounterPage({Key? key}) : super(key: key);

  @override
  State<CalorieCounterPage> createState() => _CalorieCounterPageState();
}

class _CalorieCounterPageState extends State<CalorieCounterPage> {
  final _sb = Supabase.instance.client;

  List<Map<String, dynamic>> _dishes = [];

  // Selected dishes with servings
  List<_SelectedDish> _selected = [];

  bool _loading = true;

  // ======================================================
  // 🔵 HARD-CODED PREFERENCES (for TESTING)
  // Later these will load from clients table.
  // ======================================================
  Map<String, dynamic> testPreferences = {
    'liked_dishes': ['ACHARI CHICKEN'],
    'disliked_dishes': ['ALOO QEEMA'],
    'avoided_ingredients': ['GINGER', 'PEANUTS'],
    'avoided_categories': ['DESSERT'],
    'avoided_cuisines': ['ITALIAN'],
    'notes': 'Client dislikes sour foods. Avoid heavy dinners.',
  };

  // ======================================================
  // LOAD DISH MASTER LIST
  // ======================================================
  @override
  void initState() {
    super.initState();
    _loadDishes();
  }

  Future<void> _loadDishes() async {
    setState(() => _loading = true);
    try {
      final rows = await _sb
          .from('dishes_new')
          .select('''
      id,
      name,
      calories,
      protein_g,
      carbs_g,
      fat_g,
      fiber_g,
      sodium_mg,
      calcium_mg,
      iron_mg,
      default_servings
    ''')
          .order('name');
      _dishes = List<Map<String, dynamic>>.from(rows);
    } catch (e) {
      debugPrint("Error loading dishes: $e");
    } finally {
      setState(() => _loading = false);
    }
  }

  // ======================================================
  // DISH SEARCH POPUP
  // ======================================================
  Future<Map<String, dynamic>?> _pickDishDialog() async {
    final searchCtrl = TextEditingController();
    List<Map<String, dynamic>> filtered = List.from(_dishes);

    return showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSB) => AlertDialog(
          title: const Text("Select Dish"),
          content: SizedBox(
            width: 380,
            height: 500,
            child: Column(
              children: [
                TextField(
                  controller: searchCtrl,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: "Search dish…",
                  ),
                  onChanged: (q) {
                    setSB(() {
                      filtered = _dishes
                          .where(
                            (d) =>
                                d['name'].toString().toLowerCase().contains(q),
                          )
                          .toList();
                    });
                  },
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: ListView.builder(
                    itemCount: filtered.length,
                    itemBuilder: (_, i) {
                      final d = filtered[i];
                      return ListTile(
                        title: Text(d['name']),
                        subtitle: Text(
                          "${d['calories'].toStringAsFixed(0)} kcal per serving",
                        ),
                        onTap: () => Navigator.pop(ctx, d),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ======================================================
  // PREFERENCE CHECK ENGINE
  // Returns:
  //   NONE  → OK
  //   LIKE  → GREEN
  //   DISLIKE → RED
  //   INGREDIENT_ALERT → YELLOW
  //   CATEGORY_ALERT → PURPLE
  // ======================================================
  String getPreferenceStatus(Map<String, dynamic> dish) {
    final name = dish['name'].toString();
    final ingredients = List<String>.from(dish['ingredients'] ?? []);
    final category = dish['category']?.toString() ?? '';
    final cuisine = dish['cuisine']?.toString() ?? '';

    // 1. DISLIKED DISH
    if (testPreferences['disliked_dishes'].contains(
      name.toUpperCase().trim(),
    )) {
      return "DISLIKE";
    }

    // 2. AVOIDED INGREDIENTS
    for (final a in testPreferences['avoided_ingredients']) {
      if (ingredients.any(
        (ing) =>
            ing.toString().toUpperCase().contains(a.toString().toUpperCase()),
      )) {
        return "INGREDIENT_ALERT";
      }
    }

    // 3. AVOIDED CATEGORY
    for (final c in testPreferences['avoided_categories']) {
      if (category.toUpperCase() == c.toUpperCase()) {
        return "CATEGORY_ALERT";
      }
    }

    // 4. AVOIDED CUISINE
    for (final c in testPreferences['avoided_cuisines']) {
      if (cuisine.toUpperCase() == c.toUpperCase()) {
        return "CATEGORY_ALERT";
      }
    }

    // 5. LIKED DISH
    if (testPreferences['liked_dishes'].contains(name.toUpperCase().trim())) {
      return "LIKE";
    }

    return "NONE";
  }

  // Alert color mapping
  Color badgeColorFor(String status) {
    switch (status) {
      case "DISLIKE":
        return Colors.red;
      case "INGREDIENT_ALERT":
        return Colors.orange;
      case "CATEGORY_ALERT":
        return Colors.purple;
      case "LIKE":
        return Colors.green;
      default:
        return Colors.grey.shade400;
    }
  }

  // ======================================================
  // CALCULATE TOTAL NUTRITION
  // ======================================================
  Map<String, double> _calculateTotals() {
    double cal = 0, p = 0, c = 0, f = 0;

    for (final item in _selected) {
      final d = item.dish;
      final s = item.servings.toDouble();

      cal += (d['calories'] ?? 0) * s;
      p += (d['protein_g'] ?? 0) * s;
      c += (d['carbs_g'] ?? 0) * s;
      f += (d['fat_g'] ?? 0) * s;
    }

    return {'cal': cal, 'p': p, 'c': c, 'f': f};
  }

  // ======================================================
  // PREFERENCES POPUP
  // ======================================================
  void _openPreferencesPopup() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Client Preferences"),
        content: SizedBox(
          width: 420,
          height: 500,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _prefGroup("Liked Dishes", testPreferences['liked_dishes']),
                _prefGroup(
                  "Disliked Dishes",
                  testPreferences['disliked_dishes'],
                ),
                _prefGroup(
                  "Avoid Ingredients",
                  testPreferences['avoided_ingredients'],
                ),
                _prefGroup(
                  "Avoid Categories",
                  testPreferences['avoided_categories'],
                ),
                _prefGroup(
                  "Avoid Cuisines",
                  testPreferences['avoided_cuisines'],
                ),
                const SizedBox(height: 10),
                Text(
                  "Notes:",
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                ),
                Text(
                  testPreferences['notes'],
                  style: const TextStyle(fontSize: 13),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("Close"),
          ),
        ],
      ),
    );
  }

  Widget _prefGroup(String title, List items) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          children: items
              .map<Widget>(
                (e) => Chip(
                  label: Text(
                    e.toString(),
                    style: const TextStyle(color: Colors.white),
                  ),
                  backgroundColor: Colors.blueGrey,
                ),
              )
              .toList(),
        ),
        const SizedBox(height: 12),
      ],
    );
  }

  // ======================================================
  // UI STARTS HERE
  // ======================================================
  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final totals = _calculateTotals();
    final cal = totals['cal']!;
    final p = totals['p']!;
    final carbs = totals['c']!;
    final fat = totals['f']!;
    final macroTotal = p + carbs + fat;

    final pPct = macroTotal > 0 ? ((p / macroTotal) * 100).toDouble() : 0.0;
    final cPct = macroTotal > 0 ? ((carbs / macroTotal) * 100).toDouble() : 0.0;
    final fPct = macroTotal > 0 ? ((fat / macroTotal) * 100).toDouble() : 0.0;
    return Scaffold(
      appBar: AppBar(
        title: const Text("Preferences Test + Calorie Counter"),
        actions: [
          IconButton(
            icon: const Icon(Icons.person),
            tooltip: "View Client Preferences",
            onPressed: _openPreferencesPopup,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: const Text("Add Dish"),
        onPressed: () async {
          final dish = await _pickDishDialog();
          if (dish != null) {
            setState(() {
              _selected.add(_SelectedDish(dish: dish, servings: 1));
            });
          }
        },
      ),

      body: Column(
        children: [
          // ======================================================
          // SELECTED DISHES LIST
          // ======================================================
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(12),
              children: [
                for (int i = 0; i < _selected.length; i++)
                  _dishRow(i, _selected[i]),
              ],
            ),
          ),

          // ======================================================
          // DAILY TOTAL NUTRITION SUMMARY
          // ======================================================
          Container(
            padding: const EdgeInsets.all(16),
            color: Colors.grey.shade100,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "Total Calories: ${cal.toStringAsFixed(0)} kcal",
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  "Protein: ${p.toStringAsFixed(1)}g  |  "
                  "Carbs: ${carbs.toStringAsFixed(1)}g  |  "
                  "Fat: ${fat.toStringAsFixed(1)}g",
                  style: const TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          _macroBar(pPct.toDouble(), Colors.green),
                          _macroBar(cPct.toDouble(), Colors.blue),
                          _macroBar(fPct.toDouble(), Colors.purple),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ======================================================
  // SINGLE DISH ROW + PREFERENCE ALERT BADGES
  // ======================================================
  Widget _dishRow(int index, _SelectedDish item) {
    final pref = getPreferenceStatus(item.dish);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            // Dish name + colored badge
            Expanded(
              flex: 6,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      item.dish['name'],
                      style: const TextStyle(fontSize: 16),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: badgeColorFor(pref),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      pref == "NONE"
                          ? ""
                          : pref == "DISLIKE"
                          ? "X"
                          : pref == "LIKE"
                          ? "♥"
                          : "!",
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                ],
              ),
            ),

            // Servings input
            Expanded(
              flex: 3,
              child: TextFormField(
                initialValue: item.servings.toString(),
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: "Servings",
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                onChanged: (v) {
                  final sv = int.tryParse(v) ?? 1;
                  setState(() => item.servings = sv);
                },
              ),
            ),

            IconButton(
              icon: const Icon(Icons.delete, color: Colors.redAccent),
              onPressed: () => setState(() => _selected.removeAt(index)),
            ),
          ],
        ),
      ),
    );
  }

  // Macro bar segments
  Widget _macroBar(double percent, Color color) {
    final flex = percent.isNaN || percent <= 0 ? 1 : percent.round();
    return Expanded(
      flex: flex,
      child: Container(height: 12, color: color.withOpacity(0.85)),
    );
  }
}

// ======================================================
// MODEL FOR SELECTED DISH
// ======================================================
class _SelectedDish {
  Map<String, dynamic> dish;
  int servings;

  _SelectedDish({required this.dish, required this.servings});
}
