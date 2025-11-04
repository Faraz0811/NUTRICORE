import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AddIngredientPage extends StatefulWidget {
  const AddIngredientPage({Key? key}) : super(key: key);

  @override
  State<AddIngredientPage> createState() => _AddIngredientPageState();
}

class _AddIngredientPageState extends State<AddIngredientPage> {
  final _formKey = GlobalKey<FormState>();

  final _ingredientNameController = TextEditingController();
  final _costController = TextEditingController();
  final _vendorController = TextEditingController();

  String? _selectedUnit;
  String? _selectedStorage;
  String? _selectedCategory;

  // Filters
  String? _filterName;
  String? _filterCategory;
  String? _filterVendor;
  String? _filterStorage;

  String? _editingId;

  List<Map<String, dynamic>> _ingredients = [];

  // Units synced with Supabase (case-insensitive)
  final List<String> _units = const ['g', 'kg', 'ml', 'ltr', 'L', 'pcs'];
  final List<String> _storageTypes = const ['Dry', 'Fridge', 'Freezer'];
  final List<String> _categories = const [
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
    _fetchIngredients();
  }

  // ---------------- FETCH INGREDIENTS (works with postgrest v1) ----------------
  Future<void> _fetchIngredients() async {
    var query = Supabase.instance.client
        .from('ingredients_uuid')
        .select()
        .order('ingredient_name', ascending: true);

    // Use .filter() so it compiles with your current postgrest version.
    if (_filterName?.isNotEmpty ?? false) {
      query = query.filter(
        'ingredient_name',
        'ilike',
        '%${_filterName!.trim()}%',
      );
    }
    if (_filterCategory?.isNotEmpty ?? false) {
      query = query.filter('category', 'eq', _filterCategory);
    }
    if (_filterVendor?.isNotEmpty ?? false) {
      query = query.filter('vendor_id', 'ilike', '%${_filterVendor!.trim()}%');
    }
    if (_filterStorage?.isNotEmpty ?? false) {
      query = query.filter('storage_type', 'eq', _filterStorage);
    }

    try {
      final response = await query;
      setState(() {
        _ingredients = List<Map<String, dynamic>>.from(response);
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Load failed: $e')));
    }
  }

  // ---------------- ADD OR UPDATE INGREDIENT ----------------
  Future<void> _addOrUpdateIngredient() async {
    final name = _ingredientNameController.text.trim();
    final cost = double.tryParse(_costController.text.trim()) ?? 0.0;
    final vendor = _vendorController.text.trim();

    if (name.isEmpty || _selectedUnit == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please fill name and unit')),
      );
      return;
    }

    final data = {
      'ingredient_name': name,
      'unit': _selectedUnit,
      'cost_per_unit': cost == 0.0 ? null : cost,
      'vendor_id': vendor.isEmpty ? null : vendor,
      'storage_type': _selectedStorage,
      'category': _selectedCategory,
    };

    try {
      if (_editingId == null) {
        await Supabase.instance.client.from('ingredients_uuid').insert(data);
      } else {
        await Supabase.instance.client
            .from('ingredients_uuid')
            .update(data)
            .eq('id', _editingId!)
            .select();
      }
      _clearForm();
      await _fetchIngredients();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Save failed: $e')));
    }
  }

  // ---------------- CLEAR FORM ----------------
  void _clearForm() {
    _ingredientNameController.clear();
    _costController.clear();
    _vendorController.clear();
    setState(() {
      _selectedUnit = null;
      _selectedStorage = null;
      _selectedCategory = null;
      _editingId = null;
    });
  }

  // ---------------- DELETE INGREDIENT ----------------
  Future<void> _deleteIngredient(String id) async {
    // You already configured ON DELETE CASCADE on dishes_recipe → safe to delete.
    try {
      await Supabase.instance.client
          .from('ingredients_uuid')
          .delete()
          .eq('id', id);
      await _fetchIngredients();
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

  // ---------------- EDIT INGREDIENT ----------------
  void _editIngredient(Map<String, dynamic> ingredient) {
    setState(() {
      _editingId = ingredient['id'];
      _ingredientNameController.text = ingredient['ingredient_name'] ?? '';
      _selectedUnit = ingredient['unit'];
      _costController.text = (ingredient['cost_per_unit'] != null)
          ? ingredient['cost_per_unit'].toString()
          : '';
      _vendorController.text = ingredient['vendor_id'] ?? '';
      _selectedStorage = ingredient['storage_type'];
      _selectedCategory = ingredient['category'];
    });
  }

  // ---------------- UI ----------------
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Ingredients')),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // --------- FILTERS (now with Search name) ----------
            Container(
              padding: const EdgeInsets.symmetric(vertical: 8.0, horizontal: 8),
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
                        child: TextFormField(
                          decoration: const InputDecoration(
                            labelText: 'Search name',
                            prefixIcon: Icon(Icons.search),
                          ),
                          onChanged: (val) {
                            _filterName = val;
                            _fetchIngredients();
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: _filterCategory,
                          hint: const Text('Category'),
                          onChanged: (val) {
                            _filterCategory = val;
                            _fetchIngredients();
                          },
                          items: _categories
                              .map(
                                (c) =>
                                    DropdownMenuItem(value: c, child: Text(c)),
                              )
                              .toList(),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextFormField(
                          decoration: const InputDecoration(
                            labelText: 'Vendor contains',
                          ),
                          onChanged: (val) {
                            _filterVendor = val;
                            _fetchIngredients();
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: _filterStorage,
                          hint: const Text('Storage'),
                          onChanged: (val) {
                            _filterStorage = val;
                            _fetchIngredients();
                          },
                          items: _storageTypes
                              .map(
                                (s) =>
                                    DropdownMenuItem(value: s, child: Text(s)),
                              )
                              .toList(),
                        ),
                      ),
                    ],
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () {
                        setState(() {
                          _filterName = null;
                          _filterCategory = null;
                          _filterVendor = null;
                          _filterStorage = null;
                        });
                        _fetchIngredients();
                      },
                      child: const Text('Clear Filters'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // --------- ADD / UPDATE FORM ----------
            Form(
              key: _formKey,
              child: Column(
                children: [
                  TextFormField(
                    controller: _ingredientNameController,
                    decoration: const InputDecoration(
                      labelText: 'Ingredient Name',
                    ),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: _selectedUnit,
                    hint: const Text('Select Unit'),
                    onChanged: (val) => setState(() => _selectedUnit = val),
                    items: _units
                        .map((u) => DropdownMenuItem(value: u, child: Text(u)))
                        .toList(),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _costController,
                    decoration: const InputDecoration(
                      labelText: 'Cost per Unit',
                    ),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _vendorController,
                    decoration: const InputDecoration(labelText: 'Vendor'),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: _selectedCategory,
                    hint: const Text('Category'),
                    onChanged: (val) => setState(() => _selectedCategory = val),
                    items: _categories
                        .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                        .toList(),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: _selectedStorage,
                    hint: const Text('Storage Type'),
                    onChanged: (val) => setState(() => _selectedStorage = val),
                    items: _storageTypes
                        .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                        .toList(),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      ElevatedButton(
                        onPressed: _addOrUpdateIngredient,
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
            const SizedBox(height: 16),

            // --------- LIST ----------
            const Text(
              'Ingredient List',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            Expanded(
              child: _ingredients.isEmpty
                  ? const Center(child: Text('No ingredients found.'))
                  : ListView.builder(
                      itemCount: _ingredients.length,
                      itemBuilder: (context, index) {
                        final item = _ingredients[index];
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
                                  onPressed: () => _editIngredient(item),
                                ),
                                IconButton(
                                  icon: const Icon(
                                    Icons.delete,
                                    color: Colors.red,
                                  ),
                                  onPressed: () =>
                                      _deleteIngredient(item['id']),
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
