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
  // ======================================================
  // ⭐ MEAL SET TEMPLATES (reusable saved combinations)
  // ======================================================
  bool _templatesLoaded = false;
  List<_MealSetTemplate> _mealSetTemplates = [];

  DateTime _selectedDate = DateTime.now();
  bool _loading = true;
  bool _dirty = false; // ⭐ tracks unsaved changes
  String _search = '';
  String? _selectedRiderId;
  String? _selectedGroupId; // ⭐ NEW

  bool _showInactiveClients = false;
  bool _alertFilterOnly = false; // ⭐ NEW: show only clients that have alerts
  // ⭐ NEW: History Filter Variables
  // ⭐ NEW: Selection filter (All / Selected / Unselected)
  _SelectionFilter _selectionFilter = _SelectionFilter.all;
  DateTime? _historyDate;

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
    _loadPresets(); // load saved preset/notes first (fire-and-forget)
    _loadAll(); // then load data from Supabase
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
  // ⭐ MEAL SETS (Today Sets + Saved Templates)
  // ======================================================

  _MealSetDef _mealSetDefForClient(String clientId) {
    final meals = _clientMeals[clientId] ?? <int, _MealEdit>{};

    final Map<int, List<_DishEdit>> out = {
      1: <_DishEdit>[],
      2: <_DishEdit>[],
      3: <_DishEdit>[],
      4: <_DishEdit>[],
    };

    for (int meal = 1; meal <= 4; meal++) {
      final dishes = meals[meal]?.dishes ?? const <_DishEdit>[];
      out[meal] = dishes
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

    return _MealSetDef(meals: out);
  }

  String _dishNameForId(String dishId) {
    if (dishId.isEmpty) return '';
    return _dishNameById[dishId] ??
        ((_dishById(dishId)?['name'] ?? dishId).toString());
  }

  String _mealSetMealSummary(_MealSetDef def, int meal, {int maxDishes = 2}) {
    final dishes = def.meals[meal] ?? const <_DishEdit>[];
    if (dishes.isEmpty) return '—';

    final shown = dishes.take(maxDishes).toList();
    final parts = shown.map((d) {
      final name = _dishNameForId(d.dishId);
      final presetSuffix =
          (d.preset.trim().isNotEmpty && d.preset.trim() != 'Normal')
          ? ' (${d.preset})'
          : '';
      return '$name ×${d.servings}$presetSuffix';
    }).toList();

    final remaining = dishes.length - shown.length;
    if (remaining > 0) parts.add('+$remaining');

    return parts.join('  ');
  }

  Map<String, int> _mealSetTotalsForMeal(
    _MealSetDef def,
    int meal,
    int multiplier,
  ) {
    final Map<String, int> totals = {};
    final dishes = def.meals[meal] ?? const <_DishEdit>[];

    for (final d in dishes) {
      if (d.dishId.isEmpty || d.servings <= 0) continue;
      totals[d.dishId] = (totals[d.dishId] ?? 0) + (d.servings * multiplier);
    }

    return totals;
  }

  List<_MealSetGroup> _computeMealSetGroupsForClients(
    List<Map<String, dynamic>> clients,
  ) {
    final Map<String, _MealSetGroup> map = {};

    for (final c in clients) {
      final cid = (c['id'] ?? '').toString();
      if (cid.isEmpty) continue;

      final def = _mealSetDefForClient(cid);
      if (def.isEmpty) continue; // skip "no meals assigned"

      final sig = def.signature();
      final group = map.putIfAbsent(
        sig,
        () => _MealSetGroup(signature: sig, def: def, clientIds: <String>[]),
      );
      group.clientIds.add(cid);
    }

    final list = map.values.toList();
    list.sort((a, b) => b.count.compareTo(a.count));
    return list;
  }

  void _applyMealSetToClients(Set<String> clientIds, _MealSetDef def) {
    if (clientIds.isEmpty) return;

    setState(() {
      for (final cid in clientIds) {
        _clientMeals.putIfAbsent(cid, () => {});
        final meals = _clientMeals[cid]!;

        for (int meal = 1; meal <= 4; meal++) {
          meals.putIfAbsent(meal, () => _MealEdit());
          final mealEdit = meals[meal]!;

          final newDishes = def.meals[meal] ?? const <_DishEdit>[];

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
  }

  // ---------------- Templates (Supabase) ----------------
  Future<void> _loadMealSetTemplates({
    bool force = false,
    bool silent = false,
  }) async {
    if (_templatesLoaded && !force) return;

    try {
      final rows = await _sb
          .from('meal_set_templates')
          .select('id, name, definition, created_at')
          .order('created_at', ascending: false);

      final List<_MealSetTemplate> list = [];

      for (final raw in (rows as List)) {
        if (raw is! Map) continue;
        final row = Map<String, dynamic>.from(raw as Map);

        final id = (row['id'] ?? '').toString();
        final name = (row['name'] ?? '').toString().trim();
        if (id.isEmpty || name.isEmpty) continue;

        final defRaw = row['definition'];
        Map<String, dynamic> defMap = {};

        if (defRaw is Map) {
          defMap = Map<String, dynamic>.from(defRaw as Map);
        } else if (defRaw is String && defRaw.trim().isNotEmpty) {
          defMap = Map<String, dynamic>.from(jsonDecode(defRaw) as Map);
        }

        final createdAtStr = (row['created_at'] ?? '').toString();
        DateTime? createdAt;
        if (createdAtStr.isNotEmpty) {
          createdAt = DateTime.tryParse(createdAtStr);
        }

        list.add(
          _MealSetTemplate(
            id: id,
            name: name,
            def: _MealSetDef.fromJson(defMap),
            createdAt: createdAt,
          ),
        );
      }

      if (!mounted) {
        _mealSetTemplates = list;
        _templatesLoaded = true;
        return;
      }

      setState(() {
        _mealSetTemplates = list;
        _templatesLoaded = true;
      });
    } catch (e) {
      debugPrint('Failed to load meal set templates: $e');
      if (!silent) {
        _toast('Meal set templates not available (DB table missing?).');
      }
      // Don't lock it as loaded, so you can retry later.
      _templatesLoaded = false;
    }
  }

  Future<void> _saveMealSetTemplate(String name, _MealSetDef def) async {
    final clean = name.trim();
    if (clean.isEmpty) return;

    try {
      await _sb.from('meal_set_templates').insert({
        'name': clean,
        'definition': def.toJson(),
      });

      _toast('Template saved: $clean');
      await _loadMealSetTemplates(force: true, silent: true);
    } catch (e) {
      _toast('Failed to save template: $e');
    }
  }

  Future<void> _deleteMealSetTemplate(String id) async {
    try {
      await _sb.from('meal_set_templates').delete().eq('id', id);
      _toast('Template deleted');
      await _loadMealSetTemplates(force: true, silent: true);
    } catch (e) {
      _toast('Failed to delete template: $e');
    }
  }

  Future<String?> _promptTextDialog({
    required BuildContext ctx,
    required String title,
    String? initialValue,
    String hint = '',
  }) async {
    final controller = TextEditingController(text: initialValue ?? '');

    final ok = await showDialog<bool>(
      context: ctx,
      builder: (dCtx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          decoration: InputDecoration(
            hintText: hint,
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dCtx, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (ok != true) return null;

    final text = controller.text.trim();
    if (text.isEmpty) return null;
    return text;
  }

  Future<_MealSetDef?> _pickMealSetTargetDialog({
    required BuildContext ctx,
    required List<_MealSetGroup> todaySets,
    required List<_MealSetTemplate> templates,
    String? excludeSignature,
  }) async {
    return showDialog<_MealSetDef>(
      context: ctx,
      builder: (dCtx) {
        return AlertDialog(
          title: const Text('Replace with…'),
          content: SizedBox(
            width: 520,
            height: 520,
            child: ListView(
              children: [
                const Text(
                  "Today's sets",
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                ...todaySets
                    .asMap()
                    .entries
                    .where((e) {
                      final g = e.value;
                      return excludeSignature == null ||
                          g.signature != excludeSignature;
                    })
                    .map((e) {
                      final idx = e.key + 1;
                      final g = e.value;
                      final subtitle =
                          'M1: ${_mealSetMealSummary(g.def, 1)}\n'
                          'M2: ${_mealSetMealSummary(g.def, 2)}\n'
                          'M3: ${_mealSetMealSummary(g.def, 3)}\n'
                          'M4: ${_mealSetMealSummary(g.def, 4)}';

                      return ListTile(
                        leading: const Icon(Icons.today),
                        title: Text('Set $idx  —  ${g.count} clients'),
                        subtitle: Text(subtitle),
                        onTap: () => Navigator.pop(dCtx, g.def),
                      );
                    }),
                const Divider(),
                const Text(
                  'Templates',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                if (templates.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'No templates saved yet.',
                      style: TextStyle(color: Colors.black54),
                    ),
                  )
                else
                  ...templates.map((t) {
                    final subtitle =
                        'M1: ${_mealSetMealSummary(t.def, 1)}\n'
                        'M2: ${_mealSetMealSummary(t.def, 2)}\n'
                        'M3: ${_mealSetMealSummary(t.def, 3)}\n'
                        'M4: ${_mealSetMealSummary(t.def, 4)}';

                    return ListTile(
                      leading: const Icon(Icons.bookmark),
                      title: Text(t.name),
                      subtitle: Text(subtitle),
                      onTap: () => Navigator.pop(dCtx, t.def),
                    );
                  }),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dCtx),
              child: const Text('Cancel'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _openMealSetsDialog() async {
    // Load templates (if table exists)
    await _loadMealSetTemplates(silent: true);

    // Group sets based on CURRENT filters (rider/group/search/history/etc.)
    final baseClients = _filteredClientsBase;
    final groups = _computeMealSetGroupsForClients(baseClients);

    // Build name map once for fast lookup in dialog
    final Map<String, String> clientName = {
      for (final c in _clients)
        (c['id'] ?? '').toString(): (c['full_name'] ?? '').toString(),
    };

    await showDialog(
      context: context,
      builder: (ctx) {
        bool showTemplates = false;

        return StatefulBuilder(
          builder: (ctx, setDlg) {
            return AlertDialog(
              title: Text('Meal sets — ${_yyyyMmDd(_selectedDate)}'),
              content: SizedBox(
                width: 980,
                height: 620,
                child: Column(
                  children: [
                    Row(
                      children: [
                        ChoiceChip(
                          label: Text("Today's sets (${groups.length})"),
                          selected: !showTemplates,
                          onSelected: (_) =>
                              setDlg(() => showTemplates = false),
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          label: Text(
                            'Templates (${_mealSetTemplates.length})',
                          ),
                          selected: showTemplates,
                          onSelected: (_) => setDlg(() => showTemplates = true),
                        ),
                        const Spacer(),
                        Text(
                          'Uses your current filters',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.black.withOpacity(0.55),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: showTemplates
                          ? _buildTemplatesList(ctx)
                          : _buildTodaySetsList(ctx, groups, clientName),
                    ),
                  ],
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

  Widget _buildTodaySetsList(
    BuildContext dialogCtx,
    List<_MealSetGroup> groups,
    Map<String, String> clientName,
  ) {
    if (groups.isEmpty) {
      return const Center(
        child: Text(
          'No meal sets found (no meals assigned for clients in current filters).',
          style: TextStyle(color: Colors.black54),
        ),
      );
    }

    return ListView.builder(
      itemCount: groups.length,
      itemBuilder: (_, i) {
        final g = groups[i];
        final count = g.count;

        final subtitle =
            'M1: ${_mealSetMealSummary(g.def, 1)}  |  '
            'M2: ${_mealSetMealSummary(g.def, 2)}  |  '
            'M3: ${_mealSetMealSummary(g.def, 3)}  |  '
            'M4: ${_mealSetMealSummary(g.def, 4)}';

        final clientNames = g.clientIds
            .map((id) => clientName[id] ?? id)
            .where((n) => n.trim().isNotEmpty)
            .toList();

        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: ExpansionTile(
            title: Text('Set ${i + 1} — $count clients'),
            subtitle: Text(
              subtitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            childrenPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            children: [
              // Meals detail (per-client)
              for (int meal = 1; meal <= 4; meal++) ...[
                Text(
                  _menuMealLabel(meal),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                if ((g.def.meals[meal] ?? const <_DishEdit>[]).isEmpty)
                  const Text('—', style: TextStyle(color: Colors.black54))
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: -6,
                    children: (g.def.meals[meal] ?? const <_DishEdit>[]).map((
                      d,
                    ) {
                      final name = _dishNameForId(d.dishId);
                      final preset = d.preset.trim();
                      final presetSuffix =
                          (preset.isNotEmpty && preset != 'Normal')
                          ? ' • $preset'
                          : '';
                      return Chip(
                        label: Text('$name ×${d.servings}$presetSuffix'),
                        visualDensity: VisualDensity.compact,
                      );
                    }).toList(),
                  ),
                const SizedBox(height: 10),

                // Packing totals
                Text(
                  'Packing totals (${count}× this set)',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Colors.black54,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: -6,
                  children: _mealSetTotalsForMeal(g.def, meal, count).entries
                      .map((e) {
                        final name = _dishNameForId(e.key);
                        return Chip(
                          label: Text('$name ×${e.value}'),
                          visualDensity: VisualDensity.compact,
                          backgroundColor: Colors.grey.shade100,
                        );
                      })
                      .toList(),
                ),
                const Divider(height: 22),
              ],

              // Clients list
              Text(
                'Clients ($count)',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: -6,
                children: [
                  ...clientNames
                      .take(24)
                      .map(
                        (n) => Chip(
                          label: Text(n),
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                  if (clientNames.length > 24)
                    Chip(
                      label: Text('+${clientNames.length - 24} more'),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
              const SizedBox(height: 12),

              // Actions
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  ElevatedButton.icon(
                    icon: const Icon(Icons.select_all),
                    label: const Text('Select these clients'),
                    onPressed: () {
                      setState(() {
                        _selected
                          ..clear()
                          ..addAll(g.clientIds);
                        _selectionFilter = _SelectionFilter.selectedOnly;
                      });
                      Navigator.pop(dialogCtx);
                    },
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.swap_horiz),
                    label: const Text('Replace with…'),
                    onPressed: () async {
                      final target = await _pickMealSetTargetDialog(
                        ctx: dialogCtx,
                        todaySets: groups,
                        templates: _mealSetTemplates,
                        excludeSignature: g.signature,
                      );
                      if (target == null) return;

                      final ok = await showDialog<bool>(
                        context: dialogCtx,
                        builder: (c) => AlertDialog(
                          title: const Text('Confirm replace'),
                          content: Text(
                            'This will overwrite Meal 1–4 for $count client(s). Continue?',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(c, false),
                              child: const Text('Cancel'),
                            ),
                            ElevatedButton(
                              onPressed: () => Navigator.pop(c, true),
                              child: const Text('Replace'),
                            ),
                          ],
                        ),
                      );

                      if (ok != true) return;

                      _applyMealSetToClients(g.clientIds.toSet(), target);
                      Navigator.pop(dialogCtx);
                    },
                  ),
                  TextButton.icon(
                    icon: const Icon(Icons.bookmark_add_outlined),
                    label: const Text('Save as template'),
                    onPressed: () async {
                      final defaultName =
                          'Set ${i + 1} (${_yyyyMmDd(_selectedDate)})';
                      final name = await _promptTextDialog(
                        ctx: dialogCtx,
                        title: 'Template name',
                        initialValue: defaultName,
                        hint: 'e.g. Low-carb Set A',
                      );
                      if (name == null) return;

                      await _saveMealSetTemplate(name, g.def);
                    },
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildTemplatesList(BuildContext dialogCtx) {
    if (_mealSetTemplates.isEmpty) {
      return const Center(
        child: Text(
          'No templates saved yet.\n\nTip: Open a set in “Today’s sets” and tap “Save as template”.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.black54),
        ),
      );
    }

    return ListView.builder(
      itemCount: _mealSetTemplates.length,
      itemBuilder: (_, i) {
        final t = _mealSetTemplates[i];
        final subtitle =
            'M1: ${_mealSetMealSummary(t.def, 1)}  |  '
            'M2: ${_mealSetMealSummary(t.def, 2)}  |  '
            'M3: ${_mealSetMealSummary(t.def, 3)}  |  '
            'M4: ${_mealSetMealSummary(t.def, 4)}';

        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: ExpansionTile(
            title: Text(t.name),
            subtitle: Text(
              subtitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            childrenPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            children: [
              for (int meal = 1; meal <= 4; meal++) ...[
                Text(
                  _menuMealLabel(meal),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                if ((t.def.meals[meal] ?? const <_DishEdit>[]).isEmpty)
                  const Text('—', style: TextStyle(color: Colors.black54))
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: -6,
                    children: (t.def.meals[meal] ?? const <_DishEdit>[]).map((
                      d,
                    ) {
                      final name = _dishNameForId(d.dishId);
                      final preset = d.preset.trim();
                      final presetSuffix =
                          (preset.isNotEmpty && preset != 'Normal')
                          ? ' • $preset'
                          : '';
                      return Chip(
                        label: Text('$name ×${d.servings}$presetSuffix'),
                        visualDensity: VisualDensity.compact,
                      );
                    }).toList(),
                  ),
                const Divider(height: 22),
              ],
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  ElevatedButton.icon(
                    icon: const Icon(Icons.playlist_add_check),
                    label: Text(
                      _selected.isEmpty
                          ? 'Apply (select clients first)'
                          : 'Apply to ${_selected.length} selected',
                    ),
                    onPressed: _selected.isEmpty
                        ? null
                        : () async {
                            final ok = await showDialog<bool>(
                              context: dialogCtx,
                              builder: (c) => AlertDialog(
                                title: const Text('Confirm apply'),
                                content: Text(
                                  'This will overwrite Meal 1–4 for ${_selected.length} client(s). Continue?',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(c, false),
                                    child: const Text('Cancel'),
                                  ),
                                  ElevatedButton(
                                    onPressed: () => Navigator.pop(c, true),
                                    child: const Text('Apply'),
                                  ),
                                ],
                              ),
                            );
                            if (ok != true) return;

                            _applyMealSetToClients(_selected.toSet(), t.def);
                            Navigator.pop(dialogCtx);
                          },
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Delete template'),
                    onPressed: () async {
                      final ok = await showDialog<bool>(
                        context: dialogCtx,
                        builder: (c) => AlertDialog(
                          title: const Text('Delete template?'),
                          content: Text('Delete "${t.name}"?'),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(c, false),
                              child: const Text('Cancel'),
                            ),
                            ElevatedButton(
                              onPressed: () => Navigator.pop(c, true),
                              child: const Text('Delete'),
                            ),
                          ],
                        ),
                      );
                      if (ok != true) return;

                      await _deleteMealSetTemplate(t.id);
                    },
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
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

        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(150),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            child: Column(
              children: [
                // SEARCH FIELD ------------------------
                TextField(
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Search clients...',
                  ),
                  onChanged: (v) => setState(() => _search = v),
                ),

                const SizedBox(height: 8),

                // RIDER / GROUP / SELECT ALL / CLEAR ------------------------
                Row(
                  children: [
                    const Icon(Icons.directions_bike, size: 18),
                    const SizedBox(width: 8),

                    // Rider filter
                    Expanded(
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

                    const SizedBox(width: 8),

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

                    const SizedBox(width: 8),

                    Text(
                      '${_filteredClients.length} clients',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),

                    const SizedBox(width: 8),

                    ElevatedButton.icon(
                      icon: const Icon(Icons.select_all),
                      label: const Text('Select All'),
                      onPressed: () {
                        // Capture first (important when selection-filter is active)
                        final ids = _filteredClients
                            .map((c) => c['id'].toString())
                            .toList();

                        setState(() {
                          _selected
                            ..clear()
                            ..addAll(ids);

                          // If user was viewing "Unselected only", flip so they can see the result
                          if (_selectionFilter ==
                              _SelectionFilter.unselectedOnly) {
                            _selectionFilter = _SelectionFilter.selectedOnly;
                          }
                        });
                      },
                    ),

                    const SizedBox(width: 4),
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
                    const SizedBox(width: 4),

                    ElevatedButton.icon(
                      icon: const Icon(Icons.clear_all),
                      label: const Text('Clear'),
                      onPressed: () {
                        setState(() {
                          _selected.clear();
                          _historyClientIds.clear();
                          _historyDishIds.clear();
                          _historyDate = null;
                          _historyMealNumber = null; // ✅ NEW
                          _historyShowNonReceivers = false;
                          _historyMatchAllDishes =
                              true; // ✅ reset to AND default

                          // ✅ Optional but recommended: reset selection view to All so you don't end up with an empty list
                          _selectionFilter = _SelectionFilter.all;
                        });
                      },
                    ),
                    const SizedBox(width: 4),

                    ElevatedButton.icon(
                      icon: const Icon(Icons.history),
                      label: const Text("History Filter"),
                      onPressed: _openHistoryFilterDialog,
                    ),
                  ],
                ),

                const SizedBox(height: 4),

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

                    // ⭐ NEW: Selection view filter (All / Selected / Unselected)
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
              ],
            ),
          ),
        ),
      ),
      // ⭐ MAIN BODY — HISTORY PANEL + ACTION BUTTONS + TODAY'S MENU + CLIENT LIST
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                // ⭐ ACTION BUTTONS — ALWAYS VISIBLE UNDER FILTERS
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                  child: Row(
                    children: [
                      ElevatedButton.icon(
                        icon: const Icon(Icons.playlist_add),
                        label: const Text('Assign Dish'),
                        onPressed: _openBulkAssignDialog,
                      ),
                      const SizedBox(width: 8),

                      OutlinedButton.icon(
                        icon: const Icon(Icons.swap_horiz),
                        label: const Text('Replace Dish'),
                        onPressed: _openBulkReplaceDialog,
                      ),
                      const SizedBox(width: 8),

                      OutlinedButton.icon(
                        icon: const Icon(Icons.delete_sweep),
                        label: const Text('Remove Dish'),
                        onPressed: _openBulkRemoveDialog,
                      ),
                      const SizedBox(width: 8),

                      TextButton.icon(
                        icon: const Icon(Icons.local_shipping_outlined),
                        label: const Text("Delivery Report"),
                        onPressed: _openDeliveryReport,
                      ),
                      const SizedBox(width: 8),

                      TextButton.icon(
                        icon: const Icon(Icons.restaurant_menu),
                        label: const Text("Kitchen Summary"),
                        onPressed: _openKitchenSummary,
                      ),
                      const SizedBox(width: 8),

                      TextButton.icon(
                        icon: const Icon(Icons.date_range),
                        label: const Text("Multi-Day Summary"),
                        onPressed: _openMultiKitchenSummary,
                      ),
                      const SizedBox(width: 8),

                      TextButton.icon(
                        icon: const Icon(Icons.layers_outlined),
                        label: const Text("Meal Sets"),
                        onPressed: _openMealSetsDialog,
                      ),

                      const Spacer(),
                      if (_selected.isNotEmpty)
                        Text(
                          '${_selected.length} selected',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Colors.deepPurple,
                          ),
                        ),
                    ],
                  ),
                ), // ⭐ TODAY'S MENU BAR – ALSO FIXED
                _buildTodayMenuBar(),
                const SizedBox(height: 4),

                // ⭐ ONLY THE CLIENT LIST SCROLLS
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _loadAll, // 👈 THIS is your real loader
                    child: ListView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
                      itemCount: _filteredClients.length,
                      itemBuilder: (_, i) => _clientCard(_filteredClients[i]),
                    ),
                  ),
                ),
              ],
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
        width: 260,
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

                  return InputChip(
                    label: Text(
                      count > 0 ? '$name  ×$count' : name,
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
              const Text(
                'Use + in each meal box',
                style: TextStyle(fontSize: 11, color: Colors.black54),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [_mealBox(1), _mealBox(2), _mealBox(3), _mealBox(4)],
            ),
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
      debugPrint('⚠️ day_menus sync failed: $e');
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
                value: _presets.contains(dish.preset) ? dish.preset : null,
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
  final String signature;
  final _MealSetDef def;
  final List<String> clientIds;

  _MealSetGroup({
    required this.signature,
    required this.def,
    required this.clientIds,
  });

  int get count => clientIds.length;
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
