// ======================================================
// HOME NAVIGATION
// ------------------------------------------------------
// Purpose: Manages bottom navigation for all main pages
// (Clients, Ingredients, Dishes, Recipe Builder, Meal Planner, Diet Chart, Calorie Counter)
// ======================================================

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:provider/provider.dart';
import 'app_session.dart';

// ✅ Main app pages
import 'clients_page.dart';
import 'add_ingredient.dart';
import 'add_dish_selection.dart';
import 'recipe_builder.dart';
import 'meal_planner.dart';
import 'diet_chart_page.dart';
import 'calorie_counter_page.dart';
import 'staff_admin_page.dart';
import 'auth/client_home_page.dart';
import 'lead_requests_page.dart';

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

  Future<void> _openImpersonateDialog() async {
    final sb = Supabase.instance.client;

    List<Map<String, dynamic>> clients = [];
    try {
      final rows = await sb
          .from('clients')
          .select('id, full_name')
          .order('full_name');

      clients = List<Map<String, dynamic>>.from(rows as List);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Failed to load clients: $e')));
      return;
    }

    final picked = await showDialog<Map<String, dynamic>?>(
      context: context,
      builder: (ctx) {
        final searchCtrl = TextEditingController();
        List<Map<String, dynamic>> filtered = List.from(clients);

        void applyFilter(String q) {
          final qq = q.trim().toLowerCase();
          filtered = clients.where((c) {
            final name = (c['full_name'] ?? '').toString().toLowerCase();
            return name.contains(qq);
          }).toList();
        }

        return StatefulBuilder(
          builder: (ctx2, setDlg) => AlertDialog(
            title: const Text('View as client'),
            content: SizedBox(
              width: 420,
              height: 520,
              child: Column(
                children: [
                  TextField(
                    controller: searchCtrl,
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Search client...',
                    ),
                    onChanged: (v) => setDlg(() {
                      applyFilter(v);
                    }),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: ListView.builder(
                      itemCount: filtered.length,
                      itemBuilder: (_, i) {
                        final c = filtered[i];
                        final name = (c['full_name'] ?? 'Unnamed').toString();
                        return ListTile(
                          title: Text(name),
                          onTap: () => Navigator.pop(ctx2, c),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx2, null),
                child: const Text('Cancel'),
              ),
            ],
          ),
        );
      },
    );

    if (picked == null) return;

    final clientId = picked['id'].toString();
    final clientName = (picked['full_name'] ?? '').toString();

    // ✅ set impersonation
    context.read<AppSession>().impersonateClient(
      clientId: clientId,
      clientName: clientName,
    );
    await _openClientDashboardPreview();

    // Optional: jump back to Clients tab
    setState(() => _index = 0);
  }

  Future<void> _openClientDashboardPreview() async {
    final session = context.read<AppSession>();
    final clientId = session.actingClientId;

    if (clientId == null || clientId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No client selected for preview')),
      );
      return;
    }

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ClientHomePage(
          clientId: clientId,
          clientName: session.actingClientName,
          adminPreview: true, // ✅ important
        ),
      ),
    );
  }

  Widget _impersonationBanner(AppSession session) {
    final label = session.actingClientName ?? session.actingClientId ?? '';

    return Material(
      color: Colors.amber.shade100,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            const Icon(Icons.visibility, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Selected client: $label',
                style: const TextStyle(fontWeight: FontWeight.w600),
                overflow: TextOverflow.ellipsis,
              ),
            ),

            TextButton.icon(
              onPressed: _openClientDashboardPreview,
              icon: const Icon(Icons.open_in_new),
              label: const Text('Open'),
            ),

            const SizedBox(width: 6),

            TextButton.icon(
              onPressed: () => context.read<AppSession>().stopImpersonation(),
              icon: const Icon(Icons.close),
              label: const Text('Exit'),
            ),
          ],
        ),
      ),
    );
  }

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

    // 7 — Lead Requests / Notifications
    const LeadRequestsPage(),
  ];

  // ======================================================
  // BUILD
  // ======================================================
  @override
  Widget build(BuildContext context) {
    final session = context.watch<AppSession>();
    return Scaffold(
      appBar: AppBar(
        title: Text(
          session.isImpersonating
              ? 'NutriCore Admin (Client View)'
              : 'NutriCore Admin',
        ),
        actions: [
          IconButton(
            tooltip: session.isImpersonating
                ? 'Switch client'
                : 'View as client',
            icon: const Icon(Icons.switch_account),
            onPressed: _openImpersonateDialog,
          ),

          if (session.isImpersonating)
            IconButton(
              tooltip: 'Exit client view',
              icon: const Icon(Icons.logout),
              onPressed: () => context.read<AppSession>().stopImpersonation(),
            ),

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
      body: Column(
        children: [
          if (session.isImpersonating) _impersonationBanner(session),
          Expanded(
            child: IndexedStack(index: _index, children: _pages),
          ),
        ],
      ),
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
            icon: Icon(Icons.notifications_outlined),
            selectedIcon: Icon(Icons.notifications),
            label: 'Leads',
          ),
        ],
      ),
    );
  }
}
