// ======================================================
// ADD INGREDIENT PAGE (Restored Full Version)
// ------------------------------------------------------
// Includes macros, colorful bar, vendor/category filters,
// and multi-select bulk toolbar.
// ======================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AddIngredientPage extends StatefulWidget {
  final bool clientLock;
  final String? lockedClientId;

  const AddIngredientPage({
    Key? key,
    this.clientLock = false,
    this.lockedClientId,
  }) : super(key: key);

  @override
  State<AddIngredientPage> createState() => _AddIngredientPageState();
}

class _AddIngredientPageState extends State<AddIngredientPage> {
  final _sb = Supabase.instance.client;
  Future<void> _updateIngredientRatingForCurrentClient(
    String ingredientId,
    int newRating,
  ) async {
    final clientId = _selectedClientId;
    if (clientId == null) {
      _toast('Select a client first');
      return;
    }

    try {
      if (newRating == 0) {
        // remove rating row
        await _sb.from('ingredient_ratings').delete().match({
          'client_id': clientId,
          'ingredient_id': ingredientId,
        });
      } else {
        // upsert rating row
        await _sb.from('ingredient_ratings').upsert({
          'client_id': clientId,
          'ingredient_id': ingredientId,
          'rating': newRating,
        }, onConflict: 'client_id,ingredient_id');
      }

      // update local cache
      final key = _ingredientRatingKey(clientId, ingredientId);
      setState(() {
        if (newRating == 0) {
          _clientIngredientRatings.remove(key);
        } else {
          _clientIngredientRatings[key] = newRating;
        }
      });
    } catch (e) {
      debugPrint('Error updating ingredient rating: $e');
      _toast('Failed to save preference');
    }
  }

  Future<void> _pickClientForRating() async {
    if (_clients.isEmpty) {
      _toast('No clients loaded');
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

                              setState(() {
                                _selectedClientId = id;
                                _clientIngredientRatings
                                    .clear(); // clear old cache
                              });

                              await _loadIngredientRatingsForClient(id);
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

  Widget buildIngredientRatingRow({
    required String id,
    required String ingredientName,
    required int currentRating,
  }) {
    // We’ll encode the options in the rating int:
    // 0 = not set
    // 1 = Okay
    // 2 = Less
    // 3 = Not at all
    // 4 = Allergic

    final options = [
      {'value': 1, 'label': 'Okay'},
      {'value': 2, 'label': 'Less'},
      {'value': 3, 'label': 'Not at all'},
      {'value': 4, 'label': 'Allergic'},
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Small heading (client-specific preference)
          Text(
            '$ingredientName – client preference',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),

          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final opt in options)
                ChoiceChip(
                  label: Text(opt['label'] as String),
                  selected: currentRating == opt['value'],
                  selectedColor: Colors.deepPurple.shade100,
                  onSelected: (_) {
                    // If already selected and tapped again, you can clear it by sending 0
                    final value = opt['value'] as int;
                    final newValue = currentRating == value
                        ? 0
                        : value; // toggle
                    _updateIngredientRatingForCurrentClient(id, newValue);
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }

  // ------------------ Data ------------------
  List<Map<String, dynamic>> _all = [];
  List<Map<String, dynamic>> _filtered = [];
  List<String> _vendors = [];

  bool _loading = true;
  String? _error;

  // ------------------ Filters ------------------
  final TextEditingController _q = TextEditingController();
  String? _cat;
  String? _sto;
  String? _vendor;

  // ------------------ Constants ------------------
  static const _units = ['g', 'kg', 'ml', 'ltr', 'L', 'pcs'];
  static const _storageTypes = ['Dry', 'Fridge', 'Freezer'];

  // Default built‑in categories
  static const List<String> _defaultCategories = [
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

  // Mutable list used everywhere in the UI
  final List<String> _categories = List<String>.from(_defaultCategories);
  // ------------------ Select mode (existing) ------------------
  bool _selectMode = false;
  final Set<String> _selected = <String>{};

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

  // ------------------ Client list + ingredient ratings ------------------
  List<Map<String, dynamic>> _clients = [];

  /// key: "<clientId>::<ingredientId>", value: rating int
  /// 0 = none, 1 = Okay, 2 = Less, 3 = Not at all, 4 = Allergic
  final Map<String, int> _clientIngredientRatings = {};
  bool _clientMode = false;
  String? _selectedClientId;

  String _ingredientRatingKey(String clientId, String ingredientId) =>
      '$clientId::$ingredientId';
  @override
  @override
  void initState() {
    super.initState();

    // ✅ Client portal lock: force client mode + lock client id
    if (widget.clientLock && widget.lockedClientId != null) {
      _clientMode = true;
      _selectedClientId = widget.lockedClientId;

      // Load ratings for this locked client immediately
      _loadIngredientRatingsForClient(widget.lockedClientId!);
    } else {
      // Admin mode only: allow selecting any client
      _loadClients();
    }

    _load();
    _loadVendors();
  }
  // ======================================================
  // LOAD DATA
  // ======================================================

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final rows = await _sb
          .from('ingredients_uuid')
          .select('''
            id,
            ingredient_name,
            unit,
            cost_per_unit,
            vendor_id,
            vendor_ids,
            storage_type,
            category,
            categories,
            calories,
            protein_g,
            carbs_g,
            fat_g,
            fiber_g,
            sodium_mg,
            calcium_mg,
            iron_mg,
            rating
          ''')
          .order('ingredient_name', ascending: true);

      _all = List<Map<String, dynamic>>.from(rows as List);

      // 🔸 Rebuild category list from defaults + ALL category tags in DB
      final dbCats = <String>{};
      for (final row in _all) {
        for (final c in _rowCategories(row)) {
          final trimmed = c.trim();
          if (trimmed.isNotEmpty) dbCats.add(trimmed);
        }
      }

      final merged = <String>{
        ..._defaultCategories, // your built‑in defaults
        ...dbCats, // all actually used tags
      }.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

      _categories
        ..clear()
        ..addAll(merged);

      // apply filters to build _filtered from _all
      _applyFilters();
    } catch (e) {
      _error = 'Load failed: $e';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadClients() async {
    try {
      final rows = await _sb
          .from('clients')
          .select('id, full_name')
          .order('full_name', ascending: true);

      debugPrint('Loaded ${rows.length} clients');

      setState(() {
        _clients = List<Map<String, dynamic>>.from(rows as List);
      });
    } catch (e) {
      debugPrint('Client load failed: $e');
      setState(() {
        _clients = [];
      });
    }
  }

  Future<void> _loadVendors() async {
    try {
      final rows = await _sb
          .from('vendors_uuid')
          .select('name')
          .order('name', ascending: true);
      _vendors = List<String>.from(
        rows.map((v) => v['name']?.toString() ?? ''),
      );
    } catch (e) {
      debugPrint('Vendor load failed: $e');
      _vendors = [];
    }
  }

  Future<void> _loadIngredientRatingsForClient(String clientId) async {
    if (clientId.isEmpty) {
      setState(() => _clientIngredientRatings.clear());
      return;
    }

    try {
      final rows = await _sb
          .from('ingredient_ratings')
          .select('ingredient_id, rating')
          .eq('client_id', clientId);

      final Map<String, int> newMap = {};
      for (final row in List<Map<String, dynamic>>.from(rows as List)) {
        final ingredientId = (row['ingredient_id'] ?? '').toString();
        final ratingVal = (row['rating'] as num?)?.toInt() ?? 0;

        if (ingredientId.isEmpty || ratingVal <= 0) continue;

        final key = _ingredientRatingKey(clientId, ingredientId);
        newMap[key] = ratingVal;
      }

      if (!mounted) return;
      setState(() {
        _clientIngredientRatings
          ..clear()
          ..addAll(newMap);
      });
    } catch (e) {
      debugPrint('❌ Failed to load ingredient ratings: $e');
      if (!mounted) return;
      setState(() {
        _clientIngredientRatings.clear();
      });
    }
  }

  // ======================================================
  // FILTERING
  // ======================================================

  void _applyFilters() {
    final q = _q.text.trim().toLowerCase();
    final cat = (_cat ?? '').trim().toLowerCase().replaceAll(' ', '');
    final sto = (_sto ?? '').trim().toLowerCase().replaceAll(' ', '');
    final ven = (_vendor ?? '').trim().toLowerCase();

    bool matches(Map<String, dynamic> r) {
      final name = (r['ingredient_name'] ?? '').toString().trim().toLowerCase();

      final vendors = <String>{
        if ((r['vendor_id'] ?? '').toString().trim().isNotEmpty)
          (r['vendor_id'] ?? '').toString().trim().toLowerCase(),
        ...((r['vendor_ids'] is List)
            ? (r['vendor_ids'] as List)
                  .map((e) => e?.toString().trim().toLowerCase())
                  .whereType<String>()
            : const Iterable<String>.empty()),
      };
      final vTxt = vendors.join(', ');

      // 🔸 list of all categories for this ingredient
      final cats = _rowCategories(
        r,
      ).map((c) => c.toLowerCase().replaceAll(' ', '')).toList();

      final storage = (r['storage_type'] ?? '')
          .toString()
          .trim()
          .toLowerCase()
          .replaceAll(' ', '');

      // ✅ Category filter with multi-categories
      bool catOk;
      if (cat.isEmpty) {
        // no category filter selected → accept everything
        catOk = true;
      } else {
        // match if ANY category tag matches selected filter
        catOk = cats.any((c) => c.contains(cat) || cat.contains(c));
      }

      final stoOk = sto.isEmpty || storage == sto;
      final venOk = ven.isEmpty || vTxt.contains(ven);
      final qOk = q.isEmpty || name.contains(q) || vTxt.contains(q);

      return catOk && stoOk && venOk && qOk;
    }

    _filtered = _all.where(matches).toList();
    if (mounted) setState(() {});
  }

  /// Get list of categories for an ingredient row.
  /// Uses `categories` (text[]) if present, otherwise falls back to single `category`.
  List<String> _rowCategories(Map<String, dynamic> r) {
    final List<String> result = [];

    // Prefer the array column `categories`
    if (r['categories'] is List) {
      for (final e in (r['categories'] as List)) {
        final s = (e ?? '').toString().trim();
        if (s.isNotEmpty) result.add(s);
      }
    }

    // Fallback to single `category` if array is empty
    if (result.isEmpty) {
      final single = (r['category'] ?? '').toString().trim();
      if (single.isNotEmpty) result.add(single);
    }

    return result;
  }
  // ======================================================
  // ADD / EDIT FORM
  // ======================================================

  Future<void> _openForm({Map<String, dynamic>? existing}) async {
    final isEditing = existing != null;

    // Existing categories (from `categories` array or single `category`)
    final List<String> existingCats = existing == null
        ? <String>[]
        : _rowCategories(existing);

    // Text field for multi-categories (comma separated)
    final TextEditingController categoriesCtrl = TextEditingController(
      text: existingCats.join(', '), // prefill when editing
    );

    // ------------------ NUTRITION CONTROLLERS ------------------
    final TextEditingController calCtrl = TextEditingController(
      text: (existing?['calories'] ?? '').toString(),
    );
    final TextEditingController proteinCtrl = TextEditingController(
      text: (existing?['protein_g'] ?? '').toString(),
    );
    final TextEditingController carbsCtrl = TextEditingController(
      text: (existing?['carbs_g'] ?? '').toString(),
    );
    final TextEditingController fatCtrl = TextEditingController(
      text: (existing?['fat_g'] ?? '').toString(),
    );
    final TextEditingController fiberCtrl = TextEditingController(
      text: (existing?['fiber_g'] ?? '').toString(),
    );
    final TextEditingController sodiumCtrl = TextEditingController(
      text: (existing?['sodium_mg'] ?? '').toString(),
    );
    final TextEditingController calciumCtrl = TextEditingController(
      text: (existing?['calcium_mg'] ?? '').toString(),
    );
    final TextEditingController ironCtrl = TextEditingController(
      text: (existing?['iron_mg'] ?? '').toString(),
    );

    final TextEditingController nameCtrl = TextEditingController(
      text: existing?['ingredient_name'] ?? '',
    );
    final TextEditingController unitCtrl = TextEditingController(
      text: existing?['unit'] ?? '',
    );
    final TextEditingController costCtrl = TextEditingController(
      text: (existing?['cost_per_unit'] ?? '').toString(),
    );

    String? category = existing?['category'];
    String? storage = existing?['storage_type'];

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isEditing ? 'Edit Ingredient' : 'Add Ingredient'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Ingredient Name',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: unitCtrl,
                decoration: const InputDecoration(
                  labelText: 'Unit (g, ml, pcs...)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: costCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Cost per Unit',
                  border: OutlineInputBorder(),
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                ],
              ),
              const SizedBox(height: 8),

              // ------------------ NUTRITION INPUT FIELDS ------------------
              TextField(
                controller: calCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Calories (per 100g)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: proteinCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Protein (g)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: carbsCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Carbs (g)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: fatCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Fat (g)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: fiberCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Fiber (g)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: sodiumCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Sodium (mg)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: calciumCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Calcium (mg)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: ironCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Iron (mg)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),

              // Main category dropdown (first / primary category)
              DropdownButtonFormField<String>(
                value: _categories.contains(category) ? category : null,
                hint: const Text('Category'),
                items: _categories
                    .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                    .toList(),
                onChanged: (v) => category = v,
              ),
              const SizedBox(height: 8),

              // Multi-categories input (comma separated)
              TextField(
                controller: categoriesCtrl,
                decoration: const InputDecoration(
                  labelText: 'Categories (comma separated)',
                  helperText: 'Example: Meat, Red meat, High protein',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),

              DropdownButtonFormField<String>(
                value: _storageTypes.contains(storage) ? storage : null,
                hint: const Text('Storage Type'),
                items: _storageTypes
                    .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                    .toList(),
                onChanged: (v) => storage = v,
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
    );

    if (ok != true) return;

    if (nameCtrl.text.trim().isEmpty) {
      _toast('Ingredient name is required');
      return;
    }

    try {
      // Build categories list from text field + dropdown
      List<String> categories = categoriesCtrl.text
          .split(',')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();

      if (category != null && category!.trim().isNotEmpty) {
        final mainCat = category!.trim();
        if (!categories.contains(mainCat)) {
          categories.insert(0, mainCat);
        } else {
          // move to front if already present
          categories.remove(mainCat);
          categories.insert(0, mainCat);
        }
      }

      final String? mainCategory = categories.isNotEmpty
          ? categories.first
          : null;

      final data = {
        'ingredient_name': nameCtrl.text.trim(),
        'unit': unitCtrl.text.trim(),
        'cost_per_unit':
            double.tryParse(costCtrl.text.trim().replaceAll(',', '.')) ?? 0,

        // main + multi categories
        'category': mainCategory,
        'categories': categories.isEmpty ? null : categories,

        'storage_type': storage,

        // 🌟 NUTRITION FIELDS
        'calories':
            double.tryParse(calCtrl.text.trim().replaceAll(',', '.')) ?? 0,
        'protein_g':
            double.tryParse(proteinCtrl.text.trim().replaceAll(',', '.')) ?? 0,
        'carbs_g':
            double.tryParse(carbsCtrl.text.trim().replaceAll(',', '.')) ?? 0,
        'fat_g': double.tryParse(fatCtrl.text.trim().replaceAll(',', '.')) ?? 0,
        'fiber_g':
            double.tryParse(fiberCtrl.text.trim().replaceAll(',', '.')) ?? 0,
        'sodium_mg':
            double.tryParse(sodiumCtrl.text.trim().replaceAll(',', '.')) ?? 0,
        'calcium_mg':
            double.tryParse(calciumCtrl.text.trim().replaceAll(',', '.')) ?? 0,
        'iron_mg':
            double.tryParse(ironCtrl.text.trim().replaceAll(',', '.')) ?? 0,
      };

      if (isEditing) {
        await _sb
            .from('ingredients_uuid')
            .update(data)
            .eq('id', existing!['id']);
      } else {
        await _sb.from('ingredients_uuid').insert(data);
      }

      await _load();
      _toast(isEditing ? 'Ingredient updated' : 'Ingredient added');
    } catch (e) {
      _toast('Save failed: $e');
    }
  }
  // ======================================================
  // DELETE
  // ======================================================

  Future<void> _delete(String id) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete ingredient?'),
        content: const Text('This will also remove it from linked recipes.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    try {
      await _sb.from('ingredients_uuid').delete().eq('id', id);
      await _load();
      _toast('Deleted successfully');
    } catch (e) {
      _toast('Delete failed: $e');
    }
  }

  // ======================================================
  // UI
  // ======================================================

  @override
  Widget build(BuildContext context) {
    final showToolbar = _selectMode && _selected.isNotEmpty;

    final int totalCount = _all.length; // all ingredients in DB
    final int filteredCount = _filtered.length; // after search/filters

    final String titleText = _selectMode
        ? 'Selected: ${_selected.length} / $filteredCount'
        : 'Ingredients ($filteredCount/$totalCount)';

    return Scaffold(
      appBar: AppBar(
        title: Text(titleText),
        actions: [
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
          IconButton(icon: const Icon(Icons.refresh), onPressed: _load),
        ],

        bottom: PreferredSize(
          // a bit taller now to comfortably fit filters + toolbar
          preferredSize: const Size.fromHeight(140),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                child: TextField(
                  controller: _q,
                  onChanged: (_) => _applyFilters(),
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

              // 🔹 Category / Storage / Vendor filters
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    _buildFilterChip(
                      'Category',
                      _cat,
                      _categories,
                      (v) => setState(() {
                        _cat = v;
                        _applyFilters();
                      }),
                    ),
                    const SizedBox(width: 8),
                    _buildFilterChip(
                      'Storage',
                      _sto,
                      _storageTypes,
                      (v) => setState(() {
                        _sto = v;
                        _applyFilters();
                      }),
                    ),
                    const SizedBox(width: 8),
                    _buildFilterChip(
                      'Vendor',
                      _vendor,
                      _vendors,
                      (v) => setState(() {
                        _vendor = v;
                        _applyFilters();
                      }),
                    ),
                    const SizedBox(width: 8),
                    TextButton.icon(
                      onPressed: () {
                        setState(() {
                          _cat = null;
                          _sto = null;
                          _vendor = null;
                          _q.clear();
                        });
                        _applyFilters();
                      },
                      icon: const Icon(Icons.clear_all, size: 18),
                      label: const Text('Clear Filters'),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 8),

              // ⭐ SELECT ALL TOOLBAR
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    ElevatedButton.icon(
                      icon: const Icon(Icons.select_all),
                      label: const Text("Select All"),
                      onPressed: () {
                        setState(() {
                          _selectMode = true;
                          _selected.clear();
                          _selected.addAll(
                            _filtered.map((r) => r['id'].toString()).toList(),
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
              ),
              const SizedBox(height: 4),
            ],
          ),
        ),
      ),

      floatingActionButton: (widget.clientLock)
          ? null
          : (!_selectMode
                ? FloatingActionButton.extended(
                    onPressed: () => _openForm(),
                    icon: const Icon(Icons.add),
                    label: const Text('Add Ingredient'),
                  )
                : null),
      body: Stack(
        children: [
          Column(
            children: [
              // ⭐ NEW: client mode bar
              _buildClientModeBar(),

              // existing list / loading logic
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _error != null
                    ? Center(child: Text(_error!))
                    : _filtered.isEmpty
                    ? const Center(child: Text('No ingredients found.'))
                    : RefreshIndicator(
                        onRefresh: _load,
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
                          itemCount: _filtered.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 8),
                          itemBuilder: (_, i) => _buildCard(_filtered[i], i),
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
  // BUILD CARD (MACROS + BAR)
  // ======================================================
  Widget _buildCard(Map<String, dynamic> r, int index) {
    final id = (r['id'] ?? '').toString();
    final selected = _selected.contains(id);
    final ingredientName = (r['ingredient_name'] ?? '').toString();
    final displayIndex = index + 1;
    final cats = _rowCategories(r);
    final categoryLabel = cats.isEmpty ? '-' : cats.join(', ');
    // 🔍 current rating for this ingredient for the selected client (if any)
    int currentRating = 0;
    if (_clientMode && _selectedClientId != null) {
      final key = _ingredientRatingKey(_selectedClientId!, id);
      currentRating = _clientIngredientRatings[key] ?? 0;
    }

    final cal = (r['calories'] ?? 0).toDouble();
    final p = (r['protein_g'] ?? 0).toDouble();
    final c = (r['carbs_g'] ?? 0).toDouble();
    final f = (r['fat_g'] ?? 0).toDouble();
    final totalMacro = p + c + f;
    final pPct = totalMacro > 0 ? (p / totalMacro) * 100 : 0;
    final cPct = totalMacro > 0 ? (c / totalMacro) * 100 : 0;
    final fPct = totalMacro > 0 ? (f / totalMacro) * 100 : 0;

    return Card(
      color: selected ? Colors.deepPurple.shade50 : null,
      child: InkWell(
        onLongPress: widget.clientLock
            ? null
            : () {
                if (!_selectMode) _toggleSelectMode(true);
                _toggleSelected(id);
              },

        onTap: () {
          if (widget.clientLock) {
            // Client should not edit ingredient record
            return;
          }
          if (_selectMode) {
            _toggleSelected(id);
          } else {
            _openForm(existing: r);
          }
        },
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 🔹 Header row: checkbox (in select mode), name, edit/delete buttons
              Row(
                children: [
                  if (_selectMode)
                    Checkbox(
                      value: selected,
                      onChanged: (_) => _toggleSelected(id),
                    ),
                  Expanded(
                    child: Text(
                      '$displayIndex. $ingredientName',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),

                  // ⭐ ALWAYS show Edit / Delete, even in select mode
                  if (!widget.clientLock)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.edit, color: Colors.blue),
                          onPressed: () => _openForm(existing: r),
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.delete,
                            color: Colors.redAccent,
                          ),
                          onPressed: () => _delete(r['id'] as String),
                        ),
                      ],
                    ),
                ],
              ),

              // 🔹 Category / Storage line
              Text(
                'Category: $categoryLabel • Storage: ${r['storage_type'] ?? '-'}',
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 6),

              // 🔹 Macro values (Cal, P, C, F)
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  _iconText(
                    Icons.local_fire_department,
                    'Cal: ${cal.toStringAsFixed(1)}',
                    Colors.orange,
                  ),
                  _iconText(
                    Icons.fitness_center,
                    'P: ${p.toStringAsFixed(2)}g',
                    Colors.green,
                  ),
                  _iconText(
                    Icons.bubble_chart,
                    'C: ${c.toStringAsFixed(2)}g',
                    Colors.blue,
                  ),
                  _iconText(
                    Icons.water_drop,
                    'F: ${f.toStringAsFixed(2)}g',
                    Colors.purple,
                  ),
                ],
              ),

              // 🔹 Cost display
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  _iconText(
                    Icons.payments,
                    r['cost_per_unit'] == null || r['cost_per_unit'] == 0
                        ? 'Cost: —'
                        : 'Cost: Rs ${r['cost_per_unit'].toStringAsFixed(3)}',
                    Colors.deepPurple,
                  ),
                ],
              ),

              const SizedBox(height: 6),

              // 🔹 Sodium / Calcium / Iron
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  _iconText(
                    Icons.grain,
                    'Na: ${(r['sodium_mg'] ?? 0).toString()}mg',
                    Colors.teal,
                  ),
                  _iconText(
                    Icons.health_and_safety,
                    'Ca: ${(r['calcium_mg'] ?? 0).toString()}mg',
                    Colors.indigo,
                  ),
                  _iconText(
                    Icons.bloodtype,
                    'Fe: ${(r['iron_mg'] ?? 0).toString()}mg',
                    Colors.brown,
                  ),
                ],
              ),

              // ⭐ Ingredient rating row (only when a client is selected)
              // TEMP TEST: always show rating row to check UI
              buildIngredientRatingRow(
                id: id,
                ingredientName: ingredientName,
                currentRating: currentRating,
              ),
              if (totalMacro > 0) ...[
                const SizedBox(height: 8),
                const Text(
                  'Macro ratio (per 100g):',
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
              ],
            ],
          ),
        ),
      ),
    );
  }

  // ------------------ CLIENT MODE BAR (switch + client dropdown) ------------------
  Widget _buildClientModeBar() {
    // ✅ Client lock: no switch, no picker, no other clients visible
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

    // ✅ Admin version (your existing UI)
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      child: Row(
        children: [
          Switch(
            value: _clientMode,
            onChanged: (val) async {
              setState(() {
                _clientMode = val;
                if (!val) {
                  _clientIngredientRatings.clear();
                }
              });

              if (val && _selectedClientId != null) {
                await _loadIngredientRatingsForClient(_selectedClientId!);
              }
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
                onTap: _pickClientForRating,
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
  } // BULK TOOLBAR + HELPERS
  // ======================================================

  Widget _buildBulkToolbar() {
    return Positioned(
      left: 12,
      right: 12,
      bottom: 16,
      child: Card(
        elevation: 6,
        color: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              Text(
                '${_selected.length} of ${_filtered.length} selected',
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  color: Colors.black54,
                ),
              ),
              TextButton.icon(
                onPressed: _bulkSetCategory,
                icon: const Icon(Icons.category),
                label: const Text('Category'),
              ),
              TextButton.icon(
                onPressed: _bulkSetStorage,
                icon: const Icon(Icons.inventory_2),
                label: const Text('Storage'),
              ),
              TextButton.icon(
                onPressed: _bulkSetVendor,
                icon: const Icon(Icons.store),
                label: const Text('Vendor'),
              ),
              TextButton.icon(
                onPressed: _bulkDelete,
                icon: const Icon(Icons.delete_forever, color: Colors.redAccent),
                label: const Text('Delete'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _bulkSetCategory() async {
    final picked = await _pickFromList('Set Category', _categories);
    if (picked == null) return;
    await _sb
        .from('ingredients_uuid')
        .update({'category': picked})
        .in_('id', _selected.toList());
    _toggleSelectMode(false);
    await _load();
  }

  Future<void> _bulkSetStorage() async {
    final picked = await _pickFromList('Set Storage', _storageTypes);
    if (picked == null) return;
    await _sb
        .from('ingredients_uuid')
        .update({'storage_type': picked})
        .in_('id', _selected.toList());
    _toggleSelectMode(false);
    await _load();
  }

  Future<void> _bulkSetVendor() async {
    if (_vendors.isEmpty) {
      await _loadVendors(); // ensure vendor list is loaded
    }

    final picked = await _pickFromList('Set Vendor', _vendors);
    if (picked == null) return;

    try {
      await _sb
          .from('ingredients_uuid')
          .update({'vendor_id': picked})
          .in_('id', _selected.toList());
      _toggleSelectMode(false);
      await _load();
      _toast('Vendor updated for selected ingredients');
    } catch (e) {
      _toast('Failed to update vendor: $e');
    }
  }

  Future<void> _bulkDelete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete selected?'),
        content: Text('Delete ${_selected.length} ingredients?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    await _sb.from('ingredients_uuid').delete().in_('id', _selected.toList());
    _toggleSelectMode(false);
    await _load();
  }

  Future<String?> _pickFromList(String title, List<String> options) async {
    String? selected;
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Wrap(
          spacing: 8,
          children: options
              .map(
                (o) => ChoiceChip(
                  label: Text(o),
                  selected: selected == o,
                  onSelected: (sel) {
                    selected = sel ? o : null;
                    (ctx as Element).markNeedsBuild();
                  },
                ),
              )
              .toList(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, selected),
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    return selected;
  }

  Widget _buildFilterChip(
    String label,
    String? value,
    List<String> options,
    Function(String?) onSelected,
  ) {
    return FilterChip(
      label: Text(
        value == null ? label : '$label: $value',
        style: TextStyle(
          color: value == null ? Colors.black54 : Colors.deepPurple,
        ),
      ),
      selected: value != null,
      selectedColor: Colors.deepPurple.shade50,
      onSelected: (_) async {
        final result = await _pickFromList('Select $label', options);
        if (result != null) onSelected(result);
      },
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

  Widget _macroSegment(String label, double percent, Color color) {
    return Expanded(
      flex: percent.clamp(0, 100).round(),
      child: Container(
        height: 18,
        color: color.withOpacity(0.9),
        alignment: Alignment.center,
        child: Text(
          '${percent.toStringAsFixed(0)}%',
          style: const TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
      ),
    );
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }
}
