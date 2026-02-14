// ======================================================
// ADD DISH SELECTION PAGE — Full Featured
// ------------------------------------------------------
// - Top filter chips (Chef / Meal / Cuisine / Ingredient) + Search
// - Multi-select (long press) + Bulk toolbar (Chef / Meal / Cuisine / Add Ingredient)
// - Elegant card UI: Rs currency, macro/micro numbers, calorie-based macro ratio bar
// - Supabase integration via v_dishes_for_app
// ======================================================

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'add_dish_page.dart';
import 'recipe_builder.dart';
import 'day_menu_state.dart';
import 'dart:typed_data';
import 'dart:html' as html; // ignore: avoid_web_libraries_in_flutter
import 'dart:async';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'production_summary_page.dart';

class AddDishSelectionPage extends StatefulWidget {
  final bool clientLock;
  final String? lockedClientId;

  const AddDishSelectionPage({
    Key? key,
    this.clientLock = false,
    this.lockedClientId,
  }) : super(key: key);

  @override
  State<AddDishSelectionPage> createState() => _AddDishSelectionPageState();
}

enum DishSortMode { nameAsc, lastUsedDesc }

class _AddDishSelectionPageState extends State<AddDishSelectionPage> {
  // ------------------ Supabase ------------------
  final _sb = Supabase.instance.client;

  // ------------------ Data ------------------
  // ------------------ Data ------------------
  // ------------------ Data ------------------
  List<Map<String, dynamic>> _dishes = [];
  bool _loading = true;
  String? _error;

  // ------------------ Packaging boxes (NEW) ------------------
  List<Map<String, dynamic>> _packagingBoxes = [];
  final Map<String, String> _packagingBoxNameById = {};
  final Map<String, String?> _dishPackagingBoxId =
      {}; // dishId -> packagingBoxId (nullable)

  // ------------------ Multi-select ------------------
  bool _selectMode = false;
  final Set<String> _selected = <String>{};

  // ------------------ Client Rating Mode ------------------
  bool _clientMode = false; // client rating on/off
  String? _selectedClientId; // which client is selected
  List<Map<String, dynamic>> _clients = []; // client list for dropdown

  // ------------------ Client Rating State (in-memory) ------------------
  // key: "<clientId>::<dishId>", value: 'loved' | 'liked' | 'neutral' | 'disliked' | 'never_again'
  final Map<String, String> _clientDishRatings = {};
  // Notes per dish per client (key: "<clientId>::<dishId>")
  final Map<String, String> _clientDishNotes = {};

  String _ratingKey(String clientId, String dishId) =>
      '$clientId::$dishId'; // ------------------ Filters ------------------
  String? _filterChef;
  String? _filterMeal;
  String? _filterCuisine;
  String? _filterCuisineExclude; // exclude (has not)
  final Set<String> _filterIngredients = <String>{}; // include
  final Set<String> _filterIngredientsExclude = <String>{}; // exclude
  String _searchQuery = '';
  // Rating filter in client mode: 'loved', 'liked', 'neutral', 'disliked', 'never_again', 'unrated'
  String? _ratingFilter;
  // ------------------ Sort mode ------------------
  DishSortMode _sortMode = DishSortMode.nameAsc;
  // ======================================================
  // TOP MEAL TABS (NEW UI)
  // ======================================================
  static const List<String> _mealTabs = [
    'all',
    'breakfast',
    'lunch',
    'snack',
    'dinner',
  ];

  String _activeMealTab = 'all'; // change to 'lunch' if you prefer default

  String _mealTabLabel(String key) {
    switch (key) {
      case 'breakfast':
        return 'Breakfast';
      case 'lunch':
        return 'Lunch';
      case 'snack':
        return 'Evening Snack';
      case 'dinner':
        return 'Dinner';
      default:
        return 'All';
    }
  }

  String _titleCase(String s) {
    final t = s.trim();
    if (t.isEmpty) return t;
    return t
        .split(RegExp(r'\s+'))
        .map((w) => w.isEmpty ? w : (w[0].toUpperCase() + w.substring(1)))
        .join(' ');
  } // Ingredient universe (populated on load)

  final List<String> _allIngredients = [];

  // UI constants
  static const _maxIngredientChips = 5;
  // ======================================================
  // Last 1–2 usage dates per dish (from diet_chart)
  // ======================================================
  final Map<String, List<DateTime>> _dishLastDates = {};

  // Format date as "Sun 30 Nov 25"
  String _fmtShortDate(DateTime d) {
    const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];

    final wd = weekdays[d.weekday - 1]; // 1 = Mon, 7 = Sun
    final m = months[d.month - 1]; // 1 = Jan
    final yy = (d.year % 100).toString().padLeft(2, '0');

    // Example: "Sun 30 Nov 25"
    return '$wd ${d.day} $m $yy';
  }

  // ======================================================
  // LIFECYCLE
  // ======================================================
  @override
  void initState() {
    super.initState();

    // ✅ Client portal lock: force client mode + lock client id
    if (widget.clientLock && widget.lockedClientId != null) {
      _clientMode = true;
      _selectedClientId = widget.lockedClientId;

      // ✅ NEW: preload existing ratings + notes for locked client
      _loadClientDishRatings(_selectedClientId!);
      _loadClientDishNotes(_selectedClientId!);
    }

    _loadPackagingBoxes(); // ✅ NEW
    _loadDishes();

    // ✅ Only load clients list if NOT locked (prevents privacy leak)
    if (!(widget.clientLock && widget.lockedClientId != null)) {
      _loadClients();
    } else {
      _clients = []; // make sure list stays empty
    }
  }

  @override
  void dispose() {
    super.dispose();
  }

  // ======================================================
  // LOADERS
  // ======================================================
  Future<void> _loadClients() async {
    try {
      final rows = await _sb
          .from('clients')
          .select('id, full_name')
          .order('full_name');

      _clients = List<Map<String, dynamic>>.from(rows as List);
    } catch (e) {
      _toast('Failed to load clients: $e');
      _clients = [];
    }

    if (!mounted) return;
    setState(() {});
  }

  Future<void> _loadDishes() async {
    // ✅ Preserve selection if user is currently in multi-select mode
    final bool preserveSelection = _selectMode && _selected.isNotEmpty;
    final Set<String> prevSelected = preserveSelection
        ? Set<String>.from(_selected)
        : <String>{};

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final rows = await _sb
          .from('v_dishes_for_app')
          .select('''
            id, name, total_servings, meal_types, cuisine_tags,
            ingredients, ingredient_text, chef_names,
            cal_per_serv, protein_per_serv, carbs_per_serv,
            fat_per_serv, fiber_per_serv, sodium_mg_per_serv,
            calcium_mg_per_serv, iron_mg_per_serv,
            cost_per_serv, cost_total
          ''')
          .order('name', ascending: true);

      _dishes = List<Map<String, dynamic>>.from(rows as List);

      // Build ingredient universe for ingredient filter
      _allIngredients
        ..clear()
        ..addAll(
          _dishes
              .expand(
                (d) =>
                    (d['ingredients'] as List?)
                        ?.map((e) => e.toString().trim())
                        .where((e) => e.isNotEmpty) ??
                    const Iterable<String>.empty(),
              )
              .toSet()
              .toList(),
        )
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      // ------------------------------------------------------
      // Load last 1–2 usage dates per dish from diet_chart
      // ------------------------------------------------------
      try {
        final usageRows = await _sb
            .from('diet_chart')
            .select('dish_id, plan_date')
            .order('plan_date', ascending: false);

        _dishLastDates.clear();
        for (final r in usageRows as List) {
          final dishId = (r['dish_id'] ?? '').toString();
          final dateStr = (r['plan_date'] ?? '').toString();
          if (dishId.isEmpty || dateStr.isEmpty) continue;

          final dt = DateTime.tryParse(dateStr);
          if (dt == null) continue;

          final list = _dishLastDates.putIfAbsent(dishId, () => []);
          if (list.length < 2) {
            // keep only the 2 most recent dates
            list.add(dt);
          }
        }
      } catch (e) {
        // If this fails, we still show dishes; we just don't show last-used info.
        debugPrint('Failed to load dish usage dates: $e');
        _dishLastDates.clear();
      }

      // reset selection state
      // ✅ Preserve selection (only if user was in multi-select mode)
      // ✅ NEW: load packaging box assignments (from base table)
      await _loadDishPackagingAssignments();
      if (preserveSelection) {
        // Keep only selected dish IDs that still exist after reload
        final existingIds = _dishes
            .map((d) => (d['id'] ?? '').toString())
            .where((id) => id.isNotEmpty)
            .toSet();

        _selected
          ..clear()
          ..addAll(prevSelected.where(existingIds.contains));

        // Keep select mode ON only if selection still has items
        _selectMode = _selected.isNotEmpty;
      } else {
        // Default behavior (like before)
        _selected.clear();
        _selectMode = false;
      }
    } catch (e) {
      _error = 'Failed to load dishes: $e';
    } finally {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  } // ======================================================
  // PACKAGING BOXES (NEW)
  // ======================================================

  Future<void> _loadPackagingBoxes() async {
    try {
      final rows = await _sb
          .from('packaging_boxes')
          .select('id, name, notes')
          .order('name');

      _packagingBoxes = List<Map<String, dynamic>>.from(rows as List);

      _packagingBoxNameById
        ..clear()
        ..addEntries(
          _packagingBoxes
              .map((b) {
                final id = (b['id'] ?? '').toString();
                final name = (b['name'] ?? '').toString();
                return MapEntry(id, name);
              })
              .where((e) => e.key.isNotEmpty),
        );

      if (mounted) setState(() {});
    } catch (e) {
      debugPrint('Failed to load packaging boxes: $e');
      // (Optional) _toast('Failed to load packaging boxes: $e');
    }
  }

  Future<void> _loadDishPackagingAssignments() async {
    try {
      final ids = _dishes
          .map((d) => (d['id'] ?? '').toString())
          .where((id) => id.isNotEmpty)
          .toList();

      _dishPackagingBoxId.clear();
      if (ids.isEmpty) return;

      const chunkSize = 500;
      for (int i = 0; i < ids.length; i += chunkSize) {
        final end = (i + chunkSize < ids.length) ? (i + chunkSize) : ids.length;
        final chunk = ids.sublist(i, end);

        final rows = await _sb
            .from('dishes')
            .select('id, packaging_box_id')
            .in_('id', chunk);

        for (final r in List<Map<String, dynamic>>.from(rows as List)) {
          final dishId = (r['id'] ?? '').toString();
          final boxId = r['packaging_box_id']?.toString();
          if (dishId.isEmpty) continue;

          _dishPackagingBoxId[dishId] = (boxId == null || boxId.isEmpty)
              ? null
              : boxId;
        }
      }

      if (mounted) setState(() {});
    } catch (e) {
      debugPrint('Failed to load dish packaging assignments: $e');
    }
  }

  String _packagingLabelForDish(String dishId) {
    final boxId = _dishPackagingBoxId[dishId];
    if (boxId == null || boxId.isEmpty) return 'Packaging: none';

    final name = _packagingBoxNameById[boxId];
    if (name != null && name.trim().isNotEmpty) return 'Box: $name';

    return 'Box selected';
  }

  Future<Map<String, dynamic>?> _createPackagingBoxDialog({
    String? initialName,
  }) async {
    final nameCtrl = TextEditingController(text: initialName ?? '');
    final notesCtrl = TextEditingController();

    final created = await showDialog<Map<String, dynamic>?>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add packaging box'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Box name',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: notesCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Notes (optional)',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              final name = nameCtrl.text.trim();
              final notes = notesCtrl.text.trim();

              if (name.isEmpty) {
                _toast('Enter a box name');
                return;
              }

              try {
                final inserted = await _sb
                    .from('packaging_boxes')
                    .insert({
                      'name': name,
                      'notes': notes.isEmpty ? null : notes,
                    })
                    .select('id, name, notes')
                    .single();

                Navigator.pop(ctx, Map<String, dynamic>.from(inserted));
              } catch (e) {
                _toast('Failed to create box: $e');
              }
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );

    nameCtrl.dispose();
    notesCtrl.dispose();

    return created;
  }

  Future<Map<String, dynamic>?> _pickPackagingBoxDialog() async {
    if (_packagingBoxes.isEmpty) {
      await _loadPackagingBoxes();
    }

    final searchCtrl = TextEditingController();
    List<Map<String, dynamic>> filtered = List<Map<String, dynamic>>.from(
      _packagingBoxes,
    );

    void applyFilter() {
      final q = searchCtrl.text.trim().toLowerCase();
      filtered = _packagingBoxes.where((b) {
        final name = (b['name'] ?? '').toString().toLowerCase();
        return q.isEmpty || name.contains(q);
      }).toList();
    }

    final picked = await showDialog<Map<String, dynamic>?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setStateSB) => AlertDialog(
          title: const Text('Select packaging box'),
          content: SizedBox(
            width: 520,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: searchCtrl,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Search boxes…',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (_) => setStateSB(() => applyFilter()),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 360,
                  child: ListView(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.clear),
                        title: const Text('No packaging (clear)'),
                        onTap: () =>
                            Navigator.pop(ctx, <String, dynamic>{'id': null}),
                      ),
                      const Divider(),
                      for (final b in filtered)
                        ListTile(
                          leading: const Icon(Icons.inventory_2_outlined),
                          title: Text((b['name'] ?? '').toString()),
                          subtitle:
                              ((b['notes'] ?? '').toString().trim().isEmpty)
                              ? null
                              : Text(
                                  (b['notes'] ?? '').toString(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                          onTap: () => Navigator.pop(ctx, b),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('Add new'),
              onPressed: () async {
                final created = await _createPackagingBoxDialog(
                  initialName: searchCtrl.text.trim(),
                );
                if (created == null) return;

                await _loadPackagingBoxes();
                Navigator.pop(ctx, created);
              },
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, null),
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    );

    searchCtrl.dispose();
    return picked;
  }

  Future<void> _setPackagingForDish(
    String dishId,
    String? packagingBoxId,
  ) async {
    try {
      await _sb
          .from('dishes')
          .update({'packaging_box_id': packagingBoxId})
          .eq('id', dishId);

      setState(() {
        _dishPackagingBoxId[dishId] = packagingBoxId;
      });

      _toast('Saved — ${_packagingLabelForDish(dishId)}');
    } catch (e) {
      _toast('Failed to save packaging: $e');
    }
  }

  Future<void> _assignPackagingBoxToSelected() async {
    if (_selected.isEmpty) return;

    final picked = await _pickPackagingBoxDialog();
    if (picked == null) return;

    final pickedId = picked['id']?.toString();
    final boxId = (pickedId == null || pickedId.trim().isEmpty)
        ? null
        : pickedId.trim();

    try {
      await _sb
          .from('dishes')
          .update({'packaging_box_id': boxId})
          .in_('id', _selected.toList());

      setState(() {
        for (final dishId in _selected) {
          _dishPackagingBoxId[dishId] = boxId;
        }
      });

      _toast(
        boxId == null
            ? 'Cleared packaging box for ${_selected.length} dishes'
            : 'Assigned box to ${_selected.length} dishes',
      );
    } catch (e) {
      _toast('Bulk update failed: $e');
    }
  }

  Widget _buildPackagingChip(String dishId) {
    final boxId = _dishPackagingBoxId[dishId];
    final label = _packagingLabelForDish(dishId);

    return InputChip(
      avatar: const Icon(Icons.inventory_2_outlined, size: 18),
      label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      visualDensity: VisualDensity.compact,
      onPressed: widget.clientLock
          ? null
          : () async {
              final picked = await _pickPackagingBoxDialog();
              if (picked == null) return;

              final pickedId = picked['id']?.toString();
              final newId = (pickedId == null || pickedId.trim().isEmpty)
                  ? null
                  : pickedId.trim();

              await _setPackagingForDish(dishId, newId);
            },
      onDeleted: (widget.clientLock || boxId == null || boxId.isEmpty)
          ? null
          : () async {
              await _setPackagingForDish(dishId, null);
            },
      deleteIcon: const Icon(Icons.close, size: 18),
    );
  }

  // ======================================================
  // LOAD EXISTING RATINGS FOR SELECTED CLIENT (MENU CONTEXT)
  // ======================================================
  Future<void> _loadClientDishRatings(String clientId) async {
    try {
      final rows = await _sb
          .from('meal_ratings')
          .select('dish_id, rating, context')
          .eq('client_id', clientId)
          .eq('context', 'menu');

      final list = List<Map<String, dynamic>>.from(rows as List);

      // Reset local map and repopulate
      _clientDishRatings.clear();
      for (final r in list) {
        final dishId = (r['dish_id'] ?? '').toString();
        final rating = (r['rating'] ?? '').toString();
        if (dishId.isEmpty || rating.isEmpty) continue;

        // ✅ NEW: Neutral is now “no rating”
        if (rating == 'neutral') continue;

        final key = _ratingKey(clientId, dishId);
        _clientDishRatings[key] = rating;
      }

      if (mounted) setState(() {});
    } catch (e) {
      _toast('Failed to load ratings: $e');
    }
  }

  // ======================================================
  // LOAD NOTES FOR SELECTED CLIENT (MENU CONTEXT)
  // ======================================================
  Future<void> _loadClientDishNotes(String clientId) async {
    try {
      final rows = await _sb
          .from('dish_notes')
          .select('dish_id, note, context')
          .eq('client_id', clientId)
          .eq('context', 'menu');

      _clientDishNotes.clear();

      for (final r in List<Map<String, dynamic>>.from(rows as List)) {
        final dishId = (r['dish_id'] ?? '').toString();
        final note = (r['note'] ?? '').toString();
        if (dishId.isEmpty || note.trim().isEmpty) continue;

        _clientDishNotes[_ratingKey(clientId, dishId)] = note.trim();
      }

      if (mounted) setState(() {});
    } catch (e) {
      _toast('Failed to load notes: $e');
    }
  }

  Future<void> _openDishNoteDialog({
    required String clientId,
    required String dishId,
    required String dishName,
  }) async {
    final key = _ratingKey(clientId, dishId);
    final existing = _clientDishNotes[key] ?? '';

    final ctrl = TextEditingController(text: existing);

    final result = await showDialog<String?>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Note for $dishName'),
        content: TextField(
          controller: ctrl,
          maxLines: 5,
          decoration: const InputDecoration(
            hintText:
                'Type feedback (e.g., less spicy, more sauce, too oily...)',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, ''), // clear note
            child: const Text('Clear note'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    ctrl.dispose();

    if (result == null) return;

    final newNote = result.trim();
    setState(() {
      if (newNote.isEmpty) {
        _clientDishNotes.remove(key);
      } else {
        _clientDishNotes[key] = newNote;
      }
    });

    await _saveClientDishNote(
      clientId: clientId,
      dishId: dishId,
      note: newNote.isEmpty ? null : newNote,
    );

    _toast(newNote.isEmpty ? 'Note cleared' : 'Note saved');
  }

  // ======================================================
  // SAVE NOTE TO Supabase
  // ======================================================
  Future<void> _saveClientDishNote({
    required String clientId,
    required String dishId,
    required String? note, // null/empty => delete
  }) async {
    try {
      final trimmed = (note ?? '').trim();

      if (trimmed.isEmpty) {
        await _sb.from('dish_notes').delete().match({
          'client_id': clientId,
          'dish_id': dishId,
          'context': 'menu',
        });
      } else {
        await _sb.from('dish_notes').upsert({
          'client_id': clientId,
          'dish_id': dishId,
          'context': 'menu',
          'note': trimmed,
          'updated_at': DateTime.now().toIso8601String(),
        }, onConflict: 'client_id,dish_id,context');
      }
    } catch (e) {
      _toast('Failed to save note: $e');
    }
  }

  // ======================================================
  // FILTERS + SEARCH
  // ======================================================
  void _applyFilters() => setState(() {});

  int _filtersAppliedCount() {
    int n = 0;
    if ((_filterChef ?? '').isNotEmpty) n++;
    if (_activeMealTab != 'all')
      n++; // meal tab selection    if ((_filterCuisine ?? '').isNotEmpty) n++;
    if (_filterIngredients.isNotEmpty) n++; // include
    if ((_filterCuisineExclude ?? '').isNotEmpty) n++;
    if (_filterIngredientsExclude.isNotEmpty) n++; // exclude
    if (_searchQuery.isNotEmpty) n++;
    if (_hasAnyMacroFilter) n++;
    return n;
  }

  List<Map<String, dynamic>> get _filteredDishes {
    final q = _searchQuery.toLowerCase();
    final chef = (_filterChef ?? '').toLowerCase();
    final meal = (_filterMeal ?? '').toLowerCase();
    final cuisine = (_filterCuisine ?? '').toLowerCase();
    final cuisineNo = (_filterCuisineExclude ?? '').toLowerCase();
    final tabMeal = _activeMealTab.toLowerCase();
    final neededIngredients = _filterIngredients
        .map((e) => e.toLowerCase())
        .toList();

    final excludedIngredients = _filterIngredientsExclude
        .map((e) => e.toLowerCase())
        .toList();

    // 1) Apply all filters first
    final list = _dishes.where((d) {
      final name = (d['name'] ?? '').toString().toLowerCase();

      final chefNames = ((d['chef_names'] as List?) ?? [])
          .map((e) => (e ?? '').toString().toLowerCase())
          .where((e) => e.isNotEmpty)
          .toList();

      final meals = ((d['meal_types'] as List?) ?? [])
          .map((e) => (e ?? '').toString().toLowerCase())
          .where((e) => e.isNotEmpty)
          .toList();

      final cuisines = ((d['cuisine_tags'] as List?) ?? [])
          .map((e) => (e ?? '').toString().toLowerCase())
          .where((e) => e.isNotEmpty)
          .toList();

      final ingredients = ((d['ingredients'] as List?) ?? [])
          .map((e) => (e ?? '').toString().toLowerCase())
          .where((e) => e.isNotEmpty)
          .toList();

      // ---------- existing filters ----------
      final matchesSearch =
          q.isEmpty ||
          name.contains(q) ||
          chefNames.any((c) => c.contains(q)) ||
          ingredients.any((ing) => ing.contains(q));

      final matchesChef = chef.isEmpty || chefNames.any((c) => c == chef);
      final matchesMealTab = tabMeal == 'all' || meals.any((m) => m == tabMeal);

      // (Optional: keep the old _filterMeal logic if you ever re-enable it)
      final matchesMealFilter = meal.isEmpty || meals.any((m) => m == meal);

      final matchesMeal = matchesMealTab && matchesMealFilter;
      final matchesCuisine =
          cuisine.isEmpty || cuisines.any((c) => c == cuisine);
      // EXCLUDE: dish must NOT have this cuisine tag
      final matchesCuisineExclude =
          cuisineNo.isEmpty || !cuisines.any((c) => c == cuisineNo);

      // include: dish must CONTAIN all selected ingredients
      final matchesIngredientsInclude =
          neededIngredients.isEmpty ||
          neededIngredients.every(
            (sel) => ingredients.any((ing) => ing == sel),
          );

      // exclude: dish must NOT contain any of these ingredients
      final matchesIngredientsExclude =
          excludedIngredients.isEmpty ||
          excludedIngredients.every(
            (sel) => !ingredients.any((ing) => ing == sel),
          );

      final matchesIngredients =
          matchesIngredientsInclude && matchesIngredientsExclude;

      // ⭐ Rating filter (only in client mode with a selected client)
      bool matchesRating = true;
      if (_clientMode && _selectedClientId != null && _ratingFilter != null) {
        final dishId = (d['id'] ?? '').toString();
        final key = _ratingKey(_selectedClientId!, dishId);
        final rating = _clientDishRatings[key]; // may be null

        if (_ratingFilter == 'unrated') {
          matchesRating = rating == null;
        } else {
          matchesRating = rating == _ratingFilter;
        }
      }

      // ---------- NEW: macro range filters ----------
      // Adjust the keys here if your column names differ
      final cal = _num(
        d['calories'] ?? d['cal_per_serv'] ?? d['cal_per_serving'],
      );
      final prot = _num(
        d['protein_g'] ?? d['protein_per_serv'] ?? d['protein_per_serving'],
      );
      final carbs = _num(
        d['carbs_g'] ?? d['carbs_per_serv'] ?? d['carbs_per_serving'],
      );
      final fat = _num(d['fat_g'] ?? d['fat_per_serv'] ?? d['fat_per_serving']);

      final matchesMacros =
          _within(_minCal, _maxCal, cal) &&
          _within(_minProtein, _maxProtein, prot) &&
          _within(_minCarbs, _maxCarbs, carbs) &&
          _within(_minFat, _maxFat, fat);

      // Everything combined
      return matchesSearch &&
          matchesChef &&
          matchesMeal &&
          matchesCuisine &&
          matchesCuisineExclude &&
          matchesIngredients &&
          matchesRating &&
          matchesMacros;
    }).toList();

    // 2) Sort filtered list according to _sortMode
    list.sort((a, b) {
      switch (_sortMode) {
        case DishSortMode.nameAsc:
          final an = (a['name'] ?? '').toString().toLowerCase();
          final bn = (b['name'] ?? '').toString().toLowerCase();
          return an.compareTo(bn);

        case DishSortMode.lastUsedDesc:
          final da = _lastUsedDate(a);
          final db = _lastUsedDate(b);
          return db.compareTo(da); // newest first
      }
    });

    return list;
  }

  // Parse "last used" date from a dish map.
  // TODO: replace `'last_used_date'` with your actual key or logic.
  // Last-used helper: use the in-memory _dishLastDates map
  DateTime _lastUsedDate(Map<String, dynamic> d) {
    final DateTime fallback = DateTime.fromMillisecondsSinceEpoch(0);

    // Each dish row has an id; we use that to look up dates
    final id = (d['id'] ?? '').toString();
    if (id.isEmpty) return fallback;

    final dates = _dishLastDates[id];
    if (dates == null || dates.isEmpty) return fallback;

    // In _loadDishes we read diet_chart ordered by plan_date DESC
    // and push dates while list.length < 2, so index 0 is newest.
    return dates.first;
  }
  // ========= MACRO RANGE FILTERS =========

  // Calories
  double? _minCal;
  double? _maxCal;

  // Protein (g)
  double? _minProtein;
  double? _maxProtein;

  // Carbs (g)
  double? _minCarbs;
  double? _maxCarbs;

  // Fat (g)
  double? _minFat;
  double? _maxFat;

  // Small helpers
  double _num(dynamic v) {
    if (v == null) return 0;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? 0;
  }

  double? _parseDoubleOrNull(String text) {
    final t = text.trim();
    if (t.isEmpty) return null;
    return double.tryParse(t);
  }

  bool _within(double? min, double? max, double value) {
    if (min != null && value < min) return false;
    if (max != null && value > max) return false;
    return true;
  }

  bool get _hasAnyMacroFilter =>
      _minCal != null ||
      _maxCal != null ||
      _minProtein != null ||
      _maxProtein != null ||
      _minCarbs != null ||
      _maxCarbs != null ||
      _minFat != null ||
      _maxFat != null;

  // ======================================================
  // DELETE DISH (single dish)
  // ======================================================
  Future<void> _deleteDish(String dishId, String dishName) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete dish?'),
        content: Text(
          'This will permanently delete "$dishName" and its recipe '
          'from the database. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (ok != true) return;

    try {
      // Remove from local "today's menu" state if present
      DayMenuState.dishIds.remove(dishId);

      // Delete related rows first (avoids FK errors)
      await _sb.from('dishes_recipe').delete().eq('dish_id', dishId);
      await _sb.from('dish_chefs').delete().eq('dish_id', dishId);
      await _sb.from('meal_ratings').delete().eq('dish_id', dishId);
      await _sb.from('dish_notes').delete().eq('dish_id', dishId);

      await _sb.from('recipe_steps').delete().eq('dish_id', dishId);

      // Finally delete the dish itself
      await _sb.from('dishes_new').delete().eq('id', dishId);
      _toast('Deleted "$dishName"');
      await _loadDishes();
    } catch (e) {
      _toast('Failed to delete dish: $e');
    }
  }
  // ======================================================
  // PDF Export: Dish Directory
  // ======================================================

  Future<void> _exportDishDirectoryPdf() async {
    try {
      final filtered = _filteredDishes;

      // Export selected dishes if in select mode and user selected something,
      // otherwise export the filtered list.
      final exportList = (_selectMode && _selected.isNotEmpty)
          ? filtered
                .where((d) => _selected.contains(d['id']?.toString() ?? ''))
                .toList()
          : filtered;

      if (exportList.isEmpty) {
        _toast('No dishes to export (empty filter/selection).');
        return;
      }

      // Build a human-readable filter summary for the PDF header
      final filters = <String>[];
      if (_searchQuery.trim().isNotEmpty)
        filters.add('Search: "${_searchQuery.trim()}"');
      if (_filterChef != null && _filterChef!.trim().isNotEmpty)
        filters.add('Chef: ${_filterChef!}');
      if (_filterMeal != null && _filterMeal!.trim().isNotEmpty)
        filters.add('Meal: ${_filterMeal!}');
      if (_filterCuisine != null && _filterCuisine!.trim().isNotEmpty)
        filters.add('Cuisine: ${_filterCuisine!}');
      if (_filterIngredients.isNotEmpty)
        filters.add('Has: ${_filterIngredients.join(", ")}');
      if (_filterIngredientsExclude.isNotEmpty)
        filters.add('No: ${_filterIngredientsExclude.join(", ")}');

      final filterSummary = filters.isEmpty
          ? 'No filters'
          : filters.join(' • ');

      // Helper to safely join a dynamic List into a string
      String _joinList(dynamic value, {int? maxItems}) {
        if (value is! List) return '';
        final items = value
            .where((e) => e != null && e.toString().trim().isNotEmpty)
            .map((e) => e.toString().trim())
            .toList();

        if (items.isEmpty) return '';
        if (maxItems != null && items.length > maxItems) {
          final head = items.take(maxItems).join(', ');
          final more = items.length - maxItems;
          return '$head, … (+$more)';
        }
        return items.join(', ');
      }

      final now = DateTime.now();
      final ts =
          '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}';
      final fileName = 'dish_directory_$ts.pdf';

      final pdf = pw.Document();

      // Build table rows
      final data = <List<String>>[];
      for (var i = 0; i < exportList.length; i++) {
        final d = exportList[i];

        final name = (d['name'] ?? '').toString();

        // v_dishes_for_app typically provides chef_names, meal_types, cuisine_tags, ingredients
        final chefs = _joinList(d['chef_names']);
        final meals = _joinList(d['meal_types']);
        final cuisines = _joinList(d['cuisine_tags']);

        // Ingredients can be long; keep it compact to fit more rows.
        // Increase maxItems if you want more ingredients per row in the PDF.
        final ingredients = _joinList(d['ingredients'], maxItems: 12);

        data.add([
          '${i + 1}',
          name,
          chefs,
          meals,
          cuisines,
          ingredients,
          '', // Notes column for manual edits by your team
        ]);
      }

      pdf.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4.landscape,
          margin: const pw.EdgeInsets.all(18),
          footer: (ctx) => pw.Align(
            alignment: pw.Alignment.centerRight,
            child: pw.Text(
              'Page ${ctx.pageNumber} / ${ctx.pagesCount}',
              style: pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
            ),
          ),
          build: (pw.Context ctx) => [
            pw.Text(
              'Nutricore — Dish Directory',
              style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 4),
            pw.Text(
              'Total dishes: ${exportList.length} • Exported: $now',
              style: pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
            ),
            pw.SizedBox(height: 2),
            pw.Text(
              filterSummary,
              style: pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
            ),
            pw.SizedBox(height: 10),

            pw.Table.fromTextArray(
              context: ctx,
              headers: const [
                '#',
                'Dish',
                'Chef(s)',
                'Meal Types',
                'Cuisine Tags',
                'Ingredients',
                'Notes',
              ],
              data: data,
              headerStyle: pw.TextStyle(
                fontSize: 9,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.black,
              ),
              cellStyle: const pw.TextStyle(fontSize: 8),
              headerDecoration: const pw.BoxDecoration(
                color: PdfColors.grey300,
              ),
              cellPadding: const pw.EdgeInsets.symmetric(
                horizontal: 3,
                vertical: 2,
              ),
              border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
              columnWidths: const {
                0: pw.FixedColumnWidth(18), // #
                1: pw.FlexColumnWidth(2.2), // Dish
                2: pw.FlexColumnWidth(1.3), // Chef(s)
                3: pw.FlexColumnWidth(1.0), // Meal Types
                4: pw.FlexColumnWidth(1.0), // Cuisine
                5: pw.FlexColumnWidth(2.8), // Ingredients
                6: pw.FlexColumnWidth(1.2), // Notes
              },
            ),
          ],
        ),
      );

      final bytes = await pdf.save();
      _downloadPdfWeb(bytes, fileName, openInNewTab: true);

      _toast('Exported PDF (${exportList.length} dishes)');
    } catch (e) {
      _toast('PDF export failed: $e');
    }
  }

  void _downloadPdfWeb(
    Uint8List bytes,
    String filename, {
    bool openInNewTab = false,
  }) {
    final blob = html.Blob([bytes], 'application/pdf');
    final url = html.Url.createObjectUrlFromBlob(blob);

    // Preview (optional)
    if (openInNewTab) {
      html.window.open(url, '_blank');
    }

    // Download
    final anchor = html.AnchorElement(href: url)
      ..setAttribute('download', filename)
      ..click();

    // Revoke after a short delay so the preview tab has time to load the blob URL.
    Timer(const Duration(seconds: 8), () {
      html.Url.revokeObjectUrl(url);
    });
  }

  Future<void> _openMacroFilterDialog() async {
    // controllers pre‑filled with current values (if any)
    final calMinCtrl = TextEditingController(
      text: _minCal?.toStringAsFixed(0) ?? '',
    );
    final calMaxCtrl = TextEditingController(
      text: _maxCal?.toStringAsFixed(0) ?? '',
    );

    final pMinCtrl = TextEditingController(
      text: _minProtein?.toStringAsFixed(0) ?? '',
    );
    final pMaxCtrl = TextEditingController(
      text: _maxProtein?.toStringAsFixed(0) ?? '',
    );

    final cMinCtrl = TextEditingController(
      text: _minCarbs?.toStringAsFixed(0) ?? '',
    );
    final cMaxCtrl = TextEditingController(
      text: _maxCarbs?.toStringAsFixed(0) ?? '',
    );

    final fMinCtrl = TextEditingController(
      text: _minFat?.toStringAsFixed(0) ?? '',
    );
    final fMaxCtrl = TextEditingController(
      text: _maxFat?.toStringAsFixed(0) ?? '',
    );

    await showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: const Text('Macro filters'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Leave a field empty for “any”.\n'
                  'Example: min 400, max 600 = 400–600 kcal.',
                  style: TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 12),

                // Calories
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Calories (kcal / serving)',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: calMinCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Min',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: calMaxCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Max',
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Protein
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Protein (g / serving)',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: pMinCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Min',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: pMaxCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Max',
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Carbs
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Carbs (g / serving)',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: cMinCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Min',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: cMaxCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Max',
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Fat
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Fat (g / serving)',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: fMinCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Min',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: fMaxCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Max',
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () {
                // Clear only macro filters
                setState(() {
                  _minCal = _maxCal = null;
                  _minProtein = _maxProtein = null;
                  _minCarbs = _maxCarbs = null;
                  _minFat = _maxFat = null;
                });
                Navigator.pop(ctx);
              },
              child: const Text('Clear macros'),
            ),
            ElevatedButton(
              onPressed: () {
                setState(() {
                  _minCal = _parseDoubleOrNull(calMinCtrl.text);
                  _maxCal = _parseDoubleOrNull(calMaxCtrl.text);

                  _minProtein = _parseDoubleOrNull(pMinCtrl.text);
                  _maxProtein = _parseDoubleOrNull(pMaxCtrl.text);

                  _minCarbs = _parseDoubleOrNull(cMinCtrl.text);
                  _maxCarbs = _parseDoubleOrNull(cMaxCtrl.text);

                  _minFat = _parseDoubleOrNull(fMinCtrl.text);
                  _maxFat = _parseDoubleOrNull(fMaxCtrl.text);
                });
                Navigator.pop(ctx);
              },
              child: const Text('Apply'),
            ),
          ],
        );
      },
    );
  }

  // ======================================================
  // SELECTION HELPERS
  // ======================================================
  void _toggleSelectMode([bool? on]) {
    setState(() {
      _selectMode = on ?? !_selectMode;
      if (!_selectMode) _selected.clear();
    });
  }

  void _toggleSelected(String id) {
    setState(() {
      if (_selected.contains(id)) {
        _selected.remove(id);
      } else {
        _selected.add(id);
      }
      if (_selected.isEmpty) _selectMode = false;
    });
  }

  Future<void> _removeChefFromDish(String dishId, String chefName) async {
    // Ask for confirmation
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove chef?'),
        content: Text('Remove "$chefName" from this dish?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    try {
      // 1️⃣ Find chef id by name
      final rows = await _sb
          .from('chefs')
          .select('id')
          .eq('name', chefName)
          .limit(1);

      final list = List<Map<String, dynamic>>.from(rows as List);
      if (list.isEmpty) {
        _toast('Chef "$chefName" not found');
        return;
      }

      final chefId = (list.first['id'] ?? '').toString();
      if (chefId.isEmpty) {
        _toast('Chef id missing');
        return;
      }

      // 2️⃣ Delete the link from dish_chefs
      await _sb
          .from('dish_chefs')
          .delete()
          .eq('dish_id', dishId)
          .eq('chef_id', chefId);

      _toast('Removed "$chefName" from dish');
      await _loadDishes(); // refresh UI
    } catch (e) {
      _toast('Failed to remove chef: $e');
    }
  }

  // ======================================================
  // NAV + TOAST
  // ======================================================
  Future<void> _openAddDish({String? id}) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => AddDishPage(dishId: id)));
    await _loadDishes();
  }

  Future<void> _openRecipeBuilder(String dishId) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => RecipeBuilderPage(initialDishId: dishId),
      ),
    );
    await _loadDishes();
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _pickClientForDishRating() async {
    if (_clients.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('No clients loaded')));
      return;
    }

    final searchCtrl = TextEditingController();
    List<Map<String, dynamic>> filtered = List.from(_clients);

    void applyFilter() {
      final q = searchCtrl.text.trim().toLowerCase();
      filtered = _clients.where((c) {
        final name = (c['full_name'] ?? '').toString().toLowerCase();
        return name.contains(q);
      }).toList();
    }

    await showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setStateSB) {
            return AlertDialog(
              title: const Text('Select client'),
              content: SizedBox(
                width: 400,
                height: 400,
                child: Column(
                  children: [
                    // 🔍 search bar
                    TextField(
                      controller: searchCtrl,
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Search clients...',
                      ),
                      onChanged: (_) {
                        setStateSB(applyFilter);
                      },
                    ),
                    const SizedBox(height: 8),
                    // 👥 filtered client list
                    Expanded(
                      child: ListView.builder(
                        itemCount: filtered.length,
                        itemBuilder: (_, i) {
                          final c = filtered[i];
                          final id = (c['id'] ?? '').toString();
                          final name = (c['full_name'] ?? 'Unnamed').toString();

                          return ListTile(
                            title: Text(name),
                            onTap: () async {
                              Navigator.pop(ctx); // close dialog

                              // ⬇️ SAME LOGIC as your old dropdown onChanged
                              setState(() {
                                _selectedClientId = id;
                                _clientDishRatings
                                    .clear(); // reset before loading
                                _ratingFilter = null;
                              });

                              await _loadClientDishRatings(id);
                              await _loadClientDishNotes(id);
                            },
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
  // GROUPING: cuisine -> dishes
  // ======================================================
  Map<String, List<Map<String, dynamic>>> _groupByCuisine(
    List<Map<String, dynamic>> dishes,
  ) {
    final map = <String, List<Map<String, dynamic>>>{};

    for (final d in dishes) {
      final cuisines = ((d['cuisine_tags'] as List?) ?? [])
          .map((e) => (e ?? '').toString().trim())
          .where((e) => e.isNotEmpty)
          .toList();

      final key = cuisines.isNotEmpty ? cuisines.first : 'Other';
      map.putIfAbsent(key, () => []).add(d);
    }

    final keys = map.keys.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

    return {for (final k in keys) k: map[k]!};
  }

  Widget _buildMealTabsBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      alignment: Alignment.centerLeft,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final t in _mealTabs)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(_mealTabLabel(t)),
                  selected: _activeMealTab == t,
                  onSelected: (_) {
                    setState(() => _activeMealTab = t);
                    _applyFilters();
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  // ======================================================
  // BUILD
  // ======================================================
  @override
  Widget build(BuildContext context) {
    final showToolbar =
        !widget.clientLock && _selectMode && _selected.isNotEmpty;
    final filtered = _filteredDishes;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _selectMode
              ? 'Selected: ${_selected.length}'
              : 'Dishes (${filtered.length}/${_dishes.length})',
        ),
        actions: [
          if (!_selectMode)
            if (!widget.clientLock && !_selectMode)
              IconButton(
                tooltip: 'Select multiple',
                icon: const Icon(Icons.checklist),
                onPressed: () => _toggleSelectMode(true),
              ),
          if (!widget.clientLock && _selectMode)
            IconButton(
              tooltip: 'Cancel selection',
              icon: const Icon(Icons.close),
              onPressed: () => _toggleSelectMode(false),
            ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Reload data',
            onPressed: _loadDishes,
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Reload data',
            onPressed: _loadDishes,
          ),
          if (!widget.clientLock)
            IconButton(
              tooltip: "Production Summary (Today's Menu)",
              icon: const Icon(Icons.construction),
              onPressed: () async {
                if (DayMenuState.dishIds.isEmpty) {
                  _toast("Today's menu is empty — add dishes first.");
                  return;
                }

                await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => ProductionSummaryPage(
                      dishIds: DayMenuState.dishIds.toList(),
                    ),
                  ),
                );
              },
            ),
          IconButton(
            tooltip: 'Export Dish List (PDF)',
            icon: const Icon(Icons.picture_as_pdf),
            onPressed: _exportDishDirectoryPdf,
          ),
          PopupMenuButton<DishSortMode>(
            tooltip: 'Sort',
            icon: const Icon(Icons.sort),
            onSelected: (mode) {
              setState(() => _sortMode = mode);
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: DishSortMode.nameAsc,
                child: Text('Name (A–Z)'),
              ),
              PopupMenuItem(
                value: DishSortMode.lastUsedDesc,
                child: Text('Last used (newest)'),
              ),
            ],
          ),
        ],
      ),

      floatingActionButton: !_selectMode
          ? FloatingActionButton.extended(
              onPressed: () => _openAddDish(),
              icon: const Icon(Icons.add),
              label: const Text('Add Dish'),
            )
          : null,

      body: Stack(
        children: [
          Column(
            children: [
              // ⭐ CLIENT MODE BAR
              _buildClientModeBar(),
              _buildMealTabsBar(), // ✅ NEW
              // existing filter bar
              _buildFilterBar(),

              // dish list
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _error != null
                    ? Center(child: Text(_error!))
                    : filtered.isEmpty
                    ? const Center(child: Text('No dishes found.'))
                    : RefreshIndicator(
                        onRefresh: _loadDishes,
                        child: Builder(
                          builder: (context) {
                            final grouped = _groupByCuisine(filtered);
                            final cuisineKeys = grouped.keys.toList(
                              growable: false,
                            );

                            return ListView.builder(
                              padding: EdgeInsets.fromLTRB(
                                12,
                                8,
                                12,
                                showToolbar ? 88 : 96,
                              ),
                              itemCount: cuisineKeys.length,
                              itemBuilder: (_, idx) {
                                final cuisine = cuisineKeys[idx];
                                final dishes = grouped[cuisine] ?? [];

                                final title = _activeMealTab == 'all'
                                    ? _titleCase(cuisine)
                                    : '${_titleCase(cuisine)} ${_mealTabLabel(_activeMealTab)}';

                                final subtitle =
                                    '${dishes.length} dish${dishes.length == 1 ? '' : 'es'}';

                                final cardHeight =
                                    (_clientMode && _selectedClientId != null)
                                    ? 410.0
                                    : 330.0;
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 20),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        title,
                                        style: const TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        subtitle,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: Colors.black54,
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      SizedBox(
                                        height: cardHeight,
                                        child: ListView.separated(
                                          scrollDirection: Axis.horizontal,
                                          itemCount: dishes.length,
                                          separatorBuilder: (_, __) =>
                                              const SizedBox(width: 12),
                                          itemBuilder: (_, i) =>
                                              _buildDishMiniCard(dishes[i]),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            );
                          },
                        ),
                      ),
              ),
            ],
          ),

          if (showToolbar) _buildBulkToolbar(),
        ],
      ),
    );
  }

  // ======================================================
  // CLIENT RATING ROW (4 ratings + note button)
  // ======================================================
  Widget _buildRatingRowForDish(String dishId, String dishName) {
    final clientId = _selectedClientId;
    if (clientId == null) return const SizedBox.shrink();

    final key = _ratingKey(clientId, dishId);
    final current = _clientDishRatings[key]; // may be null
    final note = _clientDishNotes[key]; // may be null
    final hasNote = (note ?? '').trim().isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Your rating',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: Colors.black87,
          ),
        ),
        const SizedBox(height: 6),

        // ✅ IMPORTANT: runSpacing must be >= 0 (no overlap)
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _ratingChip(
              'Loved',
              'loved',
              Colors.red,
              '❤️',
              dishId,
              dishName,
              current,
            ),
            _ratingChip(
              'Liked',
              'liked',
              Colors.orange,
              '🙂',
              dishId,
              dishName,
              current,
            ),
            _ratingChip(
              'Disliked',
              'disliked',
              Colors.blue,
              '❌',
              dishId,
              dishName,
              current,
            ),
            _ratingChip(
              'Never again',
              'never_again',
              Colors.black87,
              '🚫',
              dishId,
              dishName,
              current,
            ),
          ],
        ),

        const SizedBox(height: 6),

        // 📝 Add / edit note (bottom-right)
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: () => _openDishNoteDialog(
              clientId: clientId,
              dishId: dishId,
              dishName: dishName,
            ),
            icon: Icon(
              hasNote ? Icons.edit_note : Icons.note_add_outlined,
              size: 18,
              color: Colors.deepPurple,
            ),
            label: Text(
              hasNote ? 'Edit note' : 'Add note',
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ),

        // Optional: show a 1–2 line preview if note exists
        if (hasNote)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Note: ${note!.trim()}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ),
      ],
    );
  }

  Widget _ratingChip(
    String label,
    String value,
    Color color,
    String emoji,
    String dishId,
    String dishName,
    String?
    currentValue, // 👈 NEW: currently selected value for this dish+client
  ) {
    final clientId = _selectedClientId;
    if (clientId == null) {
      // no client selected yet
      return ActionChip(
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(emoji),
            const SizedBox(width: 4),
            Text(
              label,
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ],
        ),
        onPressed: () {
          _toast('Select a client first');
        },
        backgroundColor: Colors.grey.shade100,
      );
    }

    final key = _ratingKey(clientId, dishId);
    final isSelected = currentValue == value;

    return ActionChip(
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(emoji),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              color: isSelected ? Colors.white : color,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
      onPressed: () async {
        if (clientId == null) {
          _toast('Select a client first');
          return;
        }

        String? newRating;

        setState(() {
          if (isSelected) {
            // Tap again: clear rating
            _clientDishRatings.remove(key);
            newRating = null;
            _toast('Cleared rating for "$dishName"');
          } else {
            // Switch / set new rating
            _clientDishRatings[key] = value;
            newRating = value;
            _toast('Set rating "$label" for "$dishName"');
          }
        });

        // ⭐ Persist to Supabase
        await _saveClientDishRating(
          clientId: clientId,
          dishId: dishId,
          rating: newRating,
        );
      },
      backgroundColor: isSelected
          ? color.withOpacity(0.85)
          : color.withOpacity(0.06),
      shape: StadiumBorder(
        side: BorderSide(
          color: isSelected ? color.withOpacity(0.9) : color.withOpacity(0.4),
        ),
      ),
    );
  }

  // ======================================================
  // CLIENT MODE BAR (toggle + client dropdown)
  // ======================================================
  Widget _buildClientModeBar() {
    if (widget.clientLock && widget.lockedClientId != null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
        child: Row(
          children: const [
            Icon(Icons.lock, size: 18, color: Colors.deepPurple),
            SizedBox(width: 8),
            Text(
              'Client mode (locked)',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          ],
        ),
      );
    }

    // Admin version (your current code)
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      child: Row(
        children: [
          Switch(
            value: _clientMode,
            onChanged: (val) {
              setState(() {
                _clientMode = val;
                if (!val) {
                  _selectedClientId = null;
                  _clientDishRatings.clear();
                  _clientDishNotes.clear();
                  _ratingFilter = null;
                }
              });
            },
          ),
          const SizedBox(width: 4),
          const Text(
            'Client mode',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(width: 12),
          if (_clientMode)
            Expanded(
              child: InkWell(
                onTap: _pickClientForDishRating,
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Select client to rate for',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  child: Text(() {
                    if (_selectedClientId == null)
                      return 'Tap to choose client';
                    final match = _clients.firstWhere(
                      (c) => (c['id'] ?? '').toString() == _selectedClientId,
                      orElse: () => <String, dynamic>{},
                    );
                    if (match.isEmpty) return 'Tap to choose client';
                    return (match['full_name'] ?? 'Unnamed').toString();
                  }(), overflow: TextOverflow.ellipsis),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ======================================================
  // FILTER BAR (search + chips)
  // ======================================================
  Widget _buildFilterBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        border: const Border(bottom: BorderSide(color: Colors.black12)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            decoration: const InputDecoration(
              hintText: 'Search dishes, chefs, or ingredients…',
              prefixIcon: Icon(Icons.search),
              isDense: true,
              filled: true,
              border: OutlineInputBorder(),
            ),
            onChanged: (v) {
              _searchQuery = v.toLowerCase();
              _applyFilters();
            },
          ),
          const SizedBox(height: 6),

          // 🔹 Filter chips row
          Wrap(
            spacing: 8,
            children: [
              _buildFilterChip('Chef', _filterChef, () async {
                final chef = await _pickChef();
                if (chef != null) {
                  setState(() => _filterChef = chef['name']);
                  _applyFilters();
                  _toast('${_filtersAppliedCount()} filter(s) active');
                }
              }),
              _buildFilterChip('Cuisine', _filterCuisine, () async {
                final picked = await _pickCuisineTypes();
                if (picked != null && picked.isNotEmpty) {
                  setState(() => _filterCuisine = picked.first);
                  _applyFilters();
                  _toast('${_filtersAppliedCount()} filter(s) active');
                }
              }),
              _buildFilterChip('Cuisine (no)', _filterCuisineExclude, () async {
                final picked = await _pickCuisineTypes();
                if (picked != null && picked.isNotEmpty) {
                  setState(() => _filterCuisineExclude = picked.first);
                  _applyFilters();
                  _toast('${_filtersAppliedCount()} filter(s) active');
                }
              }),

              // Include ingredients: dishes that HAVE these
              FilterChip(
                label: Text(
                  _filterIngredients.isEmpty
                      ? 'Ingredient (has)'
                      : 'Has: ${_filterIngredients.length} selected',
                  style: TextStyle(
                    color: _filterIngredients.isEmpty
                        ? Colors.black54
                        : Colors.deepPurple,
                  ),
                ),
                selected: _filterIngredients.isNotEmpty,
                selectedColor: Colors.deepPurple.shade50,
                onSelected: (_) async {
                  final sel = await _pickIngredientsMulti(_filterIngredients);
                  if (sel != null) {
                    setState(() {
                      _filterIngredients
                        ..clear()
                        ..addAll(sel);
                    });
                    _applyFilters();
                    _toast('${_filtersAppliedCount()} filter(s) active');
                  }
                },
              ),

              // Exclude ingredients: dishes that do NOT have these
              FilterChip(
                label: Text(
                  _filterIngredientsExclude.isEmpty
                      ? 'Ingredient (no)'
                      : 'No: ${_filterIngredientsExclude.length} selected',
                  style: TextStyle(
                    color: _filterIngredientsExclude.isEmpty
                        ? Colors.black54
                        : Colors.deepPurple,
                  ),
                ),
                selected: _filterIngredientsExclude.isNotEmpty,
                selectedColor: Colors.deepPurple.shade50,
                onSelected: (_) async {
                  final sel = await _pickIngredientsMulti(
                    _filterIngredientsExclude,
                  );
                  if (sel != null) {
                    setState(() {
                      _filterIngredientsExclude
                        ..clear()
                        ..addAll(sel);
                    });
                    _applyFilters();
                    _toast('${_filtersAppliedCount()} filter(s) active');
                  }
                },
              ),

              // 🔹 NEW: MACRO RANGE FILTER CHIP
              FilterChip(
                label: Text(
                  _hasAnyMacroFilter ? 'Macros (on)' : 'Macros',
                  style: TextStyle(
                    color: _hasAnyMacroFilter
                        ? Colors.deepPurple
                        : Colors.black54,
                  ),
                ),
                selected: _hasAnyMacroFilter,
                selectedColor: Colors.deepPurple.shade50,
                onSelected: (_) async {
                  await _openMacroFilterDialog(); // opens the dialog
                  _applyFilters(); // re-run filters after change
                  _toast('${_filtersAppliedCount()} filter(s) active');
                },
              ),

              TextButton.icon(
                icon: const Icon(Icons.clear_all, size: 18),
                label: const Text('Clear Filters'),
                onPressed: () {
                  setState(() {
                    _filterChef = null;
                    _filterMeal = null;
                    _filterCuisine = null;
                    _filterCuisineExclude = null;
                    _filterIngredients.clear();
                    _filterIngredientsExclude.clear();
                    _searchQuery = '';

                    // 🔹 ALSO CLEAR MACRO RANGES
                    _minCal = _maxCal = null;
                    _minProtein = _maxProtein = null;
                    _minCarbs = _maxCarbs = null;
                    _minFat = _maxFat = null;
                    // ✅ NEW: also reset the TOP meal tabs
                    _activeMealTab = 'all';

                    // ✅ Optional but recommended: also reset rating filter chips
                    _ratingFilter = null;
                  });
                  _applyFilters();
                  _toast('All filters cleared');
                },
              ),
            ],
          ),

          const SizedBox(height: 8),

          // ⭐ SELECT ALL / CLEAR toolbar
          if (!widget.clientLock)
            Row(
              children: [
                ElevatedButton.icon(
                  icon: const Icon(Icons.select_all),
                  label: const Text("Select All"),
                  onPressed: () {
                    setState(() {
                      _selectMode = true;
                      _selected.clear();
                      _selected.addAll(
                        _filteredDishes
                            .map((d) => (d['id'] ?? '').toString())
                            .toList(),
                      );
                    });
                  },
                ),
                const SizedBox(width: 8),
                ElevatedButton.icon(
                  icon: const Icon(Icons.clear),
                  label: const Text("Clear"),
                  onPressed: () {
                    setState(() {
                      _selected.clear();
                      if (_selected.isEmpty) _selectMode = false;
                    });
                  },
                ),
              ],
            ),
          // ⭐ RATING FILTERS (only in client mode with a selected client)
          if (_clientMode && _selectedClientId != null) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _ratingFilterChip('All', null, Colors.grey),
                _ratingFilterChip('Unrated', 'unrated', Colors.grey),
                _ratingFilterChip('Loved', 'loved', Colors.red),
                _ratingFilterChip('Liked', 'liked', Colors.orange),
                _ratingFilterChip('Disliked', 'disliked', Colors.blue),
                _ratingFilterChip('Never again', 'never_again', Colors.black87),
              ],
            ),
          ],
        ],
      ),
    );
  }

  // ======================================================
  // NEW MINI CARD (used in horizontal lists)
  // Keeps ALL functionality: select-mode, open recipe builder, profile, today, delete, ratings
  // ======================================================
  Widget _buildDishMiniCard(Map<String, dynamic> d) {
    final id = (d['id'] ?? '').toString();
    final selected = _selected.contains(id);
    final inMenu = DayMenuState.dishIds.contains(id);

    final name = (d['name'] ?? 'Untitled Dish').toString();

    final chefNames = ((d['chef_names'] as List?) ?? [])
        .map((e) => (e ?? '').toString().trim())
        .where((e) => e.isNotEmpty)
        .toList();

    final ingredients = ((d['ingredients'] as List?) ?? [])
        .map((e) => (e ?? '').toString().trim())
        .where((e) => e.isNotEmpty)
        .toList();

    final cal = _num(d['cal_per_serv']);
    final p = _num(d['protein_per_serv']);
    final c = _num(d['carbs_per_serv']);
    final f = _num(d['fat_per_serv']);

    final cost = _num(d['cost_per_serv']);

    // Macro ratio bar (4/4/9 rule)
    final pKcal = p * 4;
    final cKcal = c * 4;
    final fKcal = f * 9;
    final totalKcal = (pKcal + cKcal + fKcal).clamp(1, double.infinity);
    final pPct = (pKcal / totalKcal) * 100;
    final cPct = (cKcal / totalKcal) * 100;
    final fPct = (fKcal / totalKcal) * 100;

    String ingSummary() {
      if (ingredients.isEmpty) return 'No ingredients';
      final head = ingredients.take(3).join(', ');
      return ingredients.length <= 3 ? head : '$head…';
    }

    Widget macroMiniBar() {
      int flexOf(double pct) => pct.round().clamp(1, 100);
      return ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: Row(
          children: [
            Expanded(
              flex: flexOf(pPct),
              child: Container(
                height: 6,
                color: Colors.green.withOpacity(0.85),
              ),
            ),
            Expanded(
              flex: flexOf(cPct),
              child: Container(height: 6, color: Colors.blue.withOpacity(0.85)),
            ),
            Expanded(
              flex: flexOf(fPct),
              child: Container(
                height: 6,
                color: Colors.purple.withOpacity(0.85),
              ),
            ),
          ],
        ),
      );
    }

    // Compact ratings (no title text)
    Widget ratingCompact() {
      final clientId = _selectedClientId;
      if (clientId == null) return const SizedBox.shrink();

      final key = _ratingKey(clientId, id);
      final current = _clientDishRatings[key];

      final note = _clientDishNotes[key] ?? '';
      final hasNote = note.trim().isNotEmpty;

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ✅ no overlap: runSpacing must be >= 0
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _ratingChip(
                'Loved',
                'loved',
                Colors.red,
                '❤️',
                id,
                name,
                current,
              ),
              _ratingChip(
                'Liked',
                'liked',
                Colors.orange,
                '🙂',
                id,
                name,
                current,
              ),
              _ratingChip(
                'Disliked',
                'disliked',
                Colors.blue,
                '❌',
                id,
                name,
                current,
              ),
              _ratingChip(
                'Never again',
                'never_again',
                Colors.black87,
                '🚫',
                id,
                name,
                current,
              ),
            ],
          ),

          const SizedBox(height: 6),

          // 📝 Add/Edit note button
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => _openDishNoteDialog(
                clientId: clientId,
                dishId: id,
                dishName: name,
              ),
              icon: Icon(
                hasNote ? Icons.edit_note : Icons.note_add_outlined,
                size: 18,
                color: Colors.deepPurple,
              ),
              label: Text(
                hasNote ? 'Edit note' : 'Add note',
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ),

          // Optional preview (2 lines)
          if (hasNote)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                'Note: ${note.trim()}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: Colors.black54),
              ),
            ),
        ],
      );
    }

    // Admin action menu (keeps features without cluttering the card)
    Widget adminMenu() {
      if (widget.clientLock) return const SizedBox.shrink();

      return PopupMenuButton<String>(
        tooltip: 'Actions',
        onSelected: (v) async {
          if (v == 'recipe') {
            await _openRecipeBuilder(id);
          } else if (v == 'edit') {
            await _openAddDish(id: id);
          } else if (v == 'profile') {
            await _openDishProfile(id, name);
          } else if (v == 'today') {
            setState(() {
              if (inMenu) {
                DayMenuState.dishIds.remove(id);
              } else {
                DayMenuState.dishIds.add(id);
              }
            });
            _toast(
              inMenu ? "Removed from today's menu" : "Added to today's menu",
            );
          } else if (v == 'delete') {
            await _deleteDish(id, name);
          }
        },
        itemBuilder: (_) => [
          const PopupMenuItem(
            value: 'recipe',
            child: Text('Open Recipe Builder'),
          ),
          const PopupMenuItem(value: 'edit', child: Text('Edit Dish')),
          const PopupMenuItem(value: 'profile', child: Text('Dish Profile')),
          PopupMenuItem(
            value: 'today',
            child: Text(
              inMenu ? "Remove from Today's Menu" : "Add to Today's Menu",
            ),
          ),
          const PopupMenuDivider(),
          const PopupMenuItem(value: 'delete', child: Text('Delete Dish')),
        ],
        child: const Icon(Icons.more_horiz, size: 20),
      );
    }

    return SizedBox(
      width: 300,
      child: Card(
        elevation: 2,
        color: selected ? Colors.deepPurple.shade50 : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onLongPress: widget.clientLock
              ? null
              : () {
                  if (!_selectMode) _toggleSelectMode(true);
                  _toggleSelected(id);
                },
          onTap: () {
            if (widget.clientLock) return;
            if (_selectMode) {
              _toggleSelected(id);
            } else {
              _openRecipeBuilder(id);
            }
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Image placeholder (until you add real images)
              ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(14),
                ),
                child: Container(
                  height: 120,
                  width: double.infinity,
                  color: Colors.grey.shade200,
                  child: Stack(
                    children: [
                      const Center(
                        child: Icon(
                          Icons.image,
                          size: 36,
                          color: Colors.black38,
                        ),
                      ),
                      if (_selectMode)
                        Positioned(
                          top: 6,
                          left: 6,
                          child: Checkbox(
                            value: selected,
                            onChanged: (_) => _toggleSelected(id),
                          ),
                        ),
                      if (!widget.clientLock)
                        Positioned(
                          top: 6,
                          right: 6,
                          child: Material(
                            color: Colors.white.withOpacity(0.85),
                            borderRadius: BorderRadius.circular(18),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              child: adminMenu(),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),

              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),

                    // Chef shown only in admin view
                    if (!_clientMode &&
                        !widget.clientLock &&
                        chefNames.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          'by ${chefNames.first}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.black54,
                          ),
                        ),
                      ),

                    const SizedBox(height: 6),
                    Text(
                      ingSummary(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.black54,
                      ),
                    ),

                    const SizedBox(height: 6),

                    // ✅ NEW: Packaging box chip
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [_buildPackagingChip(id)],
                    ),

                    const SizedBox(height: 8),
                    // kcal + macros
                    Row(
                      children: [
                        const Icon(
                          Icons.local_fire_department,
                          size: 16,
                          color: Colors.orange,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '${cal.toStringAsFixed(0)} kcal',
                          style: const TextStyle(fontSize: 12),
                        ),
                        const Spacer(),
                        Text(
                          'P ${p.toStringAsFixed(0)}g',
                          style: const TextStyle(fontSize: 12),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'C ${c.toStringAsFixed(0)}g',
                          style: const TextStyle(fontSize: 12),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'F ${f.toStringAsFixed(0)}g',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ],
                    ),

                    const SizedBox(height: 8),

                    // price only in admin (not client mode)
                    if (!_clientMode && !widget.clientLock)
                      Text(
                        'Rs ${cost.toStringAsFixed(0)}',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: Colors.green,
                        ),
                      ),

                    const SizedBox(height: 8),

                    // bottom macro bar
                    macroMiniBar(),

                    // ratings (only when client mode + client selected)
                    if (_clientMode && _selectedClientId != null) ...[
                      const SizedBox(height: 10),
                      ratingCompact(),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFilterChip(String label, String? current, VoidCallback onTap) {
    return FilterChip(
      label: Text(
        current == null ? label : '$label: $current',
        style: TextStyle(
          color: current == null ? Colors.black54 : Colors.deepPurple,
        ),
      ),
      selected: current != null,
      selectedColor: Colors.deepPurple.shade50,
      onSelected: (_) => onTap(),
    );
  } // ======================================================

  // DISH CARD — Elegant UI with Rs + macros + ratio bar
  // ======================================================
  Widget _buildDishCard(Map<String, dynamic> d, {required int index}) {
    final id = (d['id'] ?? '').toString();
    final selected = _selected.contains(id);
    final inMenu = DayMenuState.dishIds.contains(id); // ⭐

    // Core fields
    final name = (d['name'] ?? 'Untitled Dish').toString();
    final dates = _dishLastDates[id] ?? [];
    final chefNames = ((d['chef_names'] as List?) ?? [])
        .map((e) => (e ?? '').toString().trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final meals = ((d['meal_types'] as List?) ?? [])
        .map((e) => (e ?? '').toString().trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final cuisines = ((d['cuisine_tags'] as List?) ?? [])
        .map((e) => (e ?? '').toString().trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final ingredients = ((d['ingredients'] as List?) ?? [])
        .map((e) => (e ?? '').toString().trim())
        .where((e) => e.isNotEmpty)
        .toList();

    // Nutrition + cost
    final cal = (d['cal_per_serv'] ?? 0).toDouble();
    final p = (d['protein_per_serv'] ?? 0).toDouble();
    final c = (d['carbs_per_serv'] ?? 0).toDouble();
    final f = (d['fat_per_serv'] ?? 0).toDouble();
    final fiber = (d['fiber_per_serv'] ?? 0).toDouble();
    final sodium = (d['sodium_mg_per_serv'] ?? 0).toDouble();
    final calcium = (d['calcium_mg_per_serv'] ?? 0).toDouble();
    final iron = (d['iron_mg_per_serv'] ?? 0).toDouble();
    final cost = (d['cost_per_serv'] ?? 0).toDouble();
    final total = (d['cost_total'] ?? 0).toDouble();

    // Calorie-based macro ratio (4/4/9 rule)
    final pKcal = p * 4;
    final cKcal = c * 4;
    final fKcal = f * 9;
    final totalKcal = (pKcal + cKcal + fKcal).clamp(1, double.infinity);
    final pPct = (pKcal / totalKcal) * 100;
    final cPct = (cKcal / totalKcal) * 100;
    final fPct = (fKcal / totalKcal) * 100;

    return Card(
      color: selected ? Colors.deepPurple.shade50 : Colors.grey.shade50,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onLongPress: widget.clientLock
            ? null
            : () {
                if (!_selectMode) _toggleSelectMode(true);
                _toggleSelected(id);
              },
        onTap: () {
          if (widget.clientLock) {
            // Client should not open recipe builder
            return;
          }
          if (_selectMode) {
            _toggleSelected(id);
          } else {
            _openRecipeBuilder(id);
          }
        },
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ---------- Header row ----------
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_selectMode)
                    Checkbox(
                      value: selected,
                      onChanged: (_) => _toggleSelected(id),
                    ),

                  // Dish name on the left
                  Expanded(
                    child: Text(
                      '$index. ${name.toUpperCase()}',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),

                  // Right-hand cluster: chef + icons + last-used
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      // Chef chip + profile icon + today icon
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // ✅ Hide chef names in client mode (and also when locked client view)
                          if (!_clientMode &&
                              !widget.clientLock &&
                              chefNames.isNotEmpty) ...[
                            Wrap(
                              spacing: 4,
                              children: chefNames
                                  .map(
                                    (c) => InputChip(
                                      label: Text('Chef: $c'),
                                      backgroundColor: Colors.blue.shade50,
                                      visualDensity: VisualDensity.compact,
                                      onDeleted: () =>
                                          _removeChefFromDish(id, c),
                                    ),
                                  )
                                  .toList(),
                            ),
                            const SizedBox(width: 4),
                          ],

                          // Dish profile button (bar chart)
                          if (!widget.clientLock)
                            IconButton(
                              icon: const Icon(
                                Icons.bar_chart,
                                size: 20,
                                color: Colors.deepPurple,
                              ),
                              tooltip: 'View dish profile',
                              onPressed: () => _openDishProfile(id, name),
                            ),
                          const SizedBox(width: 4),

                          // ⭐ Today’s menu toggle button
                          if (!widget.clientLock)
                            IconButton(
                              icon: Icon(
                                Icons.today,
                                size: 20,
                                color: inMenu ? Colors.deepPurple : Colors.grey,
                              ),
                              tooltip: inMenu
                                  ? 'Remove from today\'s menu'
                                  : 'Add to today\'s menu',
                              onPressed: () {
                                setState(() {
                                  if (inMenu) {
                                    DayMenuState.dishIds.remove(id);
                                  } else {
                                    DayMenuState.dishIds.add(id);
                                  }
                                });
                                _toast(
                                  inMenu
                                      ? 'Removed from today\'s menu'
                                      : 'Added to today\'s menu',
                                );
                              },
                            ),
                          const SizedBox(width: 4),

                          // 🗑 Delete dish button
                          if (!widget.clientLock)
                            IconButton(
                              icon: const Icon(
                                Icons.delete,
                                size: 20,
                                color: Colors.redAccent,
                              ),
                              tooltip: 'Delete this dish',
                              onPressed: () => _deleteDish(id, name),
                            ),
                        ],
                      ),
                      // ---------- Last used info (ONLY here, on the right) ----------
                      if (dates.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(
                              Icons.history,
                              size: 18,
                              color: Colors.deepPurple,
                            ),
                            const SizedBox(width: 6),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                const Text(
                                  'Last used',
                                  style: TextStyle(
                                    fontSize: 13, // bigger
                                    fontWeight: FontWeight.w700, // bolder
                                    color: Colors.deepPurple, // colored label
                                  ),
                                ),
                                const SizedBox(height: 2),
                                if (dates.length == 1)
                                  Text(
                                    _fmtShortDate(dates[0]),
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                      color: Colors.black87,
                                    ),
                                  )
                                else ...[
                                  Text(
                                    _fmtShortDate(dates[0]),
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                      color: Colors.black87,
                                    ),
                                  ),
                                  Text(
                                    _fmtShortDate(dates[1]),
                                    style: const TextStyle(
                                      fontSize: 13,
                                      color: Colors.black54,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ],
              ),

              const SizedBox(height: 8),
              // ---------- Tags ----------
              Wrap(
                spacing: 6,
                runSpacing: -6,
                children: [
                  // ---------- Meal Type Chips (with delete) ----------
                  // ---------- Meal Type Chips (with delete) ----------
                  for (final m in meals)
                    InputChip(
                      label: Text(m[0].toUpperCase() + m.substring(1)),
                      backgroundColor: Colors.purple.shade50.withOpacity(0.6),
                      deleteIcon: const Icon(Icons.close, size: 18),
                      onDeleted: widget.clientLock
                          ? null
                          : () async {
                              final updated = List<String>.from(meals);
                              updated.remove(m);

                              try {
                                await _sb
                                    .from('dishes_new')
                                    .update({'meal_types': updated})
                                    .eq('id', id);

                                setState(() {
                                  d['meal_types'] = updated; // keep map synced
                                });

                                _toast("Removed meal type: $m");
                              } catch (e) {
                                _toast("Failed to remove meal type");
                              }
                            },
                    ),

                  // ---------- Cuisine Chips (with delete) ----------
                  for (final cTag in cuisines)
                    InputChip(
                      label: Text(cTag[0].toUpperCase() + cTag.substring(1)),
                      backgroundColor: Colors.orange.shade50.withOpacity(0.6),
                      deleteIcon: const Icon(Icons.close, size: 18),
                      onDeleted: widget.clientLock
                          ? null
                          : () async {
                              final updated = List<String>.from(cuisines);
                              updated.remove(cTag);

                              try {
                                await _sb
                                    .from('dishes_new')
                                    .update({'cuisine_tags': updated})
                                    .eq('id', id);

                                setState(() {
                                  d['cuisine_tags'] =
                                      updated; // update original map
                                });

                                _toast("Removed cuisine: $cTag");
                              } catch (e) {
                                _toast("Failed to remove cuisine");
                              }
                            },
                    ),
                ],
              ),

              // ---------- Ingredients ----------
              if (ingredients.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: -6,
                  children: [
                    for (
                      int j = 0;
                      j < ingredients.length && j < _maxIngredientChips;
                      j++
                    )
                      Chip(
                        label: Text(ingredients[j]),
                        backgroundColor: Colors.green.shade50,
                      ),
                    if (ingredients.length > _maxIngredientChips)
                      Chip(
                        label: Text(
                          '+${ingredients.length - _maxIngredientChips} more',
                        ),
                        backgroundColor: Colors.grey.shade100,
                      ),
                  ],
                ),
              ],

              const SizedBox(height: 8),

              // ---------- Macro/Micro Section ----------
              _macroLine(
                Icons.local_fire_department,
                'Calories',
                '${cal.toStringAsFixed(1)} kcal',
                Colors.orange,
              ),
              _macroLine(
                Icons.fitness_center,
                'Protein',
                '${p.toStringAsFixed(1)} g',
                Colors.green,
              ),
              _macroLine(
                Icons.bubble_chart,
                'Carbs',
                '${c.toStringAsFixed(1)} g',
                Colors.blue,
              ),
              _macroLine(
                Icons.water_drop,
                'Fat',
                '${f.toStringAsFixed(1)} g',
                Colors.purple,
              ),
              const SizedBox(height: 4),
              Text(
                'Micros / serv: Na ${sodium.toStringAsFixed(1)} mg · Ca ${calcium.toStringAsFixed(1)} mg · Fe ${iron.toStringAsFixed(1)} mg · Fib ${fiber.toStringAsFixed(1)} g',
                style: const TextStyle(fontSize: 12, color: Colors.black54),
              ),

              // ---------- Macro ratio bar ----------
              const SizedBox(height: 6),
              const Text(
                'Macro calorie ratio:',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
              ),
              const SizedBox(height: 4),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Row(
                  children: [
                    _macroSegment('P', pPct, Colors.green),
                    _macroSegment('C', cPct, Colors.blue),
                    _macroSegment('F', fPct, Colors.purple),
                  ],
                ),
              ),

              if (!_clientMode) ...[
                Text(
                  "Rs ${cost.toStringAsFixed(0)} • Total Rs ${total.toStringAsFixed(0)}",
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Colors.deepPurple,
                  ),
                ),
              ],
              const SizedBox(height: 8),

              // ⭐ CLIENT RATING ROW (only in client mode with a client selected)
              if (_clientMode && _selectedClientId != null)
                _buildRatingRowForDish(id, name),

              Align(
                alignment: Alignment.centerRight,
                child: Text(
                  'Servings: ${(d['total_servings'] ?? 1)}',
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _ratingFilterChip(String label, String? value, Color color) {
    final isSelected = _ratingFilter == value;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          color: isSelected ? Colors.white : color,
        ),
      ),
      selected: isSelected,
      selectedColor: color.withOpacity(0.9),
      backgroundColor: color.withOpacity(0.06),
      onSelected: (_) {
        setState(() {
          // toggle off if same chip tapped
          if (_ratingFilter == value) {
            _ratingFilter = null;
          } else {
            _ratingFilter = value;
          }
        });
        _applyFilters();
      },
    );
  }

  Widget _macroLine(IconData icon, String label, String value, Color color) {
    return Row(
      children: [
        Icon(icon, color: color, size: 18),
        const SizedBox(width: 4),
        Text(
          '$label: ',
          style: TextStyle(
            color: color,
            fontWeight: FontWeight.w600,
            fontSize: 13,
          ),
        ),
        Text(value, style: const TextStyle(fontSize: 13)),
      ],
    );
  }

  Widget _macroSegment(String label, double percent, Color color) {
    return Expanded(
      flex: percent.round().clamp(0, 100),
      child: Container(
        height: 16,
        color: color.withOpacity(0.85),
        alignment: Alignment.center,
        child: Text(
          '${percent.toStringAsFixed(0)}%',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 10,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }

  Widget _ratingGroupTile(String title, List<String> clients) {
    if (clients.isEmpty) {
      return Text(
        '$title: none',
        style: const TextStyle(fontSize: 13, color: Colors.black54),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$title (${clients.length})',
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: -4,
          children: clients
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

  // ======================================================
  // DISH PROFILE DIALOG
  // ======================================================
  Future<void> _openDishProfile(String dishId, String dishName) async {
    try {
      final rows = await _sb
          .from('meal_ratings')
          .select('client_id, rating')
          .eq('dish_id', dishId)
          .eq('context', 'menu');

      final ratings = List<Map<String, dynamic>>.from(rows as List);

      if (ratings.isEmpty) {
        _toast('No ratings yet for this dish.');
        return;
      }

      // Get distinct client IDs
      final clientIds = ratings
          .map((r) => (r['client_id'] ?? '').toString())
          .where((id) => id.isNotEmpty)
          .toSet()
          .toList();

      // Fetch client names for these IDs
      final clientRows = await _sb
          .from('clients')
          .select('id, full_name')
          .in_('id', clientIds);

      final clientsMap = <String, String>{};
      for (final c in List<Map<String, dynamic>>.from(clientRows as List)) {
        final id = (c['id'] ?? '').toString();
        final name = (c['full_name'] ?? 'Unnamed').toString();
        clientsMap[id] = name;
      }

      // Group by rating
      final Map<String, List<String>> ratingToClients = {
        'loved': [],
        'liked': [],
        'neutral': [],
        'disliked': [],
        'never_again': [],
      };

      for (final r in ratings) {
        final clientId = (r['client_id'] ?? '').toString();
        final rating = (r['rating'] ?? '').toString();
        final name = clientsMap[clientId] ?? clientId;
        if (ratingToClients.containsKey(rating)) {
          ratingToClients[rating]!.add(name);
        }
      }

      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Dish profile – $dishName'),
          content: SizedBox(
            width: 380,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _ratingGroupTile('Loved ❤️', ratingToClients['loved']!),
                  const SizedBox(height: 8),
                  _ratingGroupTile('Liked 🙂', ratingToClients['liked']!),
                  const SizedBox(height: 8),
                  _ratingGroupTile('Neutral 😐', ratingToClients['neutral']!),
                  const SizedBox(height: 8),
                  _ratingGroupTile('Disliked ❌', ratingToClients['disliked']!),
                  const SizedBox(height: 8),
                  _ratingGroupTile(
                    'Never again 🚫',
                    ratingToClients['never_again']!,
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

  // ======================================================
  // BULK TOOLBAR (multi-select bottom bar)
  // ======================================================
  Widget _buildBulkToolbar() {
    return Positioned(
      left: 12,
      right: 12,
      bottom: 16,
      child: Card(
        elevation: 6,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              Text(
                '${_selected.length} selected',
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  color: Colors.black54,
                ),
              ),
              TextButton.icon(
                onPressed: _assignChefToSelected,
                icon: const Icon(Icons.person),
                label: const Text('Chef'),
              ),
              TextButton.icon(
                onPressed: _assignMealTypeToSelected,
                icon: const Icon(Icons.restaurant_menu),
                label: const Text('Meal'),
              ),
              TextButton.icon(
                onPressed: _assignCuisineToSelected,
                icon: const Icon(Icons.local_offer_outlined),
                label: const Text('Cuisine'),
              ),
              TextButton.icon(
                onPressed: _addIngredientToSelected,
                icon: const Icon(Icons.local_dining),
                label: const Text('Add ingredient'),
              ),
              TextButton.icon(
                onPressed: _removeIngredientFromSelected, // 👈 NEW
                icon: const Icon(Icons.remove_circle_outline),
                label: const Text('Remove ingredient'),
              ),
              TextButton.icon(
                onPressed: _assignPackagingBoxToSelected,
                icon: const Icon(Icons.inventory_2_outlined),
                label: const Text('Box'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // Pick a single ingredient (by search) for bulk REMOVE
  Future<List<_IngredientRef>?> _pickIngredientsForBulkRemove() async {
    final rows = <_BulkRemoveIngRow>[_BulkRemoveIngRow()];

    Future<void> _search(_BulkRemoveIngRow row, String q) async {
      final qq = q.trim();
      if (qq.isEmpty) {
        row.suggestions = [];
        return;
      }
      try {
        final res = await _sb
            .from('v_ingredients_full')
            .select('id, ingredient_name')
            .ilike('ingredient_name', '%$qq%')
            .limit(12);

        row.suggestions = List<Map<String, dynamic>>.from(res as List);
      } catch (e) {
        debugPrint('Ingredient search failed: $e');
        row.suggestions = [];
      }
    }

    final result = await showDialog<List<_IngredientRef>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setStateSB) => AlertDialog(
          title: const Text('Choose ingredients to remove'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (int idx = 0; idx < rows.length; idx++) ...[
                    Builder(
                      builder: (_) {
                        final row = rows[idx];

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  'Ingredient ${idx + 1}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const Spacer(),
                                if (rows.length > 1)
                                  IconButton(
                                    tooltip: 'Remove this ingredient row',
                                    icon: const Icon(Icons.close),
                                    onPressed: () {
                                      row.dispose();
                                      rows.removeAt(idx);
                                      setStateSB(() {});
                                    },
                                  ),
                              ],
                            ),

                            TextField(
                              controller: row.nameCtrl,
                              decoration: const InputDecoration(
                                hintText: 'Search ingredient',
                                prefixIcon: Icon(Icons.search),
                              ),
                              onChanged: (v) async {
                                // If user types again, force re-select
                                row.ingredientId = null;
                                row.ingredientName = null;

                                await _search(row, v);
                                setStateSB(() {});
                              },
                            ),

                            if (row.suggestions.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Container(
                                decoration: BoxDecoration(
                                  border: Border.all(color: Colors.black12),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Column(
                                  children: [
                                    for (final s in row.suggestions.take(8))
                                      ListTile(
                                        dense: true,
                                        title: Text(
                                          (s['ingredient_name'] ?? '')
                                              .toString(),
                                        ),
                                        onTap: () {
                                          row.ingredientId = (s['id'] ?? '')
                                              .toString();
                                          row.ingredientName =
                                              (s['ingredient_name'] ?? '')
                                                  .toString();
                                          row.nameCtrl.text =
                                              row.ingredientName ?? '';
                                          row.suggestions = [];
                                          setStateSB(() {});
                                        },
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        );
                      },
                    ),
                    const Divider(height: 24),
                  ],

                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      icon: const Icon(Icons.add),
                      label: const Text('Add another ingredient'),
                      onPressed: () {
                        rows.add(_BulkRemoveIngRow());
                        setStateSB(() {});
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, null),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                // Build list (dedupe by ingredientId)
                final Map<String, _IngredientRef> byId = {};

                for (final r in rows) {
                  final id = (r.ingredientId ?? '').trim();
                  final name = (r.ingredientName ?? r.nameCtrl.text.trim())
                      .trim();

                  if (id.isEmpty) continue;
                  byId[id] = _IngredientRef(
                    id,
                    name.isEmpty ? 'Ingredient' : name,
                  );
                }

                if (byId.isEmpty) {
                  _toast('Pick at least 1 ingredient');
                  return;
                }

                Navigator.pop(ctx, byId.values.toList());
              },
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );

    // cleanup controllers
    for (final r in rows) {
      r.dispose();
    }

    return result;
  }

  // Remove chosen ingredient from all SELECTED dishes
  Future<void> _removeIngredientFromSelected() async {
    if (_selected.isEmpty) return;

    final picks = await _pickIngredientsForBulkRemove();
    if (picks == null || picks.isEmpty) return;

    final names = picks.map((e) => e.name).toList();
    final preview = names.take(6).join(', ');
    final more = names.length - (names.length > 6 ? 6 : names.length);
    final previewText = more > 0 ? '$preview, +$more more' : preview;

    // Confirm with the user
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove ingredients?'),
        content: Text(
          'Remove ${picks.length} ingredient(s) from ${_selected.length} selected dishes?\n\n'
          'Ingredients:\n$previewText',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );

    if (ok != true) return;

    try {
      final ingredientIds = picks.map((e) => e.id).toList();

      await _sb
          .from('dishes_recipe')
          .delete()
          .in_('dish_id', _selected.toList())
          .in_('ingredient_id', ingredientIds);

      _toast(
        'Removed ${ingredientIds.length} ingredient(s) from ${_selected.length} dishes',
      );
      await _loadDishes();
    } catch (e) {
      _toast('Failed to remove ingredient(s): $e');
    }
  }

  // ======================================================
  // PICKERS & BULK ACTIONS
  // ======================================================
  Future<Map<String, dynamic>?> _pickChef() async {
    try {
      final chefs = await _sb.from('chefs').select('id, name').order('name');
      Map<String, dynamic>? selected;
      await showDialog(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Select Chef'),
          content: SizedBox(
            width: 320,
            height: 340,
            child: ListView(
              children: [
                for (final c in List<Map<String, dynamic>>.from(chefs as List))
                  ListTile(
                    title: Text((c['name'] ?? '') as String),
                    onTap: () {
                      selected = c;
                      Navigator.pop(context);
                    },
                  ),
              ],
            ),
          ),
        ),
      );
      return selected;
    } catch (e) {
      _toast('Load chefs failed: $e');
      return null;
    }
  }

  Future<List<String>?> _pickMealTypes() async {
    const options = ['breakfast', 'lunch', 'dinner', 'snack'];
    final Set<String> picked = {};
    await showDialog(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Select Meal Type'),
          content: Wrap(
            spacing: 8,
            children: options
                .map(
                  (m) => FilterChip(
                    label: Text(m[0].toUpperCase() + m.substring(1)),
                    selected: picked.contains(m),
                    onSelected: (sel) {
                      setState(() {
                        sel ? picked.add(m) : picked.remove(m);
                      });
                    },
                  ),
                )
                .toList(),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );
    return picked.isEmpty ? null : picked.toList();
  }

  Future<List<String>?> _pickCuisineTypes() async {
    const options = [
      'continental',
      'desi',
      'fast food',
      'chinese',
      'thai',
      'mexican',
      'middle eastern',
      'indian',
      'pakistani',
      'italian',
      'vegan',
      'dessert',
      'beverage',
    ];
    final Set<String> picked = {};
    await showDialog(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Select Cuisine'),
          content: Wrap(
            spacing: 8,
            children: options
                .map(
                  (m) => FilterChip(
                    label: Text(m[0].toUpperCase() + m.substring(1)),
                    selected: picked.contains(m),
                    onSelected: (sel) {
                      setState(() {
                        sel ? picked.add(m) : picked.remove(m);
                      });
                    },
                  ),
                )
                .toList(),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );
    return picked.isEmpty ? null : picked.toList();
  }

  Future<Set<String>?> _pickIngredientsMulti(
    Set<String> currentSelection,
  ) async {
    final sel = Set<String>.from(currentSelection);
    final searchCtrl = TextEditingController();
    List<String> results = List<String>.from(_allIngredients);

    void _rebuild(String q) {
      final qq = q.toLowerCase().trim();
      results = _allIngredients
          .where((ing) => qq.isEmpty || ing.toLowerCase().contains(qq))
          .toList();
    }

    return showDialog<Set<String>>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Filter by ingredient'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: searchCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Search ingredient',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (v) => setState(() => _rebuild(v)),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 300,
                  child: ListView(
                    children: [
                      for (final ing in results)
                        CheckboxListTile(
                          dense: true,
                          title: Text(ing),
                          value: sel.contains(ing),
                          onChanged: (v) => setState(() {
                            v == true ? sel.add(ing) : sel.remove(ing);
                          }),
                        ),
                    ],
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
              onPressed: () => Navigator.pop(ctx, sel),
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );
  } // ======================================================

  // BULK ACTIONS
  // ======================================================
  Future<void> _assignChefToSelected() async {
    if (_selected.isEmpty) return;
    final chef = await _pickChef();
    if (chef == null) return;

    try {
      final rows = _selected
          .map((dishId) => {'dish_id': dishId, 'chef_id': chef['id']})
          .toList();

      await _sb.from('dish_chefs').upsert(rows, onConflict: 'dish_id,chef_id');

      _toast('Assigned ${chef['name']} to ${_selected.length} dishes');
      await _loadDishes();
    } catch (e) {
      _toast('Assign chef failed: $e');
    }
  }

  // ======================================================
  // SAVE CLIENT–DISH RATING TO Supabase
  // ======================================================
  Future<void> _saveClientDishRating({
    required String clientId,
    required String dishId,
    required String? rating, // null = clear
  }) async {
    try {
      if (rating == null) {
        // Clear rating -> delete row for this client+dish
        await _sb.from('meal_ratings').delete().match({
          'client_id': clientId,
          'dish_id': dishId,
          'context': 'menu',
        });
      } else {
        // Upsert: if exists update, else insert
        await _sb.from('meal_ratings').upsert({
          'client_id': clientId,
          'dish_id': dishId,
          'rating': rating, // 'loved' / 'liked' / ...
          'context': 'menu', // we tag this as menu-level rating
          'rated_by': 'admin', // you are rating as admin
          'rated_at': DateTime.now().toIso8601String(),
        }, onConflict: 'client_id,dish_id,context');
      }
    } catch (e) {
      _toast('Failed to save rating: $e');
    }
  }

  Future<void> _assignMealTypeToSelected() async {
    if (_selected.isEmpty) return;

    final picked = await _pickMealTypes();
    if (picked == null || picked.isEmpty) return;

    try {
      for (final dishId in _selected) {
        // Fetch the dish from local cache
        final dish = _dishes.firstWhere((d) => d['id'] == dishId);

        // Old meal_types list, always lowercase
        final oldList = ((dish['meal_types'] as List?) ?? [])
            .map((e) => e.toString().toLowerCase())
            .toList();

        // Merge → avoid duplicates
        final updated = {
          ...oldList,
          ...picked.map((e) => e.toLowerCase()),
        }.toList();

        // Update DB
        await _sb
            .from('dishes_new')
            .update({'meal_types': updated})
            .eq('id', dishId);

        // Update local UI cache
        dish['meal_types'] = updated;
      }

      _toast('Updated meal types for ${_selected.length} dishes');
      await _loadDishes();
    } catch (e) {
      _toast('Update meal types failed: $e');
    }
  }

  Future<void> _assignCuisineToSelected() async {
    if (_selected.isEmpty) return;

    final picked = await _pickCuisineTypes();
    if (picked == null || picked.isEmpty) return;

    try {
      for (final dishId in _selected) {
        // Get current cuisine tags
        final dish = _dishes.firstWhere((d) => d['id'] == dishId);
        final oldList = ((dish['cuisine_tags'] as List?) ?? [])
            .map((e) => e.toString().toLowerCase())
            .toList();

        // Merge lists + remove duplicates
        final updated = {
          ...oldList,
          ...picked.map((e) => e.toLowerCase()),
        }.toList();

        // Update single dish
        await _sb
            .from('dishes_new')
            .update({'cuisine_tags': updated})
            .eq('id', dishId);

        // Update local cache so UI refreshes instantly
        dish['cuisine_tags'] = updated;
      }

      _toast('Updated cuisine tags for ${_selected.length} dishes');
      await _loadDishes();
    } catch (e) {
      _toast('Update cuisine tags failed: $e');
    }
  }

  Future<void> _addIngredientToSelected() async {
    if (_selected.isEmpty) return;

    // 👇 MULTI pick instead of single
    final adds = await _pickIngredientsAndQty();
    if (adds == null || adds.isEmpty) return;

    try {
      // Build all rows: selected dishes × selected ingredients
      final payload = <Map<String, dynamic>>[];

      for (final dishId in _selected) {
        for (final add in adds) {
          payload.add({
            'dish_id': dishId,
            'ingredient_id': add.ingredientId,
            'quantity': add.qtyGrams,
          });
        }
      }

      // Chunk to avoid huge request (safe for large selections)
      const chunkSize = 500;
      for (int i = 0; i < payload.length; i += chunkSize) {
        final end = (i + chunkSize < payload.length)
            ? (i + chunkSize)
            : payload.length;

        final chunk = payload.sublist(i, end);

        await _sb
            .from('dishes_recipe')
            .upsert(chunk, onConflict: 'dish_id,ingredient_id');
      }

      _toast(
        'Added ${adds.length} ingredient(s) to ${_selected.length} dishes',
      );
      await _loadDishes();
    } catch (e) {
      _toast('Add ingredient failed: $e');
    }
  }

  Future<List<_AddIngredientRequest>?> _pickIngredientsAndQty() async {
    final rows = <_BulkAddIngRow>[_BulkAddIngRow()];

    Future<void> _search(_BulkAddIngRow row, String q) async {
      final qq = q.trim();
      if (qq.isEmpty) {
        row.suggestions = [];
        return;
      }
      try {
        final res = await _sb
            .from('v_ingredients_full')
            .select('id, ingredient_name')
            .ilike('ingredient_name', '%$qq%')
            .limit(12);

        row.suggestions = List<Map<String, dynamic>>.from(res as List);
      } catch (e) {
        debugPrint('Ingredient search failed: $e');
        row.suggestions = [];
      }
    }

    final result = await showDialog<List<_AddIngredientRequest>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setStateSB) => AlertDialog(
          title: Text('Add ingredients to ${_selected.length} selected dishes'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (int idx = 0; idx < rows.length; idx++) ...[
                    Builder(
                      builder: (_) {
                        final row = rows[idx];

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  'Ingredient ${idx + 1}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const Spacer(),
                                if (rows.length > 1)
                                  IconButton(
                                    tooltip: 'Remove this ingredient row',
                                    icon: const Icon(Icons.close),
                                    onPressed: () {
                                      row.dispose();
                                      rows.removeAt(idx);
                                      setStateSB(() {});
                                    },
                                  ),
                              ],
                            ),

                            TextField(
                              controller: row.nameCtrl,
                              decoration: const InputDecoration(
                                hintText: 'Search ingredient',
                                prefixIcon: Icon(Icons.search),
                              ),
                              onChanged: (v) async {
                                // If user types again, force re-select
                                row.ingredientId = null;
                                row.ingredientName = null;

                                await _search(row, v);
                                setStateSB(() {});
                              },
                            ),

                            if (row.suggestions.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Container(
                                decoration: BoxDecoration(
                                  border: Border.all(color: Colors.black12),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Column(
                                  children: [
                                    for (final s in row.suggestions.take(8))
                                      ListTile(
                                        dense: true,
                                        title: Text(
                                          (s['ingredient_name'] ?? '')
                                              .toString(),
                                        ),
                                        onTap: () {
                                          row.ingredientId = (s['id'] ?? '')
                                              .toString();
                                          row.ingredientName =
                                              (s['ingredient_name'] ?? '')
                                                  .toString();
                                          row.nameCtrl.text =
                                              row.ingredientName ?? '';
                                          row.suggestions = [];
                                          setStateSB(() {});
                                        },
                                      ),
                                  ],
                                ),
                              ),
                            ],

                            const SizedBox(height: 10),

                            TextField(
                              controller: row.qtyCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: const InputDecoration(
                                labelText: 'Quantity (grams)',
                                helperText:
                                    'Enter grams to add to each selected dish',
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                    const Divider(height: 24),
                  ],

                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      icon: const Icon(Icons.add),
                      label: const Text('Add another ingredient'),
                      onPressed: () {
                        rows.add(_BulkAddIngRow());
                        setStateSB(() {});
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, null),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                // Build list (dedupe by ingredientId)
                final Map<String, _AddIngredientRequest> byId = {};

                for (final r in rows) {
                  final id = (r.ingredientId ?? '').trim();
                  final name = (r.ingredientName ?? r.nameCtrl.text.trim())
                      .trim();

                  final qty =
                      double.tryParse(
                        r.qtyCtrl.text.trim().replaceAll(',', '.'),
                      ) ??
                      0;

                  if (id.isEmpty || qty <= 0) continue;

                  byId[id] = _AddIngredientRequest(id, name, qty);
                }

                if (byId.isEmpty) {
                  _toast('Pick at least 1 ingredient + valid quantity');
                  return;
                }

                Navigator.pop(ctx, byId.values.toList());
              },
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );

    // cleanup controllers
    for (final r in rows) {
      r.dispose();
    }

    return result;
  }
}

// ======================================================
// Helper model OUTSIDE the State class
// ======================================================
class _AddIngredientRequest {
  final String ingredientId;
  final String ingredientName;
  final double qtyGrams;

  const _AddIngredientRequest(
    this.ingredientId,
    this.ingredientName,
    this.qtyGrams,
  );
}
// ======================================================
// Helpers for MULTI ingredient dialogs
// ======================================================

class _BulkAddIngRow {
  String? ingredientId;
  String? ingredientName;

  final TextEditingController nameCtrl = TextEditingController();
  final TextEditingController qtyCtrl = TextEditingController(text: '10');

  List<Map<String, dynamic>> suggestions = [];

  void dispose() {
    nameCtrl.dispose();
    qtyCtrl.dispose();
  }
}

class _BulkRemoveIngRow {
  String? ingredientId;
  String? ingredientName;

  final TextEditingController nameCtrl = TextEditingController();
  List<Map<String, dynamic>> suggestions = [];

  void dispose() {
    nameCtrl.dispose();
  }
}

class _IngredientRef {
  final String id;
  final String name;
  const _IngredientRef(this.id, this.name);
}
