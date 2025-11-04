import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AddIngredientPage extends StatefulWidget {
  const AddIngredientPage({Key? key}) : super(key: key);

  @override
  State<AddIngredientPage> createState() => _AddIngredientPageState();
}

class _AddIngredientPageState extends State<AddIngredientPage> {
  final _formKey = GlobalKey<FormState>();
  final _client = Supabase.instance.client;

  final _nameCtrl = TextEditingController();
  final _costCtrl = TextEditingController();
  final _vendorMultiCtrl = TextEditingController(); // comma-separated list
  String? _unit;
  String? _storage;
  String? _category;

  // Filters
  final _filterNameCtrl = TextEditingController();
  final _filterVendorCtrl = TextEditingController(); // comma-separated
  String? _filterCategory;
  String? _filterStorage;

  String? _editingId;

  List<Map<String, dynamic>> _all = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _filtered = <Map<String, dynamic>>[];
  bool _loading = true;

  static const List<String> _units = ['g', 'kg', 'ml', 'ltr', 'L', 'pcs'];
  static const List<String> _storageTypes = ['Dry', 'Fridge', 'Freezer'];
  static const List<String> _categories = [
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

  @override
  void initState() {
    super.initState();
    _loadAll();
    _filterNameCtrl.addListener(_applyFilters);
    _filterVendorCtrl.addListener(_applyFilters);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _costCtrl.dispose();
    _vendorMultiCtrl.dispose();
    _filterNameCtrl.dispose();
    _filterVendorCtrl.dispose();
    super.dispose();
  }

  List<String> _parseTags(String raw) {
    return raw
        .split(RegExp(r'[,\n]'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toSet()
        .toList();
  }

  Future<void> _loadAll() async {
    setState(() => _loading = true);
    try {
      final resp = await _client
          .from('ingredients_uuid')
          .select() // vendor_ids will come through as List<dynamic> if present
          .order('ingredient_name', ascending: true);

      _all = List<Map<String, dynamic>>.from(resp);
      _applyFilters();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Load failed: $e')));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _applyFilters() {
    final q = _filterNameCtrl.text.trim().toLowerCase();
    final cat = _filterCategory ?? '';
    final sto = _filterStorage ?? '';
    final vendorTokens = _parseTags(
      _filterVendorCtrl.text.toLowerCase(),
    ); // OR semantics

    _filtered = _all.where((row) {
      final name = (row['ingredient_name'] ?? '').toString().toLowerCase();
      if (q.isNotEmpty && !name.contains(q)) return false;

      if (cat.isNotEmpty && (row['category'] ?? '') != cat) return false;
      if (sto.isNotEmpty && (row['storage_type'] ?? '') != sto) return false;

      if (vendorTokens.isNotEmpty) {
        // Build a lowercased vendor list from vendor_ids or fallback to vendor_id
        final List<String> vendors = [];
        final arr = row['vendor_ids'];
        if (arr is List) {
          for (final v in arr) {
            final s = v?.toString().trim();
            if (s != null && s.isNotEmpty) vendors.add(s.toLowerCase());
          }
        }
        if (vendors.isEmpty) {
          final single = (row['vendor_id'] ?? '').toString().trim();
          if (single.isNotEmpty) vendors.add(single.toLowerCase());
        }
        // match ANY vendor token
        final anyMatch = vendorTokens.any(
          (tok) => vendors.any((v) => v.contains(tok)),
        );
        if (!anyMatch) return false;
      }

      return true;
    }).toList();

    setState(() {});
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    final cost = double.tryParse(_costCtrl.text.trim());
    final vendors = _parseTags(_vendorMultiCtrl.text); // keep original casing
    if (name.isEmpty || _unit == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please fill name and unit')),
      );
      return;
    }

    final data = {
      'ingredient_name': name,
      'unit': _unit,
      'cost_per_unit': cost,
      'vendor_ids': vendors.isEmpty ? null : vendors, // NEW: multi-vendor
      'vendor_id': vendors.isEmpty
          ? null
          : vendors.first, // keep first for compatibility
      'storage_type': _storage,
      'category': _category,
    };

    try {
      if (_editingId == null) {
        await _client.from('ingredients_uuid').insert(data);
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Added')));
      } else {
        await _client
            .from('ingredients_uuid')
            .update(data)
            .eq('id', _editingId!)
            .select();
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Updated')));
      }
      _clearForm();
      await _loadAll();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Save failed: $e')));
    }
  }

  void _edit(Map<String, dynamic> row) {
    _editingId = row['id']?.toString();
    _nameCtrl.text = (row['ingredient_name'] ?? '').toString();
    _unit = (row['unit'] ?? '').toString().isEmpty ? null : row['unit'];
    _costCtrl.text = row['cost_per_unit']?.toString() ?? '';
    _storage = (row['storage_type'] ?? '').toString().isEmpty
        ? null
        : row['storage_type'];
    _category = (row['category'] ?? '').toString().isEmpty
        ? null
        : row['category'];

    // Load vendors
    String vendorsStr = '';
    final arr = row['vendor_ids'];
    if (arr is List) {
      final list = arr
          .map((e) => e?.toString())
          .whereType<String>()
          .where((s) => s.trim().isNotEmpty)
          .toList();
      if (list.isNotEmpty) vendorsStr = list.join(', ');
    } else {
      final v = (row['vendor_id'] ?? '').toString().trim();
      if (v.isNotEmpty) vendorsStr = v;
    }
    _vendorMultiCtrl.text = vendorsStr;
    setState(() {});
  }

  void _clearForm() {
    _editingId = null;
    _nameCtrl.clear();
    _unit = null;
    _costCtrl.clear();
    _vendorMultiCtrl.clear();
    _storage = null;
    _category = null;
    setState(() {});
  }

  Future<void> _delete(String id) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Remove ingredient?'),
        content: const Text('This will also remove it from any recipes.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _client.from('ingredients_uuid').delete().eq('id', id);
      await _loadAll();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Deleted')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Delete failed: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Ingredients')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            // Filters
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.grey.shade100,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                children: [
                  const Text(
                    'Filter Ingredients',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: _filterNameCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Search name',
                            prefixIcon: Icon(Icons.search),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: _filterCategory,
                          hint: const Text('Category'),
                          items: _categories
                              .map(
                                (c) =>
                                    DropdownMenuItem(value: c, child: Text(c)),
                              )
                              .toList(),
                          onChanged: (v) {
                            _filterCategory = v;
                            _applyFilters();
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _filterVendorCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Vendor(s), comma‑separated',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: _filterStorage,
                          hint: const Text('Storage'),
                          items: _storageTypes
                              .map(
                                (s) =>
                                    DropdownMenuItem(value: s, child: Text(s)),
                              )
                              .toList(),
                          onChanged: (v) {
                            _filterStorage = v;
                            _applyFilters();
                          },
                        ),
                      ),
                    ],
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () {
                        _filterNameCtrl.clear();
                        _filterVendorCtrl.clear();
                        _filterCategory = null;
                        _filterStorage = null;
                        _applyFilters();
                      },
                      child: const Text('Clear Filters'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Form
            Form(
              key: _formKey,
              child: Column(
                children: [
                  TextFormField(
                    controller: _nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Ingredient Name',
                    ),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: _unit,
                    hint: const Text('Select Unit'),
                    items: _units
                        .map((u) => DropdownMenuItem(value: u, child: Text(u)))
                        .toList(),
                    onChanged: (v) => setState(() => _unit = v),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _costCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Cost per Unit',
                    ),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(
                        RegExp(r'^\d*[,.]?\d{0,3}$'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  // NEW: multi-vendor input
                  TextFormField(
                    controller: _vendorMultiCtrl,
                    decoration: const InputDecoration(
                      labelText:
                          'Vendor(s) — comma separated (e.g., Metro, Al-Fatah)',
                      helperText:
                          'You can enter multiple vendors; first is stored as primary.',
                    ),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: _category,
                    hint: const Text('Category'),
                    items: _categories
                        .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                        .toList(),
                    onChanged: (v) => setState(() => _category = v),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: _storage,
                    hint: const Text('Storage Type'),
                    items: _storageTypes
                        .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                        .toList(),
                    onChanged: (v) => setState(() => _storage = v),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      ElevatedButton(
                        onPressed: _save,
                        child: Text(
                          _editingId == null ? 'Add Ingredient' : 'Update',
                        ),
                      ),
                      if (_editingId != null)
                        TextButton(
                          onPressed: _clearForm,
                          child: const Text('Cancel Edit'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // List
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _filtered.isEmpty
                  ? const Center(child: Text('No ingredients found.'))
                  : ListView.builder(
                      itemCount: _filtered.length,
                      itemBuilder: (_, i) {
                        final item = _filtered[i];
                        final vendorList = (item['vendor_ids'] is List)
                            ? (item['vendor_ids'] as List)
                                  .map((e) => e?.toString())
                                  .whereType<String>()
                                  .toList()
                            : <String>[
                                if ((item['vendor_id'] ?? '')
                                    .toString()
                                    .trim()
                                    .isNotEmpty)
                                  (item['vendor_id'] as String),
                              ];
                        return Card(
                          child: ListTile(
                            title: Text(item['ingredient_name'] ?? '-'),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Unit: ${item['unit'] ?? '-'} • Cost: ${item['cost_per_unit'] ?? '-'}',
                                ),
                                Text(
                                  'Category: ${item['category'] ?? '-'} • Storage: ${item['storage_type'] ?? '-'}',
                                ),
                                if (vendorList.isNotEmpty)
                                  Wrap(
                                    spacing: 6,
                                    children: vendorList
                                        .map((v) => Chip(label: Text(v)))
                                        .toList(),
                                  ),
                              ],
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: const Icon(
                                    Icons.edit,
                                    color: Colors.blue,
                                  ),
                                  onPressed: () => _edit(item),
                                ),
                                IconButton(
                                  icon: const Icon(
                                    Icons.delete,
                                    color: Colors.red,
                                  ),
                                  onPressed: () => _delete(item['id']),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
