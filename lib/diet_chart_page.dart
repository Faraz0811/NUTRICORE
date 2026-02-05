// ======================================================
// DIET CHART PAGE — Multi-Client + Daily Nutrition Summary
// ------------------------------------------------------
// - Multiple dishes per meal (Add/Remove per client)
// - Bulk assignment for selected clients
// - Per-dish servings + preset (Non-Spicy, Mild, etc.)
// - Per-client daily calories + macros + micros
// - Macronutrient ratio bar (Protein / Carbs / Fat)
// - Searchable dish picker (popup dialog)
// ======================================================

import 'dart:convert'; // ⭐ for jsonEncode/jsonDecode (meal-set signatures & templates)

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'delivery_report_page.dart';
import 'kitchen_summary_page.dart';
import 'kitchen_summary_multi.dart';
import 'rating/rate_meal_page.dart';
import 'day_menu_state.dart';
import 'intake_wizard/client_form_wizard.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/intl.dart';

enum _SelectionFilter { all, selectedOnly, unselectedOnly }

enum _DishPickMode { menuOnly, allDishes }

class DietChartPage extends StatefulWidget {
  const DietChartPage({Key? key}) : super(key: key);

  @override
  State<DietChartPage> createState() => _DietChartPageState();
}

class _DietChartPageState extends State<DietChartPage> {
  final _sb = Supabase.instance.client;

  List<Map<String, dynamic>> _clients = [];
  List<Map<String, dynamic>> _riders = [];
  List<Map<String, dynamic>> _dishes = [];

  // ⭐ dish_id -> name (fast lookup; avoids repeated list scanning)
  final Map<String, String> _dishNameById = {};
  // ⭐ client_id -> full_name (fast lookup for meal set UI)
  final Map<String, String> _clientNameById = {};

  // ⭐ Previous-days dishes per client:
  // client_id -> (dishName -> total servings for that day)
  // client_id -> meal_number -> (dishName -> total servings)
  Map<String, Map<int, Map<String, double>>> _prevDay1MealsByClient =
      {}; // date-1
  Map<String, Map<int, Map<String, double>>> _prevDay2MealsByClient =
      {}; // date-2  // ⭐ NEW: client groups (same tables as ClientsPage)
  List<Map<String, dynamic>> _clientGroups = [];
  // client_id -> set of group_ids
  final Map<String, Set<String>> _clientGroupIds = {};
  // All dishes that appear anywhere in the plan for the selected date
  final Set<String> _todayDishIds = <String>{};

  // client_id -> meal_number (1–4) -> _MealEdit
  final Map<String, Map<int, _MealEdit>> _clientMeals = {};
  final Set<String> _expanded = {};
  final Set<String> _selected = {};

  /// Ingredient ratings for all clients.
  /// key: "<clientId>::<ingredientId>"  value: rating int (1..4)
  /// 1 = Okay, 2 = Less, 3 = Not at all, 4 = Allergic
  final Map<String, int> _ingredientRatings = {};

  String _ingredientRatingKey(String clientId, String ingredientId) =>
      '$clientId::$ingredientId';

  // ⭐ Menu rating cache: "<clientId>::<dishId>" -> rating ('loved','liked',...)
  final Map<String, String> _menuRatings = {};
  String _menuRatingKey(String clientId, String dishId) => '$clientId::$dishId';

  DateTime _selectedDate = DateTime.now();
  bool _loading = true;
  bool _dirty = false; // ⭐ tracks unsaved changes
  String _search = '';
  String? _selectedRiderId;
  String? _selectedGroupId; // ⭐ NEW
  // ⭐ NEW: Dish filter (today's plan)
  // If set: show only clients who have this dish anywhere in today's plan.
  String? _filterDishId;

  bool _showInactiveClients = false;
  bool _alertFilterOnly = false; // ⭐ NEW: show only clients that have alerts
  // ⭐ NEW: History Filter Variables
  // ⭐ NEW: Selection filter (All / Selected / Unselected)
  // ======================================================
  // ⭐ Collapsible top sections
  // ======================================================
  bool _controlsExpanded = true; // Filters + actions
  bool _todayMenuExpanded =
      false; // Today's menu (I recommend default collapsed)
  bool _mealSetsExpanded = false; // Meal sets (I recommend default collapsed
  _SelectionFilter _selectionFilter = _SelectionFilter.all;
  DateTime? _historyDate;
  bool _mealSetsCollapsed = false;
  // ⭐ NEW: History meal filter
  // null = All meals, 1..4 = specific meal
  int? _historyMealNumber;

  List<String> _historyDishIds = []; // multiple dishes

  // ⭐ NEW: History status filter
  // false = Received, true = Did NOT receive
  bool _historyShowNonReceivers = false;

  bool _historyMatchAllDishes = true;
  List<String> _historyClientIds = [];
  // ⭐ MULTI-DISH history selection

  // ⭐ TODAY'S MENU
  // We keep DayMenuState.dishIds as the UNION of all meal menus (so other pages won't break).
  Set<String> get _dayMenuDishIds => DayMenuState.dishIds;

  // meal_number (1–4) -> dish IDs for that meal
  final Map<int, Set<String>> _dayMenuDishIdsByMeal = {
    1: <String>{},
    2: <String>{},
    3: <String>{},
    4: <String>{},
  };

  // dish_id -> total servings across all clients for the day
  final Map<String, int> _dayMenuCounts = {};
  @override
  void initState() {
    super.initState();
    _loadPresets();
    _loadMealSetTemplates(); // ⭐ NEW
    _loadAll();
  }

  Future<void> _confirmLogout() async {
    // Optional: warn if you have unsaved changes
    final message = _dirty
        ? 'You have unsaved changes. Logout anyway?'
        : 'Logout from NutriCore?';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm logout'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Logout'),
          ),
        ],
      ),
    );

    if (ok != true) return;

    await Supabase.instance.client.auth.signOut();
  }

  // ======================================================
  // DATA LOADERS
  // ======================================================
  Future<void> _loadAll() async {
    setState(() => _loading = true);

    try {
      final dateStr = _selectedDate.toIso8601String().substring(0, 10);

      // 🔥 VERY IMPORTANT — CLEAR previous meals every time date changes
      _clientMeals.clear();
      _todayDishIds.clear();

      // 1) LOAD CLIENTS
      final clientRows = await _sb
          .from('clients')
          .select('id, full_name, is_active, preference_notes, rider_id')
          .order('full_name');

      // 2) LOAD RIDERS
      final riderRows = await _sb
          .from('riders')
          .select('id, name')
          .order('name');

      // ⭐ NEW: 3) LOAD GROUPS + MEMBERSHIP
      final groupRows = await _sb
          .from('client_groups')
          .select('id, name')
          .order('name');

      final memberRows = await _sb
          .from('client_group_members')
          .select('client_id, group_id');

      // 4) LOAD DISHES (from nutrition view, with ingredient IDs)
      final dishes = await _sb
          .from('v_dishes_for_app')
          .select('''
          id,
          name,
          ingredient_ids,
          calories:cal_per_serv,
          protein_g:protein_per_serv,
          carbs_g:carbs_per_serv,
          fat_g:fat_per_serv,
          fiber_g:fiber_per_serv,
          sodium_mg:sodium_mg_per_serv,
          calcium_mg:calcium_mg_per_serv,
          iron_mg:iron_mg_per_serv,
          cost_per_serv
        ''')
          .order('name');

      _clients = List<Map<String, dynamic>>.from(clientRows as List);
      _riders = List<Map<String, dynamic>>.from(riderRows as List);
      _dishes = List<Map<String, dynamic>>.from(dishes as List);
      // ⭐ Build client_id -> client name map once (used by meal sets UI)
      _clientNameById.clear();
      for (final c in _clients) {
        final id = (c['id'] ?? '').toString();
        final name = (c['full_name'] ?? '').toString();
        if (id.isNotEmpty) {
          _clientNameById[id] = name.isEmpty ? id : name;
        }
      }
      // ⭐ Build dish_id -> dish name map once (used by history strips)
      _dishNameById.clear();
      for (final d in _dishes) {
        final id = (d['id'] ?? '').toString();
        final name = (d['name'] ?? '').toString();
        if (id.isNotEmpty && name.isNotEmpty) {
          _dishNameById[id] = name;
        }
      }
      await _loadPrevDaysSummaryForClients();
      // ⭐ NEW: store groups + client→groups map
      _clientGroups = List<Map<String, dynamic>>.from(groupRows as List);

      _clientGroupIds.clear();
      for (final row in memberRows as List) {
        final cid = (row['client_id'] ?? '').toString();
        final gid = (row['group_id'] ?? '').toString();
        if (cid.isEmpty || gid.isEmpty) continue;
        _clientGroupIds.putIfAbsent(cid, () => <String>{}).add(gid);
      }

      // 4) LOAD ingredient ratings for all clients
      final ingRatingRows = await _sb
          .from('ingredient_ratings')
          .select('client_id, ingredient_id, rating');

      final tmpIngredientRatings = <String, int>{};
      for (final row in List<Map<String, dynamic>>.from(
        ingRatingRows as List,
      )) {
        final cid = (row['client_id'] ?? '').toString();
        final ingId = (row['ingredient_id'] ?? '').toString();
        final ratingVal = (row['rating'] as num?)?.toInt() ?? 0;

        if (cid.isEmpty || ingId.isEmpty || ratingVal <= 0) continue;

        final key = _ingredientRatingKey(cid, ingId);
        tmpIngredientRatings[key] = ratingVal;
      }

      _ingredientRatings
        ..clear()
        ..addAll(tmpIngredientRatings);

      // 5) LOAD diet_chart rows for selected date
      final dietRows = await _sb
          .from('diet_chart')
          .select('''
          client_id,
          meal_number,
          dish_id,
          servings,
          preset,
          dish_index
        ''')
          .eq('plan_date', dateStr)
          .order('meal_number')
          .order('dish_index');

      // ⭐ Load today's menu from database (safe typed version)
      // ⭐ Load today's menu from database (with meal_number)
      List<Map<String, dynamic>> menuRowsDay = [];

      try {
        final rawMenuRows = await _sb
            .from('day_menus')
            .select('dish_id, servings, meal_number')
            .eq('plan_date', dateStr);

        menuRowsDay = (rawMenuRows as List).cast<Map<String, dynamic>>();
      } catch (_) {
        // Backward-compatible fallback if meal_number doesn't exist yet
        final rawMenuRows = await _sb
            .from('day_menus')
            .select('dish_id, servings')
            .eq('plan_date', dateStr);

        menuRowsDay = (rawMenuRows as List)
            .cast<Map<String, dynamic>>()
            .map((m) => {...m, 'meal_number': 1})
            .toList();
      }

      // Reset per-meal sets
      for (int m = 1; m <= 4; m++) {
        _dayMenuDishIdsByMeal[m]!.clear();
      }

      // Fill meal sets + counts
      _dayMenuCounts.clear();

      for (final row in menuRowsDay) {
        final dishId = (row['dish_id'] ?? '').toString();
        if (dishId.isEmpty) continue;

        final mealNum = (row['meal_number'] as num?)?.toInt() ?? 1;
        final safeMeal = (mealNum < 1)
            ? 1
            : (mealNum > 4)
            ? 4
            : mealNum;

        _dayMenuDishIdsByMeal[safeMeal]!.add(dishId);

        final servings = (row['servings'] as num?)?.toInt() ?? 0;
        _dayMenuCounts[dishId] = servings;
      }

      // Sync union (compat for existing code)
      _syncDayMenuUnionFromMeals(); // 6) LOAD MENU RATINGS (context = 'menu') FOR ALL CLIENTS ON THIS PAGE
      _menuRatings.clear();
      final clientIds = _clients.map((c) => c['id'].toString()).toList();
      if (clientIds.isNotEmpty) {
        final ratingRows = await _sb
            .from('meal_ratings')
            .select('client_id, dish_id, rating')
            .eq('context', 'menu')
            .in_('client_id', clientIds);

        for (final r in ratingRows as List) {
          final cid = r['client_id']?.toString() ?? '';
          final did = r['dish_id']?.toString() ?? '';
          final rating = r['rating']?.toString() ?? '';

          if (cid.isEmpty || did.isEmpty || rating.isEmpty) continue;

          _menuRatings[_menuRatingKey(cid, did)] = rating;
        }
      }

      // ⭐ INITIALIZE EMPTY MEALS FOR ALL CLIENTS
      for (final c in _clients) {
        final cid = c['id'].toString(); // UUID string
        _clientMeals[cid] = {}; // RESET

        for (int m = 1; m <= 4; m++) {
          _clientMeals[cid]![m] = _MealEdit(); // EMPTY MEAL
        }
      }

      // ⭐ FILL MEALS FROM DATABASE FOR THIS DATE
      _todayDishIds.clear(); // make sure it is per-date
      for (final row in dietRows as List) {
        final cid = row['client_id'].toString();
        final mealNum = (row['meal_number'] as num?)?.toInt() ?? 1;

        final dishId = row['dish_id']?.toString() ?? '';
        final servings = (row['servings'] as num?)?.toInt() ?? 1;
        final preset = (row['preset'] ?? 'Normal').toString();
        // track which dishes are actually used today
        if (dishId.isNotEmpty) {
          _todayDishIds.add(dishId);
        }
        // ⭐ Load previous 2 days (per client) so we can show them next to today's plan

        if (_clientMeals.containsKey(cid)) {
          _clientMeals[cid]![mealNum]!.dishes.add(
            _DishEdit(dishId: dishId, servings: servings, preset: preset),
          );
        }
      }

      // ✅ SYNC "Today's menu" bar with dishes used today
      //  DayMenuState.dishIds
      //    ..clear()
      //   ..addAll(_todayDishIds);
    } catch (e) {
      debugPrint("Load failed: $e");
    } finally {
      if (mounted) {
        _recomputeMenuCounts();
        setState(() => _loading = false);
      }
    }
  }

  // ======================================================
  // ⭐ Load previous 2 days dish totals per client
  // ------------------------------------------------------
  // Aggregates per client like Kitchen Summary:
  // DishName -> total servings (across all meals)
  // ======================================================
  Future<void> _loadPrevDaysSummaryForClients() async {
    final d1 = _yyyyMmDd(_selectedDate.subtract(const Duration(days: 1)));
    final d2 = _yyyyMmDd(_selectedDate.subtract(const Duration(days: 2)));

    final clientIds = _clients
        .map((c) => (c['id'] ?? '').toString())
        .where((id) => id.isNotEmpty)
        .toList();

    if (clientIds.isEmpty) {
      _prevDay1MealsByClient = {};
      _prevDay2MealsByClient = {};
      return;
    }

    try {
      final rows = await _sb
          .from('diet_chart')
          .select('client_id, plan_date, meal_number, dish_id, servings')
          .in_('plan_date', [d1, d2])
          .in_('client_id', clientIds);

      final day1 = <String, Map<int, Map<String, double>>>{};
      final day2 = <String, Map<int, Map<String, double>>>{};

      for (final r in List<Map<String, dynamic>>.from(rows as List)) {
        final cid = (r['client_id'] ?? '').toString();
        final planDate = (r['plan_date'] ?? '').toString();
        final mealNum = (r['meal_number'] as num?)?.toInt() ?? 1;
        final dishId = (r['dish_id'] ?? '').toString();
        final servings = (r['servings'] as num?)?.toDouble() ?? 0.0;

        if (cid.isEmpty || dishId.isEmpty || servings <= 0) continue;

        final name = _dishNameById[dishId] ?? dishId;

        final target = (planDate == d1)
            ? day1
            : (planDate == d2)
            ? day2
            : null;

        if (target == null) continue;

        final clientMealMap = target.putIfAbsent(
          cid,
          () => <int, Map<String, double>>{},
        );

        final mealDishMap = clientMealMap.putIfAbsent(
          mealNum,
          () => <String, double>{},
        );

        mealDishMap[name] = (mealDishMap[name] ?? 0) + servings;
      }

      _prevDay1MealsByClient = day1;
      _prevDay2MealsByClient = day2;
    } catch (e) {
      debugPrint('Prev-days per-meal summary load failed: $e');
      _prevDay1MealsByClient = {};
      _prevDay2MealsByClient = {};
    }
  }

  Future<void> _openHistoryFilterDialog() async {
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setStateDialog) {
            return AlertDialog(
              title: const Text(
                "Meal History Filter",
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              content: SizedBox(
                width: 420,
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // DATE PICKER ----------------------
                      const Text(
                        "Date:",
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              _historyDate == null
                                  ? "Select a date"
                                  : "${_historyDate!.year}-${_historyDate!.month.toString().padLeft(2, '0')}-${_historyDate!.day.toString().padLeft(2, '0')}",
                            ),
                          ),
                          TextButton(
                            child: const Text("Pick"),
                            onPressed: () async {
                              final picked = await showDatePicker(
                                context: context,
                                initialDate: _selectedDate,
                                firstDate: DateTime(2020),
                                lastDate: DateTime(2100),
                              );
                              if (picked != null) {
                                setState(() => _historyDate = picked);
                                setStateDialog(() {});
                              }
                            },
                          ),
                        ],
                      ),

                      const SizedBox(height: 16),

                      // MEAL PICKER -----------------------
                      const Text(
                        "Meal:",
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 6),
                      DropdownButtonFormField<int?>(
                        value: _historyMealNumber,
                        decoration: const InputDecoration(
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: const [
                          DropdownMenuItem<int?>(
                            value: null,
                            child: Text('All meals'),
                          ),
                          DropdownMenuItem<int?>(
                            value: 1,
                            child: Text('Meal 1'),
                          ),
                          DropdownMenuItem<int?>(
                            value: 2,
                            child: Text('Meal 2'),
                          ),
                          DropdownMenuItem<int?>(
                            value: 3,
                            child: Text('Meal 3'),
                          ),
                          DropdownMenuItem<int?>(
                            value: 4,
                            child: Text('Meal 4 / Snack'),
                          ),
                        ],
                        onChanged: (v) {
                          setState(() => _historyMealNumber = v);
                          setStateDialog(() {});
                        },
                      ),

                      const SizedBox(height: 16),

                      // DISHES ---------------------------
                      const Text(
                        "Select Dish(es)",
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 6),

                      Wrap(
                        spacing: 8,
                        children: _historyDishIds.map((id) {
                          final dish = _dishById(id);
                          final name = (dish?['name'] ?? "Unnamed").toString();
                          return InputChip(
                            label: Text(name),
                            onDeleted: () {
                              setState(() => _historyDishIds.remove(id));
                              setStateDialog(() {});
                            },
                          );
                        }).toList(),
                      ),

                      const SizedBox(height: 8),
                      TextButton.icon(
                        icon: const Icon(Icons.add),
                        label: const Text("Add Dish"),
                        onPressed: () async {
                          final picked = await _pickHistoryDishDialog(
                            date: _historyDate,
                            mealNumber: _historyMealNumber,
                          );

                          if (picked == null) return;

                          final id = picked['id'].toString();
                          if (id.isEmpty) return;

                          if (!_historyDishIds.contains(id)) {
                            setState(() => _historyDishIds.add(id));
                          }
                          setStateDialog(() {});
                        },
                      ),
                      const SizedBox(height: 16),

                      // ✅ AND / OR MATCH MODE ------------------
                      const Text(
                        "Dish match",
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 6),

                      Row(
                        children: [
                          Expanded(
                            child: RadioListTile<bool>(
                              title: const Text("All (AND)"),
                              value: true,
                              groupValue: _historyMatchAllDishes,
                              onChanged: (v) {
                                setState(() => _historyMatchAllDishes = v!);
                                setStateDialog(() {});
                              },
                            ),
                          ),
                          Expanded(
                            child: RadioListTile<bool>(
                              title: const Text("Any (OR)"),
                              value: false,
                              groupValue: _historyMatchAllDishes,
                              onChanged: (v) {
                                setState(() => _historyMatchAllDishes = v!);
                                setStateDialog(() {});
                              },
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 16),

                      // RECEIVED / NOT RECEIVED ------------------
                      const Text(
                        "Status",
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: RadioListTile<bool>(
                              title: const Text("Received"),
                              value: false,
                              groupValue: _historyShowNonReceivers,
                              onChanged: (v) {
                                setState(() => _historyShowNonReceivers = v!);
                                setStateDialog(() {});
                              },
                            ),
                          ),
                          Expanded(
                            child: RadioListTile<bool>(
                              title: const Text("Did NOT receive"),
                              value: true,
                              groupValue: _historyShowNonReceivers,
                              onChanged: (v) {
                                setState(() => _historyShowNonReceivers = v!);
                                setStateDialog(() {});
                              },
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    _clearHistoryFilter();
                    Navigator.pop(ctx);
                  },
                  child: const Text("Clear"),
                ),
                TextButton(
                  onPressed: () async {
                    await _applyHistoryFilter();
                    Navigator.pop(ctx);
                  },
                  child: const Text("Apply"),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _applyHistoryFilter() async {
    // If filter not fully configured, reset
    if (_historyDate == null || _historyDishIds.isEmpty) {
      setState(() => _historyClientIds = []);
      return;
    }

    final dateStr = _historyDate!.toIso8601String().substring(0, 10);

    // Ensure uniqueness (just in case)
    final selectedDishSet = _historyDishIds.map((e) => e.toString()).toSet();
    final dishIdList = selectedDishSet.toList();

    try {
      // Load all rows for selected dishes on that date
      var query = _sb
          .from('diet_chart')
          .select('client_id, dish_id, meal_number')
          .eq('plan_date', dateStr)
          .in_('dish_id', dishIdList);

      if (_historyMealNumber != null) {
        query = query.eq('meal_number', _historyMealNumber);
      }

      final rows = await query;
      final rowsList = List<Map<String, dynamic>>.from(rows as List);

      // client -> set of selected dishes they received
      final Map<String, Set<String>> receivedMap = {};

      for (final row in rowsList) {
        final cid = (row['client_id'] ?? '').toString();
        final did = (row['dish_id'] ?? '').toString();
        if (cid.isEmpty || did.isEmpty) continue;
        receivedMap.putIfAbsent(cid, () => <String>{}).add(did);
      }

      // All client IDs (used for NOT-received logic)
      final Set<String> allClientIds = _clients
          .map((c) => (c['id'] ?? '').toString())
          .where((id) => id.isNotEmpty)
          .toSet();

      // Clients who received ANY selected dish
      final Set<String> clientsAny = receivedMap.keys.toSet();

      // Clients who received ALL selected dishes
      final Set<String> clientsAll = receivedMap.entries
          .where((e) => e.value.containsAll(selectedDishSet))
          .map((e) => e.key)
          .toSet();

      Set<String> result;

      if (_historyShowNonReceivers == false) {
        // ✅ RECEIVED
        result = _historyMatchAllDishes ? clientsAll : clientsAny;
      } else {
        // ✅ DID NOT RECEIVE
        //
        // We invert the same condition:
        // - If match ALL (AND): NOT(all) => missing at least one selected dish
        // - If match ANY (OR):  NOT(any) => received none of the selected dishes
        result = _historyMatchAllDishes
            ? allClientIds.difference(clientsAll)
            : allClientIds.difference(clientsAny);
      }

      setState(() => _historyClientIds = result.toList());
    } catch (e) {
      debugPrint("History Filter FAILED: $e");
    }
  }

  /// Completely clear the meal‑history filter and show all clients again.
  void _clearHistoryFilter() {
    setState(() {
      _historyDate = null;
      _historyMealNumber = null; // ✅ NEW
      _historyDishIds.clear();

      _historyMatchAllDishes = true; // ✅ default = AND
      _historyShowNonReceivers = false;

      _historyClientIds = [];
    });
  }

  void _unselectAllClients() {
    setState(() {
      _selected.clear();

      // If user was viewing Selected-only, don’t leave them on an empty screen
      if (_selectionFilter == _SelectionFilter.selectedOnly) {
        _selectionFilter = _SelectionFilter.all;
      }
    });
  }

  void _selectRemainingClients() {
    final base = _filteredClientsBase;

    if (base.isEmpty) {
      _toast('No clients in the current filters.');
      return;
    }

    // Remaining = base-filtered minus currently selected
    final remainingIds = base
        .map((c) => c['id'].toString())
        .where((id) => id.isNotEmpty && !_selected.contains(id))
        .toList();

    if (remainingIds.isEmpty) {
      _toast('No remaining clients — everything is already selected.');
      return;
    }

    setState(() {
      _selected
        ..clear()
        ..addAll(remainingIds);

      // Show the new working set immediately
      _selectionFilter = _SelectionFilter.selectedOnly;
    });
  }

  void _collapseAllClients() {
    if (_expanded.isEmpty) return;
    setState(() => _expanded.clear());
  }

  // ======================================================
  // PRESETS / QUICK NOTES STORAGE
  // ======================================================
  static const String _presetStorageKey = 'diet_chart_presets_v1';
  // ======================================================
  // ⭐ Meal Set Templates (Saved + Generator)
  // ======================================================
  static const String _mealSetTemplatesStorageKey =
      'diet_chart_meal_set_templates_v1';

  List<_MealSetTemplate> _mealSetTemplates = [];

  // base presets; you can tweak this list anytime
  // base presets; you can tweak this list anytime
  List<String> _presets = [
    'Normal',
    'Non-spicy',
    'Mild',
    'Extra spicy',
    'Low salt',
    'Low carb',
    'High protein',
  ];
  Future<void> _loadMealSetTemplates() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_mealSetTemplatesStorageKey);
      if (raw == null || raw.trim().isEmpty) return;

      final decoded = jsonDecode(raw);
      if (decoded is! List) return;

      final list = <_MealSetTemplate>[];

      for (final item in decoded) {
        if (item is! Map) continue;

        final id = (item['id'] ?? '').toString();
        final name = (item['name'] ?? '').toString();
        final defRaw = item['def'];

        if (id.isEmpty || name.isEmpty || defRaw is! Map) continue;

        final createdAtMs = (item['created_at_ms'] as num?)?.toInt();
        final createdAt = createdAtMs == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(createdAtMs);

        final def = _MealSetDef.fromJson(Map<String, dynamic>.from(defRaw));

        list.add(
          _MealSetTemplate(id: id, name: name, def: def, createdAt: createdAt),
        );
      }

      if (!mounted) return;
      setState(() => _mealSetTemplates = list);
    } catch (e) {
      debugPrint('Failed to load meal set templates: $e');
    }
  }

  Future<void> _saveMealSetTemplates() async {
    try {
      final prefs = await SharedPreferences.getInstance();

      final jsonList = _mealSetTemplates.map((t) {
        return {
          'id': t.id,
          'name': t.name,
          'created_at_ms': t.createdAt?.millisecondsSinceEpoch,
          'def': t.def.toJson(),
        };
      }).toList();

      await prefs.setString(_mealSetTemplatesStorageKey, jsonEncode(jsonList));
    } catch (e) {
      debugPrint('Failed to save meal set templates: $e');
    }
  }

  String _newTemplateId() => DateTime.now().microsecondsSinceEpoch.toString();

  List<String> _clientIdsMatchingTemplateInCurrentFilters(_MealSetDef def) {
    final baseMap = _tokenServingsFromTemplateMeals(def.meals);

    final ids = <String>[];

    for (final c in _filteredClientsBase) {
      final cid = (c['id'] ?? '').toString();
      if (cid.isEmpty) continue;

      final clientMap = _tokenServingsFromClientMeals(cid);
      if (_clientContainsBaseTemplate(clientMap, baseMap)) {
        ids.add(cid);
      }
    }

    return ids;
  }

  void _applyTemplateMealsToSelectedClients(Map<int, List<_DishEdit>> meals) {
    if (_selected.isEmpty) {
      _toast('Select at least one client first.');
      return;
    }

    setState(() {
      for (final cid in _selected) {
        _applyMealTemplateToClient(cid, meals);
      }
      _dirty = true;
    });

    _recomputeMenuCounts();
  }

  Future<void> _loadPresets() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getStringList(_presetStorageKey);
      if (stored != null && stored.isNotEmpty) {
        setState(() {
          // merge, avoiding duplicates
          for (final p in stored) {
            if (!_presets.contains(p)) _presets.add(p);
          }
        });
      }
    } catch (e) {
      debugPrint('Failed to load saved presets: $e');
    }
  }

  Future<void> _savePresets() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_presetStorageKey, _presets);
    } catch (e) {
      debugPrint('Failed to save presets: $e');
    }
  }

  Future<void> _editPresetForDish(
    String cid,
    int meal,
    int index,
    _DishEdit dish,
  ) async {
    final controller = TextEditingController(text: dish.preset);

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Preset / note'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'Preset / note',
            hintText: 'e.g. non-spicy, no salad, without rice',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (ok != true) return;

    final text = controller.text.trim();
    if (text.isEmpty) return;

    setState(() {
      // update this dish
      _clientMeals[cid]![meal]!.dishes[index] = dish.copyWith(preset: text);
      _dirty = true; // ⭐

      // remember in dropdown for future
      if (!_presets.contains(text)) {
        _presets.add(text);
        _savePresets();
      }
    });
  }

  Future<void> _managePresets() async {
    // simple dialog where you can delete presets you added
    final temp = List<String>.from(_presets);

    await showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setStateDialog) {
            return AlertDialog(
              title: const Text('Manage presets / notes'),
              content: SizedBox(
                width: 320,
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: temp.length,
                  itemBuilder: (_, i) {
                    final p = temp[i];
                    return ListTile(
                      dense: true,
                      title: Text(p),
                      trailing: IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          setStateDialog(() {
                            temp.removeAt(i);
                          });
                        },
                      ),
                    );
                  },
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Close'),
                ),
              ],
            );
          },
        );
      },
    );

    // save back any changes
    setState(() {
      _presets = temp;
    });
    await _savePresets();
  }

  // SAVE LOGIC
  // ======================================================
  Future<void> _saveAll() async {
    final date = _yyyyMmDd(_selectedDate);

    try {
      // 1) HARD RESET this date in DB first.
      //    This ensures what you see in UI becomes the DB truth.
      await _sb.from('diet_chart').delete().eq('plan_date', date);

      // 2) Build fresh rows to insert
      final List<Map<String, dynamic>> rows = [];

      _clientMeals.forEach((clientId, mealMap) {
        mealMap.forEach((mealNum, mealEdit) {
          int dishIndex = 1; // ✅ only increments for REAL dishes

          for (final d in mealEdit.dishes) {
            if (d.dishId.isEmpty) continue;

            rows.add({
              'client_id': clientId,
              'plan_date': date,
              'meal_number': mealNum,
              'dish_id': d.dishId,
              'servings': d.servings,
              'preset': d.preset,
              'dish_index': dishIndex,
            });

            dishIndex++;
          }
        });
      });

      // 3) Insert (no upsert needed because we deleted first)
      if (rows.isNotEmpty) {
        await _sb.from('diet_chart').insert(rows);
      }

      // ✅ mark clean AFTER success
      if (mounted) {
        setState(() => _dirty = false);
      }

      // success UI
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: Colors.green.shade600,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          duration: const Duration(seconds: 2),
          content: Row(
            children: const [
              Icon(Icons.check_circle, color: Colors.white, size: 20),
              SizedBox(width: 10),
              Text("Saved successfully", style: TextStyle(fontSize: 14)),
            ],
          ),
        ),
      );
    } catch (e) {
      _toast("Save failed: $e");

      // ❌ DO NOT set _dirty=false on error.
      // If save fails, the UI is still dirty.
    }
  }

  // BULK ASSIGN
  // ======================================================
  Future<void> _openBulkAssignDialog() async {
    if (_selected.isEmpty) {
      _toast('Select at least one client');
      return;
    }

    // 👇 Each map represents one row in the dialog
    // { meal: 1..4, dishId: String?, servings: int, preset: String }
    final List<Map<String, dynamic>> rows = [
      {'meal': 1, 'dishId': null, 'servings': 1, 'preset': 'Normal'},
    ];

    await showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setStateDialog) {
            return AlertDialog(
              title: const Text('Bulk Assign Dish'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // 🔁 one block for each row
                    ...rows.asMap().entries.map((entry) {
                      final index = entry.key;
                      final row = entry.value;

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Header with "Dish #n" and remove button
                          if (rows.length > 1)
                            Padding(
                              padding: const EdgeInsets.only(
                                top: 8.0,
                                bottom: 4.0,
                              ),
                              child: Row(
                                children: [
                                  Text(
                                    'Dish ${index + 1}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const Spacer(),
                                  IconButton(
                                    icon: const Icon(Icons.close),
                                    tooltip: 'Remove this row',
                                    onPressed: () {
                                      setStateDialog(() {
                                        rows.removeAt(index);
                                      });
                                    },
                                  ),
                                ],
                              ),
                            ),

                          // 🥗 Meal dropdown
                          DropdownButtonFormField<int>(
                            value: row['meal'] as int,
                            decoration: const InputDecoration(
                              labelText: 'Meal',
                            ),
                            items: const [
                              DropdownMenuItem(value: 1, child: Text('Meal 1')),
                              DropdownMenuItem(value: 2, child: Text('Meal 2')),
                              DropdownMenuItem(value: 3, child: Text('Meal 3')),
                              DropdownMenuItem(
                                value: 4,
                                child: Text('Meal 4 / Snack'),
                              ),
                            ],
                            onChanged: (v) {
                              if (v == null) return;
                              setStateDialog(() => row['meal'] = v);
                            },
                          ),
                          const SizedBox(height: 8),

                          // 🍛 Dish dropdown
                          //
                          // 👉 IMPORTANT:
                          // Replace the "items:" and maybe "value:" / "onChanged:"
                          // lines here with the SAME code you currently use in your
                          // single‑row dialog. The only difference is that you read/write
                          // row['dishId'] instead of a single variable.
                          // 🍛 Dish picker (uses today's menu + search dialog)
                          InkWell(
                            onTap: () async {
                              // Prefer today's menu; fall back to full list with search
                              final mealNum = (row['meal'] as int?) ?? 1;
                              final picked = await _pickDishForMealDialog(
                                mealNum,
                              );
                              if (picked == null) return;

                              final id = picked['id'].toString();
                              setStateDialog(() {
                                row['dishId'] = id;
                              });
                            },
                            child: InputDecorator(
                              decoration: const InputDecoration(
                                labelText: 'Dish',
                                border: OutlineInputBorder(),
                              ),
                              child: Text(() {
                                final id = row['dishId'] as String?;
                                if (id == null || id.isEmpty)
                                  return 'Tap to choose';

                                final dish = _dishById(id);
                                if (dish == null || dish.isEmpty)
                                  return 'Tap to choose';

                                return (dish['name'] ?? 'Unnamed').toString();
                              }(), overflow: TextOverflow.ellipsis),
                            ),
                          ),
                          const SizedBox(height: 8),
                          // 🔢 Servings
                          TextFormField(
                            initialValue: (row['servings'] as int).toString(),
                            decoration: const InputDecoration(
                              labelText: 'Servings',
                            ),
                            keyboardType: TextInputType.number,
                            onChanged: (v) {
                              setStateDialog(() {
                                row['servings'] = int.tryParse(v) ?? 1;
                              });
                            },
                          ),
                          const SizedBox(height: 8),

                          // 🎚 Preset dropdown
                          //
                          // Again: you can copy your current preset dropdown items
                          // here if they’re different.
                          DropdownButtonFormField<String>(
                            value: row['preset'] as String,
                            decoration: const InputDecoration(
                              labelText: 'Preset',
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 'Normal',
                                child: Text('Normal'),
                              ),
                              DropdownMenuItem(
                                value: 'Low carb',
                                child: Text('Low carb'),
                              ),
                              DropdownMenuItem(
                                value: 'High protein',
                                child: Text('High protein'),
                              ),
                            ],
                            onChanged: (v) {
                              if (v == null) return;
                              setStateDialog(() => row['preset'] = v);
                            },
                          ),
                          const Divider(height: 24),
                        ],
                      );
                    }),

                    // ➕ Add another row
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        icon: const Icon(Icons.add),
                        label: const Text('Add another dish'),
                        onPressed: () {
                          setStateDialog(() {
                            rows.add({
                              'meal': 1,
                              'dishId': null,
                              'servings': 1,
                              'preset': 'Normal',
                            });
                          });
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: () async {
                    // Keep only rows that have a dish selected
                    final toApply = rows
                        .where(
                          (r) => (r['dishId'] as String?)?.isNotEmpty ?? false,
                        )
                        .toList();

                    if (toApply.isEmpty) {
                      _toast('Choose at least one dish');
                      return;
                    }

                    Navigator.pop(ctx);

                    // 🚀 Apply each row using your existing bulk-assign helper
                    for (final r in toApply) {
                      _applyBulkAssign(
                        r['dishId'] as String,
                        r['meal'] as int,
                        r['servings'] as int,
                        r['preset'] as String,
                      );
                    }

                    // Optional extra toast if you want a single summary message
                    // _toast('Assigned ${toApply.length} dish(es) to ${_selected.length} client(s)');
                    _toast(
                      'Assigned ${toApply.length} dish(es) to ${_selected.length} client(s)',
                    );
                  },
                  child: const Text('Apply'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _applyBulkAssign(String? dishId, int meal, int servings, String preset) {
    if (dishId == null) {
      _toast('Select a dish first');
      return;
    }
    if (_selected.isEmpty) {
      _toast('No clients selected for bulk assign');
      return;
    }

    setState(() {
      for (final cid in _selected) {
        _clientMeals.putIfAbsent(cid, () => {});
        _clientMeals[cid]!.putIfAbsent(meal, () => _MealEdit());
        _clientMeals[cid]![meal]!.dishes.add(
          _DishEdit(dishId: dishId, servings: servings, preset: preset),
        );
        _dirty = true; // ⭐
      }
      _recomputeMenuCounts();
    });

    _toast('Assigned to ${_selected.length} clients');
  }

  Future<void> _openClearWholeDayDialog() async {
    bool clearMenuAlso = false;

    final action = await showDialog<String?>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDlg) {
            return AlertDialog(
              title: const Text('Clear whole day?'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'This will remove all assigned dishes for ${_yyyyMmDd(_selectedDate)} '
                    'for ALL clients.',
                  ),
                  const SizedBox(height: 12),
                  CheckboxListTile(
                    value: clearMenuAlso,
                    contentPadding: EdgeInsets.zero,
                    title: const Text("Also clear Today's menu"),
                    subtitle: const Text(
                      'This will remove the dish chips for the day as well.',
                    ),
                    onChanged: (v) => setDlg(() => clearMenuAlso = v ?? false),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, null),
                  child: const Text('Cancel'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx, 'clear_only'),
                  child: const Text('Clear only'),
                ),
                ElevatedButton.icon(
                  icon: const Icon(Icons.save),
                  label: const Text('Clear & Save'),
                  onPressed: () => Navigator.pop(ctx, 'clear_and_save'),
                ),
              ],
            );
          },
        );
      },
    );

    if (action == null) return;

    final saveNow = (action == 'clear_and_save');
    await _clearWholeDay(clearMenuAlso: clearMenuAlso, saveNow: saveNow);
  }

  Future<void> _clearWholeDay({
    required bool clearMenuAlso,
    required bool saveNow,
  }) async {
    // 1) Clear all assignments in-memory
    setState(() {
      for (final meals in _clientMeals.values) {
        for (final mealEdit in meals.values) {
          mealEdit.dishes.clear();
        }
      }

      _todayDishIds.clear();
      _dirty = true;

      // Clear menu counts always (they will be recomputed)
      _dayMenuCounts.clear();

      // Optionally clear today's menu list too
      if (clearMenuAlso) {
        DayMenuState.dishIds.clear(); // _dayMenuDishIds points to this set
      }
    });

    // 2) Recompute menu counts (this will set counts to 0)
    _recomputeMenuCounts();

    // 3) Optional: immediately save to DB
    if (saveNow) {
      await _saveAll();
    } else {
      _toast('Cleared day (not saved yet) — press Save to confirm.');
    }
  }

  // ======================================================
  // BULK REMOVE
  // ======================================================
  Future<void> _openBulkRemoveDialog() async {
    if (_selected.isEmpty) {
      _toast('Select at least one client first');
      return;
    }

    // Each row = one remove operation (meal + optional dish)
    // dishId == null means "clear the whole meal"
    final List<Map<String, dynamic>> ops = [
      {'meal': 1, 'dishId': null},
    ];

    await showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDlg) {
            return AlertDialog(
              title: const Text('Bulk Remove Dish'),
              content: SizedBox(
                width: 480,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ...ops.asMap().entries.map((entry) {
                        final index = entry.key;
                        final op = entry.value;

                        final int meal = (op['meal'] as int?) ?? 1;
                        final String? dishId = op['dishId'] as String?;

                        final String dishLabel = (dishId == null)
                            ? 'All dishes in this meal'
                            : ((_dishById(dishId)?['name'] ?? 'Unnamed')
                                  .toString());

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (ops.length > 1)
                              Row(
                                children: [
                                  Text(
                                    'Remove ${index + 1}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const Spacer(),
                                  IconButton(
                                    icon: const Icon(Icons.close),
                                    tooltip: 'Remove this row',
                                    onPressed: () {
                                      setDlg(() => ops.removeAt(index));
                                    },
                                  ),
                                ],
                              ),

                            DropdownButtonFormField<int>(
                              decoration: const InputDecoration(
                                labelText: 'Meal',
                              ),
                              value: meal,
                              items: List.generate(
                                4,
                                (i) => DropdownMenuItem(
                                  value: i + 1,
                                  child: Text('Meal ${i + 1}'),
                                ),
                              ),
                              onChanged: (v) {
                                setDlg(() => op['meal'] = v ?? 1);
                              },
                            ),
                            const SizedBox(height: 8),

                            InkWell(
                              onTap: () async {
                                final selected = await showDialog<Map<String, dynamic>?>(
                                  context: ctx,
                                  builder: (ctx2) {
                                    String search = "";

                                    return StatefulBuilder(
                                      builder: (ctx2, setSB) {
                                        final filtered = [
                                          {
                                            'id': null,
                                            'name': 'All dishes in this meal',
                                          },
                                          ..._dishes.where((d) {
                                            final name = (d['name'] ?? '')
                                                .toString()
                                                .toLowerCase();
                                            return search.isEmpty ||
                                                name.contains(search);
                                          }),
                                        ];

                                        return AlertDialog(
                                          title: const Text(
                                            "Select Dish to Remove",
                                          ),
                                          content: SizedBox(
                                            width: 420,
                                            height: 450,
                                            child: Column(
                                              children: [
                                                TextField(
                                                  decoration:
                                                      const InputDecoration(
                                                        prefixIcon: Icon(
                                                          Icons.search,
                                                        ),
                                                        hintText:
                                                            "Search dish...",
                                                      ),
                                                  onChanged: (text) {
                                                    search = text
                                                        .trim()
                                                        .toLowerCase();
                                                    setSB(() {});
                                                  },
                                                ),
                                                const SizedBox(height: 10),
                                                Expanded(
                                                  child: ListView.builder(
                                                    itemCount: filtered.length,
                                                    itemBuilder: (_, i) {
                                                      final item = filtered[i];
                                                      final isAll =
                                                          item['id'] == null;
                                                      return ListTile(
                                                        title: Text(
                                                          isAll
                                                              ? "All dishes in this meal"
                                                              : (item['name'] ??
                                                                        'Unnamed')
                                                                    .toString(),
                                                        ),
                                                        onTap: () =>
                                                            Navigator.pop(
                                                              ctx2,
                                                              item,
                                                            ),
                                                      );
                                                    },
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        );
                                      },
                                    );
                                  },
                                );

                                if (selected == null) return;

                                final pickedId = selected['id'];
                                setDlg(() {
                                  op['dishId'] = (pickedId == null)
                                      ? null
                                      : pickedId.toString();
                                });
                              },
                              child: InputDecorator(
                                decoration: const InputDecoration(
                                  labelText: 'Dish',
                                  border: OutlineInputBorder(),
                                ),
                                child: Text(
                                  dishLabel,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),

                            const Divider(height: 24),
                          ],
                        );
                      }).toList(),

                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          icon: const Icon(Icons.add),
                          label: const Text('Add another dish'),
                          onPressed: () {
                            setDlg(() {
                              ops.add({'meal': 1, 'dishId': null});
                            });
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                ElevatedButton.icon(
                  icon: const Icon(Icons.delete),
                  label: const Text('Remove'),
                  onPressed: () {
                    Navigator.pop(ctx);
                    _applyBulkRemoveMulti(ops);
                  },
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _applyBulkRemoveMulti(List<Map<String, dynamic>> ops) {
    if (_selected.isEmpty) {
      _toast('No clients selected for bulk remove');
      return;
    }

    // Normalize ops: group by meal
    final Set<int> clearMeals = {};
    final Map<int, Set<String>> removeDishIdsByMeal = {};

    for (final op in ops) {
      final meal = (op['meal'] as int?) ?? 1;
      final String? dishId = op['dishId'] as String?;

      if (dishId == null || dishId.isEmpty) {
        clearMeals.add(meal);
      } else {
        removeDishIdsByMeal.putIfAbsent(meal, () => <String>{}).add(dishId);
      }
    }

    setState(() {
      for (final cid in _selected) {
        final meals = _clientMeals[cid];
        if (meals == null) continue;

        // 1) clear whole meals
        for (final meal in clearMeals) {
          meals[meal]?.dishes.clear();
        }

        // 2) remove specific dishes (skip meals that were cleared)
        removeDishIdsByMeal.forEach((meal, dishIds) {
          if (clearMeals.contains(meal)) return;
          meals[meal]?.dishes.removeWhere((d) => dishIds.contains(d.dishId));
        });
      }

      _dirty = true;
    });

    _recomputeMenuCounts();

    // Friendly message
    final removedCount = removeDishIdsByMeal.values.fold<int>(
      0,
      (sum, s) => sum + s.length,
    );

    if (clearMeals.isNotEmpty && removedCount > 0) {
      _toast(
        'Cleared meals ${clearMeals.toList()..sort()} + removed $removedCount dish(es) '
        'for ${_selected.length} clients',
      );
    } else if (clearMeals.isNotEmpty) {
      _toast(
        'Cleared meals ${clearMeals.toList()..sort()} for ${_selected.length} clients',
      );
    } else {
      _toast('Removed $removedCount dish(es) for ${_selected.length} clients');
    }
  }

  // ======================================================
  // KITCHEN SUMMARY / DELIVERY REPORT / MULTI-DAY
  // ======================================================
  void _openKitchenSummary() {
    // Dish name -> total servings
    final Map<String, double> dishTotals = {};

    for (final client in _clients) {
      final cidStr = client['id'].toString();

      final meals = _clientMeals[cidStr];
      if (meals == null) continue;

      for (int m = 1; m <= 4; m++) {
        final mealEdit = meals[m];
        if (mealEdit == null) continue;

        for (final dishEdit in mealEdit.dishes) {
          if (dishEdit.dishId.isEmpty || dishEdit.servings <= 0) continue;

          final dish = _dishes.firstWhere(
            (d) => d['id'].toString() == dishEdit.dishId,
            orElse: () => <String, dynamic>{},
          );
          if (dish.isEmpty) continue;

          final name = dish['name'].toString();
          final servings = dishEdit.servings.toDouble();

          dishTotals[name] = (dishTotals[name] ?? 0) + servings;
        }
      }
    }

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            KitchenSummaryPage(date: _selectedDate, totals: dishTotals),
      ),
    );
  }

  void _openMultiKitchenSummary() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => KitchenSummaryMultiPage(
          initialStart: _selectedDate, // current date
          initialEnd: _selectedDate, // same day initially
        ),
      ),
    );
  }

  Future<void> _openDeliveryReport() async {
    // 🔄 First load the meals for the selected date
    setState(() => _loading = true);
    await _loadAll(); // <-- THIS FIXES EVERYTHING
    setState(() => _loading = false);

    // Now collect clients who actually have meals for that date
    final List<Map<String, dynamic>> reportClients = [];

    for (final client in _clients) {
      // ✅ Skip inactive clients
      if (client['is_active'] != true) continue;

      final cid = client['id'].toString();
      final meals = _clientMeals[cid];

      if (meals == null) continue;

      final hasMeals = meals.values.any((mealEdit) {
        return mealEdit.dishes.isNotEmpty;
      });

      if (hasMeals) {
        reportClients.add(client);
      }
    }
    // Build final report structure
    final reportData = reportClients.map((client) {
      final cid = client['id'].toString();
      return {
        'client': client,
        'meals': _clientMeals[cid],
        'notes': client['preference_notes'],
      };
    }).toList();

    // 👉 Now push the Delivery Report screen
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => DeliveryReportPage(
          date: _selectedDate,
          data: reportData,
          dishes: _dishes,
        ),
      ),
    );
  }

  // ======================================================
  // TOGGLE CLIENT ACTIVE / INACTIVE FROM DIET CHART
  // ======================================================
  Future<void> _toggleClientActive(Map<String, dynamic> client) async {
    final id = client['id'].toString();
    final current = client['is_active'] == true;
    final newVal = !current;

    // Update local state immediately so UI feels snappy
    setState(() {
      client['is_active'] = newVal;

      final idx = _clients.indexWhere((c) => c['id'].toString() == id);
      if (idx != -1) {
        _clients[idx]['is_active'] = newVal;
      }
    });

    try {
      await _sb.from('clients').update({'is_active': newVal}).eq('id', id);
    } catch (e) {
      // Roll back on error
      setState(() {
        client['is_active'] = current;
        final idx = _clients.indexWhere((c) => c['id'].toString() == id);
        if (idx != -1) {
          _clients[idx]['is_active'] = current;
        }
      });
      _toast('Failed to update client status: $e');
    }
  }
  // ======================================================
  // HELPERS REQUIRED BY UI
  // ======================================================

  String _riderLabelFor(Map<String, dynamic> client) {
    final riderId = client['rider_id'];
    if (riderId == null) return 'No rider';
    final match = _riders.firstWhere(
      (r) => r['id'] == riderId,
      orElse: () => <String, dynamic>{},
    );
    if (match.isEmpty) return 'No rider';
    return match['name']?.toString() ?? 'No rider';
  }

  String _riderShortFor(Map<String, dynamic> client) {
    final label = _riderLabelFor(client);
    if (label == 'No rider') return 'No rider';
    if (label.length <= 14) return label;
    return '${label.substring(0, 13)}…';
  }

  // Returns dish row from _dishes by dishId
  Map<String, dynamic>? _dishById(String dishId) {
    if (dishId.isEmpty) return null;
    return _dishes.firstWhere(
      (d) => d['id'].toString() == dishId,
      orElse: () => <String, dynamic>{},
    );
  }

  /// ✅ NEW: True if this client's plan (for the selected date) contains [dishId]
  /// in ANY meal.
  bool _clientHasDishToday(String clientId, String dishId) {
    if (clientId.isEmpty || dishId.isEmpty) return false;

    final meals = _clientMeals[clientId];
    if (meals == null) return false;

    for (final mealEdit in meals.values) {
      if (mealEdit.dishes.any((d) => d.dishId == dishId)) return true;
    }
    return false;
  }

  double _num(dynamic v) {
    if (v == null) return 0;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? 0;
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  String _yyyyMmDd(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2023),
      lastDate: DateTime(2035),
    );

    if (picked == null || picked == _selectedDate) return;

    setState(() {
      _selectedDate = picked;
    });

    // 🔴 THIS WAS MISSING
    await _loadAll();
  }

  /// Dishes to show in bulk-assign dropdown.
  /// Uses today's menu chips (DayMenuState) if any; otherwise falls back
  /// to the full dish list.
  List<Map<String, dynamic>> get _todayDishes {
    final ids = _dayMenuDishIds; // <-- from DayMenuState

    // If no "today's menu" is defined, show all dishes
    if (ids.isEmpty) return _dishes;

    final list = _dishes
        .where((d) => ids.contains((d['id'] ?? '').toString()))
        .toList();

    // Sort nicely by name
    list.sort(
      (a, b) => (a['name'] ?? '').toString().toLowerCase().compareTo(
        (b['name'] ?? '').toString().toLowerCase(),
      ),
    );

    return list;
  }

  // ======================================================
  // Does this client have ANY alert in today's plan?
  // (Either disliked/never_again dish OR bad ingredient rating)
  // ======================================================
  bool _clientHasAlert(String clientId) {
    final meals = _clientMeals[clientId];
    if (meals == null) return false;

    for (final mealEntry in meals.entries) {
      final mealEdit = mealEntry.value;

      for (final dEdit in mealEdit.dishes) {
        if (dEdit.dishId.isEmpty) continue;

        final dishData = _dishById(dEdit.dishId);
        if (dishData == null || dishData.isEmpty) continue;

        // 1) Dish-level rating (menu)
        final dishRating = _menuRatings[_menuRatingKey(clientId, dEdit.dishId)];
        if (dishRating == 'disliked' || dishRating == 'never_again') {
          return true;
        }

        // 2) Ingredient-level ratings
        final List<dynamic> ingIds =
            (dishData['ingredient_ids'] as List?) ?? const [];
        for (final ing in ingIds) {
          final key = _ingredientRatingKey(clientId, ing.toString());
          final ingRating = _ingredientRatings[key] ?? 0;
          // 3 = Not at all, 4 = Allergic
          if (ingRating >= 3) {
            return true;
          }
        }
      }
    }

    return false;
  }

  // ======================================================
  // Dish options for bulk assign / multi-row dialog
  // ======================================================
  List<Map<String, dynamic>> get _dishOptionsForAssign {
    // For now just use the full dishes list.
    // Each item must have 'id' and 'name'.
    return _dishes;
  }

  // Filter clients by search + rider filter (NO selection-filter here)
  List<Map<String, dynamic>> get _filteredClientsBase {
    final q = _search.trim().toLowerCase();

    // Start with all clients
    List<Map<String, dynamic>> list = _clients.where((c) {
      final isActive = c['is_active'] == true;

      // Inactive filter
      if (!_showInactiveClients && !isActive) return false;

      // Rider filter
      if (_selectedRiderId != null) {
        if (c['rider_id']?.toString() != _selectedRiderId) return false;
      }

      // Group filter (client can belong to many groups)
      if (_selectedGroupId != null) {
        final cid = c['id'].toString();
        final groupsForClient = _clientGroupIds[cid] ?? const <String>{};
        if (!groupsForClient.contains(_selectedGroupId)) return false;
      }

      // Search filter
      if (q.isNotEmpty) {
        final name = (c['full_name'] ?? '').toString().toLowerCase();
        final notes = (c['preference_notes'] ?? '').toString().toLowerCase();
        if (!name.contains(q) && !notes.contains(q)) return false;
      }

      return true;
    }).toList();

    // ✅ NEW: APPLY DISH FILTER (today's plan)
    final did = (_filterDishId ?? '').trim();
    if (did.isNotEmpty) {
      list = list.where((c) {
        final cid = (c['id'] ?? '').toString();
        return _clientHasDishToday(cid, did);
      }).toList();
    }

    // APPLY MEAL HISTORY FILTER
    final bool historyConfigured =
        _historyDate != null && _historyDishIds.isNotEmpty;

    if (historyConfigured) {
      if (_historyClientIds.isNotEmpty) {
        list = list
            .where((c) => _historyClientIds.contains(c['id'].toString()))
            .toList();
      } else {
        list = [];
      }
    }

    // Only clients that have alerts in today's plan
    if (_alertFilterOnly) {
      list = list.where((c) => _clientHasAlert(c['id'].toString())).toList();
    }

    return list;
  }

  // Visible clients list (selection filter applied on top)
  List<Map<String, dynamic>> get _filteredClients {
    var list = _filteredClientsBase;

    switch (_selectionFilter) {
      case _SelectionFilter.selectedOnly:
        list = list
            .where((c) => _selected.contains(c['id'].toString()))
            .toList();
        break;

      case _SelectionFilter.unselectedOnly:
        list = list
            .where((c) => !_selected.contains(c['id'].toString()))
            .toList();
        break;

      case _SelectionFilter.all:
        break;
    }

    return list;
  }

  // ======================================================
  // CLIENT DISH PROFILE (from Diet Chart)
  // ======================================================
  Widget _clientDishRatingGroupTile(String title, List<String> dishes) {
    if (dishes.isEmpty) {
      return Text(
        '$title: none',
        style: const TextStyle(fontSize: 13, color: Colors.black54),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$title (${dishes.length})',
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: -4,
          children: dishes
              .map(
                (name) => Chip(
                  label: Text(name),
                  backgroundColor: Colors.grey.shade100,
                  visualDensity: VisualDensity.compact,
                ),
              )
              .toList(),
        ),
      ],
    );
  }

  Future<void> _openClientDishProfile(Map<String, dynamic> client) async {
    final clientId = (client['id'] ?? '').toString();
    final clientName = (client['full_name'] ?? 'Client').toString();

    try {
      final rows = await _sb
          .from('meal_ratings')
          .select('dish_id, rating')
          .eq('client_id', clientId)
          .eq('context', 'menu');

      final ratings = List<Map<String, dynamic>>.from(rows as List);

      if (ratings.isEmpty) {
        _toast('No menu ratings yet for $clientName.');
        return;
      }

      final dishIds = ratings
          .map((r) => (r['dish_id'] ?? '').toString())
          .where((id) => id.isNotEmpty)
          .toSet()
          .toList();

      final dishRows = await _sb
          .from('dishes_new')
          .select('id, name')
          .in_('id', dishIds);

      final dishMap = <String, String>{};
      for (final d in List<Map<String, dynamic>>.from(dishRows as List)) {
        final id = (d['id'] ?? '').toString();
        final name = (d['name'] ?? 'Unnamed').toString();
        dishMap[id] = name;
      }

      final Map<String, List<String>> ratingToDishes = {
        'loved': [],
        'liked': [],
        'neutral': [],
        'disliked': [],
        'never_again': [],
      };

      for (final r in ratings) {
        final dId = (r['dish_id'] ?? '').toString();
        final rating = (r['rating'] ?? '').toString();
        final dishName = dishMap[dId] ?? dId;
        if (ratingToDishes.containsKey(rating)) {
          ratingToDishes[rating]!.add(dishName);
        }
      }

      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Dish profile – $clientName'),
          content: SizedBox(
            width: 380,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _clientDishRatingGroupTile(
                    'Loved ❤️',
                    ratingToDishes['loved']!,
                  ),
                  const SizedBox(height: 8),
                  _clientDishRatingGroupTile(
                    'Liked 🙂',
                    ratingToDishes['liked']!,
                  ),
                  const SizedBox(height: 8),
                  _clientDishRatingGroupTile(
                    'Neutral 😐',
                    ratingToDishes['neutral']!,
                  ),
                  const SizedBox(height: 8),
                  _clientDishRatingGroupTile(
                    'Disliked ❌',
                    ratingToDishes['disliked']!,
                  ),
                  const SizedBox(height: 8),
                  _clientDishRatingGroupTile(
                    'Never again 🚫',
                    ratingToDishes['never_again']!,
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (e) {
      _toast('Failed to load dish profile: $e');
    }
  }

  Future<void> _openClientIngredientProfile(Map<String, dynamic> client) async {
    final clientId = (client['id'] ?? '').toString();
    final clientName = (client['full_name'] ?? 'Client').toString();

    try {
      // 1) Get all ingredient ratings for this client
      final rows = await _sb
          .from('ingredient_ratings')
          .select('ingredient_id, rating')
          .eq('client_id', clientId);

      final ratings = List<Map<String, dynamic>>.from(rows as List);

      if (ratings.isEmpty) {
        _toast('No ingredient ratings yet for $clientName.');
        return;
      }

      // 2) Collect ingredient IDs
      final ingIds = ratings
          .map((r) => (r['ingredient_id'] ?? '').toString())
          .where((id) => id.isNotEmpty)
          .toSet()
          .toList();

      // 3) Fetch ingredient names
      final ingRows = await _sb
          .from('ingredients_uuid')
          .select('id, ingredient_name')
          .in_('id', ingIds);

      final ingMap = <String, String>{};
      for (final ing in List<Map<String, dynamic>>.from(ingRows as List)) {
        final id = (ing['id'] ?? '').toString();
        final name = (ing['ingredient_name'] ?? 'Unnamed').toString();
        ingMap[id] = name;
      }

      // 4) Group by rating (1..4)
      final Map<int, List<String>> ratingToIngredients = {
        1: [],
        2: [],
        3: [],
        4: [],
      };

      for (final r in ratings) {
        final id = (r['ingredient_id'] ?? '').toString();
        final ratingVal = (r['rating'] as num?)?.toInt() ?? 0;
        if (!ratingToIngredients.containsKey(ratingVal)) continue;

        final ingName = ingMap[id] ?? id;
        ratingToIngredients[ratingVal]!.add(ingName);
      }

      // Sort each list alphabetically
      for (final list in ratingToIngredients.values) {
        list.sort();
      }

      // 5) Show dialog (reuse the same chip layout widget)
      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Ingredient profile – $clientName'),
          content: SizedBox(
            width: 380,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _clientDishRatingGroupTile('Okay ✅', ratingToIngredients[1]!),
                  const SizedBox(height: 8),
                  _clientDishRatingGroupTile(
                    'Less 🤏',
                    ratingToIngredients[2]!,
                  ),
                  const SizedBox(height: 8),
                  _clientDishRatingGroupTile(
                    'Not at all ❌',
                    ratingToIngredients[3]!,
                  ),
                  const SizedBox(height: 8),
                  _clientDishRatingGroupTile(
                    'Allergic 🚫',
                    ratingToIngredients[4]!,
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (e) {
      _toast('Failed to load ingredient profile: $e');
    }
  }

  // ======================================================
  // POPUP SEARCH DIALOG FOR SELECTING DISH (for per-row pick)
  // ======================================================
  Future<Map<String, dynamic>?> _pickDishDialog() async {
    final searchCtrl = TextEditingController();
    List<Map<String, dynamic>> filtered = List.from(_dishes);

    void applyFilter() {
      final q = searchCtrl.text.trim().toLowerCase();
      filtered = _dishes
          .where((d) => (d['name'] ?? '').toString().toLowerCase().contains(q))
          .toList();
    }

    return showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setStateSB) {
            return AlertDialog(
              title: const Text('Select Dish'),
              content: SizedBox(
                width: 400,
                height: 400,
                child: Column(
                  children: [
                    TextField(
                      controller: searchCtrl,
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: "Search dish…",
                      ),
                      onChanged: (_) {
                        setStateSB(() => applyFilter());
                      },
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: ListView.builder(
                        itemCount: filtered.length,
                        itemBuilder: (_, i) {
                          final d = filtered[i];
                          final cal = d['calories'] ?? 0;
                          final calNum = (cal is num) ? cal.toDouble() : 0.0;
                          return ListTile(
                            title: Text(d['name'] ?? 'Unnamed'),
                            subtitle: Text('${calNum.toStringAsFixed(0)} kcal'),
                            onTap: () => Navigator.pop(ctx, d),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // ======================================================
  // DISH PICKER FOR A SPECIFIC MEAL
  // - Default shows Today's menu dishes for that meal
  // - One-click switch to "All dishes"
  // ======================================================
  Future<Map<String, dynamic>?> _pickDishForMealDialog(int mealNumber) async {
    final menuIds = _dayMenuDishIdsByMeal[mealNumber] ?? const <String>{};
    final bool hasMenu = menuIds.isNotEmpty;

    bool showAll = !hasMenu;
    String q = '';

    List<Map<String, dynamic>> baseList() {
      if (showAll || !hasMenu) return _dishes;

      return _dishes
          .where((d) => menuIds.contains((d['id'] ?? '').toString()))
          .toList();
    }

    return showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSB) {
            final list = baseList();

            final filtered = list.where((d) {
              final name = (d['name'] ?? '').toString().toLowerCase();
              return q.isEmpty || name.contains(q);
            }).toList();

            // Sort only when showing ALL dishes (menu list ordering can stay simple)
            if (showAll) {
              filtered.sort((a, b) {
                return (a['name'] ?? '').toString().toLowerCase().compareTo(
                  (b['name'] ?? '').toString().toLowerCase(),
                );
              });
            }

            return AlertDialog(
              title: Text('Select Dish — ${_menuMealLabel(mealNumber)}'),
              content: SizedBox(
                width: 420,
                height: 480,
                child: Column(
                  children: [
                    Row(
                      children: [
                        ChoiceChip(
                          label: const Text("Today's menu"),
                          selected: !showAll,
                          onSelected: hasMenu
                              ? (_) => setSB(() {
                                  showAll = false;
                                  q = '';
                                })
                              : null,
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          label: const Text("All dishes"),
                          selected: showAll,
                          onSelected: (_) => setSB(() {
                            showAll = true;
                            q = '';
                          }),
                        ),
                        const Spacer(),
                        if (!hasMenu)
                          const Text(
                            'No menu dishes for this meal',
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.black54,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: "Search dish…",
                      ),
                      onChanged: (text) => setSB(() {
                        q = text.trim().toLowerCase();
                      }),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: ListView.builder(
                        itemCount: filtered.length,
                        itemBuilder: (_, i) {
                          final d = filtered[i];
                          final cal = d['calories'] ?? 0;
                          final calNum = (cal is num) ? cal.toDouble() : 0.0;

                          return ListTile(
                            title: Text((d['name'] ?? 'Unnamed').toString()),
                            subtitle: Text('${calNum.toStringAsFixed(0)} kcal'),
                            onTap: () => Navigator.pop(ctx, d),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // ======================================================
  // DISH PICKER LIMITED TO TODAY'S MENU (fallback to full list)
  // ======================================================
  Future<Map<String, dynamic>?> _pickDishFromMenuDialog() async {
    if (_dayMenuDishIds.isEmpty) {
      // no menu defined -> use full list
      return _pickDishDialog();
    }

    final menuDishes = _dishes
        .where((d) => _dayMenuDishIds.contains(d['id'].toString()))
        .toList();

    if (menuDishes.isEmpty) {
      // menu IDs don't match current _dishes -> fall back
      return _pickDishDialog();
    }

    final searchCtrl = TextEditingController();
    List<Map<String, dynamic>> filtered = List.from(menuDishes);

    void applyFilter() {
      final q = searchCtrl.text.trim().toLowerCase();
      filtered = menuDishes
          .where((d) => (d['name'] ?? '').toString().toLowerCase().contains(q))
          .toList();
    }

    return showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setStateSB) {
            return AlertDialog(
              title: const Text('Select Dish (today\'s menu)'),
              content: SizedBox(
                width: 400,
                height: 400,
                child: Column(
                  children: [
                    TextField(
                      controller: searchCtrl,
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: "Search dish…",
                      ),
                      onChanged: (_) {
                        setStateSB(() => applyFilter());
                      },
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: ListView.builder(
                        itemCount: filtered.length,
                        itemBuilder: (_, i) {
                          final d = filtered[i];
                          final cal = d['calories'] ?? 0;
                          final calNum = (cal is num) ? cal.toDouble() : 0.0;
                          return ListTile(
                            title: Text(d['name'] ?? 'Unnamed'),
                            subtitle: Text('${calNum.toStringAsFixed(0)} kcal'),
                            onTap: () => Navigator.pop(ctx, d),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  /// ⭐ History Filter helper:
  /// Returns dishes that were actually used in diet_chart for a given date,
  /// optionally limited to one meal number.
  Future<List<Map<String, dynamic>>> _historyMenuDishesForDate(
    DateTime date, {
    int? mealNumber,
  }) async {
    final dateStr = _yyyyMmDd(date);

    try {
      final q = _sb
          .from('diet_chart')
          .select('dish_id')
          .eq('plan_date', dateStr);

      if (mealNumber != null) {
        q.eq('meal_number', mealNumber);
      }

      final rows = await q;
      final rowsList = List<Map<String, dynamic>>.from(rows as List);

      final ids = <String>{};
      for (final r in rowsList) {
        final did = (r['dish_id'] ?? '').toString();
        if (did.isNotEmpty) ids.add(did);
      }

      final list = _dishes
          .where((d) => ids.contains((d['id'] ?? '').toString()))
          .toList();

      list.sort(
        (a, b) => (a['name'] ?? '').toString().toLowerCase().compareTo(
          (b['name'] ?? '').toString().toLowerCase(),
        ),
      );

      return list;
    } catch (e) {
      debugPrint('History menu load failed: $e');
      return [];
    }
  }

  /// ⭐ Dish picker used by the Meal History Filter.
  /// - "Menu": dishes used on the selected history date (and meal if selected)
  /// - "All dishes": full list
  Future<Map<String, dynamic>?> _pickHistoryDishDialog({
    required DateTime? date,
    int? mealNumber,
  }) async {
    final String title = mealNumber == null
        ? 'Select Dish'
        : 'Select Dish — Meal $mealNumber';

    // Preload menu dishes (from diet_chart on that date)
    List<Map<String, dynamic>> menuDishes = [];
    if (date != null) {
      menuDishes = await _historyMenuDishesForDate(
        date,
        mealNumber: mealNumber,
      );
    }

    // Default mode: menu if we have it, otherwise all dishes
    _DishPickMode mode = (date != null && menuDishes.isNotEmpty)
        ? _DishPickMode.menuOnly
        : _DishPickMode.allDishes;

    final searchCtrl = TextEditingController();

    return showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSB) {
            final baseList = (mode == _DishPickMode.menuOnly)
                ? menuDishes
                : _dishes;

            final q = searchCtrl.text.trim().toLowerCase();
            final filtered = baseList.where((d) {
              final name = (d['name'] ?? '').toString().toLowerCase();
              return q.isEmpty || name.contains(q);
            }).toList();

            final menuChipLabel = (date == null)
                ? 'Menu (pick date)'
                : 'Menu (${_yyyyMmDd(date!)})';

            return AlertDialog(
              title: Text(title),
              content: SizedBox(
                width: 520,
                height: 450,
                child: Column(
                  children: [
                    Row(
                      children: [
                        ChoiceChip(
                          label: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (mode == _DishPickMode.menuOnly)
                                const Icon(Icons.check, size: 16),
                              if (mode == _DishPickMode.menuOnly)
                                const SizedBox(width: 4),
                              Text(menuChipLabel),
                            ],
                          ),
                          selected: mode == _DishPickMode.menuOnly,
                          onSelected: (date == null || menuDishes.isEmpty)
                              ? null
                              : (_) =>
                                    setSB(() => mode = _DishPickMode.menuOnly),
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          label: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (mode == _DishPickMode.allDishes)
                                const Icon(Icons.check, size: 16),
                              if (mode == _DishPickMode.allDishes)
                                const SizedBox(width: 4),
                              const Text('All dishes'),
                            ],
                          ),
                          selected: mode == _DishPickMode.allDishes,
                          onSelected: (_) =>
                              setSB(() => mode = _DishPickMode.allDishes),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),

                    if (date != null &&
                        mode == _DishPickMode.menuOnly &&
                        menuDishes.isEmpty)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 6),
                        child: Text(
                          'No dishes found for that date/meal — switch to All dishes.',
                          style: TextStyle(fontSize: 12, color: Colors.black54),
                        ),
                      ),

                    TextField(
                      controller: searchCtrl,
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Search dish...',
                      ),
                      onChanged: (_) => setSB(() {}),
                    ),
                    const SizedBox(height: 10),

                    Expanded(
                      child: filtered.isEmpty
                          ? const Center(
                              child: Text(
                                'No matching dishes',
                                style: TextStyle(color: Colors.black54),
                              ),
                            )
                          : ListView.builder(
                              itemCount: filtered.length,
                              itemBuilder: (_, i) {
                                final d = filtered[i];
                                final cal = d['calories'] ?? 0;
                                final calNum = (cal is num)
                                    ? cal.toDouble()
                                    : 0.0;

                                return ListTile(
                                  title: Text(d['name'] ?? 'Unnamed'),
                                  subtitle: Text(
                                    '${calNum.toStringAsFixed(0)} kcal',
                                  ),
                                  onTap: () => Navigator.pop(ctx, d),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // ======================================================
  // HISTORY DISH PICKER (uses today's menu if available)
  // ======================================================
  Future<void> _pickHistoryDish() async {
    final picked = await _pickDishDialog();
    if (picked == null) return;

    final id = picked['id'].toString();

    setState(() {
      if (!_historyDishIds.contains(id)) {
        _historyDishIds.add(id);
      }
    });

    await _applyHistoryFilter();
  }

  // ======================================================
  // BULK REPLACE (replaces a whole meal for selected clients)
  // ======================================================
  Future<void> _openBulkReplaceDialog() async {
    if (_selected.isEmpty) {
      _toast('Select at least one client first');
      return;
    }

    // Same structure as bulk-assign rows
    final List<Map<String, dynamic>> rows = [
      {'meal': 1, 'dishId': null, 'servings': 1, 'preset': 'Normal'},
    ];

    await showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDlg) {
            return AlertDialog(
              title: const Text('Bulk Replace Meal'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ...rows.asMap().entries.map((entry) {
                      final index = entry.key;
                      final row = entry.value;

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (rows.length > 1)
                            Row(
                              children: [
                                Text(
                                  'Dish ${index + 1}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const Spacer(),
                                IconButton(
                                  icon: const Icon(Icons.close),
                                  tooltip: 'Remove this row',
                                  onPressed: () => setDlg(() {
                                    rows.removeAt(index);
                                  }),
                                ),
                              ],
                            ),

                          DropdownButtonFormField<int>(
                            value: row['meal'] as int,
                            decoration: const InputDecoration(
                              labelText: 'Meal',
                            ),
                            items: const [
                              DropdownMenuItem(value: 1, child: Text('Meal 1')),
                              DropdownMenuItem(value: 2, child: Text('Meal 2')),
                              DropdownMenuItem(value: 3, child: Text('Meal 3')),
                              DropdownMenuItem(
                                value: 4,
                                child: Text('Meal 4 / Snack'),
                              ),
                            ],
                            onChanged: (v) {
                              if (v == null) return;
                              setDlg(() => row['meal'] = v);
                            },
                          ),
                          const SizedBox(height: 8),

                          InkWell(
                            onTap: () async {
                              final mealNum = (row['meal'] as int?) ?? 1;
                              final picked = await _pickDishForMealDialog(
                                mealNum,
                              );
                              if (picked == null) return;

                              setDlg(() {
                                row['dishId'] = picked['id'].toString();
                              });
                            },
                            child: InputDecorator(
                              decoration: const InputDecoration(
                                labelText: 'Dish',
                                border: OutlineInputBorder(),
                              ),
                              child: Text(() {
                                final id = row['dishId'] as String?;
                                if (id == null || id.isEmpty) {
                                  return 'Tap to choose';
                                }
                                final dish = _dishById(id);
                                if (dish == null || dish.isEmpty) {
                                  return 'Tap to choose';
                                }
                                return (dish['name'] ?? 'Unnamed').toString();
                              }(), overflow: TextOverflow.ellipsis),
                            ),
                          ),
                          const SizedBox(height: 8),

                          TextFormField(
                            initialValue: (row['servings'] as int).toString(),
                            decoration: const InputDecoration(
                              labelText: 'Servings',
                            ),
                            keyboardType: TextInputType.number,
                            onChanged: (v) {
                              setDlg(() {
                                row['servings'] = int.tryParse(v) ?? 1;
                              });
                            },
                          ),
                          const SizedBox(height: 8),

                          DropdownButtonFormField<String>(
                            value: (row['preset'] ?? 'Normal').toString(),
                            decoration: const InputDecoration(
                              labelText: 'Preset / note',
                            ),
                            items: _presets
                                .map(
                                  (p) => DropdownMenuItem<String>(
                                    value: p,
                                    child: Text(p),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) {
                              if (v == null) return;
                              setDlg(() => row['preset'] = v);
                            },
                          ),
                          const Divider(height: 24),
                        ],
                      );
                    }),

                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        icon: const Icon(Icons.add),
                        label: const Text('Add another dish'),
                        onPressed: () => setDlg(() {
                          rows.add({
                            'meal': 1,
                            'dishId': null,
                            'servings': 1,
                            'preset': 'Normal',
                          });
                        }),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                ElevatedButton.icon(
                  icon: const Icon(Icons.swap_horiz),
                  label: const Text('Replace'),
                  onPressed: () {
                    final toApply = rows
                        .where(
                          (r) => (r['dishId'] as String?)?.isNotEmpty ?? false,
                        )
                        .toList();

                    if (toApply.isEmpty) {
                      _toast('Choose at least one dish');
                      return;
                    }

                    Navigator.pop(ctx);
                    _applyBulkReplaceRows(toApply);
                  },
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _applyBulkReplaceRows(List<Map<String, dynamic>> rows) {
    if (_selected.isEmpty) return;

    // Group rows by meal number
    final Map<int, List<_DishEdit>> byMeal = {};
    for (final r in rows) {
      final meal = (r['meal'] as int?) ?? 1;
      final dishId = (r['dishId'] as String?) ?? '';
      if (dishId.isEmpty) continue;

      final servings = (r['servings'] as int?) ?? 1;
      final preset = (r['preset'] ?? 'Normal').toString();

      byMeal.putIfAbsent(meal, () => <_DishEdit>[]);
      byMeal[meal]!.add(
        _DishEdit(dishId: dishId, servings: servings, preset: preset),
      );
    }

    if (byMeal.isEmpty) {
      _toast('No valid replacement rows');
      return;
    }

    setState(() {
      for (final cid in _selected) {
        _clientMeals.putIfAbsent(cid, () => {});
        final meals = _clientMeals[cid]!;

        for (final entry in byMeal.entries) {
          final meal = entry.key;
          final newDishes = entry.value;

          meals.putIfAbsent(meal, () => _MealEdit());
          final mealEdit = meals[meal]!;

          mealEdit.dishes
            ..clear()
            ..addAll(
              newDishes.map(
                (d) => _DishEdit(
                  dishId: d.dishId,
                  servings: d.servings,
                  preset: d.preset,
                ),
              ),
            );
        }
      }

      _dirty = true;
    });

    _recomputeMenuCounts();
    _toast(
      'Replaced ${byMeal.length} meal(s) for ${_selected.length} client(s)',
    );
  }

  // ======================================================
  // ======================================================
  // ⭐ COPY / PULL DIET CHART FROM ANOTHER DATE
  // ======================================================

  bool _hasAnyAssignedDishes() {
    for (final meals in _clientMeals.values) {
      for (final mealEdit in meals.values) {
        for (final d in mealEdit.dishes) {
          if (d.dishId.isNotEmpty && d.servings > 0) return true;
        }
      }
    }
    return false;
  }

  Future<void> _openCopyPlanDialog() async {
    bool copyMenuAlso = true;

    final action = await showDialog<String?>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDlg) {
            return AlertDialog(
              title: const Text('Copy diet chart'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Target date: ${_yyyyMmDd(_selectedDate)}\n\n'
                    'This will overwrite the current on-screen meals for ALL clients on the target date. '
                    'After copying, press Save to commit.',
                  ),
                  const SizedBox(height: 12),
                  CheckboxListTile(
                    value: copyMenuAlso,
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Also copy “Today\'s menu” (day_menus)'),
                    subtitle: const Text(
                      'Recommended. Keeps the meal boxes & dish picker aligned.',
                    ),
                    onChanged: (v) => setDlg(() => copyMenuAlso = v ?? true),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, null),
                  child: const Text('Cancel'),
                ),
                OutlinedButton(
                  onPressed: () => Navigator.pop(ctx, 'yesterday'),
                  child: const Text('Copy yesterday'),
                ),
                ElevatedButton(
                  onPressed: () => Navigator.pop(ctx, 'pick'),
                  child: const Text('Pick date…'),
                ),
              ],
            );
          },
        );
      },
    );

    if (action == null) return;

    DateTime? source;

    if (action == 'yesterday') {
      // yesterday relative to TARGET date (this is what you want for planning tomorrow)
      source = _selectedDate.subtract(const Duration(days: 1));
    } else if (action == 'pick') {
      final picked = await showDatePicker(
        context: context,
        initialDate: _selectedDate.subtract(const Duration(days: 1)),
        firstDate: DateTime(2023),
        lastDate: DateTime(2035),
      );
      if (picked == null) return;
      source = picked;
    }

    if (source == null) return;

    await _copyDietChartFromDate(source, copyMenuAlso: copyMenuAlso);
  }

  Future<void> _copyDietChartFromDate(
    DateTime sourceDate, {
    required bool copyMenuAlso,
  }) async {
    final srcStr = _yyyyMmDd(sourceDate);
    final tgtStr = _yyyyMmDd(_selectedDate);

    if (srcStr == tgtStr) {
      _toast('Source and target dates are the same.');
      return;
    }

    // Confirm overwrite if target already has content or unsaved edits
    final targetHasAnything = _hasAnyAssignedDishes();

    if (_dirty || targetHasAnything) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Overwrite current plan?'),
          content: Text(
            'This will overwrite the current on-screen diet chart for $tgtStr.\n\n'
            'You can still press Save afterwards to commit it to the database.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Overwrite'),
            ),
          ],
        ),
      );

      if (ok != true) return;
    }

    setState(() => _loading = true);

    try {
      // 1) Load source diet_chart rows
      final rawDiet = await _sb
          .from('diet_chart')
          .select(
            'client_id, meal_number, dish_id, servings, preset, dish_index',
          )
          .eq('plan_date', srcStr)
          .order('meal_number')
          .order('dish_index');

      final dietRows = List<Map<String, dynamic>>.from(rawDiet as List);

      if (dietRows.isEmpty) {
        _toast('No diet chart found on $srcStr.');
        return;
      }

      // 2) Build fresh meals map for ALL clients
      final Map<String, Map<int, _MealEdit>> newMeals = {};

      for (final c in _clients) {
        final cid = (c['id'] ?? '').toString();
        if (cid.isEmpty) continue;

        newMeals[cid] = {
          1: _MealEdit(),
          2: _MealEdit(),
          3: _MealEdit(),
          4: _MealEdit(),
        };
      }

      final Set<String> newTodayDishIds = <String>{};

      for (final row in dietRows) {
        final cid = (row['client_id'] ?? '').toString();
        if (!newMeals.containsKey(cid)) continue;

        final dishId = (row['dish_id'] ?? '').toString();
        if (dishId.isEmpty) continue;

        final mealNumRaw = (row['meal_number'] as num?)?.toInt() ?? 1;
        final mealNum = (mealNumRaw < 1)
            ? 1
            : (mealNumRaw > 4)
            ? 4
            : mealNumRaw;

        final servings = (row['servings'] as num?)?.toInt() ?? 1;
        final preset = (row['preset'] ?? 'Normal').toString();

        newMeals[cid]![mealNum]!.dishes.add(
          _DishEdit(dishId: dishId, servings: servings, preset: preset),
        );

        newTodayDishIds.add(dishId);
      }

      // 3) Copy / derive day menu (optional)
      final Map<int, Set<String>> newMenuByMeal = {
        1: <String>{},
        2: <String>{},
        3: <String>{},
        4: <String>{},
      };

      if (copyMenuAlso) {
        List<Map<String, dynamic>> menuRows = [];
        try {
          final rawMenu = await _sb
              .from('day_menus')
              .select('dish_id, servings, meal_number')
              .eq('plan_date', srcStr);

          menuRows = (rawMenu as List).cast<Map<String, dynamic>>();
        } catch (_) {
          // backward compatible
          final rawMenu = await _sb
              .from('day_menus')
              .select('dish_id, servings')
              .eq('plan_date', srcStr);

          menuRows = (rawMenu as List)
              .cast<Map<String, dynamic>>()
              .map((m) => {...m, 'meal_number': 1})
              .toList();
        }

        if (menuRows.isNotEmpty) {
          for (final row in menuRows) {
            final did = (row['dish_id'] ?? '').toString();
            if (did.isEmpty) continue;

            final mealNumRaw = (row['meal_number'] as num?)?.toInt() ?? 1;
            final mealNum = (mealNumRaw < 1)
                ? 1
                : (mealNumRaw > 4)
                ? 4
                : mealNumRaw;

            newMenuByMeal[mealNum]!.add(did);
          }
        } else {
          // If no menu rows exist, derive menu from diet_chart rows
          for (final row in dietRows) {
            final did = (row['dish_id'] ?? '').toString();
            if (did.isEmpty) continue;

            final mealNumRaw = (row['meal_number'] as num?)?.toInt() ?? 1;
            final mealNum = (mealNumRaw < 1)
                ? 1
                : (mealNumRaw > 4)
                ? 4
                : mealNumRaw;

            newMenuByMeal[mealNum]!.add(did);
          }
        }
      }

      // 4) Apply into UI state
      setState(() {
        _clientMeals
          ..clear()
          ..addAll(newMeals);

        _todayDishIds
          ..clear()
          ..addAll(newTodayDishIds);

        if (copyMenuAlso) {
          for (int m = 1; m <= 4; m++) {
            _dayMenuDishIdsByMeal[m]!
              ..clear()
              ..addAll(newMenuByMeal[m]!);
          }
          _syncDayMenuUnionFromMeals();
        }

        _dirty = true;
      });

      // 5) Sync day_menus for target date (so menu doesn't revert on refresh)
      if (copyMenuAlso) {
        try {
          await _sb.from('day_menus').delete().eq('plan_date', tgtStr);
        } catch (e) {
          debugPrint('Failed to clear target day_menus: $e');
        }
      }

      // 6) Update counts + persist servings to day_menus
      await _recomputeMenuCounts();

      _toast('Copied plan from $srcStr → $tgtStr. Press Save.');
    } catch (e) {
      _toast('Copy failed: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // ======================================================
  // COPY DAY (Yesterday / Pick Date)
  // ======================================================
  Future<bool> _confirmOverwriteForCopy() async {
    // Check if there is anything already in the editor for the current day
    bool hasAnyAssigned = false;

    for (final meals in _clientMeals.values) {
      for (final mealEdit in meals.values) {
        if (mealEdit.dishes.isNotEmpty) {
          hasAnyAssigned = true;
          break;
        }
      }
      if (hasAnyAssigned) break;
    }

    final hasMenu = _dayMenuDishIds.isNotEmpty;

    // If nothing exists and not dirty -> no need to confirm
    if (!_dirty && !hasAnyAssigned && !hasMenu) return true;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Overwrite current day?'),
        content: Text(
          'Copying will replace the current plan for ${_yyyyMmDd(_selectedDate)} in the editor.\n\n'
          'Any unsaved changes will be lost. Continue?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Continue'),
          ),
        ],
      ),
    );

    return ok == true;
  }

  Future<void> _openCopyDayDialog() async {
    final proceed = await _confirmOverwriteForCopy();
    if (!proceed) return;

    final choice = await showDialog<String?>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Copy Day'),
        content: Text(
          'Copy a full diet chart into ${_yyyyMmDd(_selectedDate)}.\n\n'
          'Tip: After copying, press Save to commit it to the database.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Cancel'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(ctx, 'yesterday'),
            child: const Text('Copy Yesterday'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, 'pick'),
            child: const Text('Pick Date…'),
          ),
        ],
      ),
    );

    if (choice == null) return;

    DateTime? source;

    if (choice == 'yesterday') {
      source = _selectedDate.subtract(const Duration(days: 1));
    } else if (choice == 'pick') {
      final picked = await showDatePicker(
        context: context,
        initialDate: _selectedDate.subtract(const Duration(days: 1)),
        firstDate: DateTime(2023),
        lastDate: DateTime(2035),
      );
      if (picked == null) return;
      source = picked;
    }

    if (source == null) return;

    await _copyDietPlanFromDate(source);
  }

  Future<void> _copyDietPlanFromDate(DateTime sourceDate) async {
    final from = _yyyyMmDd(sourceDate);
    final to = _yyyyMmDd(_selectedDate);

    if (from == to) {
      _toast('Source date and target date are the same.');
      return;
    }

    setState(() => _loading = true);

    try {
      // 1) Load diet_chart rows for source date
      final dietRows = await _sb
          .from('diet_chart')
          .select(
            'client_id, meal_number, dish_id, servings, preset, dish_index',
          )
          .eq('plan_date', from)
          .order('client_id')
          .order('meal_number')
          .order('dish_index');

      final rows = (dietRows as List).cast<Map<String, dynamic>>();

      if (rows.isEmpty) {
        _toast('No diet plan found on $from.');
        return;
      }

      // 2) Load day_menus rows for source date (optional but best)
      List<Map<String, dynamic>> menuRows = [];
      try {
        final raw = await _sb
            .from('day_menus')
            .select('dish_id, meal_number')
            .eq('plan_date', from);

        menuRows = (raw as List).cast<Map<String, dynamic>>();
      } catch (_) {
        // fallback if meal_number doesn't exist
        try {
          final raw = await _sb
              .from('day_menus')
              .select('dish_id')
              .eq('plan_date', from);

          menuRows = (raw as List)
              .cast<Map<String, dynamic>>()
              .map((m) => {...m, 'meal_number': 1})
              .toList();
        } catch (_) {
          menuRows = [];
        }
      }

      // 3) Clear existing menu rows for TARGET date so old chips don't linger
      try {
        await _sb.from('day_menus').delete().eq('plan_date', to);
      } catch (_) {}

      // 4) Apply in-memory
      setState(() {
        // Clear current assignments
        for (final meals in _clientMeals.values) {
          for (final mealEdit in meals.values) {
            mealEdit.dishes.clear();
          }
        }

        _todayDishIds.clear();

        // Clear today's menu state
        for (int m = 1; m <= 4; m++) {
          _dayMenuDishIdsByMeal[m]!.clear();
        }
        _dayMenuCounts.clear();

        // A) copy menu columns first (if present)
        for (final r in menuRows) {
          final did = (r['dish_id'] ?? '').toString();
          if (did.isEmpty) continue;

          final mealNum = (r['meal_number'] as num?)?.toInt() ?? 1;
          final safeMeal = mealNum < 1 ? 1 : (mealNum > 4 ? 4 : mealNum);

          // dish can live in only one meal column
          for (int mm = 1; mm <= 4; mm++) {
            _dayMenuDishIdsByMeal[mm]!.remove(did);
          }
          _dayMenuDishIdsByMeal[safeMeal]!.add(did);
        }

        // B) copy diet rows
        for (final r in rows) {
          final cid = (r['client_id'] ?? '').toString();
          final did = (r['dish_id'] ?? '').toString();
          if (cid.isEmpty || did.isEmpty) continue;

          final mealNum = (r['meal_number'] as num?)?.toInt() ?? 1;
          final safeMeal = mealNum < 1 ? 1 : (mealNum > 4 ? 4 : mealNum);

          final servings = (r['servings'] as num?)?.toInt() ?? 1;
          final preset = (r['preset'] ?? 'Normal').toString();

          if (_clientMeals.containsKey(cid)) {
            _clientMeals[cid]![safeMeal]!.dishes.add(
              _DishEdit(dishId: did, servings: servings, preset: preset),
            );
          }

          _todayDishIds.add(did);

          // Ensure used dishes appear in today's menu if they weren't in day_menus
          final alreadyInMenu = _dayMenuDishIdsByMeal.values.any(
            (set) => set.contains(did),
          );
          if (!alreadyInMenu) {
            _dayMenuDishIdsByMeal[safeMeal]!.add(did);
          }
        }

        _syncDayMenuUnionFromMeals();

        _dirty = true;
      });

      // 5) Recompute counts + persist day_menus for target date
      await _recomputeMenuCounts();

      _toast('Copied diet plan from $from → $to. Press Save to commit.');
    } catch (e) {
      _toast('Copy failed: $e');
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  // BUILD
  // ======================================================
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 2,
        centerTitle: true,

        title: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              DateFormat('EEEE, d MMMM yyyy').format(_selectedDate),
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Colors.black,
              ),
            ),
            SizedBox(height: 2),
            Text(
              'Diet Chart (${_filteredClients.length}/${_clients.length})',
              style: const TextStyle(fontSize: 12, color: Colors.black87),
            ),
          ],
        ),

        actions: [
          IconButton(
            icon: const Icon(Icons.delete_sweep, color: Colors.redAccent),
            tooltip: 'Clear whole day',
            onPressed: _openClearWholeDayDialog,
          ),
          IconButton(
            icon: const Icon(Icons.save, color: Colors.black),
            onPressed: _saveAll,
          ),
          IconButton(
            icon: const Icon(Icons.calendar_today, color: Colors.black),
            onPressed: _pickDate,
          ),
          IconButton(
            icon: const Icon(Icons.refresh, color: Colors.black),
            onPressed: _loadAll,
          ),
          IconButton(
            icon: const Icon(Icons.logout, color: Colors.black),
            tooltip: 'Logout',
            onPressed: _confirmLogout,
          ),
          IconButton(
            icon: const Icon(Icons.unfold_less, color: Colors.black),
            tooltip: 'Collapse all client cards',
            onPressed: _expanded.isEmpty ? null : _collapseAllClients,
          ),
        ],
      ),
      // ⭐ MAIN BODY — HISTORY PANEL + ACTION BUTTONS + TODAY'S MENU + CLIENT LIST
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : LayoutBuilder(
              builder: (context, constraints) {
                // ✅ Cap how tall the whole "top area" can be.
                // Change 0.55 → 0.50 or 0.45 if you want even more space for clients.
                final topMaxHeight = constraints.maxHeight * 0.55;

                return Column(
                  children: [
                    // ✅ TOP AREA (filters + today's menu + meal sets)
                    ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: topMaxHeight),
                      child: SingleChildScrollView(
                        physics: const ClampingScrollPhysics(),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _buildControlsPanel(),
                            _buildTodayMenuBar(),
                            const SizedBox(height: 4),
                            _buildMealSetsSection(),
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(height: 4),

                    // ✅ CLIENT LIST (always gets space, no overflow)
                    Expanded(
                      child: RefreshIndicator(
                        onRefresh: _loadAll,
                        child: ListView.builder(
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
                          itemCount: _filteredClients.length,
                          itemBuilder: (_, i) =>
                              _clientCard(_filteredClients[i]),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
    );
  }

  Widget _buildControlsPanel() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      child: Card(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: Colors.black12),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          child: Column(
            children: [
              // ---------- HEADER (always visible) ----------
              Row(
                children: [
                  const Icon(Icons.tune, size: 18, color: Colors.deepPurple),
                  const SizedBox(width: 8),
                  const Text(
                    'Filters & actions',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${_filteredClients.length}/${_clients.length}',
                    style: const TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                  if (_selected.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Text(
                      '• ${_selected.length} selected',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Colors.deepPurple,
                      ),
                    ),
                  ],
                  const Spacer(),
                  IconButton(
                    icon: Icon(
                      _controlsExpanded ? Icons.expand_less : Icons.expand_more,
                    ),
                    tooltip: _controlsExpanded ? 'Collapse' : 'Expand',
                    onPressed: () {
                      setState(() => _controlsExpanded = !_controlsExpanded);
                    },
                  ),
                ],
              ),

              // ---------- BODY (collapsible) ----------
              if (_controlsExpanded) ...[
                const Divider(height: 14),

                // SEARCH FIELD
                TextField(
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Search clients...',
                  ),
                  onChanged: (v) => setState(() => _search = v),
                ),

                const SizedBox(height: 10),

                // Filters: Rider / Dish / Group (responsive)
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    // Rider filter
                    SizedBox(
                      width: 260,
                      child: DropdownButtonFormField<String?>(
                        isDense: true,
                        decoration: const InputDecoration(
                          labelText: 'Filter by rider',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        value: _selectedRiderId,
                        items: [
                          const DropdownMenuItem(
                            value: null,
                            child: Text('All riders'),
                          ),
                          ..._riders.map(
                            (r) => DropdownMenuItem(
                              value: r['id'].toString(),
                              child: Text(r['name'] ?? 'Unnamed'),
                            ),
                          ),
                        ],
                        onChanged: (v) => setState(() => _selectedRiderId = v),
                      ),
                    ),

                    // Dish filter
                    SizedBox(
                      width: 260,
                      child: InkWell(
                        onTap: () async {
                          final picked = await _pickDishDialog();
                          if (picked == null) return;

                          final id = picked['id']?.toString() ?? '';
                          if (id.isEmpty) return;

                          setState(() => _filterDishId = id);
                        },
                        child: InputDecorator(
                          decoration: InputDecoration(
                            labelText: 'Filter by dish',
                            border: const OutlineInputBorder(),
                            isDense: true,
                            suffixIcon: ((_filterDishId ?? '').isEmpty)
                                ? const Icon(Icons.search, size: 18)
                                : IconButton(
                                    tooltip: 'Clear dish filter',
                                    icon: const Icon(Icons.close, size: 18),
                                    onPressed: () {
                                      setState(() => _filterDishId = null);
                                    },
                                  ),
                          ),
                          child: Text(
                            ((_filterDishId ?? '').isEmpty)
                                ? 'All dishes'
                                : (_dishNameById[_filterDishId!] ??
                                      (_dishById(
                                            _filterDishId!,
                                          )?['name']?.toString() ??
                                          'Selected dish')),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ),

                    // Group filter
                    SizedBox(
                      width: 180,
                      child: DropdownButtonFormField<String?>(
                        isDense: true,
                        decoration: const InputDecoration(
                          labelText: 'Group',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        value: _selectedGroupId,
                        items: [
                          const DropdownMenuItem(
                            value: null,
                            child: Text('All groups'),
                          ),
                          ..._clientGroups.map(
                            (g) => DropdownMenuItem(
                              value: g['id'].toString(),
                              child: Text(
                                (g['name'] ?? '').toString(),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                        onChanged: (v) => setState(() => _selectedGroupId = v),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // Selection buttons (Wrap avoids overflow)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ElevatedButton.icon(
                      icon: const Icon(Icons.select_all),
                      label: const Text('Select All'),
                      onPressed: () {
                        final ids = _filteredClients
                            .map((c) => c['id'].toString())
                            .toList();

                        setState(() {
                          _selected
                            ..clear()
                            ..addAll(ids);

                          if (_selectionFilter ==
                              _SelectionFilter.unselectedOnly) {
                            _selectionFilter = _SelectionFilter.selectedOnly;
                          }
                        });
                      },
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.flip_to_back),
                      label: const Text('Select Remaining'),
                      onPressed: _selectRemainingClients,
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.check_box_outline_blank),
                      label: const Text('Unselect All'),
                      onPressed: _selected.isEmpty ? null : _unselectAllClients,
                    ),
                    ElevatedButton.icon(
                      icon: const Icon(Icons.clear_all),
                      label: const Text('Clear'),
                      onPressed: () {
                        setState(() {
                          _selected.clear();
                          _historyClientIds.clear();
                          _historyDishIds.clear();
                          _historyDate = null;
                          _historyMealNumber = null;
                          _historyShowNonReceivers = false;
                          _historyMatchAllDishes = true;
                          _selectionFilter = _SelectionFilter.all;

                          // ✅ NEW: clear dish filter too
                          _filterDishId = null;
                        });
                      },
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.history),
                      label: const Text("History Filter"),
                      onPressed: _openHistoryFilterDialog,
                    ),
                  ],
                ),

                const SizedBox(height: 10),

                // Switches + View chips
                Row(
                  children: [
                    Switch(
                      value: _showInactiveClients,
                      onChanged: (v) =>
                          setState(() => _showInactiveClients = v),
                    ),
                    const SizedBox(width: 4),
                    const Text('Show inactive clients'),

                    const SizedBox(width: 16),

                    FilterChip(
                      label: const Text('Only alerts'),
                      selected: _alertFilterOnly,
                      selectedColor: Colors.red.shade50,
                      onSelected: (v) => setState(() => _alertFilterOnly = v),
                    ),

                    const SizedBox(width: 16),

                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text(
                              'View:',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(width: 8),
                            ChoiceChip(
                              label: const Text('All'),
                              selected:
                                  _selectionFilter == _SelectionFilter.all,
                              onSelected: (_) => setState(
                                () => _selectionFilter = _SelectionFilter.all,
                              ),
                            ),
                            const SizedBox(width: 6),
                            ChoiceChip(
                              label: Text('Selected (${_selected.length})'),
                              selected:
                                  _selectionFilter ==
                                  _SelectionFilter.selectedOnly,
                              onSelected: (_) => setState(
                                () => _selectionFilter =
                                    _SelectionFilter.selectedOnly,
                              ),
                            ),
                            const SizedBox(width: 6),
                            ChoiceChip(
                              label: const Text('Unselected'),
                              selected:
                                  _selectionFilter ==
                                  _SelectionFilter.unselectedOnly,
                              onSelected: (_) => setState(
                                () => _selectionFilter =
                                    _SelectionFilter.unselectedOnly,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),

                const Divider(height: 18),

                // ACTION BUTTONS
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ElevatedButton.icon(
                      icon: const Icon(Icons.playlist_add),
                      label: const Text('Assign Dish'),
                      onPressed: _openBulkAssignDialog,
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.swap_horiz),
                      label: const Text('Replace Dish'),
                      onPressed: _openBulkReplaceDialog,
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.delete_sweep),
                      label: const Text('Remove Dish'),
                      onPressed: _openBulkRemoveDialog,
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.copy),
                      label: const Text('Copy Day'),
                      onPressed: _openCopyDayDialog,
                    ),

                    // Keep these two as you currently have them (working in your UI)
                    OutlinedButton.icon(
                      icon: const Icon(Icons.layers_outlined),
                      label: const Text('Meal Sets'),
                      onPressed: () => _openMealSetsDialog(replaceMode: false),
                    ),

                    OutlinedButton.icon(
                      icon: const Icon(Icons.swap_horiz),
                      label: const Text('Replace Meal Set'),
                      onPressed: () => _openMealSetsDialog(replaceMode: true),
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.auto_awesome),
                      label: const Text('Set Generator'),
                      onPressed: _openMealSetTemplatesDialog,
                    ),

                    TextButton.icon(
                      icon: const Icon(Icons.local_shipping_outlined),
                      label: const Text("Delivery Report"),
                      onPressed: _openDeliveryReport,
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.restaurant_menu),
                      label: const Text("Kitchen Summary"),
                      onPressed: _openKitchenSummary,
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.date_range),
                      label: const Text("Multi-Day Summary"),
                      onPressed: _openMultiKitchenSummary,
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // ======================================================
  // TODAY'S MENU BAR (in-memory list of dishes + counts)
  // ======================================================
  Widget _buildTodayMenuBar() {
    List<Map<String, dynamic>> _menuDishesForMeal(int meal) {
      final ids = _dayMenuDishIdsByMeal[meal] ?? const <String>{};

      final list = _dishes
          .where((d) => ids.contains(d['id'].toString()))
          .toList();

      list.sort(
        (a, b) => (a['name'] ?? '').toString().toLowerCase().compareTo(
          (b['name'] ?? '').toString().toLowerCase(),
        ),
      );

      return list;
    }

    Future<void> _addDishToMeal(int meal) async {
      final picked = await _pickDishDialog(); // full list (menu building)
      if (picked == null) return;

      final dishId = picked['id'].toString();
      final dateStr = _yyyyMmDd(_selectedDate);

      // Persist (meal_number should exist in DB)
      try {
        await _sb.from('day_menus').upsert({
          'plan_date': dateStr,
          'dish_id': dishId,
          'meal_number': meal,
          'servings': _dayMenuCounts[dishId] ?? 0,
        }, onConflict: 'plan_date,dish_id');
      } catch (e) {
        // Fallback if meal_number doesn't exist yet
        await _sb.from('day_menus').upsert({
          'plan_date': dateStr,
          'dish_id': dishId,
          'servings': _dayMenuCounts[dishId] ?? 0,
        }, onConflict: 'plan_date,dish_id');
      }

      setState(() {
        // A dish can live in only ONE meal column
        for (int m = 1; m <= 4; m++) {
          _dayMenuDishIdsByMeal[m]!.remove(dishId);
        }
        _dayMenuDishIdsByMeal[meal]!.add(dishId);

        _syncDayMenuUnionFromMeals();
        _dayMenuCounts.putIfAbsent(dishId, () => 0);
      });

      _recomputeMenuCounts();
    }

    Widget _mealBox(int meal) {
      final menuDishes = _menuDishesForMeal(meal);

      return Container(
        width: 320,
        margin: const EdgeInsets.only(right: 10),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.grey.shade50,
          border: Border.all(color: Colors.black12),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  _menuMealLabel(meal),
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.add, size: 18),
                  tooltip: 'Add dish to ${_menuMealLabel(meal)}',
                  onPressed: () => _addDishToMeal(meal),
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (menuDishes.isEmpty)
              const Text(
                'No dishes',
                style: TextStyle(fontSize: 11, color: Colors.black54),
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: -4,
                children: menuDishes.map((d) {
                  final dishId = d['id'].toString();
                  final name = (d['name'] ?? 'Unnamed').toString();
                  final count = _dayMenuCounts[dishId] ?? 0;

                  final labelText = count > 0 ? '×$count  $name' : name;

                  return InputChip(
                    label: Text(
                      labelText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: count > 0
                            ? FontWeight.w600
                            : FontWeight.w400,
                      ),
                    ),
                    onDeleted: () async {
                      final dateStr = _yyyyMmDd(_selectedDate);

                      await _sb
                          .from('day_menus')
                          .delete()
                          .eq('plan_date', dateStr)
                          .eq('dish_id', dishId);

                      setState(() {
                        _dayMenuDishIdsByMeal[meal]!.remove(dishId);
                        _syncDayMenuUnionFromMeals();
                        _dayMenuCounts.remove(dishId);
                      });
                    },
                  );
                }).toList(),
              ),
          ],
        ),
      );
    }

    final totalMenuDishes = _dayMenuDishIds.length;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                "Today's menu",
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
              ),
              const SizedBox(width: 8),
              Text(
                '($totalMenuDishes dishes)',
                style: const TextStyle(fontSize: 12, color: Colors.black54),
              ),
              const Spacer(),

              if (_todayMenuExpanded)
                const Text(
                  'Use + in each meal box',
                  style: TextStyle(fontSize: 11, color: Colors.black54),
                ),

              IconButton(
                icon: Icon(
                  _todayMenuExpanded ? Icons.expand_less : Icons.expand_more,
                  color: Colors.black54,
                ),
                tooltip: _todayMenuExpanded ? 'Collapse' : 'Expand',
                onPressed: () =>
                    setState(() => _todayMenuExpanded = !_todayMenuExpanded),
              ),
            ],
          ),

          const SizedBox(height: 6),

          if (_todayMenuExpanded)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [_mealBox(1), _mealBox(2), _mealBox(3), _mealBox(4)],
              ),
            ),
        ],
      ),
    );
  }

  // ======================================================
  // ⭐ MEAL SETS (group clients by identical M1..M4 dishes + servings + preset)
  // ======================================================

  List<_MealSet> _computeMealSetsForCurrentView() {
    // Use the SAME clients you are currently viewing (filters + selection view)
    final viewClientIds = _filteredClients
        .map((c) => (c['id'] ?? '').toString())
        .where((id) => id.isNotEmpty)
        .toSet();

    final Map<String, _MealSet> map = {};

    for (final cid in viewClientIds) {
      final meals = _clientMeals[cid];
      if (meals == null) continue;

      final keyParts = <String>[];
      final Map<int, List<_DishEdit>> snapshot = {};

      bool hasAnyDish = false;

      for (int m = 1; m <= 4; m++) {
        final dishList = (meals[m]?.dishes ?? const <_DishEdit>[])
            .where((d) => d.dishId.isNotEmpty && d.servings > 0)
            .toList();

        snapshot[m] = dishList.map((d) => d.copyWith()).toList();

        if (dishList.isNotEmpty) hasAnyDish = true;

        // Key includes: dishId + servings + preset, and keeps order
        final dishKey = dishList
            .map((d) => '${d.dishId}~${d.servings}~${d.preset}')
            .join('|');

        keyParts.add('M$m:$dishKey');
      }

      // If a client has no dishes at all, don't include in sets
      if (!hasAnyDish) continue;

      final key = keyParts.join('||');

      final existing = map[key];
      if (existing == null) {
        map[key] = _MealSet(key: key, meals: snapshot, clientIds: [cid]);
      } else {
        existing.clientIds.add(cid);
      }
    }

    final list = map.values.toList()
      ..sort((a, b) => b.clientIds.length.compareTo(a.clientIds.length));

    return list;
  }

  String _mealSetDishLabel(_DishEdit d) {
    final name =
        _dishNameById[d.dishId] ??
        (_dishById(d.dishId)?['name'] ?? d.dishId).toString();

    final preset = (d.preset.trim().isEmpty || d.preset == 'Normal')
        ? ''
        : ' (${d.preset})';

    return '$name ×${d.servings}$preset';
  }

  String _mealSetMealSummary(_MealSet set, int mealNum) {
    final dishes = set.meals[mealNum] ?? const <_DishEdit>[];
    if (dishes.isEmpty) return '—';
    return dishes.map(_mealSetDishLabel).join('  ');
  }

  Future<void> _openMealSetDetailsDialog(_MealSet set, int displayIndex) async {
    final names =
        set.clientIds
            .map((id) => _clientNameById[id] ?? id)
            .where((n) => n.trim().isNotEmpty)
            .toList()
          ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Meal Set $displayIndex — ${set.clientIds.length} clients'),
        content: SizedBox(
          width: 620,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (int m = 1; m <= 4; m++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      'M$m: ${_mealSetMealSummary(set, m)}',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                const SizedBox(height: 12),
                const Text(
                  'Clients',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: -6,
                  children: names
                      .map(
                        (n) => Chip(
                          label: Text(n),
                          visualDensity: VisualDensity.compact,
                        ),
                      )
                      .toList(),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              // Select everyone in this set (super useful for packing + bulk ops)
              setState(() {
                _selected
                  ..clear()
                  ..addAll(set.clientIds);
                _selectionFilter = _SelectionFilter.selectedOnly;
              });
              Navigator.pop(ctx);
            },
            child: const Text('Select clients'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _mealSetCard(_MealSet set, int displayIndex) {
    return InkWell(
      onTap: () => _openMealSetDetailsDialog(set, displayIndex),
      child: Container(
        width: 360,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: Colors.black12),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Set $displayIndex — ${set.clientIds.length} clients',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            for (int m = 1; m <= 4; m++)
              Text(
                'M$m: ${_mealSetMealSummary(set, m)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: Colors.black87),
              ),
            const SizedBox(height: 6),
            const Text(
              'Tap to view client names',
              style: TextStyle(fontSize: 11, color: Colors.black54),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMealSetsSection() {
    final sets = _computeMealSetsForCurrentView();
    if (sets.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ======================================================
          // HEADER ROW (TITLE + COUNT + COLLAPSE BUTTON)
          // ======================================================
          Row(
            children: [
              const Text(
                'Meal sets',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
              ),
              const SizedBox(width: 8),
              Text(
                '(${sets.length})',
                style: const TextStyle(fontSize: 12, color: Colors.black54),
              ),
              const Spacer(),

              // 👇 Collapse / Expand toggle
              TextButton.icon(
                icon: Icon(
                  _mealSetsCollapsed ? Icons.expand_more : Icons.expand_less,
                  size: 18,
                ),
                label: Text(
                  _mealSetsCollapsed ? 'Expand' : 'Collapse',
                  style: const TextStyle(fontSize: 12),
                ),
                onPressed: () {
                  setState(() {
                    _mealSetsCollapsed = !_mealSetsCollapsed;
                  });
                },
              ),
            ],
          ),

          // ======================================================
          // BODY (COLLAPSIBLE CONTENT)
          // ======================================================
          AnimatedCrossFade(
            firstChild: const SizedBox.shrink(),
            secondChild: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 6),
                const Text(
                  'Tap a set to view clients',
                  style: TextStyle(fontSize: 11, color: Colors.black54),
                ),
                const SizedBox(height: 6),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (int i = 0; i < sets.length; i++)
                        Padding(
                          padding: const EdgeInsets.only(right: 10),
                          child: _mealSetCard(sets[i], i + 1),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            crossFadeState: _mealSetsCollapsed
                ? CrossFadeState.showFirst
                : CrossFadeState.showSecond,
            duration: const Duration(milliseconds: 200),
          ),
        ],
      ),
    );
  } // ======================================================
  // ALERT HELPERS – per‑client summary of “bad” dishes
  // ======================================================

  /// For a given client, returns a map:
  ///   meal_number -> how many dishes in that meal have an alert
  Map<int, int> _clientAlertsByMeal(String clientId) {
    final Map<int, int> result = {};
    final meals = _clientMeals[clientId];
    if (meals == null) return result;

    meals.forEach((mealNum, mealEdit) {
      int count = 0;
      for (final dEdit in mealEdit.dishes) {
        if (_dishHasAlert(clientId, dEdit.dishId)) {
          count++;
        }
      }
      if (count > 0) {
        result[mealNum] = count;
      }
    });

    return result;
  }

  /// True if this (client, dish) combination is “bad”:
  /// - dish was rated Disliked / Never again, OR
  /// - dish contains an ingredient rated "Not at all" or "Allergic"
  bool _dishHasAlert(String clientId, String dishId) {
    if (dishId.isEmpty) return false;

    // ---------- dish‑level rating ----------
    bool hasBadDishRating = false;
    final dishKey = _menuRatingKey(clientId, dishId);
    final menuRating = _menuRatings[dishKey];
    if (menuRating == 'disliked' || menuRating == 'never_again') {
      hasBadDishRating = true;
    }

    // ---------- ingredient‑level rating ----------
    bool hasBadIngredientRating = false;
    final dishData = _dishById(dishId);
    if (dishData != null && dishData.isNotEmpty) {
      final List<dynamic> ingIds =
          (dishData['ingredient_ids'] as List?) ?? const [];
      for (final ing in ingIds) {
        final key = _ingredientRatingKey(clientId, ing.toString());
        final ingRating = _ingredientRatings[key] ?? 0;
        // 3 = Not at all, 4 = Allergic
        if (ingRating >= 3) {
          hasBadIngredientRating = true;
          break;
        }
      }
    }

    return hasBadDishRating || hasBadIngredientRating;
  }

  /// Human‑readable text like:
  /// "Alerts: disliked/allergic items in Meal 1, Meal 3"
  String _alertSummaryText(Map<int, int> alertsByMeal) {
    if (alertsByMeal.isEmpty) return '';
    final meals = alertsByMeal.keys.toList()..sort();
    final mealLabels = meals.map((m) => 'Meal $m').join(', ');
    return 'Alerts: disliked/allergic items in $mealLabels';
  }
  // ======================================================
  // ⭐ MEAL MATRIX (for collapsed client card)
  // Shows Meal 1..4 with Today / Yday / Day-2 without expanding
  // ======================================================

  Map<String, double> _todayMealTotalsForClient(
    String clientId,
    int mealNumber,
  ) {
    final mealEdit = _clientMeals[clientId]?[mealNumber];
    if (mealEdit == null) return const <String, double>{};

    final totals = <String, double>{};

    for (final d in mealEdit.dishes) {
      if (d.dishId.isEmpty || d.servings <= 0) continue;
      final name = _dishNameById[d.dishId] ?? d.dishId;
      totals[name] = (totals[name] ?? 0) + d.servings.toDouble();
    }

    return totals;
  }

  /// Returns a compact one-line summary like:
  /// "Chicken Haleem ×1 +2"
  String _formatMealCell(Map<String, double> totals) {
    if (totals.isEmpty) return '—';

    final entries = totals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final first = entries.first;
    final remaining = entries.length - 1;

    final qty = first.value;
    final qtyStr = (qty == qty.roundToDouble())
        ? qty.toStringAsFixed(0)
        : qty.toStringAsFixed(1);

    final name = first.key;

    return remaining > 0 ? '$name ×$qtyStr +$remaining' : '$name ×$qtyStr';
  }

  Widget _mealMatrixOnClientCard(String clientId) {
    // Don’t show it if absolutely nothing exists (today + history)
    bool any = false;
    for (int m = 1; m <= 4; m++) {
      final t = _todayMealTotalsForClient(clientId, m);
      final y =
          _prevDay1MealsByClient[clientId]?[m] ?? const <String, double>{};
      final d2 =
          _prevDay2MealsByClient[clientId]?[m] ?? const <String, double>{};
      if (t.isNotEmpty || y.isNotEmpty || d2.isNotEmpty) {
        any = true;
        break;
      }
    }
    if (!any) return const SizedBox.shrink();

    const headerStyle = TextStyle(
      fontSize: 10,
      fontWeight: FontWeight.w700,
      color: Colors.black54,
    );

    const cellStyle = TextStyle(fontSize: 10, color: Colors.black87);

    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: Colors.black12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // header
          Row(
            children: [
              const SizedBox(width: 38),
              Expanded(child: Text('Today', style: headerStyle)),
              const SizedBox(width: 6),
              Expanded(child: Text('Yday', style: headerStyle)),
              const SizedBox(width: 6),
              Expanded(child: Text('Day‑2', style: headerStyle)),
            ],
          ),
          const SizedBox(height: 6),

          // rows (Meal 1..4)
          for (int meal = 1; meal <= 4; meal++)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  SizedBox(
                    width: 38,
                    child: Text('M$meal', style: headerStyle),
                  ),

                  Expanded(
                    child: Text(
                      _formatMealCell(
                        _todayMealTotalsForClient(clientId, meal),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: cellStyle,
                    ),
                  ),
                  const SizedBox(width: 6),

                  Expanded(
                    child: Text(
                      _formatMealCell(
                        _prevDay1MealsByClient[clientId]?[meal] ??
                            const <String, double>{},
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: cellStyle,
                    ),
                  ),
                  const SizedBox(width: 6),

                  Expanded(
                    child: Text(
                      _formatMealCell(
                        _prevDay2MealsByClient[clientId]?[meal] ??
                            const <String, double>{},
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: cellStyle,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  // ======================================================
  // ⭐ "Today / Yesterday / Day-2" quick summary for ONE client
  // ======================================================
  Map<String, double> _todayDishTotalsForClient(String clientId) {
    final meals = _clientMeals[clientId];
    if (meals == null) return const <String, double>{};

    final totals = <String, double>{};

    meals.forEach((_, mealEdit) {
      for (final d in mealEdit.dishes) {
        if (d.dishId.isEmpty || d.servings <= 0) continue;

        final name = _dishNameById[d.dishId] ?? d.dishId;
        totals[name] = (totals[name] ?? 0) + d.servings.toDouble();
      }
    });

    return totals;
  }

  Widget _historyColumn(
    String title,
    String dateStr,
    Map<String, double> totals,
  ) {
    final entries = totals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final top = entries.take(6).toList();

    return Container(
      width: 280,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        border: Border.all(color: Colors.black12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$title — $dateStr',
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: Colors.black54,
            ),
          ),
          const SizedBox(height: 6),
          if (top.isEmpty)
            const Text(
              '—',
              style: TextStyle(fontSize: 11, color: Colors.black38),
            )
          else
            Wrap(
              spacing: 6,
              runSpacing: -8,
              children: [
                for (final e in top)
                  Chip(
                    label: Text(
                      '${e.key} ×${e.value.toStringAsFixed(0)}',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 10),
                    ),
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    backgroundColor: Colors.white,
                  ),
                if (entries.length > top.length)
                  Chip(
                    label: Text(
                      '+${entries.length - top.length} more',
                      style: const TextStyle(fontSize: 10),
                    ),
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    backgroundColor: Colors.white,
                  ),
              ],
            ),
        ],
      ),
    );
  }
  // ======================================================
  // ⭐ Collapsed card meal overview (Today / Yesterday / Day-2)
  // ======================================================

  String _totalsToCompactText(Map<String, double> totals, {int maxItems = 2}) {
    if (totals.isEmpty) return '—';

    final entries = totals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final shown = entries.take(maxItems).toList();
    final parts = shown
        .map((e) => '${e.key}×${e.value.toStringAsFixed(0)}')
        .toList();

    final remaining = entries.length - shown.length;
    if (remaining > 0) parts.add('+$remaining');

    // Two spaces looks nicer than comma in a tight pill
    return parts.join('  ');
  }

  Widget _miniMealPill(String label, String text, {bool highlight = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: highlight ? Colors.deepPurple.shade50 : Colors.white,
        border: Border.all(color: Colors.black12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: Colors.black54,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 10),
            ),
          ),
        ],
      ),
    );
  }

  Widget _collapsedMealLine(String clientId, int mealNumber) {
    final today = _todayMealTotalsForClient(clientId, mealNumber);
    final prev1 =
        _prevDay1MealsByClient[clientId]?[mealNumber] ??
        const <String, double>{};
    final prev2 =
        _prevDay2MealsByClient[clientId]?[mealNumber] ??
        const <String, double>{};

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          SizedBox(
            width: 56,
            child: Text(
              'M$mealNumber',
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
            ),
          ),
          Expanded(
            child: _miniMealPill(
              'T',
              _totalsToCompactText(today),
              highlight: true,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(child: _miniMealPill('Y', _totalsToCompactText(prev1))),
          const SizedBox(width: 6),
          Expanded(child: _miniMealPill('-2', _totalsToCompactText(prev2))),
        ],
      ),
    );
  }

  Widget _collapsedMealsPreview(String clientId) {
    // Only show if there's anything at all (today OR prev days)
    bool hasAnything = false;
    for (int meal = 1; meal <= 4; meal++) {
      final today = _todayMealTotalsForClient(clientId, meal);
      final prev1 = _prevDay1MealsByClient[clientId]?[meal] ?? const {};
      final prev2 = _prevDay2MealsByClient[clientId]?[meal] ?? const {};
      if (today.isNotEmpty || prev1.isNotEmpty || prev2.isNotEmpty) {
        hasAnything = true;
        break;
      }
    }
    if (!hasAnything) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: Colors.grey.shade50,
          border: Border.all(color: Colors.black12),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Meals overview (Today / Y / D-2)',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: Colors.black54,
              ),
            ),
            const SizedBox(height: 6),
            for (int meal = 1; meal <= 4; meal++)
              _collapsedMealLine(clientId, meal),
          ],
        ),
      ),
    );
  }

  // ======================================================
  Widget _clientCard(Map<String, dynamic> c) {
    final id = c['id'].toString();
    final expanded = _expanded.contains(id);
    final selected = _selected.contains(id);
    final isActive = c['is_active'] == true; // ⭐ NEW

    // 🔔 Per‑client alert info (which meals have problematic dishes)
    final alertsByMeal = _clientAlertsByMeal(id);
    final hasAlerts = alertsByMeal.isNotEmpty;

    // Build daily totals per client
    final totals = _calculateClientTotals(id);
    final p = totals.protein;
    final carbs = totals.carbs;
    final fat = totals.fat;
    final macroTotal = p + carbs + fat;
    final pPct = macroTotal > 0 ? (p / macroTotal) * 100 : 0;
    final cPct = macroTotal > 0 ? (carbs / macroTotal) * 100 : 0;
    final fPct = macroTotal > 0 ? (fat / macroTotal) * 100 : 0;
    final cal = totals.calories;
    final cost = totals.cost;

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        children: [
          ListTile(
            onTap: () => setState(() {
              expanded ? _expanded.remove(id) : _expanded.add(id);
            }),
            onLongPress: () => setState(() {
              selected ? _selected.remove(id) : _selected.add(id);
            }),
            leading: Checkbox(
              value: selected,
              onChanged: (_) => setState(() {
                selected ? _selected.remove(id) : _selected.add(id);
              }),
            ),
            title: Text(
              '${_filteredClients.indexWhere((cl) => cl['id'] == c['id']) + 1}. '
              '${c['full_name'] ?? 'Unnamed'}',
            ),

            // ✅ NEW: subtitle becomes adaptive row (left info + right meal matrix)
            subtitle: LayoutBuilder(
              builder: (context, constraints) {
                // Show matrix only when collapsed AND enough horizontal space exists.
                // Adjust this number if you want it to show sooner/later.
                final showMatrix = !expanded && constraints.maxWidth >= 950;

                final left = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Date: ${_yyyyMmDd(_selectedDate)}'),
                    const SizedBox(height: 2),

                    // ⭐ ACTIVE / INACTIVE TOGGLE
                    Row(
                      children: [
                        Text(
                          isActive ? 'Status: Active' : 'Status: Inactive',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: isActive ? Colors.green : Colors.redAccent,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Switch(
                          value: isActive,
                          onChanged: (_) => _toggleClientActive(c),
                          activeColor: Colors.deepPurple,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                        ),
                      ],
                    ),

                    const SizedBox(height: 2),

                    Row(
                      children: [
                        const Icon(
                          Icons.directions_bike,
                          size: 14,
                          color: Colors.deepPurple,
                        ),
                        const SizedBox(width: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.deepPurple.shade50,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            _riderShortFor(c),
                            style: const TextStyle(
                              fontSize: 11,
                              color: Colors.deepPurple,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),

                    // ⭐ NEW: Show meals on the collapsed client card (no expand needed)
                    if (!expanded && MediaQuery.of(context).size.width > 900)
                      _collapsedMealsPreview(id),
                    const SizedBox(height: 4),

                    // 🔔 Per‑client alert summary ...
                    if (hasAlerts)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Row(
                          children: [
                            Icon(
                              Icons.warning_amber_rounded,
                              size: 16,
                              color: Colors.red.shade700,
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                _alertSummaryText(alertsByMeal),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.red.shade700,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    // Daily totals row
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Calories: ${cal.toStringAsFixed(0)} kcal'),
                        Text('P: ${p.toStringAsFixed(1)} g'),
                        Text('C: ${carbs.toStringAsFixed(1)} g'),
                        Text('F: ${fat.toStringAsFixed(1)} g'),
                      ],
                    ),

                    const SizedBox(height: 4),

                    // Macro bar
                    SizedBox(
                      height: 16,
                      child: Row(
                        children: [
                          _macroSegment('P', pPct.toDouble(), Colors.green),
                          _macroSegment('C', cPct.toDouble(), Colors.blue),
                          _macroSegment('F', fPct.toDouble(), Colors.purple),
                        ],
                      ),
                    ),

                    // ⭐ COST TOTAL (per client per day)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        'Cost: Rs ${cost.toStringAsFixed(2)}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          color: Colors.deepPurple,
                        ),
                      ),
                    ),

                    // ⭐ Show Client Notes (if any)
                    if ((c['preference_notes'] ?? '')
                        .toString()
                        .trim()
                        .isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          "Notes: ${c['preference_notes']}",
                          style: const TextStyle(
                            fontSize: 12,
                            fontStyle: FontStyle.italic,
                            color: Colors.black87,
                          ),
                        ),
                      ),
                  ],
                );

                if (!showMatrix) return left;

                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: left),
                    const SizedBox(width: 12),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: _mealMatrixOnClientCard(id),
                    ),
                  ],
                );
              },
            ),

            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Intake summary
                IconButton(
                  icon: const Icon(
                    Icons.receipt_long,
                    size: 20,
                    color: Colors.deepPurple,
                  ),
                  tooltip: 'Intake summary',
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ClientFormWizard(
                          clientId: c['id'].toString(),
                          clientName: (c['full_name'] ?? 'Unnamed').toString(),
                          startAtReview: true,
                        ),
                      ),
                    );
                  },
                ),

                // Dish ratings profile
                IconButton(
                  icon: const Icon(
                    Icons.bar_chart,
                    size: 20,
                    color: Colors.deepPurple,
                  ),
                  tooltip: 'Dish ratings profile',
                  onPressed: () => _openClientDishProfile(c),
                ),

                // Ingredient ratings profile
                IconButton(
                  icon: const Icon(
                    Icons.spa,
                    size: 20,
                    color: Colors.deepPurple,
                  ),
                  tooltip: 'Ingredient ratings profile',
                  onPressed: () => _openClientIngredientProfile(c),
                ),

                // Expand / collapse
                IconButton(
                  icon: Icon(expanded ? Icons.expand_less : Icons.expand_more),
                  onPressed: () {
                    setState(() {
                      expanded ? _expanded.remove(id) : _expanded.add(id);
                    });
                  },
                ),
              ],
            ),
          ),

          if (expanded)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Column(
                children: [
                  for (int meal = 1; meal <= 4; meal++) _mealEditor(id, meal),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _mealHistoryBox(
    String title,
    String dateStr,
    Map<String, double> totals,
  ) {
    final entries = totals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final top = entries.take(6).toList();

    return Container(
      width: 240,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        border: Border.all(color: Colors.black12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$title — $dateStr',
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: Colors.black54,
            ),
          ),
          const SizedBox(height: 6),
          if (top.isEmpty)
            const Text(
              '—',
              style: TextStyle(fontSize: 11, color: Colors.black38),
            )
          else
            Wrap(
              spacing: 6,
              runSpacing: -8,
              children: [
                for (final e in top)
                  Chip(
                    label: Text(
                      '${e.key} ×${e.value.toStringAsFixed(0)}',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 10),
                    ),
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    backgroundColor: Colors.white,
                  ),
                if (entries.length > top.length)
                  Chip(
                    label: Text(
                      '+${entries.length - top.length} more',
                      style: const TextStyle(fontSize: 10),
                    ),
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    backgroundColor: Colors.white,
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _mealHistoryInline(String clientId, int mealNumber) {
    final prev1 =
        _prevDay1MealsByClient[clientId]?[mealNumber] ??
        const <String, double>{};
    final prev2 =
        _prevDay2MealsByClient[clientId]?[mealNumber] ??
        const <String, double>{};

    // If you want the boxes ALWAYS visible even when empty, remove this if-check.
    if (prev1.isEmpty && prev2.isEmpty) return const SizedBox.shrink();

    final d1 = _yyyyMmDd(_selectedDate.subtract(const Duration(days: 1)));
    final d2 = _yyyyMmDd(_selectedDate.subtract(const Duration(days: 2)));

    return Align(
      alignment: Alignment.centerRight,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            _mealHistoryBox('Yesterday', d1, prev1),
            const SizedBox(width: 10),
            _mealHistoryBox('Day -2', d2, prev2),
          ],
        ),
      ),
    );
  }

  // ======================================================
  // MEAL EDITOR
  // ======================================================
  Widget _mealEditor(String clientId, int mealNumber) {
    _clientMeals.putIfAbsent(clientId, () => {});
    _clientMeals[clientId]!.putIfAbsent(mealNumber, () => _MealEdit());
    final mealEdit = _clientMeals[clientId]![mealNumber]!;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              'Meal $mealNumber',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(width: 12),

            // ⭐ NEW: show previous days for THIS meal number
            Expanded(child: _mealHistoryInline(clientId, mealNumber)),

            IconButton(
              icon: const Icon(Icons.add),
              onPressed: () {
                setState(() {
                  mealEdit.dishes.add(
                    _DishEdit(dishId: '', servings: 1, preset: 'Normal'),
                  );
                });
              },
            ),
          ],
        ),
        if (mealEdit.dishes.isEmpty)
          const Padding(
            padding: EdgeInsets.only(bottom: 8.0),
            child: Text(
              'No dishes added',
              style: TextStyle(color: Colors.grey),
            ),
          )
        else
          Column(
            children: [
              for (int i = 0; i < mealEdit.dishes.length; i++)
                _dishRow(clientId, mealNumber, i),
            ],
          ),
      ],
    );
  }

  Widget _macroSegment(String label, double percent, Color color) {
    if (percent <= 0) return const SizedBox.shrink();
    return Expanded(
      flex: (percent * 10).round(),
      child: Container(
        height: 16,
        color: color.withOpacity(0.75),
        child: Center(
          child: Text(
            '$label ${percent.toStringAsFixed(0)}%',
            style: const TextStyle(fontSize: 9, color: Colors.white),
          ),
        ),
      ),
    );
  }

  void _syncDayMenuUnionFromMeals() {
    _dayMenuDishIds
      ..clear()
      ..addAll(_dayMenuDishIdsByMeal.values.expand((s) => s));
  }

  int _menuMealForDishId(String dishId) {
    for (final e in _dayMenuDishIdsByMeal.entries) {
      if (e.value.contains(dishId)) return e.key;
    }
    return 1;
  }

  String _menuMealLabel(int meal) {
    switch (meal) {
      case 1:
        return 'Meal 1';
      case 2:
        return 'Meal 2';
      case 3:
        return 'Meal 3';
      case 4:
        return 'Meal 4 / Snack';
      default:
        return 'Meal $meal';
    }
  }

  // ======================================================
  // ⭐ Meal Set "BASE + EXTRAS" helpers
  // ------------------------------------------------------
  // - BASE set = smallest (core) plan
  // - EXTRAS = extra dishes or extra servings for specific clients
  // ======================================================

  String _presetKeyForMealSet(String preset) {
    final p = preset.trim();
    if (p.isEmpty) return '';
    if (p.toLowerCase() == 'normal') return '';
    return p;
  }

  String _dishTokenKey(String dishId, String preset) {
    return '$dishId::${_presetKeyForMealSet(preset)}';
  }

  Map<int, Map<String, int>> _tokenServingsFromTemplateMeals(
    Map<int, List<_DishEdit>> templateMeals,
  ) {
    final out = <int, Map<String, int>>{
      1: <String, int>{},
      2: <String, int>{},
      3: <String, int>{},
      4: <String, int>{},
    };

    for (int meal = 1; meal <= 4; meal++) {
      final list = templateMeals[meal] ?? const <_DishEdit>[];
      for (final d in list) {
        if (d.dishId.isEmpty || d.servings <= 0) continue;
        final key = _dishTokenKey(d.dishId, d.preset);
        out[meal]![key] = (out[meal]![key] ?? 0) + d.servings;
      }
    }

    return out;
  }

  Map<int, Map<String, int>> _tokenServingsFromClientMeals(String cid) {
    final out = <int, Map<String, int>>{
      1: <String, int>{},
      2: <String, int>{},
      3: <String, int>{},
      4: <String, int>{},
    };

    final meals = _clientMeals[cid];
    if (meals == null) return out;

    for (int meal = 1; meal <= 4; meal++) {
      final list = meals[meal]?.dishes ?? const <_DishEdit>[];
      for (final d in list) {
        if (d.dishId.isEmpty || d.servings <= 0) continue;
        final key = _dishTokenKey(d.dishId, d.preset);
        out[meal]![key] = (out[meal]![key] ?? 0) + d.servings;
      }
    }

    return out;
  }

  bool _clientContainsBaseTemplate(
    Map<int, Map<String, int>> client,
    Map<int, Map<String, int>> base,
  ) {
    for (int meal = 1; meal <= 4; meal++) {
      final baseMeal = base[meal] ?? const <String, int>{};
      final clientMeal = client[meal] ?? const <String, int>{};

      for (final e in baseMeal.entries) {
        final have = clientMeal[e.key] ?? 0;
        if (have < e.value) return false;
      }
    }
    return true;
  }

  int _planWeight(Map<int, Map<String, int>> plan) {
    int total = 0;
    for (int meal = 1; meal <= 4; meal++) {
      total += plan[meal]?.values.fold<int>(0, (s, v) => s + v) ?? 0;
    }
    return total;
  }

  String _mealSetKeyFromTemplateMeals(Map<int, List<_DishEdit>> templateMeals) {
    final parts = <String>[];

    for (int meal = 1; meal <= 4; meal++) {
      final tokens = <String>[];
      final list = templateMeals[meal] ?? const <_DishEdit>[];

      for (final d in list) {
        if (d.dishId.isEmpty || d.servings <= 0) continue;
        final presetKey = _presetKeyForMealSet(d.preset);
        tokens.add('${d.dishId}^${d.servings}^$presetKey');
      }

      tokens.sort();
      parts.add('M$meal:${tokens.join(",")}');
    }

    return parts.join('|');
  }

  _DishEdit _dishEditFromToken(String token, int servings) {
    final parts = token.split('::');
    final dishId = parts.isNotEmpty ? parts[0] : '';
    final presetKey = (parts.length >= 2) ? parts[1] : '';
    final preset = presetKey.isEmpty ? 'Normal' : presetKey;

    return _DishEdit(dishId: dishId, servings: servings, preset: preset);
  }

  Map<int, List<_DishEdit>> _extrasForClientAgainstBaseMap(
    String cid,
    Map<int, Map<String, int>> baseMap,
  ) {
    final clientMap = _tokenServingsFromClientMeals(cid);

    final out = <int, List<_DishEdit>>{
      1: <_DishEdit>[],
      2: <_DishEdit>[],
      3: <_DishEdit>[],
      4: <_DishEdit>[],
    };

    for (int meal = 1; meal <= 4; meal++) {
      final clientMeal = clientMap[meal] ?? const <String, int>{};
      final baseMeal = baseMap[meal] ?? const <String, int>{};

      final extras = <_DishEdit>[];

      for (final e in clientMeal.entries) {
        final have = e.value;
        final need = baseMeal[e.key] ?? 0;
        final diff = have - need;
        if (diff <= 0) continue;

        extras.add(_dishEditFromToken(e.key, diff));
      }

      extras.sort(
        (a, b) => _dishNameQuick(
          a.dishId,
        ).toLowerCase().compareTo(_dishNameQuick(b.dishId).toLowerCase()),
      );

      out[meal] = extras;
    }

    return out;
  }

  String _extrasTooltipText(Map<int, List<_DishEdit>> extrasByMeal) {
    final lines = <String>[];

    for (int meal = 1; meal <= 4; meal++) {
      final list = extrasByMeal[meal] ?? const <_DishEdit>[];
      if (list.isEmpty) continue;

      final text = list
          .map((d) {
            final name = _dishNameQuick(d.dishId);
            final preset = _presetKeyForMealSet(d.preset).isEmpty
                ? ''
                : ' (${d.preset.trim()})';
            return '$name ×${d.servings}$preset';
          })
          .join(', ');

      lines.add('M$meal: $text');
    }

    return lines.join('\n');
  }
  // ======================================================
  // ⭐ MEAL SETS (group clients by identical Meal 1..4 template)
  // ======================================================

  List<_MealSetGroup> _computeMealSetsForCurrentFilters() {
    final baseClients = _filteredClientsBase;

    // name map for nice sorting
    final nameById = <String, String>{};
    for (final c in baseClients) {
      final cid = (c['id'] ?? '').toString();
      final nm = (c['name'] ?? '').toString();
      if (cid.isEmpty) continue;
      nameById[cid] = nm.isEmpty ? cid : nm;
    }

    // Only clients that actually have meals (sets are derived from meal assignments)
    final allWithMeals = <String>[];
    for (final c in baseClients) {
      final cid = (c['id'] ?? '').toString();
      if (cid.isEmpty) continue;
      if (_clientHasAnyAssignedDishes(cid)) allWithMeals.add(cid);
    }
    if (allWithMeals.isEmpty) return [];

    // Candidate bases = unique "base keys" from existing client plans (ignores preset)
    final exactClientsByKey = <String, List<String>>{};
    final templateByKey = <String, Map<int, List<_DishEdit>>>{};

    for (final cid in allWithMeals) {
      final meals = _clientMeals[cid];
      if (meals == null) continue;

      final key = _baseMealSetKeyFromMealsForSets(meals);
      exactClientsByKey.putIfAbsent(key, () => []).add(cid);
      templateByKey.putIfAbsent(
        key,
        () => _cloneBaseTemplateFromClientMealsForSets(meals),
      );
    }

    // Sort bases: biggest exact group first, then simpler templates first
    final keys = exactClientsByKey.keys.toList();
    keys.sort((a, b) {
      final ac = exactClientsByKey[a]!.length;
      final bc = exactClientsByKey[b]!.length;
      if (bc != ac) return bc.compareTo(ac);

      final asz = _templateDishLineCountForSets(templateByKey[a]!);
      final bsz = _templateDishLineCountForSets(templateByKey[b]!);
      if (asz != bsz) return asz.compareTo(bsz);

      return a.compareTo(b);
    });

    final unassigned = allWithMeals.toSet();
    final groups = <_MealSetGroup>[];

    // Greedy assignment: assign any client whose plan contains the base template
    for (final key in keys) {
      if (unassigned.isEmpty) break;

      final templateMeals = templateByKey[key]!;
      final matched = <String>[];

      for (final cid in unassigned) {
        if (_clientMatchesBaseTemplateForSets(cid, templateMeals)) {
          matched.add(cid);
        }
      }

      if (matched.isEmpty) continue;

      matched.sort((a, b) => (nameById[a] ?? a).compareTo(nameById[b] ?? b));

      groups.add(
        _MealSetGroup(
          key: key,
          templateMeals: templateMeals,
          clientIds: matched,
        ),
      );

      unassigned.removeAll(matched);
    }

    // Any leftovers become their own single-client set
    for (final cid in unassigned) {
      final meals = _clientMeals[cid];
      if (meals == null) continue;

      final templateMeals = _cloneBaseTemplateFromClientMealsForSets(meals);
      groups.add(
        _MealSetGroup(
          key: 'solo:$cid',
          templateMeals: templateMeals,
          clientIds: [cid],
        ),
      );
    }

    // Sort final sets by size (largest first)
    groups.sort((a, b) => b.clientIds.length.compareTo(a.clientIds.length));
    return groups;
  }

  /// Signature for grouping:
  /// - per meal: dishId + servings + preset
  /// - order-insensitive within the same meal (so same combo groups even if order differs)
  ///
  String _mealSetKeyFromMeals(Map<int, _MealEdit> meals) {
    final parts = <String>[];

    for (int m = 1; m <= 4; m++) {
      final tokens = <String>[];
      final dishes = meals[m]?.dishes ?? const <_DishEdit>[];

      for (final d in dishes) {
        if (d.dishId.isEmpty || d.servings <= 0) continue;
        tokens.add('${d.dishId}^${d.servings}^${d.preset.trim()}');
      }

      tokens.sort();
      parts.add('M$m:${tokens.join(",")}');
    }

    return parts.join('|');
  }
  // ------------------------------
  // Base meal-set helpers (ignore extras)
  // ------------------------------

  bool _isNormalPresetForSets(String preset) {
    final p = preset.trim().toLowerCase();
    return p.isEmpty || p == 'normal';
  }

  String _presetSuffixForSets(String preset) {
    return _isNormalPresetForSets(preset) ? '' : ' (${preset.trim()})';
  }

  Map<String, int> _sumServingsByDishIdForSets(List<_DishEdit> dishes) {
    final out = <String, int>{};
    for (final d in dishes) {
      if (d.dishId.trim().isEmpty) continue;
      if (d.servings <= 0) continue;
      out[d.dishId] = (out[d.dishId] ?? 0) + d.servings;
    }
    return out;
  }

  String _baseMealSetKeyFromMealsForSets(Map<int, _MealEdit> meals) {
    // Like a signature, BUT ignores preset so preset differences don't create new sets.
    final parts = <String>[];
    for (int m = 1; m <= 4; m++) {
      final dishMap = _sumServingsByDishIdForSets(meals[m]?.dishes ?? const []);
      final tokens = dishMap.entries.map((e) => '${e.key}^${e.value}').toList()
        ..sort();
      parts.add('M$m:${tokens.join(",")}');
    }
    return parts.join('|');
  }

  Map<int, List<_DishEdit>> _cloneBaseTemplateFromClientMealsForSets(
    Map<int, _MealEdit> meals,
  ) {
    // Build a "base template" from a client's current meals, summing duplicates.
    // Preset is forced to Normal here, because presets are treated as per-client extras/notes.
    final out = <int, List<_DishEdit>>{};
    for (int m = 1; m <= 4; m++) {
      final summed = _sumServingsByDishIdForSets(meals[m]?.dishes ?? const []);
      final list = summed.entries
          .map(
            (e) =>
                _DishEdit(dishId: e.key, servings: e.value, preset: 'Normal'),
          )
          .toList();

      list.sort(
        (a, b) => _dishNameQuick(
          a.dishId,
        ).toLowerCase().compareTo(_dishNameQuick(b.dishId).toLowerCase()),
      );

      out[m] = list;
    }
    return out;
  }

  int _templateDishLineCountForSets(Map<int, List<_DishEdit>> templateMeals) {
    int n = 0;
    for (int m = 1; m <= 4; m++) {
      n += (templateMeals[m] ?? const []).length;
    }
    return n;
  }

  bool _clientMatchesBaseTemplateForSets(
    String clientId,
    Map<int, List<_DishEdit>> templateMeals,
  ) {
    final clientMeals = _clientMeals[clientId];
    if (clientMeals == null) return false;

    for (int m = 1; m <= 4; m++) {
      final baseTotals = _sumServingsByDishIdForSets(
        templateMeals[m] ?? const [],
      );
      final clientTotals = _sumServingsByDishIdForSets(
        clientMeals[m]?.dishes ?? const [],
      );

      for (final e in baseTotals.entries) {
        final have = clientTotals[e.key] ?? 0;
        if (have < e.value) return false; // missing base requirement
      }
    }
    return true;
  }

  List<String> _clientExtrasVsBaseTemplateForSets(
    String clientId,
    Map<int, List<_DishEdit>> templateMeals,
  ) {
    final clientMeals = _clientMeals[clientId];
    if (clientMeals == null) return const [];

    final out = <String>[];

    for (int m = 1; m <= 4; m++) {
      final baseTotals = _sumServingsByDishIdForSets(
        templateMeals[m] ?? const [],
      );
      final clientDishes = clientMeals[m]?.dishes ?? const [];
      final clientTotals = _sumServingsByDishIdForSets(clientDishes);

      // 1) Extra servings for base dishes
      for (final e in baseTotals.entries) {
        final have = clientTotals[e.key] ?? 0;
        final extra = have - e.value;
        if (extra > 0) {
          out.add('M$m: +$extra × ${_dishNameQuick(e.key)}');
        }
      }

      // 2) Extra dishes (not in base)
      for (final e in clientTotals.entries) {
        if (!baseTotals.containsKey(e.key)) {
          // Determine a representative preset (first occurrence) for suffix
          final preset = clientDishes
              .firstWhere(
                (d) => d.dishId == e.key,
                orElse: () => _DishEdit(
                  dishId: e.key,
                  servings: e.value,
                  preset: 'Normal',
                ),
              )
              .preset;
          out.add(
            'M$m: ${_dishNameQuick(e.key)} × ${e.value}${_presetSuffixForSets(preset)}',
          );
        }
      }

      // 3) Preset notes for base dishes (so they don't create new sets)
      final noted = <String>{};
      for (final d in clientDishes) {
        if (d.dishId.trim().isEmpty) continue;
        if (!baseTotals.containsKey(d.dishId)) continue;
        if (_isNormalPresetForSets(d.preset)) continue;

        final key = 'M$m|${d.dishId}|${d.preset.trim()}';
        if (noted.add(key)) {
          out.add(
            'M$m: ${_dishNameQuick(d.dishId)}${_presetSuffixForSets(d.preset)}',
          );
        }
      }
    }

    return out;
  }

  String _baseMealSummaryInlineForSets(
    List<_DishEdit> dishes, {
    int maxItems = 2,
  }) {
    final clean = dishes
        .where((d) => d.dishId.trim().isNotEmpty && d.servings > 0)
        .toList();
    if (clean.isEmpty) return '—';

    final shown = clean
        .take(maxItems)
        .map((d) => '${_dishNameQuick(d.dishId)}×${d.servings}')
        .toList();
    final remaining = clean.length - shown.length;
    if (remaining > 0) shown.add('+$remaining');
    return shown.join('  ');
  }

  Map<int, List<_DishEdit>> _cloneMealTemplateFromMeals(
    Map<int, _MealEdit> meals,
  ) {
    final Map<int, List<_DishEdit>> out = {};
    for (int m = 1; m <= 4; m++) {
      final list = meals[m]?.dishes ?? const <_DishEdit>[];
      out[m] = list
          .where((d) => d.dishId.isNotEmpty && d.servings > 0)
          .map(
            (d) => _DishEdit(
              dishId: d.dishId,
              servings: d.servings,
              preset: d.preset,
            ),
          )
          .toList();
    }
    return out;
  }

  String _dishNameQuick(String dishId) {
    if (dishId.isEmpty) return 'Select dish';
    return _dishNameById[dishId] ??
        (_dishById(dishId)?['name']?.toString() ?? dishId);
  }

  String _mealSummaryLine(int meal, List<_DishEdit> dishes) {
    if (dishes.isEmpty) return 'M$meal: —';
    final parts = dishes
        .map((d) => '${_dishNameQuick(d.dishId)} ×${d.servings}')
        .toList();
    return 'M$meal: ${parts.join("  ")}';
  }
  // ======================================================
  // ⭐ MEAL SET MEMBERSHIP HELPERS
  // - Remove client from a set  => clear their 4 meals
  // - Add client to a set      => replace their 4 meals with the set template
  // ======================================================

  bool _clientHasAnyAssignedDishes(String cid) {
    final meals = _clientMeals[cid];
    if (meals == null) return false;

    for (final mealEdit in meals.values) {
      for (final d in mealEdit.dishes) {
        if (d.dishId.isNotEmpty && d.servings > 0) return true;
      }
    }
    return false;
  }

  void _clearClientPlan(String cid) {
    _clientMeals.putIfAbsent(cid, () => {});
    final meals = _clientMeals[cid]!;

    for (int m = 1; m <= 4; m++) {
      meals.putIfAbsent(m, () => _MealEdit());
      meals[m]!.dishes.clear();
    }
  }

  void _applyMealTemplateToClient(
    String cid,
    Map<int, List<_DishEdit>> templateMeals,
  ) {
    _clientMeals.putIfAbsent(cid, () => {});
    final meals = _clientMeals[cid]!;

    for (int m = 1; m <= 4; m++) {
      meals.putIfAbsent(m, () => _MealEdit());

      final source = templateMeals[m] ?? const <_DishEdit>[];

      meals[m]!.dishes
        ..clear()
        ..addAll(
          source
              .where((d) => d.dishId.isNotEmpty && d.servings > 0)
              .map(
                (d) => _DishEdit(
                  dishId: d.dishId,
                  servings: d.servings,
                  preset: d.preset,
                ),
              )
              .toList(),
        );
    }
  }

  /// Pick a client from the CURRENT FILTERED VIEW.
  /// (So the popup stays consistent with your filters.)
  Future<String?> _pickClientForMealSetDialog({
    required String title,
    required List<Map<String, dynamic>> candidates,
    required Set<String> excludeClientIds,
    required Map<String, int> currentSetByClient,
  }) async {
    String q = '';

    // 0 = All, 1 = Empty only, 2 = Has meals only
    int mode = 0;

    return showDialog<String>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSB) {
            bool matchesSearch(Map<String, dynamic> c) {
              final id = (c['id'] ?? '').toString();
              final name = (c['full_name'] ?? '').toString().toLowerCase();
              final notes = (c['preference_notes'] ?? '')
                  .toString()
                  .toLowerCase();
              final idLower = id.toLowerCase();

              if (q.isEmpty) return true;
              return name.contains(q) ||
                  notes.contains(q) ||
                  idLower.contains(q);
            }

            final filtered = candidates.where((c) {
              final id = (c['id'] ?? '').toString();
              if (id.isEmpty) return false;
              if (excludeClientIds.contains(id)) return false;

              // Search
              if (!matchesSearch(c)) return false;

              // Empty/Has-meals filter
              final hasMeals = _clientHasAnyAssignedDishes(id);
              if (mode == 1 && hasMeals) return false; // empty only
              if (mode == 2 && !hasMeals) return false; // has meals only

              return true;
            }).toList();

            // Sort: EMPTY clients first, then alphabetically
            filtered.sort((a, b) {
              final ida = (a['id'] ?? '').toString();
              final idb = (b['id'] ?? '').toString();

              final aHas = _clientHasAnyAssignedDishes(ida);
              final bHas = _clientHasAnyAssignedDishes(idb);

              if (aHas != bHas) {
                // empty first
                return aHas ? 1 : -1;
              }

              final an = (a['full_name'] ?? '').toString().toLowerCase();
              final bn = (b['full_name'] ?? '').toString().toLowerCase();
              return an.compareTo(bn);
            });

            String subtitleFor(String id) {
              final hasMeals = _clientHasAnyAssignedDishes(id);
              final setNo = currentSetByClient[id];

              if (!hasMeals) {
                return 'Empty plan (not in any set)';
              }

              if (setNo != null) {
                return 'Currently: Set $setNo';
              }

              // Edge case: has meals but not in any set (should rarely happen)
              return 'Has meals (unique / not in a set)';
            }

            return AlertDialog(
              title: Text(title),
              content: SizedBox(
                width: 560,
                height: 560,
                child: Column(
                  children: [
                    const Text(
                      'Selecting a client will MOVE them into this set '
                      '(their current meals will be replaced).',
                      style: TextStyle(fontSize: 12, color: Colors.black54),
                    ),
                    const SizedBox(height: 10),

                    // Search
                    TextField(
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Search client…',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (text) => setSB(() {
                        q = text.trim().toLowerCase();
                      }),
                    ),

                    const SizedBox(height: 10),

                    // ✅ NEW: quick filter chips
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('All'),
                          selected: mode == 0,
                          onSelected: (_) => setSB(() => mode = 0),
                        ),
                        ChoiceChip(
                          label: const Text('Empty only'),
                          selected: mode == 1,
                          onSelected: (_) => setSB(() => mode = 1),
                        ),
                        ChoiceChip(
                          label: const Text('Has meals'),
                          selected: mode == 2,
                          onSelected: (_) => setSB(() => mode = 2),
                        ),
                        Text(
                          '${filtered.length} shown',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.black54,
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 10),

                    Expanded(
                      child: filtered.isEmpty
                          ? const Center(
                              child: Text(
                                'No matching clients',
                                style: TextStyle(color: Colors.black54),
                              ),
                            )
                          : ListView.builder(
                              itemCount: filtered.length,
                              itemBuilder: (_, i) {
                                final c = filtered[i];
                                final id = (c['id'] ?? '').toString();
                                final name = (c['full_name'] ?? '').toString();
                                final hasMeals = _clientHasAnyAssignedDishes(
                                  id,
                                );

                                return ListTile(
                                  dense: true,
                                  title: Text(name.isEmpty ? id : name),
                                  subtitle: Text(subtitleFor(id)),
                                  trailing: !hasMeals
                                      ? Chip(
                                          label: const Text('EMPTY'),
                                          visualDensity: VisualDensity.compact,
                                          backgroundColor: Colors.green.shade50,
                                        )
                                      : null,
                                  onTap: () => Navigator.pop(ctx, id),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _openMealSetTemplatesDialog() async {
    await showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDlg) {
            return AlertDialog(
              title: Row(
                children: [
                  const Text('Meal set templates'),
                  const Spacer(),
                  TextButton.icon(
                    icon: const Icon(Icons.auto_awesome),
                    label: const Text('Generator'),
                    onPressed: () async {
                      Navigator.pop(ctx);
                      await _openMealSetGeneratorDialog();
                    },
                  ),
                ],
              ),
              content: SizedBox(
                width: 900,
                height: 560,
                child: _mealSetTemplates.isEmpty
                    ? const Center(
                        child: Text(
                          'No templates yet.\nTap “Generator” to create combinations.',
                          textAlign: TextAlign.center,
                        ),
                      )
                    : ListView.builder(
                        itemCount: _mealSetTemplates.length,
                        itemBuilder: (_, i) {
                          final t = _mealSetTemplates[i];
                          final matchedIds =
                              _clientIdsMatchingTemplateInCurrentFilters(t.def);

                          final created = (t.createdAt == null)
                              ? ''
                              : DateFormat(
                                  'yyyy-MM-dd  HH:mm',
                                ).format(t.createdAt!);

                          return Card(
                            margin: const EdgeInsets.only(bottom: 10),
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          t.name,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 15,
                                          ),
                                        ),
                                      ),
                                      if (created.isNotEmpty)
                                        Text(
                                          created,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: Colors.black54,
                                          ),
                                        ),
                                      const SizedBox(width: 8),
                                      IconButton(
                                        tooltip: 'Delete template',
                                        icon: const Icon(Icons.delete_outline),
                                        onPressed: () async {
                                          final ok = await showDialog<bool>(
                                            context: context,
                                            builder: (c2) => AlertDialog(
                                              title: const Text(
                                                'Delete template?',
                                              ),
                                              content: Text(
                                                'Delete "${t.name}"?',
                                              ),
                                              actions: [
                                                TextButton(
                                                  onPressed: () =>
                                                      Navigator.pop(c2, false),
                                                  child: const Text('Cancel'),
                                                ),
                                                ElevatedButton(
                                                  onPressed: () =>
                                                      Navigator.pop(c2, true),
                                                  child: const Text('Delete'),
                                                ),
                                              ],
                                            ),
                                          );

                                          if (ok != true) return;

                                          setState(() {
                                            _mealSetTemplates.removeWhere(
                                              (x) => x.id == t.id,
                                            );
                                          });
                                          await _saveMealSetTemplates();
                                          setDlg(() {});
                                        },
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),

                                  Text(
                                    _mealSummaryLine(
                                      1,
                                      t.def.meals[1] ?? const [],
                                    ),
                                  ),
                                  Text(
                                    _mealSummaryLine(
                                      2,
                                      t.def.meals[2] ?? const [],
                                    ),
                                  ),
                                  Text(
                                    _mealSummaryLine(
                                      3,
                                      t.def.meals[3] ?? const [],
                                    ),
                                  ),
                                  Text(
                                    _mealSummaryLine(
                                      4,
                                      t.def.meals[4] ?? const [],
                                    ),
                                  ),

                                  const SizedBox(height: 10),

                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      OutlinedButton.icon(
                                        icon: const Icon(
                                          Icons.check_circle_outline,
                                        ),
                                        label: Text(
                                          'Select matched (${matchedIds.length})',
                                        ),
                                        onPressed: matchedIds.isEmpty
                                            ? null
                                            : () {
                                                setState(() {
                                                  _selected
                                                    ..clear()
                                                    ..addAll(matchedIds);
                                                  _selectionFilter =
                                                      _SelectionFilter
                                                          .selectedOnly;
                                                });
                                                Navigator.pop(ctx);
                                              },
                                      ),
                                      ElevatedButton.icon(
                                        icon: const Icon(
                                          Icons.playlist_add_check,
                                        ),
                                        label: Text(
                                          'Apply to selected (${_selected.length})',
                                        ),
                                        onPressed: _selected.isEmpty
                                            ? null
                                            : () {
                                                Navigator.pop(ctx);
                                                _applyTemplateMealsToSelectedClients(
                                                  t.def.meals,
                                                );
                                                _toast(
                                                  'Applied "${t.name}" to ${_selected.length} clients (press Save)',
                                                );
                                              },
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Close'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  String _idxToLetter(int idx) {
    final base = 'A'.codeUnitAt(0);
    final code = base + idx;
    return String.fromCharCode(code);
  }

  Future<void> _openMealSetGeneratorDialog() async {
    final prefixCtrl = TextEditingController(text: 'Auto');
    final maxCtrl = TextEditingController(text: '50');

    // Seed options from today's menu (fast workflow)
    final options = <int, List<_DishEdit>>{
      1: (_dayMenuDishIdsByMeal[1] ?? {})
          .map((id) => _DishEdit(dishId: id, servings: 1, preset: 'Normal'))
          .toList(),
      2: (_dayMenuDishIdsByMeal[2] ?? {})
          .map((id) => _DishEdit(dishId: id, servings: 1, preset: 'Normal'))
          .toList(),
      3: (_dayMenuDishIdsByMeal[3] ?? {})
          .map((id) => _DishEdit(dishId: id, servings: 1, preset: 'Normal'))
          .toList(),
      4: (_dayMenuDishIdsByMeal[4] ?? {})
          .map((id) => _DishEdit(dishId: id, servings: 1, preset: 'Normal'))
          .toList(),
    };

    for (int m = 1; m <= 4; m++) {
      options[m]!.sort(
        (a, b) => _dishNameQuick(
          a.dishId,
        ).toLowerCase().compareTo(_dishNameQuick(b.dishId).toLowerCase()),
      );
    }

    int combosCount() {
      for (int m = 1; m <= 4; m++) {
        if (options[m]!.isEmpty) return 0;
      }
      return options[1]!.length *
          options[2]!.length *
          options[3]!.length *
          options[4]!.length;
    }

    Future<_DishEdit?> editOption(_DishEdit current) async {
      int servings = current.servings;
      String preset = _presets.contains(current.preset)
          ? current.preset
          : 'Normal';

      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDlg) => AlertDialog(
            title: const Text('Edit option'),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_dishNameQuick(current.dishId)),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Text('Servings:'),
                      const SizedBox(width: 12),
                      IconButton(
                        icon: const Icon(Icons.remove),
                        onPressed: servings <= 1
                            ? null
                            : () => setDlg(() => servings--),
                      ),
                      Text(
                        '$servings',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      IconButton(
                        icon: const Icon(Icons.add),
                        onPressed: () => setDlg(() => servings++),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: preset,
                    decoration: const InputDecoration(
                      labelText: 'Preset',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: _presets
                        .map((p) => DropdownMenuItem(value: p, child: Text(p)))
                        .toList(),
                    onChanged: (v) {
                      if (v == null) return;
                      setDlg(() => preset = v);
                    },
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Save'),
              ),
            ],
          ),
        ),
      );

      if (ok != true) return null;

      return _DishEdit(
        dishId: current.dishId,
        servings: servings,
        preset: preset,
      );
    }

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDlg) {
            Widget mealOptions(int meal) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${_menuMealLabel(meal)} options',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (int i = 0; i < options[meal]!.length; i++)
                        InputChip(
                          label: Text(
                            '${_dishNameQuick(options[meal]![i].dishId)} ×${options[meal]![i].servings}'
                            '${_presetKeyForMealSet(options[meal]![i].preset).isEmpty ? '' : ' (${options[meal]![i].preset})'}',
                            overflow: TextOverflow.ellipsis,
                          ),
                          onPressed: () async {
                            final updated = await editOption(options[meal]![i]);
                            if (updated == null) return;
                            setDlg(() => options[meal]![i] = updated);
                          },
                          onDeleted: () {
                            setDlg(() => options[meal]!.removeAt(i));
                          },
                        ),
                      ActionChip(
                        avatar: const Icon(Icons.add, size: 18),
                        label: const Text('Add'),
                        onPressed: () async {
                          final picked = await _pickDishForMealDialog(meal);
                          if (picked == null) return;
                          final id = picked['id'].toString();

                          // Prevent duplicates in same meal options
                          final exists = options[meal]!.any(
                            (d) => d.dishId == id,
                          );
                          if (exists) return;

                          setDlg(() {
                            options[meal]!.add(
                              _DishEdit(
                                dishId: id,
                                servings: 1,
                                preset: 'Normal',
                              ),
                            );
                            options[meal]!.sort(
                              (a, b) => _dishNameQuick(a.dishId)
                                  .toLowerCase()
                                  .compareTo(
                                    _dishNameQuick(b.dishId).toLowerCase(),
                                  ),
                            );
                          });
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                ],
              );
            }

            final combos = combosCount();
            final maxSets = int.tryParse(maxCtrl.text.trim()) ?? 50;

            return AlertDialog(
              title: const Text('Meal set generator'),
              content: SizedBox(
                width: 900,
                height: 560,
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      TextField(
                        controller: prefixCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Template name prefix',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: maxCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Max templates to generate (safety cap)',
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (_) => setDlg(() {}),
                      ),
                      const SizedBox(height: 12),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          combos == 0
                              ? 'Pick at least 1 option for each meal.'
                              : 'Will generate $combos combinations (capped at $maxSets).',
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            color: Colors.black87,
                          ),
                        ),
                      ),
                      const Divider(height: 24),

                      mealOptions(1),
                      mealOptions(2),
                      mealOptions(3),
                      mealOptions(4),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                ElevatedButton.icon(
                  icon: const Icon(Icons.auto_awesome),
                  label: const Text('Generate'),
                  onPressed: combos == 0
                      ? null
                      : () async {
                          final prefix = prefixCtrl.text.trim().isEmpty
                              ? 'Auto'
                              : prefixCtrl.text.trim();
                          final cap = int.tryParse(maxCtrl.text.trim()) ?? 50;

                          final existingSigs = _mealSetTemplates
                              .map((t) => t.def.signature())
                              .toSet();

                          final newTemplates = <_MealSetTemplate>[];

                          int made = 0;

                          for (int i1 = 0; i1 < options[1]!.length; i1++) {
                            for (int i2 = 0; i2 < options[2]!.length; i2++) {
                              for (int i3 = 0; i3 < options[3]!.length; i3++) {
                                for (
                                  int i4 = 0;
                                  i4 < options[4]!.length;
                                  i4++
                                ) {
                                  if (made >= cap) break;

                                  final def = _MealSetDef(
                                    meals: {
                                      1: [
                                        _DishEdit(
                                          dishId: options[1]![i1].dishId,
                                          servings: options[1]![i1].servings,
                                          preset: options[1]![i1].preset,
                                        ),
                                      ],
                                      2: [
                                        _DishEdit(
                                          dishId: options[2]![i2].dishId,
                                          servings: options[2]![i2].servings,
                                          preset: options[2]![i2].preset,
                                        ),
                                      ],
                                      3: [
                                        _DishEdit(
                                          dishId: options[3]![i3].dishId,
                                          servings: options[3]![i3].servings,
                                          preset: options[3]![i3].preset,
                                        ),
                                      ],
                                      4: [
                                        _DishEdit(
                                          dishId: options[4]![i4].dishId,
                                          servings: options[4]![i4].servings,
                                          preset: options[4]![i4].preset,
                                        ),
                                      ],
                                    },
                                  );

                                  final sig = def.signature();
                                  if (existingSigs.contains(sig)) continue;

                                  existingSigs.add(sig);

                                  final name =
                                      '$prefix M1${_idxToLetter(i1)}-M2${_idxToLetter(i2)}-M3${_idxToLetter(i3)}-M4${_idxToLetter(i4)}';

                                  newTemplates.add(
                                    _MealSetTemplate(
                                      id: _newTemplateId(),
                                      name: name,
                                      def: def,
                                      createdAt: DateTime.now(),
                                    ),
                                  );

                                  made++;
                                }
                                if (made >= cap) break;
                              }
                              if (made >= cap) break;
                            }
                            if (made >= cap) break;
                          }

                          setState(() {
                            // Put newest on top
                            _mealSetTemplates = [
                              ...newTemplates.reversed,
                              ..._mealSetTemplates,
                            ];
                          });

                          await _saveMealSetTemplates();

                          Navigator.pop(ctx);

                          _toast(
                            'Generated $made template(s). Open “Set Generator” to apply.',
                          );
                        },
                ),
              ],
            );
          },
        );
      },
    );
  }

  // ======================================================
  // ⭐ MEAL SETS DIALOG (viewer + replace-mode)
  // - Base meals shown horizontally
  // - Clients shown as vertical numbered list
  // - Extras shown next to each client (tooltip + inline)
  // ======================================================
  Future<void> _openMealSetsDialog({required bool replaceMode}) async {
    final initialSets = _computeMealSetsForCurrentFilters();
    if (initialSets.isEmpty) {
      _toast('No meal sets found for the current filters.');
      return;
    }

    final Map<String, String> nameById = {
      for (final c in _clients)
        (c['id'] ?? '').toString(): (c['full_name'] ?? '').toString(),
    };

    await showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDlg) {
            final sets = _computeMealSetsForCurrentFilters();

            // clientId -> current set number (1-based) for the picker subtitle
            final Map<String, int> setNoByClient = {};
            for (int si = 0; si < sets.length; si++) {
              for (final cid in sets[si].clientIds) {
                setNoByClient[cid] = si + 1;
              }
            }

            if (sets.isEmpty) {
              return AlertDialog(
                title: Text(replaceMode ? 'Replace meal set' : 'Meal sets'),
                content: const SizedBox(
                  width: 520,
                  height: 200,
                  child: Center(child: Text('No meal sets found.')),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Close'),
                  ),
                ],
              );
            }

            // Helper: nice display name
            String displayName(String cid) {
              final n = (nameById[cid] ?? cid).trim();
              return n.isEmpty ? cid : n;
            }

            // Helper: strip "M#: " prefix from _mealSummaryLine
            String baseMealText(int meal, List<_DishEdit> dishes) {
              final line = _mealSummaryLine(meal, dishes);
              final prefix = 'M$meal: ';
              return line.startsWith(prefix)
                  ? line.substring(prefix.length)
                  : line;
            }

            return AlertDialog(
              title: Text(replaceMode ? 'Replace meal set' : 'Meal sets'),
              content: SizedBox(
                width: 920,
                height: 600,
                child: ListView.builder(
                  itemCount: sets.length,
                  itemBuilder: (_, i) {
                    final s = sets[i];

                    // baseMap is used by your existing extras functions
                    final baseMap = _tokenServingsFromTemplateMeals(
                      s.templateMeals,
                    );

                    // Sort client IDs by name
                    final idsSorted = List<String>.from(s.clientIds);
                    idsSorted.sort((a, b) {
                      final an = displayName(a).toLowerCase();
                      final bn = displayName(b).toLowerCase();
                      return an.compareTo(bn);
                    });

                    // View-mode short list
                    final shownIds = replaceMode
                        ? idsSorted
                        : idsSorted.take(18).toList();
                    final remaining = idsSorted.length - shownIds.length;

                    Future<void> addClientToThisSet() async {
                      final pickedId = await _pickClientForMealSetDialog(
                        title: 'Add client → Set ${i + 1}',
                        candidates: _filteredClientsBase,
                        excludeClientIds: s.clientIds.toSet(),
                        currentSetByClient: setNoByClient,
                      );
                      if (pickedId == null) return;

                      setState(() {
                        _applyMealTemplateToClient(pickedId, s.templateMeals);
                        _dirty = true;
                      });

                      _recomputeMenuCounts();
                      setDlg(() {}); // refresh dialog UI

                      _toast(
                        'Moved ${displayName(pickedId)} to Set ${i + 1} (press Save)',
                      );
                    }

                    void removeClientFromThisSet(String cid) {
                      setState(() {
                        _clearClientPlan(cid); // becomes "unassigned"
                        _dirty = true;
                      });

                      _recomputeMenuCounts();
                      setDlg(() {}); // refresh dialog UI

                      _toast(
                        'Removed ${displayName(cid)} from Set ${i + 1} (plan cleared) — press Save',
                      );
                    }

                    // ✅ NEW: Add extra directly from this popup
                    Future<void> addExtraForClient(String cid) async {
                      int meal = 4;
                      String? dishId;
                      int servings = 1;
                      String preset = 'Normal';

                      final ok = await showDialog<bool>(
                        context: ctx,
                        builder: (extraCtx) {
                          return StatefulBuilder(
                            builder: (extraCtx, setExtraDlg) {
                              return AlertDialog(
                                title: Text('Add extra — ${displayName(cid)}'),
                                content: SizedBox(
                                  width: 520,
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      DropdownButtonFormField<int>(
                                        value: meal,
                                        decoration: const InputDecoration(
                                          labelText: 'Meal',
                                          border: OutlineInputBorder(),
                                          isDense: true,
                                        ),
                                        items: const [
                                          DropdownMenuItem(
                                            value: 1,
                                            child: Text('Meal 1'),
                                          ),
                                          DropdownMenuItem(
                                            value: 2,
                                            child: Text('Meal 2'),
                                          ),
                                          DropdownMenuItem(
                                            value: 3,
                                            child: Text('Meal 3'),
                                          ),
                                          DropdownMenuItem(
                                            value: 4,
                                            child: Text('Meal 4 / Snack'),
                                          ),
                                        ],
                                        onChanged: (v) {
                                          if (v == null) return;
                                          setExtraDlg(() => meal = v);
                                        },
                                      ),
                                      const SizedBox(height: 10),
                                      InkWell(
                                        onTap: () async {
                                          final picked =
                                              await _pickDishForMealDialog(
                                                meal,
                                              );
                                          if (picked == null) return;
                                          setExtraDlg(() {
                                            dishId = picked['id'].toString();
                                          });
                                        },
                                        child: InputDecorator(
                                          decoration: const InputDecoration(
                                            labelText: 'Dish',
                                            border: OutlineInputBorder(),
                                            isDense: true,
                                          ),
                                          child: Text(
                                            (dishId == null || dishId!.isEmpty)
                                                ? 'Tap to choose'
                                                : _dishNameQuick(dishId!),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      Row(
                                        children: [
                                          const Text(
                                            'Servings:',
                                            style: TextStyle(
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          IconButton(
                                            icon: const Icon(Icons.remove),
                                            onPressed: servings <= 1
                                                ? null
                                                : () => setExtraDlg(
                                                    () => servings -= 1,
                                                  ),
                                          ),
                                          Text(
                                            '$servings',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          IconButton(
                                            icon: const Icon(Icons.add),
                                            onPressed: () => setExtraDlg(
                                              () => servings += 1,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 10),
                                      DropdownButtonFormField<String>(
                                        value: preset,
                                        decoration: const InputDecoration(
                                          labelText: 'Preset / note',
                                          border: OutlineInputBorder(),
                                          isDense: true,
                                        ),
                                        items: _presets
                                            .map(
                                              (p) => DropdownMenuItem<String>(
                                                value: p,
                                                child: Text(p),
                                              ),
                                            )
                                            .toList(),
                                        onChanged: (v) {
                                          if (v == null) return;
                                          setExtraDlg(() => preset = v);
                                        },
                                      ),
                                    ],
                                  ),
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.pop(extraCtx, false),
                                    child: const Text('Cancel'),
                                  ),
                                  ElevatedButton(
                                    onPressed:
                                        (dishId == null || dishId!.isEmpty)
                                        ? null
                                        : () => Navigator.pop(extraCtx, true),
                                    child: const Text('Add extra'),
                                  ),
                                ],
                              );
                            },
                          );
                        },
                      );

                      if (ok != true) return;
                      if (dishId == null || dishId!.isEmpty) return;

                      setState(() {
                        _clientMeals.putIfAbsent(cid, () => {});
                        _clientMeals[cid]!.putIfAbsent(meal, () => _MealEdit());

                        _clientMeals[cid]![meal]!.dishes.add(
                          _DishEdit(
                            dishId: dishId!,
                            servings: servings,
                            preset: preset,
                          ),
                        );

                        _dirty = true;
                      });

                      _recomputeMenuCounts();
                      setDlg(() {}); // refresh dialog UI

                      _toast(
                        'Added extra for ${displayName(cid)} — press Save',
                      );
                    }

                    // ------------------------------
                    // Base meals row (horizontal)
                    // ------------------------------
                    Widget baseMealsRow() {
                      Widget mealBox(int meal) {
                        final dishes =
                            s.templateMeals[meal] ?? const <_DishEdit>[];
                        return Expanded(
                          child: Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: Colors.grey.shade50,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: Colors.black12),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'M$meal',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  baseMealText(meal, dishes),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ],
                            ),
                          ),
                        );
                      }

                      return Row(
                        children: [
                          mealBox(1),
                          const SizedBox(width: 8),
                          mealBox(2),
                          const SizedBox(width: 8),
                          mealBox(3),
                          const SizedBox(width: 8),
                          mealBox(4),
                        ],
                      );
                    }

                    // ------------------------------
                    // Clients column (vertical)
                    // ------------------------------
                    Widget clientsColumn() {
                      return Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Colors.black12),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Clients (${s.clientIds.length})',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 8),
                            for (int idx = 0; idx < shownIds.length; idx++)
                              Builder(
                                builder: (_) {
                                  final cid = shownIds[idx];
                                  final nm = displayName(cid);

                                  final extras = _extrasForClientAgainstBaseMap(
                                    cid,
                                    baseMap,
                                  );
                                  final hasExtras = extras.values.any(
                                    (list) => list.isNotEmpty,
                                  );

                                  final tooltip = hasExtras
                                      ? _extrasTooltipText(extras)
                                      : '';
                                  final inline = hasExtras
                                      ? tooltip.replaceAll('\n', '  •  ').trim()
                                      : '';

                                  return Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 4,
                                    ),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        SizedBox(
                                          width: 28,
                                          child: Text(
                                            '${idx + 1}.',
                                            style: const TextStyle(
                                              fontSize: 12,
                                              color: Colors.black54,
                                            ),
                                          ),
                                        ),
                                        Expanded(
                                          flex: 3,
                                          child: Text(
                                            nm,
                                            style: const TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          flex: 6,
                                          child: hasExtras
                                              ? Tooltip(
                                                  message: tooltip,
                                                  child: Text(
                                                    inline,
                                                    maxLines: 2,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      color: Colors
                                                          .deepOrange
                                                          .shade700,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                                  ),
                                                )
                                              : const SizedBox.shrink(),
                                        ),
                                        if (replaceMode) ...[
                                          IconButton(
                                            tooltip:
                                                'Add extra for this client',
                                            icon: const Icon(
                                              Icons.add_circle_outline,
                                            ),
                                            onPressed: () =>
                                                addExtraForClient(cid),
                                          ),
                                          IconButton(
                                            tooltip:
                                                'Remove client (clears their meals)',
                                            icon: const Icon(
                                              Icons.close,
                                              size: 18,
                                            ),
                                            onPressed: () =>
                                                removeClientFromThisSet(cid),
                                          ),
                                        ],
                                      ],
                                    ),
                                  );
                                },
                              ),
                            if (!replaceMode && remaining > 0)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  '+$remaining more clients…',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Colors.black54,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );
                    }

                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Header row
                            Row(
                              children: [
                                Text(
                                  'Set ${i + 1} — ${s.clientIds.length} clients',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const Spacer(),

                                if (replaceMode)
                                  IconButton(
                                    icon: const Icon(Icons.person_add_alt_1),
                                    tooltip: 'Add client to this set',
                                    onPressed: addClientToThisSet,
                                  ),

                                TextButton.icon(
                                  icon: const Icon(Icons.check_circle_outline),
                                  label: const Text('Select clients'),
                                  onPressed: () {
                                    setState(() {
                                      _selected
                                        ..clear()
                                        ..addAll(s.clientIds);
                                      _selectionFilter =
                                          _SelectionFilter.selectedOnly;
                                    });
                                    Navigator.pop(ctx);
                                  },
                                ),

                                if (replaceMode)
                                  ElevatedButton.icon(
                                    icon: const Icon(Icons.swap_horiz),
                                    label: const Text('Replace'),
                                    onPressed: () async {
                                      Navigator.pop(ctx);
                                      await _openEditMealSetDialog(s);
                                    },
                                  ),
                              ],
                            ),

                            const SizedBox(height: 10),

                            // ✅ Base meals horizontal
                            baseMealsRow(),

                            const SizedBox(height: 10),

                            if (replaceMode)
                              const Text(
                                'Tip: Extras stay in the same set and show next to the client.',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: Colors.black54,
                                ),
                              ),

                            if (replaceMode) const SizedBox(height: 8),

                            // ✅ Clients vertical list + extras
                            clientsColumn(),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Close'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // ======================================================
  // ⭐ EDIT/REPLACE ONE MEAL SET BY PICKING NEW DISHES
  // ======================================================
  Future<void> _openEditMealSetDialog(_MealSetGroup setGroup) async {
    final Map<int, List<_DishEdit>> draft = {
      for (int m = 1; m <= 4; m++)
        m: (setGroup.templateMeals[m] ?? const <_DishEdit>[])
            .map(
              (d) => _DishEdit(
                dishId: d.dishId,
                servings: d.servings,
                preset: d.preset,
              ),
            )
            .toList(),
    };

    // Always keep at least one row visible per meal
    for (int m = 1; m <= 4; m++) {
      if (draft[m]!.isEmpty) {
        draft[m]!.add(_DishEdit(dishId: '', servings: 1, preset: 'Normal'));
      }
    }

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDlg) {
            Widget dishRow(int meal, int idx) {
              final d = draft[meal]![idx];

              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      flex: 4,
                      child: InkWell(
                        onTap: () async {
                          final picked = await _pickDishForMealDialog(meal);
                          if (picked == null) return;

                          setDlg(() {
                            draft[meal]![idx] = d.copyWith(
                              dishId: picked['id'].toString(),
                            );
                          });
                        },
                        child: InputDecorator(
                          decoration: const InputDecoration(
                            border: OutlineInputBorder(),
                            isDense: true,
                            labelText: 'Dish',
                          ),
                          child: Text(
                            d.dishId.isEmpty
                                ? 'Tap to choose'
                                : _dishNameQuick(d.dishId),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),

                    // Servings stepper (no TextEditingController problems)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Decrease servings',
                          icon: const Icon(Icons.remove),
                          onPressed: (d.servings <= 1)
                              ? null
                              : () => setDlg(() {
                                  draft[meal]![idx] = d.copyWith(
                                    servings: d.servings - 1,
                                  );
                                }),
                        ),
                        Text(
                          '${d.servings}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        IconButton(
                          tooltip: 'Increase servings',
                          icon: const Icon(Icons.add),
                          onPressed: () => setDlg(() {
                            draft[meal]![idx] = d.copyWith(
                              servings: d.servings + 1,
                            );
                          }),
                        ),
                      ],
                    ),

                    const SizedBox(width: 8),

                    SizedBox(
                      width: 170,
                      child: DropdownButtonFormField<String>(
                        value: _presets.contains(d.preset)
                            ? d.preset
                            : 'Normal',
                        isDense: true,
                        decoration: const InputDecoration(
                          border: OutlineInputBorder(),
                          labelText: 'Preset',
                          isDense: true,
                        ),
                        items: _presets
                            .map(
                              (p) => DropdownMenuItem(value: p, child: Text(p)),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v == null) return;
                          setDlg(() {
                            draft[meal]![idx] = d.copyWith(preset: v);
                          });
                        },
                      ),
                    ),

                    IconButton(
                      icon: const Icon(Icons.delete_outline),
                      tooltip: 'Remove this dish',
                      onPressed: () => setDlg(() {
                        draft[meal]!.removeAt(idx);
                        if (draft[meal]!.isEmpty) {
                          draft[meal]!.add(
                            _DishEdit(
                              dishId: '',
                              servings: 1,
                              preset: 'Normal',
                            ),
                          );
                        }
                      }),
                    ),
                  ],
                ),
              );
            }

            Widget mealBlock(int meal) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          _menuMealLabel(meal),
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                        const Spacer(),
                        TextButton.icon(
                          icon: const Icon(Icons.add),
                          label: const Text('Add dish'),
                          onPressed: () => setDlg(() {
                            draft[meal]!.add(
                              _DishEdit(
                                dishId: '',
                                servings: 1,
                                preset: 'Normal',
                              ),
                            );
                          }),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    for (int i = 0; i < draft[meal]!.length; i++)
                      dishRow(meal, i),
                  ],
                ),
              );
            }

            return AlertDialog(
              title: Text(
                'Replace Set (${setGroup.clientIds.length} clients)',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              content: SizedBox(
                width: 900,
                height: 580,
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      mealBlock(1),
                      mealBlock(2),
                      mealBlock(3),
                      mealBlock(4),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                ElevatedButton.icon(
                  icon: const Icon(Icons.check),
                  label: const Text('Apply'),
                  onPressed: () {
                    // Clean empty rows
                    final cleaned = <int, List<_DishEdit>>{
                      for (int m = 1; m <= 4; m++)
                        m: draft[m]!
                            .where((d) => d.dishId.isNotEmpty && d.servings > 0)
                            .map(
                              (d) => _DishEdit(
                                dishId: d.dishId,
                                servings: d.servings,
                                preset: d.preset,
                              ),
                            )
                            .toList(),
                    };

                    final hasAny = cleaned.values
                        .expand((list) => list)
                        .any((d) => d.dishId.isNotEmpty);

                    if (!hasAny) {
                      _toast('Pick at least one dish before applying.');
                      return;
                    }

                    setState(() {
                      for (final cid in setGroup.clientIds) {
                        _clientMeals.putIfAbsent(cid, () => {});
                        final meals = _clientMeals[cid]!;

                        for (int m = 1; m <= 4; m++) {
                          meals.putIfAbsent(m, () => _MealEdit());
                          meals[m]!.dishes
                            ..clear()
                            ..addAll(
                              cleaned[m]!.map(
                                (d) => _DishEdit(
                                  dishId: d.dishId,
                                  servings: d.servings,
                                  preset: d.preset,
                                ),
                              ),
                            );
                        }
                      }
                      _dirty = true;
                    });

                    _recomputeMenuCounts();
                    Navigator.pop(ctx);
                    _toast(
                      'Meal set replaced for ${setGroup.clientIds.length} clients',
                    );
                  },
                ),
              ],
            );
          },
        );
      },
    );
  }

  // ======================================================
  // RECOMPUTE MENU DISH COUNTS FROM _clientMeals
  // ======================================================
  Future<void> _recomputeMenuCounts() async {
    final dateStr = _yyyyMmDd(_selectedDate);

    // 1) Compute counts from assignments
    final Map<String, int> counts = {};

    _clientMeals.forEach((cid, meals) {
      meals.forEach((mealNum, mealEdit) {
        for (final dEdit in mealEdit.dishes) {
          final did = dEdit.dishId;
          if (did.isEmpty) continue;
          counts[did] = (counts[did] ?? 0) + dEdit.servings;
        }
      });
    });

    // 2) Update in-memory counts (chips read from this)
    _dayMenuCounts
      ..clear()
      ..addAll(counts);

    // 3) IMPORTANT: do NOT delete day_menus rows here.
    //    We keep menu dishes even if their count is 0.
    if (_dayMenuDishIds.isEmpty) return;

    // Persist servings for menu dishes only (including 0)
    final payload = _dayMenuDishIds.map((dishId) {
      return {
        'plan_date': dateStr,
        'dish_id': dishId,
        'meal_number': _menuMealForDishId(dishId),
        'servings': counts[dishId] ?? 0,
      };
    }).toList();
    try {
      await _sb
          .from('day_menus')
          .upsert(payload, onConflict: 'plan_date,dish_id');
    } catch (e) {
      debugPrint('⚠️ day_menus sync failed (with meal_number): $e');

      // Backward compatible fallback (if meal_number column doesn't exist)
      try {
        final fallback = _dayMenuDishIds.map((dishId) {
          return {
            'plan_date': dateStr,
            'dish_id': dishId,
            'servings': counts[dishId] ?? 0,
          };
        }).toList();

        await _sb
            .from('day_menus')
            .upsert(fallback, onConflict: 'plan_date,dish_id');
      } catch (e2) {
        debugPrint('⚠️ day_menus sync failed (fallback): $e2');
      }
    }
  } // ======================================================

  // CALCULATE CLIENT TOTALS
  // ======================================================
  _ClientTotals _calculateClientTotals(String clientId) {
    double cal = 0;
    double p = 0;
    double carbs = 0;
    double fat = 0;
    double cost = 0;

    final meals = _clientMeals[clientId];
    if (meals == null) return _ClientTotals.empty();

    meals.forEach((mealNum, mealEdit) {
      for (final dEdit in mealEdit.dishes) {
        final dish = _dishById(dEdit.dishId);
        if (dish == null || dish.isEmpty) continue;

        final s = dEdit.servings.toDouble();

        cal += _num(dish['calories']) * s;
        p += _num(dish['protein_g']) * s;
        carbs += _num(dish['carbs_g']) * s;
        fat += _num(dish['fat_g']) * s;

        // 🔑 use cost_per_serv from v_dishes_for_app (fallback to cost_per_serving if present)
        final costPerServ = _num(
          dish['cost_per_serv'] ?? dish['cost_per_serving'],
        );
        cost += costPerServ * s;
      }
    });

    return _ClientTotals(
      calories: cal,
      protein: p,
      carbs: carbs,
      fat: fat,
      cost: cost,
    );
  }

  // Small badge for menu rating on Diet Chart
  Widget _ratingBadge(String? rating) {
    if (rating == null) return const SizedBox.shrink();

    late Color color;
    late String emoji;

    switch (rating) {
      case 'loved':
        color = Colors.red;
        emoji = '❤️';
        break;
      case 'liked':
        color = Colors.orange;
        emoji = '🙂';
        break;
      case 'neutral':
        color = Colors.blueGrey;
        emoji = '😐';
        break;
      case 'disliked':
        color = Colors.blue;
        emoji = '❌';
        break;
      case 'never_again':
        color = Colors.black87;
        emoji = '🚫';
        break;
      default:
        return const SizedBox.shrink();
    }

    return Container(
      margin: const EdgeInsets.only(left: 4),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withOpacity(0.08),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withOpacity(0.4)),
      ),
      child: Text(
        emoji,
        style: TextStyle(
          fontSize: 11,
          color: color,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  // ======================================================
  // DISH ROW (inside a meal)
  // ======================================================
  Widget _dishRow(String cid, int meal, int index) {
    final mealEdit = _clientMeals[cid]![meal]!;
    final dish = mealEdit.dishes[index];

    final dishData = _dishById(dish.dishId);
    final name = dishData == null || dishData.isEmpty
        ? 'Select dish'
        : (dishData['name'] ?? 'Unnamed').toString();

    // ---------- Dish-level rating (menu) ----------
    bool hasBadDishRating = false;
    String? menuRating;
    if (dish.dishId.isNotEmpty) {
      final dishKey = _menuRatingKey(cid, dish.dishId);
      menuRating = _menuRatings[dishKey];
      if (menuRating == 'disliked' || menuRating == 'never_again') {
        hasBadDishRating = true;
      }
    }

    // ---------- Ingredient-level ratings ----------
    bool hasBadIngredientRating = false;
    if (dishData != null && dishData.isNotEmpty) {
      final List<dynamic> ingIds =
          (dishData['ingredient_ids'] as List?) ?? const [];
      for (final ing in ingIds) {
        final key = _ingredientRatingKey(cid, ing.toString());
        final ingRating = _ingredientRatings[key] ?? 0;
        // 3 = Not at all, 4 = Allergic
        if (ingRating >= 3) {
          hasBadIngredientRating = true;
          break;
        }
      }
    }

    // Combine both into a single flag
    final bool isBad = hasBadDishRating || hasBadIngredientRating;

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      color: Colors.grey.shade50,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: isBad
            ? BorderSide(color: Colors.red.shade300, width: 1.2)
            : const BorderSide(color: Colors.transparent),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          children: [
            // Dish name + badge + warnings
            Expanded(
              flex: 4,
              child: InkWell(
                onTap: () async {
                  final picked = await _pickDishForMealDialog(meal);
                  if (picked != null) {
                    final newDishId = picked['id'].toString();

                    setState(() {
                      _clientMeals[cid]![meal]!.dishes[index] = dish.copyWith(
                        dishId: newDishId,
                      );
                      _dirty = true;

                      _recomputeMenuCounts();
                    });

                    // Re-check dish rating for the new dish
                    final newRating =
                        _menuRatings[_menuRatingKey(cid, newDishId)];
                    if (newRating == 'disliked' || newRating == 'never_again') {
                      _toast(
                        'Heads up: this client previously rated this dish as '
                        '${newRating == 'never_again' ? "Never again" : "Disliked"}.',
                      );
                    }
                  }
                },
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.fastfood, size: 18),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(name, overflow: TextOverflow.ellipsis),

                          // Ingredient-level warning has priority
                          if (hasBadIngredientRating)
                            Text(
                              '⚠️ Contains ingredient they avoid/allergic',
                              style: TextStyle(
                                fontSize: 11,
                                color: Colors.red.shade700,
                                fontWeight: FontWeight.w500,
                              ),
                            )
                          else if (hasBadDishRating)
                            Text(
                              menuRating == 'never_again'
                                  ? '⚠️ Never again'
                                  : '⚠️ Disliked before',
                              style: TextStyle(
                                fontSize: 11,
                                color: Colors.red.shade700,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                        ],
                      ),
                    ),

                    // Emoji badge on the right (❤️/🙂/❌/🚫) – only if we have a rating
                    if (menuRating != null) _ratingBadge(menuRating),
                  ],
                ),
              ),
            ),

            // Servings
            Expanded(
              flex: 1,
              child: TextFormField(
                initialValue: dish.servings.toString(),
                decoration: const InputDecoration(
                  labelText: 'Servings',
                  isDense: true,
                ),
                keyboardType: TextInputType.number,
                onChanged: (v) {
                  final sv = int.tryParse(v) ?? 1;
                  setState(() {
                    _clientMeals[cid]![meal]!.dishes[index] = dish.copyWith(
                      servings: sv,
                    );
                    _dirty = true; // ⭐ mark unsaved

                    _recomputeMenuCounts();
                  });
                },
              ),
            ),

            const SizedBox(width: 8),

            // Preset / quick note (with custom + manage)
            Expanded(
              flex: 2,
              child: DropdownButtonFormField<String>(
                value: _presets.contains(dish.preset)
                    ? dish.preset
                    : (_presets.isNotEmpty ? _presets.first : 'Normal'),
                isDense: true,
                decoration: const InputDecoration(
                  labelText: 'Preset / note',
                  isDense: true,
                ),
                items: [
                  ..._presets.map(
                    (p) => DropdownMenuItem<String>(value: p, child: Text(p)),
                  ),
                  const DropdownMenuItem<String>(
                    value: '__custom__',
                    child: Row(
                      children: [
                        Icon(Icons.add, size: 16),
                        SizedBox(width: 4),
                        Text('Custom…'),
                      ],
                    ),
                  ),
                  const DropdownMenuItem<String>(
                    value: '__manage__',
                    child: Row(
                      children: [
                        Icon(Icons.settings, size: 16),
                        SizedBox(width: 4),
                        Text('Manage presets…'),
                      ],
                    ),
                  ),
                ],
                onChanged: (v) async {
                  if (v == null) return;

                  if (v == '__custom__') {
                    // free‑text small note box
                    await _editPresetForDish(cid, meal, index, dish);
                  } else if (v == '__manage__') {
                    // open list and allow deleting
                    await _managePresets();
                  } else {
                    // pick an existing preset / note
                    setState(() {
                      _clientMeals[cid]![meal]!.dishes[index] = dish.copyWith(
                        preset: v,
                      );
                      _dirty = true; // ⭐
                    });
                  }
                },
              ),
            ), // ⭐ Rate Meal Button
            IconButton(
              icon: const Icon(Icons.star_rate, color: Colors.deepPurple),
              tooltip: "Rate this meal",
              onPressed: () async {
                final dishData = _dishById(dish.dishId);

                if (dishData == null || dishData.isEmpty) {
                  _toast("Select a dish first");
                  return;
                }

                final dishName = dishData['name']?.toString() ?? 'Unnamed Dish';

                await Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => RateMealPage(
                      clientId: cid,
                      dishId: dish.dishId,
                      dishName: dishName,
                      mealDate: _selectedDate,
                      mealType: "meal$meal",
                    ),
                  ),
                );
              },
            ),

            // 🗑 Delete Button
            IconButton(
              icon: const Icon(Icons.delete_outline),
              onPressed: () {
                setState(() {
                  _clientMeals[cid]![meal]!.dishes.removeAt(index);
                  _recomputeMenuCounts();
                });
              },
            ),
          ],
        ),
      ),
    );
  }
}

// ======================================================
// DATA CLASSES
// ======================================================
class _MealEdit {
  final List<_DishEdit> dishes;

  _MealEdit({List<_DishEdit>? dishes}) : dishes = dishes ?? [];
}

class _DishEdit {
  final String dishId;
  final int servings;
  final String preset;

  _DishEdit({
    required this.dishId,
    required this.servings,
    required this.preset,
  });

  _DishEdit copyWith({String? dishId, int? servings, String? preset}) {
    return _DishEdit(
      dishId: dishId ?? this.dishId,
      servings: servings ?? this.servings,
      preset: preset ?? this.preset,
    );
  }
}

class _ClientTotals {
  final double calories;
  final double protein;
  final double carbs;
  final double fat;
  final double cost;

  _ClientTotals({
    required this.calories,
    required this.protein,
    required this.carbs,
    required this.fat,
    required this.cost,
  });

  factory _ClientTotals.empty() =>
      _ClientTotals(calories: 0, protein: 0, carbs: 0, fat: 0, cost: 0);
}

class _MealSet {
  final String key;
  final Map<int, List<_DishEdit>> meals; // mealNumber -> dishes
  final List<String> clientIds;

  _MealSet({required this.key, required this.meals, required this.clientIds});
}
// ======================================================
// ⭐ MEAL SET DATA CLASSES
// ======================================================

class _MealSetDef {
  final Map<int, List<_DishEdit>> meals; // meal_number (1..4) -> dishes

  _MealSetDef({required this.meals});

  bool get isEmpty {
    for (int m = 1; m <= 4; m++) {
      final list = meals[m] ?? const <_DishEdit>[];
      if (list.any((d) => d.dishId.isNotEmpty && d.servings > 0)) {
        return false;
      }
    }
    return true;
  }

  Map<String, dynamic> toJson() {
    final mealsList = <Map<String, dynamic>>[];

    for (int m = 1; m <= 4; m++) {
      mealsList.add({
        'meal': m,
        'dishes': (meals[m] ?? const <_DishEdit>[])
            .where((d) => d.dishId.isNotEmpty && d.servings > 0)
            .map(
              (d) => {
                'dish_id': d.dishId,
                'servings': d.servings,
                'preset': d.preset,
              },
            )
            .toList(),
      });
    }

    return {'version': 1, 'meals': mealsList};
  }

  factory _MealSetDef.fromJson(Map<String, dynamic> json) {
    final Map<int, List<_DishEdit>> meals = {
      1: <_DishEdit>[],
      2: <_DishEdit>[],
      3: <_DishEdit>[],
      4: <_DishEdit>[],
    };

    final rawMeals = json['meals'];
    if (rawMeals is List) {
      for (final m in rawMeals) {
        if (m is! Map) continue;

        final mealNum = (m['meal'] as num?)?.toInt();
        if (mealNum == null || mealNum < 1 || mealNum > 4) continue;

        final rawDishes = m['dishes'];
        final list = <_DishEdit>[];

        if (rawDishes is List) {
          for (final d in rawDishes) {
            if (d is! Map) continue;

            final did = (d['dish_id'] ?? '').toString();
            final servings = (d['servings'] as num?)?.toInt() ?? 1;
            final preset = (d['preset'] ?? 'Normal').toString();

            if (did.isEmpty || servings <= 0) continue;

            list.add(
              _DishEdit(dishId: did, servings: servings, preset: preset),
            );
          }
        }

        meals[mealNum] = list;
      }
    }

    return _MealSetDef(meals: meals);
  }

  /// Stable unique signature for grouping identical meal sets.
  String signature() => jsonEncode(toJson());
}

class _MealSetGroup {
  final String key;
  final Map<int, List<_DishEdit>> templateMeals;
  final List<String> clientIds;

  _MealSetGroup({
    required this.key,
    required this.templateMeals,
    required this.clientIds,
  });
}

class _MealSetTemplate {
  final String id;
  final String name;
  final _MealSetDef def;
  final DateTime? createdAt;

  _MealSetTemplate({
    required this.id,
    required this.name,
    required this.def,
    this.createdAt,
  });
}

class _MealSetClientPlan {
  final String clientId;
  final Map<int, List<_DishEdit>> templateMeals;
  final Map<int, Map<String, int>> tokenMap;
  final int weight;

  _MealSetClientPlan({
    required this.clientId,
    required this.templateMeals,
    required this.tokenMap,
    required this.weight,
  });
}
