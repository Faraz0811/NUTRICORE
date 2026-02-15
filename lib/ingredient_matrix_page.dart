import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class IngredientMatrixPage extends StatefulWidget {
  /// If true: no edits allowed (view-only).
  final bool readOnly;

  const IngredientMatrixPage({super.key, this.readOnly = false});

  @override
  State<IngredientMatrixPage> createState() => _IngredientMatrixPageState();
}

class _IngredientMatrixPageState extends State<IngredientMatrixPage> {
  final _sb = Supabase.instance.client;

  // Filters
  final TextEditingController _searchCtrl = TextEditingController();
  String? _cat;
  String? _sto;
  String? _vendor;

  // Options
  static const List<String> _storageTypes = ['Dry', 'Fridge', 'Freezer'];
  static const List<String> _units = ['g', 'kg', 'ml', 'ltr', 'L', 'pcs'];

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

  final List<String> _categoryOptions = [];
  final List<String> _vendorOptions = [];

  // Data
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _all = [];
  List<Map<String, dynamic>> _filtered = [];

  // Matrix scroll sync (same idea as your Recipe Matrix)
  final ScrollController _mxHHeaderCtrl = ScrollController();
  final ScrollController _mxHBodyCtrl = ScrollController();
  final ScrollController _mxVLeftCtrl = ScrollController();
  final ScrollController _mxVBodyCtrl = ScrollController();

  bool _syncingH = false;
  bool _syncingV = false;

  // Layout constants
  static const double _nameColWidth = 260;
  static const double _rowHeight = 44;

  // Column definitions (matrix columns)
  final List<_IngCol> _cols = const [
    _IngCol(
      key: 'unit',
      header: 'Unit',
      width: 80,
      type: _IngCellType.dropdown,
    ),
    _IngCol(
      key: 'cost_per_unit',
      header: 'Rs / unit',
      width: 110,
      type: _IngCellType.number,
      decimals: 3,
    ),

    _IngCol(
      key: 'min_purchase_label',
      header: 'Min label',
      width: 150,
      type: _IngCellType.text,
    ),
    _IngCol(
      key: 'min_purchase_qty',
      header: 'Min qty',
      width: 90,
      type: _IngCellType.number,
      decimals: 2,
    ),
    _IngCol(
      key: 'min_purchase_cost',
      header: 'Min Rs',
      width: 90,
      type: _IngCellType.number,
      decimals: 2,
    ),
    _IngCol(
      key: 'auto_cost_per_unit',
      header: 'Auto Rs/unit',
      width: 120,
      type: _IngCellType.computed,
      decimals: 3,
      editable: false,
    ),

    _IngCol(
      key: 'category',
      header: 'Category',
      width: 140,
      type: _IngCellType.dropdown,
    ),
    _IngCol(
      key: 'categories',
      header: 'Categories',
      width: 230,
      type: _IngCellType.categories,
    ),
    _IngCol(
      key: 'storage_type',
      header: 'Storage',
      width: 110,
      type: _IngCellType.dropdown,
    ),
    _IngCol(
      key: 'vendor_id',
      header: 'Vendor',
      width: 170,
      type: _IngCellType.dropdown,
    ),

    _IngCol(
      key: 'calories',
      header: 'kcal/100g',
      width: 110,
      type: _IngCellType.number,
      decimals: 0,
    ),
    _IngCol(
      key: 'protein_g',
      header: 'P (g)',
      width: 90,
      type: _IngCellType.number,
      decimals: 2,
    ),
    _IngCol(
      key: 'carbs_g',
      header: 'C (g)',
      width: 90,
      type: _IngCellType.number,
      decimals: 2,
    ),
    _IngCol(
      key: 'fat_g',
      header: 'F (g)',
      width: 90,
      type: _IngCellType.number,
      decimals: 2,
    ),
    _IngCol(
      key: 'fiber_g',
      header: 'Fiber',
      width: 90,
      type: _IngCellType.number,
      decimals: 2,
    ),
    _IngCol(
      key: 'sodium_mg',
      header: 'Na (mg)',
      width: 90,
      type: _IngCellType.number,
      decimals: 0,
    ),
    _IngCol(
      key: 'calcium_mg',
      header: 'Ca (mg)',
      width: 90,
      type: _IngCellType.number,
      decimals: 0,
    ),
    _IngCol(
      key: 'iron_mg',
      header: 'Fe (mg)',
      width: 90,
      type: _IngCellType.number,
      decimals: 0,
    ),
  ];

  double get _gridWidth => _cols.fold<double>(0, (sum, c) => sum + c.width);

  @override
  void initState() {
    super.initState();
    _wireMatrixScrollSync();
    _loadAll();
  }

  void _wireMatrixScrollSync() {
    // Horizontal sync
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

    // Vertical sync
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
    _searchCtrl.dispose();
    _mxHHeaderCtrl.dispose();
    _mxHBodyCtrl.dispose();
    _mxVLeftCtrl.dispose();
    _mxVBodyCtrl.dispose();
    super.dispose();
  }

  double _num(dynamic v) {
    if (v == null) return 0.0;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? 0.0;
  }

  double? _numNullable(dynamic v) {
    if (v == null) return null;
    final n = _num(v);
    return n == 0 ? 0 : n;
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

  Future<void> _loadVendors() async {
    try {
      final rows = await _sb
          .from('vendors_uuid')
          .select('name')
          .order('name', ascending: true);

      final list = List<String>.from(
        (rows as List)
            .map((r) => (r['name'] ?? '').toString())
            .where((s) => s.trim().isNotEmpty),
      );

      setState(() {
        _vendorOptions
          ..clear()
          ..addAll(list);
      });
    } catch (_) {
      // no hard-fail for vendors
    }
  }

  void _buildCategoryOptionsFromData() {
    final dbCats = <String>{};
    for (final row in _all) {
      for (final c in _rowCategories(row)) {
        final s = c.trim();
        if (s.isNotEmpty) dbCats.add(s);
      }
    }

    final merged = <String>{..._defaultCategories, ...dbCats}.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

    _categoryOptions
      ..clear()
      ..addAll(merged);
  }

  Future<void> _loadAll() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      await _loadVendors();

      final rows = await _sb
          .from('ingredients_uuid')
          .select('''
            id,
            ingredient_name,
            unit,
            cost_per_unit,
            min_purchase_label,
            min_purchase_qty,
            min_purchase_cost,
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
            iron_mg
          ''')
          .order('ingredient_name', ascending: true);

      _all = List<Map<String, dynamic>>.from(rows as List);
      _buildCategoryOptionsFromData();
      _applyFilters();

      if (!mounted) return;
      setState(() {});
    } catch (e) {
      _error = 'Load failed: $e';
    } finally {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  void _applyFilters() {
    final q = _searchCtrl.text.trim().toLowerCase();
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

      final cats = _rowCategories(
        r,
      ).map((c) => c.toLowerCase().replaceAll(' ', '')).toList();

      final storage = (r['storage_type'] ?? '')
          .toString()
          .trim()
          .toLowerCase()
          .replaceAll(' ', '');

      final catOk = cat.isEmpty
          ? true
          : cats.any((c) => c.contains(cat) || cat.contains(c));
      final stoOk = sto.isEmpty || storage == sto;
      final venOk = ven.isEmpty || vTxt.contains(ven);
      final qOk = q.isEmpty || name.contains(q) || vTxt.contains(q);

      return catOk && stoOk && venOk && qOk;
    }

    _filtered = _all.where(matches).toList();
    if (mounted) setState(() {});
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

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
          height: 460,
          child: ListView.builder(
            itemCount: options.length,
            itemBuilder: (_, i) {
              final v = options[i];
              return ListTile(
                dense: true,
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

  Future<void> _editCell(Map<String, dynamic> row, _IngCol col) async {
    if (widget.readOnly || !col.editable) return;

    final id = (row['id'] ?? '').toString();
    final name = (row['ingredient_name'] ?? 'Ingredient').toString();
    if (id.isEmpty) return;

    // Computed column => no edit
    if (col.type == _IngCellType.computed) return;

    if (col.type == _IngCellType.dropdown) {
      await _editDropdown(row: row, col: col, id: id, name: name);
      return;
    }

    if (col.type == _IngCellType.categories) {
      await _editCategories(row: row, id: id, name: name);
      return;
    }

    if (col.type == _IngCellType.text) {
      await _editText(row: row, col: col, id: id, name: name);
      return;
    }

    if (col.type == _IngCellType.number) {
      await _editNumber(row: row, col: col, id: id, name: name);
      return;
    }
  }

  Future<void> _editDropdown({
    required Map<String, dynamic> row,
    required _IngCol col,
    required String id,
    required String name,
  }) async {
    List<String> options = [];

    if (col.key == 'unit') {
      final current = (row['unit'] ?? '').toString().trim();
      options = [..._units];
      if (current.isNotEmpty && !options.contains(current)) {
        options.insert(0, current);
      }
    } else if (col.key == 'storage_type') {
      options = [..._storageTypes];
    } else if (col.key == 'vendor_id') {
      options = [..._vendorOptions];
    } else if (col.key == 'category') {
      options = [..._categoryOptions];
    }

    final picked = await _pickFromList('Edit ${col.header} — $name', options);
    if (picked == null) return;

    final update = <String, dynamic>{col.key: picked};

    // If changing main category, keep categories[] consistent (main category should be first)
    if (col.key == 'category') {
      final cats = _rowCategories(row);
      final next = <String>[picked, ...cats.where((c) => c != picked)];
      update['categories'] = next;
    }

    try {
      await _sb.from('ingredients_uuid').update(update).eq('id', id);

      setState(() {
        row[col.key] = picked;
        if (update.containsKey('categories')) {
          row['categories'] = update['categories'];
        }
      });
    } catch (e) {
      _toast('Save failed: $e');
    }
  }

  Future<void> _editCategories({
    required Map<String, dynamic> row,
    required String id,
    required String name,
  }) async {
    final existingCats = _rowCategories(row);
    final ctrl = TextEditingController(text: existingCats.join(', '));

    final result = await showDialog<String?>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Edit Categories — $name'),
        content: TextField(
          controller: ctrl,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Categories (comma separated)',
            helperText: 'First category will be used as main category',
            border: OutlineInputBorder(),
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

    final nextCats = txt.isEmpty
        ? <String>[]
        : txt
              .split(',')
              .map((s) => s.trim())
              .where((s) => s.isNotEmpty)
              .toList();

    final mainCat = nextCats.isNotEmpty ? nextCats.first : null;

    final update = <String, dynamic>{
      'categories': nextCats.isEmpty ? null : nextCats,
      'category': mainCat,
    };

    try {
      await _sb.from('ingredients_uuid').update(update).eq('id', id);

      setState(() {
        row['categories'] = nextCats.isEmpty ? null : nextCats;
        row['category'] = mainCat;
      });

      // keep filter category list updated if you typed a brand-new category
      _buildCategoryOptionsFromData();
      _applyFilters();
    } catch (e) {
      _toast('Save failed: $e');
    }
  }

  Future<void> _editText({
    required Map<String, dynamic> row,
    required _IngCol col,
    required String id,
    required String name,
  }) async {
    final current = (row[col.key] ?? '').toString();

    final ctrl = TextEditingController(text: current);

    final result = await showDialog<String?>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Edit ${col.header} — $name'),
        content: TextField(
          controller: ctrl,
          decoration: InputDecoration(
            labelText: col.header,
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
    final update = <String, dynamic>{col.key: txt.isEmpty ? null : txt};

    try {
      await _sb.from('ingredients_uuid').update(update).eq('id', id);
      setState(() => row[col.key] = update[col.key]);
    } catch (e) {
      _toast('Save failed: $e');
    }
  }

  Future<void> _editNumber({
    required Map<String, dynamic> row,
    required _IngCol col,
    required String id,
    required String name,
  }) async {
    final current = row[col.key];
    final ctrl = TextEditingController(
      text: current == null ? '' : _num(current).toString(),
    );

    // Only show this on min purchase fields (super useful)
    final bool showAutoCost =
        (col.key == 'min_purchase_qty' || col.key == 'min_purchase_cost');

    bool autoUpdateCostPerUnit = true;

    final result = await showDialog<_NumEditResult?>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Edit ${col.header} — $name'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: ctrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
              ],
              decoration: InputDecoration(
                labelText: col.header,
                hintText: 'Leave empty to clear',
                border: const OutlineInputBorder(),
              ),
            ),
            if (showAutoCost) ...[
              const SizedBox(height: 10),
              CheckboxListTile(
                value: autoUpdateCostPerUnit,
                onChanged: (v) {
                  autoUpdateCostPerUnit = v ?? true;
                  (ctx as Element).markNeedsBuild();
                },
                title: const Text('Also update Rs / unit = Min Rs ÷ Min qty'),
                subtitle: const Text(
                  'This keeps cost_per_unit aligned automatically',
                ),
                controlAffinity: ListTileControlAffinity.leading,
                dense: true,
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(
              ctx,
              _NumEditResult(
                text: '',
                autoUpdateCostPerUnit: autoUpdateCostPerUnit,
              ),
            ),
            child: const Text('Clear'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(
              ctx,
              _NumEditResult(
                text: ctrl.text,
                autoUpdateCostPerUnit: autoUpdateCostPerUnit,
              ),
            ),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    ctrl.dispose();
    if (result == null) return;

    final txt = result.text.trim();
    final double? parsed = txt.isEmpty
        ? null
        : double.tryParse(txt.replaceAll(',', '.'));

    final update = <String, dynamic>{col.key: parsed};

    // If editing min purchase fields, optionally auto-update cost_per_unit
    if (showAutoCost && result.autoUpdateCostPerUnit) {
      final double? nextQty = (col.key == 'min_purchase_qty')
          ? parsed
          : (row['min_purchase_qty'] == null
                ? null
                : _num(row['min_purchase_qty']));
      final double? nextCost = (col.key == 'min_purchase_cost')
          ? parsed
          : (row['min_purchase_cost'] == null
                ? null
                : _num(row['min_purchase_cost']));

      if (nextQty != null && nextQty > 0 && nextCost != null && nextCost > 0) {
        final cpu = nextCost / nextQty;
        update['cost_per_unit'] = double.parse(cpu.toStringAsFixed(6));
      }
    }

    try {
      await _sb.from('ingredients_uuid').update(update).eq('id', id);

      setState(() {
        row[col.key] = parsed;
        if (update.containsKey('cost_per_unit')) {
          row['cost_per_unit'] = update['cost_per_unit'];
        }
      });
    } catch (e) {
      _toast('Save failed: $e');
    }
  }

  String _cellText(Map<String, dynamic> row, _IngCol col) {
    if (col.key == 'auto_cost_per_unit') {
      final qty = _num(row['min_purchase_qty']);
      final cost = _num(row['min_purchase_cost']);
      if (qty > 0 && cost > 0) {
        final v = cost / qty;
        return v.toStringAsFixed(col.decimals);
      }
      return '—';
    }

    final v = row[col.key];

    if (col.type == _IngCellType.categories) {
      final cats = _rowCategories(row);
      return cats.isEmpty ? '—' : cats.join(', ');
    }

    if (v == null) return '—';

    if (col.type == _IngCellType.number) {
      final n = _numNullable(v);
      if (n == null) return '—';
      return n.toStringAsFixed(col.decimals);
    }

    final s = v.toString().trim();
    return s.isEmpty ? '—' : s;
  }

  Alignment _cellAlign(_IngCol col) {
    if (col.type == _IngCellType.number || col.key == 'auto_cost_per_unit') {
      return Alignment.centerRight;
    }
    return Alignment.centerLeft;
  }

  @override
  Widget build(BuildContext context) {
    final countLabel = '${_filtered.length} shown / ${_all.length} total';

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.readOnly ? 'Ingredient Matrix (View)' : 'Ingredient Matrix',
        ),
        actions: [
          IconButton(
            tooltip: 'Reload',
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
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: 320,
                        child: TextField(
                          controller: _searchCtrl,
                          decoration: const InputDecoration(
                            hintText: 'Search ingredients or vendors…',
                            prefixIcon: Icon(Icons.search),
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (_) => _applyFilters(),
                        ),
                      ),

                      _filterChip(
                        label: 'Category',
                        value: _cat,
                        onPick: () async {
                          final v = await _pickFromList(
                            'Pick Category',
                            _categoryOptions,
                          );
                          if (v == null) return;
                          setState(() => _cat = v);
                          _applyFilters();
                        },
                        onClear: () {
                          setState(() => _cat = null);
                          _applyFilters();
                        },
                      ),
                      _filterChip(
                        label: 'Storage',
                        value: _sto,
                        onPick: () async {
                          final v = await _pickFromList(
                            'Pick Storage',
                            _storageTypes,
                          );
                          if (v == null) return;
                          setState(() => _sto = v);
                          _applyFilters();
                        },
                        onClear: () {
                          setState(() => _sto = null);
                          _applyFilters();
                        },
                      ),
                      _filterChip(
                        label: 'Vendor',
                        value: _vendor,
                        onPick: () async {
                          final v = await _pickFromList(
                            'Pick Vendor',
                            _vendorOptions,
                          );
                          if (v == null) return;
                          setState(() => _vendor = v);
                          _applyFilters();
                        },
                        onClear: () {
                          setState(() => _vendor = null);
                          _applyFilters();
                        },
                      ),

                      TextButton.icon(
                        onPressed: () {
                          setState(() {
                            _cat = null;
                            _sto = null;
                            _vendor = null;
                            _searchCtrl.clear();
                          });
                          _applyFilters();
                        },
                        icon: const Icon(Icons.clear_all),
                        label: const Text('Clear'),
                      ),

                      Text(
                        countLabel,
                        style: const TextStyle(color: Colors.black54),
                      ),

                      if (!widget.readOnly)
                        const Text(
                          'Tip: click any cell to edit',
                          style: TextStyle(color: Colors.black54),
                        ),
                    ],
                  ),
                ),
                const Divider(height: 1),

                Expanded(
                  child: _filtered.isEmpty
                      ? const Center(child: Text('No ingredients matched.'))
                      : _buildMatrix(),
                ),
              ],
            ),
    );
  }

  Widget _filterChip({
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

  Widget _buildMatrix() {
    return Column(
      children: [
        // ====== HEADER (sticky) ======
        Material(
          elevation: 2,
          color: Colors.grey.shade100,
          child: Container(
            height: _rowHeight,
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Colors.black12)),
            ),
            child: Row(
              children: [
                // Left fixed header
                Container(
                  width: _nameColWidth,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.centerLeft,
                  decoration: const BoxDecoration(
                    border: Border(right: BorderSide(color: Colors.black12)),
                  ),
                  child: const Text(
                    'Ingredient ↓',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),

                // Right headers (h-scroll)
                Expanded(
                  child: Scrollbar(
                    controller: _mxHHeaderCtrl,
                    thumbVisibility: true,
                    child: SingleChildScrollView(
                      controller: _mxHHeaderCtrl,
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(
                        width: _gridWidth,
                        child: Row(
                          children: [
                            for (final col in _cols)
                              Container(
                                width: col.width,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                                alignment: _cellAlign(col),
                                child: Text(
                                  col.header,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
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
              // Left fixed ingredient names (vertical scroll)
              SizedBox(
                width: _nameColWidth,
                child: Scrollbar(
                  controller: _mxVLeftCtrl,
                  thumbVisibility: true,
                  child: ListView.builder(
                    controller: _mxVLeftCtrl,
                    itemCount: _filtered.length,
                    itemExtent: _rowHeight,
                    itemBuilder: (_, i) {
                      final r = _filtered[i];
                      final name = (r['ingredient_name'] ?? 'Ingredient')
                          .toString();

                      return Container(
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          border: Border(
                            bottom: BorderSide(color: Colors.black12),
                            right: BorderSide(color: Colors.black12),
                          ),
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        alignment: Alignment.centerLeft,
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      );
                    },
                  ),
                ),
              ),

              // Right grid (horizontal + vertical)
              Expanded(
                child: Scrollbar(
                  controller: _mxHBodyCtrl,
                  thumbVisibility: true,
                  child: SingleChildScrollView(
                    controller: _mxHBodyCtrl,
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: _gridWidth,
                      child: Scrollbar(
                        controller: _mxVBodyCtrl,
                        thumbVisibility: true,
                        child: ListView.builder(
                          controller: _mxVBodyCtrl,
                          itemCount: _filtered.length,
                          itemExtent: _rowHeight,
                          itemBuilder: (_, rowIndex) {
                            final row = _filtered[rowIndex];

                            return Container(
                              decoration: const BoxDecoration(
                                color: Colors.white,
                                border: Border(
                                  bottom: BorderSide(color: Colors.black12),
                                ),
                              ),
                              child: Row(
                                children: [
                                  for (final col in _cols)
                                    InkWell(
                                      onTap: (widget.readOnly || !col.editable)
                                          ? null
                                          : () => _editCell(row, col),
                                      child: Container(
                                        width: col.width,
                                        height: double.infinity,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                        ),
                                        alignment: _cellAlign(col),
                                        decoration: BoxDecoration(
                                          border: const Border(
                                            left: BorderSide(
                                              color: Colors.black12,
                                            ),
                                          ),
                                          color:
                                              (!widget.readOnly && col.editable)
                                              ? Colors.transparent
                                              : Colors.grey.withOpacity(0.03),
                                        ),
                                        child: Text(
                                          _cellText(row, col),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontWeight:
                                                (col.key == 'cost_per_unit' ||
                                                    col.key ==
                                                        'min_purchase_cost' ||
                                                    col.key ==
                                                        'min_purchase_qty')
                                                ? FontWeight.w700
                                                : FontWeight.w400,
                                            color:
                                                (col.key == 'cost_per_unit' ||
                                                    col.key ==
                                                        'min_purchase_cost')
                                                ? Colors.green.shade700
                                                : Colors.black87,
                                          ),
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
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

enum _IngCellType { text, number, dropdown, categories, computed }

class _IngCol {
  final String key;
  final String header;
  final double width;
  final _IngCellType type;
  final int decimals;
  final bool editable;

  const _IngCol({
    required this.key,
    required this.header,
    required this.width,
    required this.type,
    this.decimals = 0,
    this.editable = true,
  });
}

class _NumEditResult {
  final String text;
  final bool autoUpdateCostPerUnit;

  const _NumEditResult({
    required this.text,
    required this.autoUpdateCostPerUnit,
  });
}
