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
  final _vendorCtrl = TextEditingController();

  String? _unit;
  String? _storage;
  String? _category;

  // Filters
  String? _filterName;
  String? _filterCategory;
  String? _filterVendor;
  String? _filterStorage;

  String? _editingId;

  // Data
  List<Map<String, dynamic>> _all = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _filtered = <Map<String, dynamic>>[];
  bool _loading = true;

  // Options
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
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _costCtrl.dispose();
    _vendorCtrl.dispose();
    super.dispose();
  }

  // -------- Load once from DB, then filter locally --------
  Future<void> _loadAll() async {
    setState(() => _loading = true);
    try {
      final resp = await _client
          .from('ingredients_uuid')
          .select()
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
    final nameQ = (_filterName ?? '').trim().toLowerCase();
    final catQ = (_filterCategory ?? '').trim();
    final venQ = (_filterVendor ?? '').trim().toLowerCase();
    final stoQ = (_filterStorage ?? '').trim();

    _filtered = _all.where((row) {
      final name = (row['ingredient_name'] ?? '').toString().toLowerCase();
      final cat = (row['category'] ?? '').toString();
      final ven = (row['vendor_id'] ?? '').toString().toLowerCase();
      final sto = (row['storage_type'] ?? '').toString();

      if (nameQ.isNotEmpty && !name.contains(nameQ)) return false;
      if (catQ.isNotEmpty && cat != catQ) return false;
      if (venQ.isNotEmpty && !ven.contains(venQ)) return false;
      if (stoQ.isNotEmpty && sto != stoQ) return false;
      return true;
    }).toList();

    setState(() {}); // refresh list
  }

  // -------- Create / Update --------
  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    final cost = double.tryParse(_costCtrl.text.trim());
    final vendor = _vendorCtrl.text.trim();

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
      'vendor_id': vendor.isEmpty ? null : vendor,
      'storage_type': _storage,
      'category': _category,
    };

    try {
      if (_editingId == null) {
        await _client.from('ingredients_uuid').insert(data);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Added')));
      } else {
        await _client
            .from('ingredients_uuid')
            .update(data)
            .eq('id', _editingId!)
            .select();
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

  // -------- Edit / Delete --------
  void _edit(Map<String, dynamic> row) {
    _editingId = row['id'] as String?;
    _nameCtrl.text = (row['ingredient_name'] ?? '').toString();
    _unit = (row['unit'] ?? '').toString().isEmpty ? null : row['unit'];
    _costCtrl.text = row['cost_per_unit']?.toString() ?? '';
    _vendorCtrl.text = (row['vendor_id'] ?? '').toString();
    _storage = (row['storage_type'] ?? '').toString().isEmpty
        ? null
        : row['storage_type'];
    _category = (row['category'] ?? '').toString().isEmpty
        ? null
        : row['category'];
    setState(() {});
  }

  void _clearForm() {
    _editingId = null;
    _nameCtrl.clear();
    _unit = null;
    _costCtrl.clear();
    _vendorCtrl.clear();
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

  // -------- UI --------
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
                          decoration: const InputDecoration(
                            labelText: 'Search name',
                            prefixIcon: Icon(Icons.search),
                          ),
                          onChanged: (v) {
                            _filterName = v;
                            _applyFilters();
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: _filterCategory,
                          hint: const Text('Category'),
                          items: _categories
                              .map(
                                (c) => DropdownMenuItem<String>(
                                  value: c,
                                  child: Text(c),
                                ),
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
                          decoration: const InputDecoration(
                            labelText: 'Vendor contains',
                          ),
                          onChanged: (v) {
                            _filterVendor = v;
                            _applyFilters();
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: _filterStorage,
                          hint: const Text('Storage'),
                          items: _storageTypes
                              .map(
                                (s) => DropdownMenuItem<String>(
                                  value: s,
                                  child: Text(s),
                                ),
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
                        _filterName = null;
                        _filterCategory = null;
                        _filterVendor = null;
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
                  TextFormField(
                    controller: _vendorCtrl,
                    decoration: const InputDecoration(labelText: 'Vendor'),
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
                        return Card(
                          child: ListTile(
                            title: Text(item['ingredient_name'] ?? '-'),
                            subtitle: Text(
                              'Unit: ${item['unit'] ?? '-'}'
                              ' • Cost: ${item['cost_per_unit'] ?? '-'}'
                              ' • Vendor: ${item['vendor_id'] ?? '-'}'
                              ' • Category: ${item['category'] ?? '-'}'
                              ' • Storage: ${item['storage_type'] ?? '-'}',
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
