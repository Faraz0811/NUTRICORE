// ======================================================
// HOME NAVIGATION
// ------------------------------------------------------
// Purpose: Manages bottom navigation for all main pages
// (Clients, Ingredients, Dishes, Recipe Builder, Meal Planner, Diet Chart, Calorie Counter)
// ======================================================

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// ✅ Main app pages
import 'clients_page.dart';
import 'add_ingredient.dart';
import 'add_dish_selection.dart';
import 'recipe_builder.dart';
import 'meal_planner.dart';
import 'diet_chart_page.dart';
import 'calorie_counter_page.dart';
import 'staff_admin_page.dart';

// ======================================================
// STATEFUL NAVIGATION WIDGET
// ======================================================

class HomeNavigation extends StatefulWidget {
  const HomeNavigation({Key? key}) : super(key: key);

  @override
  State<HomeNavigation> createState() => _HomeNavigationState();
}

class _HomeNavigationState extends State<HomeNavigation> {
  int _index = 0; // ✅ Start on Clients tab by default

  late final List<Widget> _pages = <Widget>[
    // 0 — Clients
    const ClientsPage(),

    // 1 — Ingredients
    const AddIngredientPage(),

    // 2 — Dishes
    const AddDishSelectionPage(),

    // 3 — Recipe Builder (dish selection dialog)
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
                                        setState(() {
                                          _pages[3] = RecipeBuilderPage(
                                            initialDishId: dish['id'] as String,
                                          );
                                          _index = 3; // ✅ Switch correctly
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

    // 4 — Meal Planner
    const MealPlannerPage(),

    // 5 — Diet Chart
    const DietChartPage(),

    // 6 — Calorie Counter
    const CalorieCounterPage(),
  ];

  // ======================================================
  // BUILD
  // ======================================================
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('NutriCore Admin'),
        actions: [
          IconButton(
            tooltip: 'Staff Admin (Salary / Appraisal)',
            icon: const Icon(Icons.badge_outlined),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const StaffAdminPage()),
              );
            },
          ),
        ],
      ),
      body: IndexedStack(index: _index, children: _pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.people_outline),
            selectedIcon: Icon(Icons.people),
            label: 'Clients',
          ),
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
          NavigationDestination(
            icon: Icon(Icons.calendar_month_outlined),
            selectedIcon: Icon(Icons.calendar_month),
            label: 'Diet Chart',
          ),
          NavigationDestination(
            icon: Icon(Icons.local_fire_department_outlined),
            selectedIcon: Icon(Icons.local_fire_department),
            label: 'Calories',
          ),
        ],
      ),
    );
  }
}
