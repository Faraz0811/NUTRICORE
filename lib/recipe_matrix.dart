import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter/services.dart';
import 'dart:async';
import 'dart:html' as html; // ignore: avoid_web_libraries_in_flutter
import 'dart:typed_data';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

class RecipeMatrixPage extends StatefulWidget {
  const RecipeMatrixPage({super.key});

  @override
  State<RecipeMatrixPage> createState() => _RecipeMatrixPageState();
}

class _RecipeMatrixPageState extends State<RecipeMatrixPage> {
  final _sb = Supabase.instance.client;
  final ScrollController _ingListCtrl = ScrollController();
  final ScrollController _dishListCtrl = ScrollController();
  // ✅ Matrix scroll sync controllers (for sticky left column + sticky header)
  final ScrollController _mxHHeaderCtrl =
      ScrollController(); // header row (ingredients)
  final ScrollController _mxHBodyCtrl =
      ScrollController(); // body grid (ingredients)
  final ScrollController _mxVLeftCtrl = ScrollController(); // left dish column
  final ScrollController _mxVBodyCtrl = ScrollController(); // body grid

  bool _syncingH = false;
  bool _syncingV = false;
  bool _allowPopOnce = false;

  // ---------- Raw data ----------
  List<Map<String, dynamic>> _allDishes = [];
  List<Map<String, dynamic>> _allIngredients = [];

  // ---------- Loading ----------
  bool _loading = true;
  String? _error;

  // ---------- Dish filters ----------
  final TextEditingController _dishSearchCtrl = TextEditingController();
  String? _dishChef;
  String? _dishMeal;
  String? _dishCuisine;

  // ---------- Ingredient filters ----------
  final TextEditingController _ingSearchCtrl = TextEditingController();
  String? _ingCategory;
  String? _ingStorage;
  String? _ingVendor;

  // ---------- Options (built from data) ----------
  final List<String> _chefOptions = [];
  final List<String> _mealOptions = [];
  final List<String> _cuisineOptions = [];

  final List<String> _categoryOptions = [];
  final List<String> _storageOptions = [];
  final List<String> _vendorOptions = [];

  // ---------- Selection ----------
  final Set<String> _selectedDishIds = {};
  final Set<String> _selectedIngredientIds = {};

  // ---------- Matrix values ----------
  // key: "dishId::ingredientId" -> quantity
  final Map<String, double> _qtyByPair = {};

  bool _matrixLoaded = false;

  String _pairKey(String dishId, String ingId) => '$dishId::$ingId';
  // ======================================================
  // NUTRITION TOTALS (Dish-level columns in the matrix)
  // Pulled from v_dishes_for_app (same as dish page)
  // Values shown are TOTALS for "Entry servings"
  // ======================================================
  static const List<_MacroCol> _macroCols = [
    _MacroCol(field: 'cal_per_serv', header: 'kcal', decimals: 0),
    _MacroCol(field: 'protein_per_serv', header: 'P (g)', decimals: 1),
    _MacroCol(field: 'carbs_per_serv', header: 'C (g)', decimals: 1),
    _MacroCol(field: 'fat_per_serv', header: 'F (g)', decimals: 1),
    _MacroCol(field: 'sodium_mg_per_serv', header: 'Na (mg)', decimals: 0),
  ];

  // Quick lookup caches (avoid linear searches in big selections)
  final Map<String, Map<String, dynamic>> _dishById = {};
  final Map<String, Map<String, dynamic>> _ingById = {};

  double _num(dynamic v) {
    if (v == null) return 0.0;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? 0.0;
  }

  double _dishPerServ(String dishId, String field) {
    return _num(_dishById[dishId]?[field]);
  }

  String _dishMacroText(String dishId, _MacroCol col) {
    final entryServ = _entryServings <= 0 ? 1 : _entryServings;
    final total = _dishPerServ(dishId, col.field) * entryServ;
    return total.toStringAsFixed(col.decimals);
  }

  @override
  void initState() {
    super.initState();
    _wireMatrixScrollSync(); // ✅ add this line
    _loadAll();
  }

  void _wireMatrixScrollSync() {
    // Horizontal sync: header <-> body
    _mxHHeaderCtrl.addListener(() {
      if (_syncingH) return;
      if (!_mxHBodyCtrl.hasClients || !_mxHHeaderCtrl.hasClients) return;

      _syncingH = true;
      final target = _mxHHeaderCtrl.offset.clamp(
        0.0,
        _mxHBodyCtrl.position.maxScrollExtent,
      );
      _mxHBodyCtrl.jumpTo(target);
      _syncingH = false;
    });

    _mxHBodyCtrl.addListener(() {
      if (_syncingH) return;
      if (!_mxHHeaderCtrl.hasClients || !_mxHBodyCtrl.hasClients) return;

      _syncingH = true;
      final target = _mxHBodyCtrl.offset.clamp(
        0.0,
        _mxHHeaderCtrl.position.maxScrollExtent,
      );
      _mxHHeaderCtrl.jumpTo(target);
      _syncingH = false;
    });

    // Vertical sync: left dish column <-> body grid
    _mxVLeftCtrl.addListener(() {
      if (_syncingV) return;
      if (!_mxVBodyCtrl.hasClients || !_mxVLeftCtrl.hasClients) return;

      _syncingV = true;
      final target = _mxVLeftCtrl.offset.clamp(
        0.0,
        _mxVBodyCtrl.position.maxScrollExtent,
      );
      _mxVBodyCtrl.jumpTo(target);
      _syncingV = false;
    });

    _mxVBodyCtrl.addListener(() {
      if (_syncingV) return;
      if (!_mxVLeftCtrl.hasClients || !_mxVBodyCtrl.hasClients) return;

      _syncingV = true;
      final target = _mxVBodyCtrl.offset.clamp(
        0.0,
        _mxVLeftCtrl.position.maxScrollExtent,
      );
      _mxVLeftCtrl.jumpTo(target);
      _syncingV = false;
    });
  }

  @override
  void dispose() {
    _dishSearchCtrl.dispose();
    _ingSearchCtrl.dispose();
    _ingListCtrl.dispose();
    _dishListCtrl.dispose();
    _mxHHeaderCtrl.dispose();
    _mxHBodyCtrl.dispose();
    _mxVLeftCtrl.dispose();
    _mxVBodyCtrl.dispose();
    _entryServCtrl.dispose();
    super.dispose();
  }

  // ------------------------------
  // LOAD ALL DISHES + INGREDIENTS
  // ------------------------------
  Future<void> _loadAll() async {
    setState(() {
      _loading = true;
      _error = null;
      _matrixLoaded = false;
      _qtyByPair.clear();
    });

    try {
      // Dishes from your view used in AddDishSelectionPage
      final dishRows = await _sb
          .from('v_dishes_for_app')
          .select(
            'id, name, total_servings, chef_names, meal_types, cuisine_tags, '
            'cal_per_serv, protein_per_serv, carbs_per_serv, fat_per_serv, '
            'fiber_per_serv, sodium_mg_per_serv, calcium_mg_per_serv, iron_mg_per_serv',
          )
          .order('name', ascending: true);

      _allDishes = List<Map<String, dynamic>>.from(dishRows as List);

      // Cache dish rows by id (fast lookup for names + macros)
      _dishById
        ..clear()
        ..addEntries(
          _allDishes
              .map((d) {
                final id = (d['id'] ?? '').toString();
                return MapEntry(id, d);
              })
              .where((e) => e.key.isNotEmpty),
        );

      // Dish id -> dish total_servings
      _dishServingsById
        ..clear()
        ..addEntries(
          _allDishes.map((d) {
            final id = (d['id'] ?? '').toString();
            final raw = d['total_servings'];
            final s = (raw is num)
                ? raw.toInt()
                : int.tryParse(raw?.toString() ?? '') ?? 1;
            return MapEntry(id, s <= 0 ? 1 : s);
          }),
        );

      // Ingredients from your ingredients table
      final ingRows = await _sb
          .from('ingredients_uuid')
          .select(
            'id, ingredient_name, category, categories, storage_type, vendor_id, vendor_ids',
          )
          .order('ingredient_name', ascending: true);

      _allIngredients = List<Map<String, dynamic>>.from(ingRows as List);

      // Cache ingredients by id (fast lookup for header names)
      _ingById
        ..clear()
        ..addEntries(
          _allIngredients
              .map((r) {
                final id = (r['id'] ?? '').toString();
                return MapEntry(id, r);
              })
              .where((e) => e.key.isNotEmpty),
        );

      _buildOptionsFromData();

      if (!mounted) return;
      setState(() {});
    } catch (e) {
      _error = 'Load failed: $e';
    } finally {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  void _buildOptionsFromData() {
    // dish options
    final chefs = <String>{};
    final meals = <String>{};
    final cuisines = <String>{};

    for (final d in _allDishes) {
      for (final c in ((d['chef_names'] as List?) ?? const [])) {
        final s = (c ?? '').toString().trim();
        if (s.isNotEmpty) chefs.add(s);
      }
      for (final m in ((d['meal_types'] as List?) ?? const [])) {
        final s = (m ?? '').toString().trim();
        if (s.isNotEmpty) meals.add(s);
      }
      for (final cu in ((d['cuisine_tags'] as List?) ?? const [])) {
        final s = (cu ?? '').toString().trim();
        if (s.isNotEmpty) cuisines.add(s);
      }
    }

    _chefOptions
      ..clear()
      ..addAll(
        chefs.toList()
          ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase())),
      );

    _mealOptions
      ..clear()
      ..addAll(
        meals.toList()
          ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase())),
      );

    _cuisineOptions
      ..clear()
      ..addAll(
        cuisines.toList()
          ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase())),
      );

    // ingredient options
    final cats = <String>{};
    final stos = <String>{};
    final vends = <String>{};

    for (final r in _allIngredients) {
      for (final c in _rowCategories(r)) {
        final s = c.trim();
        if (s.isNotEmpty) cats.add(s);
      }

      final st = (r['storage_type'] ?? '').toString().trim();
      if (st.isNotEmpty) stos.add(st);

      // vendor_id in your app appears to hold vendor name string (and vendor_ids may be a list)
      final v1 = (r['vendor_id'] ?? '').toString().trim();
      if (v1.isNotEmpty) vends.add(v1);

      if (r['vendor_ids'] is List) {
        for (final v in (r['vendor_ids'] as List)) {
          final s = (v ?? '').toString().trim();
          if (s.isNotEmpty) vends.add(s);
        }
      }
    }

    _categoryOptions
      ..clear()
      ..addAll(
        cats.toList()
          ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase())),
      );

    _storageOptions
      ..clear()
      ..addAll(
        stos.toList()
          ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase())),
      );

    _vendorOptions
      ..clear()
      ..addAll(
        vends.toList()
          ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase())),
      );
  }

  List<String> _rowCategories(Map<String, dynamic> r) {
    final out = <String>[];
    if (r['categories'] is List) {
      for (final e in (r['categories'] as List)) {
        final s = (e ?? '').toString().trim();
        if (s.isNotEmpty) out.add(s);
      }
    }
    if (out.isEmpty) {
      final single = (r['category'] ?? '').toString().trim();
      if (single.isNotEmpty) out.add(single);
    }
    return out;
  }

  // ------------------------------
  // FILTERED LISTS
  // ------------------------------
  List<Map<String, dynamic>> get _filteredDishes {
    final q = _dishSearchCtrl.text.trim().toLowerCase();

    return _allDishes.where((d) {
      final name = (d['name'] ?? '').toString().toLowerCase();

      final chefs = ((d['chef_names'] as List?) ?? const [])
          .map((e) => (e ?? '').toString().trim().toLowerCase())
          .where((s) => s.isNotEmpty)
          .toList();

      final meals = ((d['meal_types'] as List?) ?? const [])
          .map((e) => (e ?? '').toString().trim().toLowerCase())
          .where((s) => s.isNotEmpty)
          .toList();

      final cuisines = ((d['cuisine_tags'] as List?) ?? const [])
          .map((e) => (e ?? '').toString().trim().toLowerCase())
          .where((s) => s.isNotEmpty)
          .toList();

      final qOk =
          q.isEmpty ||
          name.contains(q) ||
          chefs.any((c) => c.contains(q)) ||
          cuisines.any((c) => c.contains(q));
      final chefOk =
          (_dishChef == null) ||
          chefs.any((c) => c == _dishChef!.toLowerCase());
      final mealOk =
          (_dishMeal == null) ||
          meals.any((m) => m == _dishMeal!.toLowerCase());
      final cuisineOk =
          (_dishCuisine == null) ||
          cuisines.any((c) => c == _dishCuisine!.toLowerCase());

      return qOk && chefOk && mealOk && cuisineOk;
    }).toList();
  }

  List<Map<String, dynamic>> get _filteredIngredients {
    final q = _ingSearchCtrl.text.trim().toLowerCase();

    return _allIngredients.where((r) {
      final name = (r['ingredient_name'] ?? '').toString().trim().toLowerCase();

      final cats = _rowCategories(
        r,
      ).map((c) => c.trim().toLowerCase()).toList();
      final storage = (r['storage_type'] ?? '').toString().trim().toLowerCase();

      final vendors = <String>{
        (r['vendor_id'] ?? '').toString().trim().toLowerCase(),
        if (r['vendor_ids'] is List)
          ...((r['vendor_ids'] as List)
              .map((e) => (e ?? '').toString().trim().toLowerCase())
              .where((s) => s.isNotEmpty)),
      }.where((s) => s.isNotEmpty).toList();

      final qOk =
          q.isEmpty || name.contains(q) || vendors.any((v) => v.contains(q));
      final catOk =
          (_ingCategory == null) ||
          cats.any((c) => c == _ingCategory!.toLowerCase());
      final stoOk =
          (_ingStorage == null) || storage == _ingStorage!.toLowerCase();
      final venOk =
          (_ingVendor == null) ||
          vendors.any((v) => v == _ingVendor!.toLowerCase());

      return qOk && catOk && stoOk && venOk;
    }).toList();
  }

  // ------------------------------
  // LOAD MATRIX VALUES (existing recipes)
  // ------------------------------
  Future<void> _loadMatrix() async {
    if (_selectedDishIds.isEmpty || _selectedIngredientIds.isEmpty) {
      _toast('Select at least 1 dish and 1 ingredient');
      return;
    }

    setState(() {
      _matrixLoaded = false;
      _qtyByPair.clear();
    });

    try {
      final rows = await _sb
          .from('dishes_recipe')
          .select('dish_id, ingredient_id, quantity')
          .in_('dish_id', _selectedDishIds.toList())
          .in_('ingredient_id', _selectedIngredientIds.toList());

      for (final r in List<Map<String, dynamic>>.from(rows as List)) {
        final dishId = (r['dish_id'] ?? '').toString();
        final ingId = (r['ingredient_id'] ?? '').toString();
        final qty = (r['quantity'] as num?)?.toDouble() ?? 0.0;

        if (dishId.isEmpty || ingId.isEmpty) continue;
        _qtyByPair[_pairKey(dishId, ingId)] = qty;
      }

      if (!mounted) return;
      setState(() => _matrixLoaded = true);
    } catch (e) {
      _toast('Failed to load matrix: $e');
    }
  }

  // ✅ Servings entry mode
  int _entryServings = 1;
  final TextEditingController _entryServCtrl = TextEditingController(text: '1');

  // Dish id -> dish total_servings
  final Map<String, int> _dishServingsById = {};
  // ------------------------------
  // EDIT A CELL
  // ------------------------------
  Future<void> _editCell({
    required String dishId,
    required String dishName,
    required String ingId,
    required String ingName,
  }) async {
    final key = _pairKey(dishId, ingId);
    final stored = _qtyByPair[key]; // stored in DB units
    final dishServ = (_dishServingsById[dishId] ?? 1);
    final displayQty = (stored == null)
        ? null
        : (stored * (_entryServings / dishServ));

    final ctrl = TextEditingController(
      text: displayQty?.toStringAsFixed(3) ?? '',
    );
    final result = await showDialog<String?>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('$dishName  •  $ingName'),
        content: TextField(
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Quantity (grams) for $_entryServings servings',
            helperText: 'Dish base servings: $dishServ (auto-scaled on save)',
            hintText: 'Leave empty to clear',
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, ''), // clear
            child: const Text('Clear'),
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

    final txt = result.trim();
    final parsed = txt.isEmpty
        ? null
        : double.tryParse(txt.replaceAll(',', '.'));

    try {
      if (parsed == null || parsed <= 0) {
        // delete row
        await _sb.from('dishes_recipe').delete().match({
          'dish_id': dishId,
          'ingredient_id': ingId,
        });
        setState(() {
          _qtyByPair.remove(key);
        });
      } else {
        // ✅ Convert "entered qty for entry servings" -> "stored qty for dish base servings"
        final entryServ = _entryServings <= 0 ? 1 : _entryServings; // safety
        final storedQty = parsed * (dishServ / entryServ);

        final storedRounded = double.parse(storedQty.toStringAsFixed(3));

        await _sb.from('dishes_recipe').upsert({
          'dish_id': dishId,
          'ingredient_id': ingId,
          'quantity': storedRounded, // ✅ store base-servings quantity
        }, onConflict: 'dish_id,ingredient_id');

        setState(() {
          _qtyByPair[key] =
              storedRounded; // ✅ keep in-memory stored value consistent
        });
      }
    } catch (e) {
      _toast('Save failed: $e');
    }
  }

  // ------------------------------
  // UI HELPERS
  // ------------------------------
  Future<String?> _pickFromList(String title, List<String> options) async {
    if (options.isEmpty) {
      _toast('No options found');
      return null;
    }

    String? selected;
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 420,
          height: 420,
          child: ListView.builder(
            itemCount: options.length,
            itemBuilder: (_, i) {
              final v = options[i];
              return ListTile(
                title: Text(v),
                trailing: selected == v ? const Icon(Icons.check) : null,
                onTap: () {
                  selected = v;
                  Navigator.pop(ctx);
                },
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
      ),
    );

    return selected;
  }

  Widget _chip({
    required String label,
    required String? value,
    required VoidCallback onPick,
    required VoidCallback onClear,
  }) {
    return FilterChip(
      label: Text(value == null ? label : '$label: $value'),
      selected: value != null,
      selectedColor: Colors.deepPurple.shade50,
      onSelected: (_) => onPick(),
      avatar: value == null
          ? null
          : GestureDetector(
              onTap: onClear,
              child: const Icon(Icons.close, size: 16),
            ),
    );
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _exportMatrixPdf() async {
    if (_selectedDishIds.isEmpty || _selectedIngredientIds.isEmpty) {
      _toast('Select dishes + ingredients first');
      return;
    }
    if (!_matrixLoaded) {
      await _loadMatrix();
      if (!_matrixLoaded) return;
    }

    final dishIds = _selectedDishIds.toList()
      ..sort(
        (a, b) => _dishNameById(
          a,
        ).toLowerCase().compareTo(_dishNameById(b).toLowerCase()),
      );

    final ingIds = _selectedIngredientIds.toList()
      ..sort(
        (a, b) => _ingNameById(
          a,
        ).toLowerCase().compareTo(_ingNameById(b).toLowerCase()),
      );

    // ✅ Chunk ingredient columns so PDF stays readable
    const int maxIngColsPerPage = 7; // macros are added too

    final pdf = pw.Document();
    final now = DateTime.now();

    // filter summary
    final filters = <String>[];
    if (_dishChef != null) filters.add('Chef: $_dishChef');
    if (_dishMeal != null) filters.add('Meal: $_dishMeal');
    if (_dishCuisine != null) filters.add('Cuisine: $_dishCuisine');
    if (_ingCategory != null) filters.add('Category: $_ingCategory');
    if (_ingStorage != null) filters.add('Storage: $_ingStorage');
    if (_ingVendor != null) filters.add('Vendor: $_ingVendor');
    final filterSummary = filters.isEmpty ? 'No filters' : filters.join(' • ');

    for (int start = 0; start < ingIds.length; start += maxIngColsPerPage) {
      final chunk = ingIds.sublist(
        start,
        (start + maxIngColsPerPage > ingIds.length)
            ? ingIds.length
            : start + maxIngColsPerPage,
      );

      // Build table rows for this chunk
      final headers = <String>[
        'Dish',
        ..._macroCols.map((c) => c.header),
        ...chunk.map(_ingNameById),
      ];

      final data = <List<String>>[];

      for (final dishId in dishIds) {
        final row = <String>[];
        row.add(_dishNameById(dishId));

        // Macros (totals for entry servings)
        for (final mc in _macroCols) {
          row.add(_dishMacroText(dishId, mc));
        }

        // Ingredient quantities
        for (final ingId in chunk) {
          final stored = _qtyByPair[_pairKey(dishId, ingId)];
          final dishServ = (_dishServingsById[dishId] ?? 1);

          final display = (stored == null || stored <= 0)
              ? null
              : stored * (_entryServings / dishServ);

          row.add(display == null ? '' : display.toStringAsFixed(3));
        }

        data.add(row);
      }

      pdf.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4.landscape,
          margin: const pw.EdgeInsets.all(18),
          build: (ctx) => [
            pw.Text(
              'NutriCore — Recipe Matrix',
              style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 4),
            pw.Text('Exported: $now', style: const pw.TextStyle(fontSize: 9)),
            pw.Text(filterSummary, style: const pw.TextStyle(fontSize: 9)),
            pw.SizedBox(height: 8),
            pw.Text(
              'Entry servings: $_entryServings  •  Macros shown are totals for entry servings',
              style: const pw.TextStyle(fontSize: 9),
            ),
            pw.SizedBox(height: 10),
            pw.Table.fromTextArray(
              headers: headers,
              data: data,
              headerStyle: pw.TextStyle(
                fontSize: 9,
                fontWeight: pw.FontWeight.bold,
              ),
              cellStyle: const pw.TextStyle(fontSize: 8),
              headerDecoration: const pw.BoxDecoration(
                color: PdfColors.grey300,
              ),
              cellPadding: const pw.EdgeInsets.symmetric(
                horizontal: 4,
                vertical: 3,
              ),
              border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
            ),
          ],
        ),
      );
    }

    final bytes = await pdf.save();

    final ts =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}';
    final fileName = 'recipe_matrix_$ts.pdf';

    final blob = html.Blob([bytes], 'application/pdf');
    final url = html.Url.createObjectUrlFromBlob(blob);

    html.AnchorElement(href: url)
      ..setAttribute('download', fileName)
      ..click();

    Timer(const Duration(seconds: 4), () {
      html.Url.revokeObjectUrl(url);
    });

    _toast('PDF downloaded (includes macros).');
  }

  String _dishNameById(String id) {
    final m = _dishById[id];
    return (m?['name'] ?? 'Dish').toString();
  }

  // ---------- Web download helper ----------
  void _downloadTextWeb(
    String text,
    String filename, {
    String mime = 'text/plain',
  }) {
    final bytes = Uint8List.fromList(text.codeUnits);
    final blob = html.Blob([bytes], mime);
    final url = html.Url.createObjectUrlFromBlob(blob);

    final anchor = html.AnchorElement(href: url)
      ..setAttribute('download', filename)
      ..click();

    Timer(const Duration(seconds: 2), () {
      html.Url.revokeObjectUrl(url);
    });
  }

  // ---------- Build TSV (Excel-friendly) ----------
  String _safeTsv(String s) {
    // Avoid breaking the file with tabs/newlines
    return s.replaceAll('\t', ' ').replaceAll('\n', ' ').replaceAll('\r', ' ');
  }

  String _buildMatrixTsv() {
    final dishIds = _selectedDishIds.toList()
      ..sort(
        (a, b) => _dishNameById(
          a,
        ).toLowerCase().compareTo(_dishNameById(b).toLowerCase()),
      );

    final ingIds = _selectedIngredientIds.toList()
      ..sort(
        (a, b) => _ingNameById(
          a,
        ).toLowerCase().compareTo(_ingNameById(b).toLowerCase()),
      );

    final lines = <String>[];

    // Header: Dish + Macros + Ingredients
    lines.add(
      [
        _safeTsv('Dish'),
        ..._macroCols.map((c) => _safeTsv(c.header)),
        ...ingIds.map((id) => _safeTsv(_ingNameById(id))),
      ].join('\t'),
    );

    // Rows
    for (final dishId in dishIds) {
      final row = <String>[];
      row.add(_safeTsv(_dishNameById(dishId)));

      // Macro totals for entry servings
      for (final mc in _macroCols) {
        row.add(_dishMacroText(dishId, mc));
      }

      // Ingredient quantities
      for (final ingId in ingIds) {
        final key = _pairKey(dishId, ingId);
        final stored = _qtyByPair[key];
        final dishServ = (_dishServingsById[dishId] ?? 1);

        final display = (stored == null || stored <= 0)
            ? null
            : stored * (_entryServings / dishServ);

        row.add(display == null ? '' : display.toStringAsFixed(3));
      }

      lines.add(row.join('\t'));
    }

    return lines.join('\n');
  }

  Future<void> _downloadMatrixTsvFile() async {
    if (_selectedDishIds.isEmpty || _selectedIngredientIds.isEmpty) {
      _toast('Select dishes + ingredients first');
      return;
    }
    if (!_matrixLoaded) {
      await _loadMatrix();
      if (!_matrixLoaded) return;
    }

    final now = DateTime.now();
    final ts =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}';

    final fileName = 'recipe_matrix_$ts.tsv';
    final tsv = _buildMatrixTsv();

    _downloadTextWeb(tsv, fileName, mime: 'text/tab-separated-values');
    _toast('Downloaded TSV. Send this file on WhatsApp as a document.');
  }

  String _csvEscape(String s) => '"${s.replaceAll('"', '""')}"';

  Future<void> _exportMatrixCsvToClipboard() async {
    if (_selectedDishIds.isEmpty || _selectedIngredientIds.isEmpty) {
      _toast('Select dishes + ingredients first');
      return;
    }

    // Ensure values are loaded
    if (!_matrixLoaded) {
      await _loadMatrix();
      if (!_matrixLoaded) return;
    }

    final dishIds = _selectedDishIds.toList()
      ..sort(
        (a, b) => _dishNameById(
          a,
        ).toLowerCase().compareTo(_dishNameById(b).toLowerCase()),
      );

    final ingIds = _selectedIngredientIds.toList()
      ..sort(
        (a, b) => _ingNameById(
          a,
        ).toLowerCase().compareTo(_ingNameById(b).toLowerCase()),
      );

    final lines = <String>[];

    // Header: Dish + Macros + Ingredients
    lines.add(
      [
        _csvEscape('Dish'),
        ..._macroCols.map((c) => _csvEscape(c.header)),
        ...ingIds.map((id) => _csvEscape(_ingNameById(id))),
      ].join(','),
    );

    // Rows
    for (final dishId in dishIds) {
      final row = <String>[];
      row.add(_csvEscape(_dishNameById(dishId)));

      // Macro totals for entry servings
      for (final mc in _macroCols) {
        row.add(_dishMacroText(dishId, mc));
      }

      // Ingredient quantities
      for (final ingId in ingIds) {
        final key = _pairKey(dishId, ingId);
        final stored = _qtyByPair[key];
        final dishServ = (_dishServingsById[dishId] ?? 1);

        final display = (stored == null || stored <= 0)
            ? null
            : stored * (_entryServings / dishServ);

        row.add(display == null ? '' : display.toStringAsFixed(3));
      }

      lines.add(row.join(','));
    }

    final csv = lines.join('\n');

    await Clipboard.setData(ClipboardData(text: csv));
    _toast('Matrix CSV copied (includes macros). Paste into Excel/Sheets.');
  }

  String _ingNameById(String id) {
    final m = _ingById[id];
    return (m?['ingredient_name'] ?? 'Ingredient').toString();
  }

  // ------------------------------
  // BUILD MATRIX WIDGET
  // ------------------------------
  Widget _buildMatrix() {
    if (_selectedDishIds.isEmpty || _selectedIngredientIds.isEmpty) {
      return const Center(
        child: Text('Select dishes + ingredients to build matrix.'),
      );
    }

    if (!_matrixLoaded) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Matrix not loaded yet.'),
            const SizedBox(height: 8),
            ElevatedButton.icon(
              onPressed: _loadMatrix,
              icon: const Icon(Icons.grid_on),
              label: const Text('Load Matrix'),
            ),
          ],
        ),
      );
    }

    final dishIds = _selectedDishIds.toList()
      ..sort(
        (a, b) => _dishNameById(
          a,
        ).toLowerCase().compareTo(_dishNameById(b).toLowerCase()),
      );

    final ingIds = _selectedIngredientIds.toList()
      ..sort(
        (a, b) => _ingNameById(
          a,
        ).toLowerCase().compareTo(_ingNameById(b).toLowerCase()),
      );

    // widths
    // widths
    const double dishColWidth = 240;
    const double macroColWidth = 92;
    const double rightBorderWidth = 1; // BorderSide default width is 1.0

    // ✅ Add 1px because the right border consumes layout space
    final double leftColWidth =
        dishColWidth + (_macroCols.length * macroColWidth) + rightBorderWidth;

    const double cellWidth = 140; // each ingredient column
    const double rowHeight = 44;
    final gridWidth = ingIds.length * cellWidth;

    return Column(
      children: [
        // ====== HEADER ROW (sticky) ======
        Material(
          elevation: 2,
          color: Colors.grey.shade100,
          child: Container(
            height: rowHeight,
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Colors.black12)),
            ),
            child: Row(
              children: [
                // top-left fixed header (Dish + Macro headers)
                Container(
                  width: leftColWidth,
                  decoration: const BoxDecoration(
                    border: Border(right: BorderSide(color: Colors.black12)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: dishColWidth,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        alignment: Alignment.centerLeft,
                        child: const Text(
                          'Dish ↓',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                      for (final col in _macroCols)
                        Container(
                          width: macroColWidth,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          alignment: Alignment.centerRight,
                          child: Text(
                            col.header,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                    ],
                  ),
                ),

                // Ingredient headers (h-scroll)
                Expanded(
                  child: Scrollbar(
                    controller: _mxHHeaderCtrl,
                    thumbVisibility: true,
                    child: SingleChildScrollView(
                      controller: _mxHHeaderCtrl,
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(
                        width: gridWidth,
                        child: Row(
                          children: [
                            for (final ingId in ingIds)
                              Container(
                                width: cellWidth,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  _ingNameById(ingId),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),

        // ====== BODY ======
        Expanded(
          child: Row(
            children: [
              // Left fixed dish+macro columns (vertical scroll only)
              SizedBox(
                width: leftColWidth,
                child: Scrollbar(
                  controller: _mxVLeftCtrl,
                  thumbVisibility: true,
                  child: ListView.builder(
                    controller: _mxVLeftCtrl,
                    itemCount: dishIds.length,
                    itemExtent: rowHeight,
                    itemBuilder: (_, i) {
                      final dishId = dishIds[i];

                      return Container(
                        decoration: const BoxDecoration(
                          border: Border(
                            bottom: BorderSide(color: Colors.black12),
                            right: BorderSide(color: Colors.black12),
                          ),
                          color: Colors.white,
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: dishColWidth,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              alignment: Alignment.centerLeft,
                              child: Text(
                                _dishNameById(dishId),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),

                            // Nutrition totals (for entry servings)
                            for (final col in _macroCols)
                              Container(
                                width: macroColWidth,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                                alignment: Alignment.centerRight,
                                child: Text(
                                  _dishMacroText(dishId, col),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: Colors.deepPurple,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),

              // Right ingredient grid (horizontal + vertical)
              Expanded(
                child: Scrollbar(
                  controller: _mxHBodyCtrl,
                  thumbVisibility: true,
                  child: SingleChildScrollView(
                    controller: _mxHBodyCtrl,
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: gridWidth,
                      child: Scrollbar(
                        controller: _mxVBodyCtrl,
                        thumbVisibility: true,
                        child: ListView.builder(
                          controller: _mxVBodyCtrl,
                          itemCount: dishIds.length,
                          itemExtent: rowHeight,
                          itemBuilder: (_, rowIndex) {
                            final dishId = dishIds[rowIndex];
                            final dishName = _dishNameById(dishId);

                            return Container(
                              decoration: const BoxDecoration(
                                border: Border(
                                  bottom: BorderSide(color: Colors.black12),
                                ),
                                color: Colors.white,
                              ),
                              child: Row(
                                children: [
                                  for (final ingId in ingIds)
                                    _matrixCell(
                                      dishId: dishId,
                                      dishName: dishName,
                                      ingId: ingId,
                                      ingName: _ingNameById(ingId),
                                      width: cellWidth,
                                    ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _matrixCell({
    required String dishId,
    required String dishName,
    required String ingId,
    required String ingName,
    required double width,
  }) {
    final key = _pairKey(dishId, ingId);

    // ✅ Stored in DB units (base servings for that dish)
    final double? stored = _qtyByPair[key];

    // ✅ Dish base servings (from v_dishes_for_app.total_servings)
    final int dishServRaw = _dishServingsById[dishId] ?? 1;
    final int dishServ = dishServRaw <= 0 ? 1 : dishServRaw;

    // ✅ Entry servings (what you type in the UI)
    final int entryServRaw = _entryServings;
    final int entryServ = entryServRaw <= 0 ? 1 : entryServRaw;

    // ✅ Display value = scaled to entry servings
    final double? display = (stored == null || stored <= 0)
        ? null
        : stored * (entryServ / dishServ);

    final bool hasValue = display != null && display > 0;

    return InkWell(
      onTap: () => _editCell(
        dishId: dishId,
        dishName: dishName,
        ingId: ingId,
        ingName: ingName,
      ),
      child: Container(
        width: width,
        height: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          color: hasValue
              ? Colors.deepPurple.withOpacity(0.06)
              : Colors.transparent,
          border: const Border(left: BorderSide(color: Colors.black12)),
        ),
        child: Text(
          hasValue ? display!.toStringAsFixed(3) : '—',
          style: TextStyle(
            fontWeight: hasValue ? FontWeight.w700 : FontWeight.w400,
            color: hasValue ? Colors.deepPurple : Colors.black54,
          ),
        ),
      ),
    );
  }

  // ------------------------------
  // BUILD
  // ------------------------------
  @override
  Widget build(BuildContext context) {
    final dishes = _filteredDishes;
    final ings = _filteredIngredients;

    // ✅ These MUST be here (inside build method), NOT inside children:[]
    final h = MediaQuery.of(context).size.height;
    final selectorHeight = (h * 0.42).clamp(300.0, 560.0);

    final canBuild =
        _selectedDishIds.isNotEmpty && _selectedIngredientIds.isNotEmpty;

    return WillPopScope(
      onWillPop: () async => _allowPopOnce, // blocks browser swipe-back
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () {
              _allowPopOnce = true;
              Navigator.of(context).pop();
            },
          ),
          title: const Text('Recipe Matrix'),
          actions: [
            IconButton(
              tooltip: 'Reload data',
              icon: const Icon(Icons.refresh),
              onPressed: _loadAll,
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? Center(child: Text(_error!))
            : Column(
                children: [
                  // Filters row
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                    child: Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        // Dish filters
                        _chip(
                          label: 'Chef',
                          value: _dishChef,
                          onPick: () async {
                            final picked = await _pickFromList(
                              'Pick Chef',
                              _chefOptions,
                            );
                            if (picked == null) return;
                            setState(() => _dishChef = picked);
                          },
                          onClear: () => setState(() => _dishChef = null),
                        ),
                        _chip(
                          label: 'Meal',
                          value: _dishMeal,
                          onPick: () async {
                            final picked = await _pickFromList(
                              'Pick Meal',
                              _mealOptions,
                            );
                            if (picked == null) return;
                            setState(() => _dishMeal = picked);
                          },
                          onClear: () => setState(() => _dishMeal = null),
                        ),
                        _chip(
                          label: 'Cuisine',
                          value: _dishCuisine,
                          onPick: () async {
                            final picked = await _pickFromList(
                              'Pick Cuisine',
                              _cuisineOptions,
                            );
                            if (picked == null) return;
                            setState(() => _dishCuisine = picked);
                          },
                          onClear: () => setState(() => _dishCuisine = null),
                        ),

                        const SizedBox(width: 10),

                        // Ingredient filters
                        _chip(
                          label: 'Category',
                          value: _ingCategory,
                          onPick: () async {
                            final picked = await _pickFromList(
                              'Pick Category',
                              _categoryOptions,
                            );
                            if (picked == null) return;
                            setState(() => _ingCategory = picked);
                          },
                          onClear: () => setState(() => _ingCategory = null),
                        ),
                        _chip(
                          label: 'Storage',
                          value: _ingStorage,
                          onPick: () async {
                            final picked = await _pickFromList(
                              'Pick Storage',
                              _storageOptions,
                            );
                            if (picked == null) return;
                            setState(() => _ingStorage = picked);
                          },
                          onClear: () => setState(() => _ingStorage = null),
                        ),
                        _chip(
                          label: 'Vendor',
                          value: _ingVendor,
                          onPick: () async {
                            final picked = await _pickFromList(
                              'Pick Vendor',
                              _vendorOptions,
                            );
                            if (picked == null) return;
                            setState(() => _ingVendor = picked);
                          },
                          onClear: () => setState(() => _ingVendor = null),
                        ),

                        TextButton.icon(
                          onPressed: () {
                            setState(() {
                              _dishChef = null;
                              _dishMeal = null;
                              _dishCuisine = null;
                              _ingCategory = null;
                              _ingStorage = null;
                              _ingVendor = null;
                              _dishSearchCtrl.clear();
                              _ingSearchCtrl.clear();
                              _matrixLoaded = false;
                              _qtyByPair.clear();
                            });
                          },
                          icon: const Icon(Icons.clear_all),
                          label: const Text('Clear filters'),
                        ),
                      ],
                    ),
                  ),

                  // Search + Selection lists (taller + with scrollbars)
                  SizedBox(
                    height: selectorHeight,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        children: [
                          // Ingredients selector
                          Expanded(
                            child: _selectorBox(
                              title: 'Ingredients',
                              searchCtrl: _ingSearchCtrl,
                              hint: 'Search ingredients…',
                              totalLabel:
                                  '${_selectedIngredientIds.length} selected / ${ings.length} shown',
                              onSelectAll: () {
                                setState(() {
                                  _selectedIngredientIds
                                    ..clear()
                                    ..addAll(
                                      ings
                                          .map(
                                            (r) => (r['id'] ?? '').toString(),
                                          )
                                          .where((id) => id.isNotEmpty),
                                    );
                                  _matrixLoaded = false;
                                  _qtyByPair.clear();
                                });
                              },
                              onClear: () {
                                setState(() {
                                  _selectedIngredientIds.clear();
                                  _matrixLoaded = false;
                                  _qtyByPair.clear();
                                });
                              },
                              list: Scrollbar(
                                controller: _ingListCtrl,
                                thumbVisibility: true,
                                child: ListView.builder(
                                  controller: _ingListCtrl,
                                  itemCount: ings.length,
                                  itemBuilder: (_, i) {
                                    final r = ings[i];
                                    final id = (r['id'] ?? '').toString();
                                    final name = (r['ingredient_name'] ?? '')
                                        .toString();
                                    final selected = _selectedIngredientIds
                                        .contains(id);

                                    return CheckboxListTile(
                                      dense: true,
                                      value: selected,
                                      title: Text(
                                        name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      onChanged: (v) {
                                        setState(() {
                                          if (v == true) {
                                            _selectedIngredientIds.add(id);
                                          } else {
                                            _selectedIngredientIds.remove(id);
                                          }
                                          _matrixLoaded = false;
                                        });
                                      },
                                    );
                                  },
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),

                          // Dishes selector
                          Expanded(
                            child: _selectorBox(
                              title: 'Dishes',
                              searchCtrl: _dishSearchCtrl,
                              hint: 'Search dishes…',
                              totalLabel:
                                  '${_selectedDishIds.length} selected / ${dishes.length} shown',
                              onSelectAll: () {
                                setState(() {
                                  _selectedDishIds
                                    ..clear()
                                    ..addAll(
                                      dishes
                                          .map(
                                            (d) => (d['id'] ?? '').toString(),
                                          )
                                          .where((id) => id.isNotEmpty),
                                    );
                                  _matrixLoaded = false;
                                  _qtyByPair.clear();
                                });
                              },
                              onClear: () {
                                setState(() {
                                  _selectedDishIds.clear();
                                  _matrixLoaded = false;
                                  _qtyByPair.clear();
                                });
                              },
                              // ✅ IMPORTANT: dishes use _dishListCtrl (not _ingListCtrl)
                              list: Scrollbar(
                                controller: _dishListCtrl,
                                thumbVisibility: true,
                                child: ListView.builder(
                                  controller: _dishListCtrl,
                                  itemCount: dishes.length,
                                  itemBuilder: (_, i) {
                                    final d = dishes[i];
                                    final id = (d['id'] ?? '').toString();
                                    final name = (d['name'] ?? '').toString();
                                    final selected = _selectedDishIds.contains(
                                      id,
                                    );

                                    return CheckboxListTile(
                                      dense: true,
                                      value: selected,
                                      title: Text(
                                        name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      onChanged: (v) {
                                        setState(() {
                                          if (v == true) {
                                            _selectedDishIds.add(id);
                                          } else {
                                            _selectedDishIds.remove(id);
                                          }
                                          _matrixLoaded = false;
                                        });
                                      },
                                    );
                                  },
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // ✅ THIS is the exact place for the Big Build button:
                  // Right AFTER the selector SizedBox, and BEFORE the Divider.
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                    child: Row(
                      children: [
                        ElevatedButton.icon(
                          onPressed: canBuild ? _loadMatrix : null,
                          icon: const Icon(Icons.grid_on),
                          label: const Text('Build / Refresh Matrix'),
                        ),
                        const SizedBox(width: 12),
                        SizedBox(
                          width: 140,
                          child: TextField(
                            controller: _entryServCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: false,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Entry servings',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                            onChanged: (_) {
                              final v = int.tryParse(
                                _entryServCtrl.text.trim(),
                              );
                              if (v == null) return;
                              if (v <= 0) return;
                              setState(() => _entryServings = v);
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        OutlinedButton.icon(
                          onPressed: canBuild
                              ? _exportMatrixCsvToClipboard
                              : null,
                          icon: const Icon(Icons.download),
                          label: const Text('Export CSV'),
                        ),
                        const SizedBox(width: 10),
                        OutlinedButton.icon(
                          onPressed: canBuild ? _exportMatrixPdf : null,
                          icon: const Icon(Icons.picture_as_pdf),
                          label: const Text('PDF'),
                        ),
                        const SizedBox(width: 10),
                        OutlinedButton.icon(
                          onPressed: canBuild ? _downloadMatrixTsvFile : null,
                          icon: const Icon(Icons.table_chart),
                          label: const Text('Download Excel'),
                        ),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Text(
                            'Select dishes + ingredients above, then click Build Matrix.',
                            style: TextStyle(color: Colors.black54),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const Divider(height: 1),

                  // Matrix Area
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                      child: _buildMatrix(),
                    ),
                  ),
                ],
              ),
      ), // Scaffold
    ); // WillPopScope
  }

  Widget _selectorBox({
    required String title,
    required TextEditingController searchCtrl,
    required String hint,
    required String totalLabel,
    required VoidCallback onSelectAll,
    required VoidCallback onClear,
    required Widget list,
  }) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          children: [
            Row(
              children: [
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                const Spacer(),
                Text(
                  totalLabel,
                  style: const TextStyle(color: Colors.black54, fontSize: 12),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: searchCtrl,
              decoration: InputDecoration(
                hintText: hint,
                prefixIcon: const Icon(Icons.search),
                isDense: true,
                border: const OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                TextButton.icon(
                  onPressed: onSelectAll,
                  icon: const Icon(Icons.select_all, size: 18),
                  label: const Text('Select All'),
                ),
                const SizedBox(width: 8),
                TextButton.icon(
                  onPressed: onClear,
                  icon: const Icon(Icons.clear, size: 18),
                  label: const Text('Clear'),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Expanded(child: list),
          ],
        ),
      ),
    );
  }
}

class _MacroCol {
  final String field; // column name in v_dishes_for_app
  final String header; // header text shown in matrix/export
  final int decimals; // formatting

  const _MacroCol({
    required this.field,
    required this.header,
    required this.decimals,
  });
}
