import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// ✅ Your existing imports
import 'add_ingredient.dart';
import 'add_dish_selection.dart';
import 'recipe_builder.dart';
import 'meal_planner.dart'; // ✅ new import for Meal Planner page

class HomeNavigation extends StatefulWidget {
  const HomeNavigation({Key? key}) : super(key: key);

  @override
  State<HomeNavigation> createState() => _HomeNavigationState();
}

class _HomeNavigationState extends State<HomeNavigation> {
  int _index = 1; // start on Dishes tab

  late final List<Widget> _pages = <Widget>[
    // 0 — Ingredients
    const AddIngredientPage(),

    // 1 — Dishes
    const AddDishSelectionPage(),

    // 2 — Recipe Builder (with dish selection popup)
    Builder(
      builder: (context) => Center(
        child: ElevatedButton.icon(
          icon: const Icon(Icons.restaurant_menu),
          label: const Text('Select a dish to open Recipe Builder'),
          style: ElevatedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
            textStyle: const TextStyle(fontSize: 16),
          ),
          onPressed: () async {
            final client = Supabase.instance.client;
            try {
              final dishes = await client
                  .from('dishes_new')
                  .select('id, name')
                  .order('name');

              if (!context.mounted) return;

              showDialog(
                context: context,
                builder: (ctx) {
                  List<Map<String, dynamic>> filtered =
                      List<Map<String, dynamic>>.from(dishes);
                  final searchCtrl = TextEditingController();

                  void filterList(String query) {
                    setState(() {
                      filtered = List<Map<String, dynamic>>.from(dishes)
                          .where(
                            (d) => d['name'].toString().toLowerCase().contains(
                              query.toLowerCase(),
                            ),
                          )
                          .toList();
                    });
                  }

                  return StatefulBuilder(
                    builder: (context, setState) => AlertDialog(
                      title: const Text('Select Dish'),
                      content: SizedBox(
                        width: 300,
                        height: 450,
                        child: Column(
                          children: [
                            TextField(
                              controller: searchCtrl,
                              decoration: const InputDecoration(
                                prefixIcon: Icon(Icons.search),
                                hintText: 'Search dish...',
                                isDense: true,
                              ),
                              onChanged: filterList,
                            ),
                            const SizedBox(height: 8),
                            Expanded(
                              child: ListView(
                                children: [
                                  for (final dish in filtered)
                                    ListTile(
                                      title: Text(dish['name']),
                                      onTap: () {
                                        Navigator.pop(ctx);
                                        // 🧭 Load selected dish into Recipe Builder
                                        setState(() {
                                          _pages[2] = RecipeBuilderPage(
                                            initialDishId: dish['id'] as String,
                                          );
                                          _index = 2; // switch to the tab
                                        });
                                      },
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              );
            } catch (e) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Failed to load dishes: $e')),
              );
            }
          },
        ),
      ),
    ),

    // 3 — Meal Planner
    const MealPlannerPage(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(index: _index, children: _pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.inventory_2_outlined),
            selectedIcon: Icon(Icons.inventory_2),
            label: 'Ingredients',
          ),
          NavigationDestination(
            icon: Icon(Icons.restaurant_menu_outlined),
            selectedIcon: Icon(Icons.restaurant_menu),
            label: 'Dishes',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long),
            label: 'Recipe Builder',
          ),
          NavigationDestination(
            icon: Icon(Icons.event_note_outlined),
            selectedIcon: Icon(Icons.event_note),
            label: 'Meal Planner',
          ),
        ],
      ),
    );
  }
}
