import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AddIngredientPage extends StatefulWidget {
  const AddIngredientPage({Key? key}) : super(key: key);

  @override
  State<AddIngredientPage> createState() => _AddIngredientPageState();
}

class _AddIngredientPageState extends State<AddIngredientPage> {
  final _formKey = GlobalKey<FormState>();

  final TextEditingController _ingredientNameController =
      TextEditingController();
  final TextEditingController _costController = TextEditingController();
  final TextEditingController _vendorController = TextEditingController();

  String? _selectedUnit;
  String? _selectedStorage;
  String? _selectedCategory;
  String? _filterCategory;
  String? _filterVendor;
  String? _filterStorage;
  String? _editingId;

  List<Map<String, dynamic>> _ingredients = [];

  // Units synced with Supabase (case-insensitive)
  final List<String> _units = ['g', 'kg', 'ml', 'ltr', 'L', 'pcs'];
  final List<String> _storageTypes = ['Dry', 'Fridge', 'Freezer'];
  final List<String> _categories = [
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

  // ---------------- FETCH INGREDIENTS ----------------
  Future<void> _fetchIngredients() async {
    var query = Supabase.instance.client.from('ingredients_uuid').select();

    if (_filterCategory?.isNotEmpty ?? false) {
      query = query.eq('category', _filterCategory);
    }
    if (_filterVendor?.isNotEmpty ?? false) {
      query = query.ilike('vendor_id', '%$_filterVendor%');
    }
    if (_filterStorage?.isNotEmpty ?? false) {
      query = query.eq('storage_type', _filterStorage);
    }

    try {
      final response = await query.order('ingredient_name', ascending: true);
      setState(() {
        _ingredients = List<Map<String, dynamic>>.from(response);
      });
      print('Fetched ${_ingredients.length} ingredients successfully.');
    } catch (e) {
      print('⚠️ Error fetching ingredients: $e');
    }
  }

  // ---------------- ADD OR UPDATE INGREDIENT ----------------
  Future<void> _addOrUpdateIngredient() async {
    final name = _ingredientNameController.text.trim();
    final cost = double.tryParse(_costController.text.trim()) ?? 0.0;
    final vendor = _vendorController.text.trim();

    if (name.isEmpty || _selectedUnit == null) return;

    final data = {
      'ingredient_name': name,
      'unit': _selectedUnit,
      'cost_per_unit': cost == 0.0 ? null : cost,
      'vendor_id': vendor.isEmpty ? null : vendor,
      'storage_type': _selectedStorage,
      'category': _selectedCategory,
    };

    if (_editingId == null) {
      print('🟢 Inserting new ingredient...');
      await Supabase.instance.client.from('ingredients_uuid').insert(data);
    } else {
      final id = _editingId!.trim();
      print('🟡 Updating ingredient with ID: "$id"');

      try {
        final response = await Supabase.instance.client
            .from('ingredients_uuid')
            .update(data)
            .eq('id', id)
            .select();

        print('Update response: $response');

        if (response.isNotEmpty) {
          print('✅ Update successful for ${response.first['ingredient_name']}');
        } else {
          print('⚠️ Update failed or no record found for ID: $id');
        }
      } catch (e) {
        print('❌ Error during update: $e');
      }
    }

    _clearForm();
    _fetchIngredients();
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
    await Supabase.instance.client
        .from('ingredients_uuid')
        .delete()
        .eq('id', id);
    _fetchIngredients();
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
    print('Editing ingredient with ID: $_editingId');
  }

  // ---------------- UI ----------------
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Add Ingredients')),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ---------------- FILTER SECTION ----------------
            Container(
              padding: const EdgeInsets.symmetric(vertical: 8.0),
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
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: _filterCategory,
                          hint: const Text('Filter by Category'),
                          onChanged: (val) => setState(() {
                            _filterCategory = val;
                            _fetchIngredients();
                          }),
                          items: _categories
                              .map(
                                (cat) => DropdownMenuItem(
                                  value: cat,
                                  child: Text(cat),
                                ),
                              )
                              .toList(),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextFormField(
                          decoration: const InputDecoration(
                            labelText: 'Filter by Vendor',
                          ),
                          onChanged: (val) {
                            _filterVendor = val.trim();
                            _fetchIngredients();
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: _filterStorage,
                          hint: const Text('Filter by Storage'),
                          onChanged: (val) => setState(() {
                            _filterStorage = val;
                            _fetchIngredients();
                          }),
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
                  TextButton(
                    onPressed: () {
                      setState(() {
                        _filterCategory = null;
                        _filterVendor = null;
                        _filterStorage = null;
                      });
                      _fetchIngredients();
                    },
                    child: const Text('Clear Filters'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // ---------------- ADD / UPDATE SECTION ----------------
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
                    items: _units.map((unit) {
                      return DropdownMenuItem(value: unit, child: Text(unit));
                    }).toList(),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _costController,
                    decoration: const InputDecoration(
                      labelText: 'Cost per Unit (optional)',
                    ),
                    keyboardType: TextInputType.number,
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _vendorController,
                    decoration: const InputDecoration(
                      labelText: 'Vendor (optional)',
                    ),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: _selectedCategory,
                    hint: const Text('Select Category (optional)'),
                    onChanged: (val) => setState(() => _selectedCategory = val),
                    items: _categories
                        .map(
                          (cat) =>
                              DropdownMenuItem(value: cat, child: Text(cat)),
                        )
                        .toList(),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: _selectedStorage,
                    hint: const Text('Select Storage Type (optional)'),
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
                          _editingId == null
                              ? 'Add Ingredient'
                              : 'Update Ingredient',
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
            const SizedBox(height: 24),

            // ---------------- INGREDIENT LIST ----------------
            const Text(
              'Ingredient List',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: _ingredients.length,
                itemBuilder: (context, index) {
                  final item = _ingredients[index];
                  return Card(
                    child: ListTile(
                      title: Text(item['ingredient_name']),
                      subtitle: Text(
                        'Unit: ${item['unit'] ?? '-'} | Cost: ${item['cost_per_unit'] ?? '-'} | '
                        'Vendor: ${item['vendor_id'] ?? '-'} | Category: ${item['category'] ?? '-'} | '
                        'Storage: ${item['storage_type'] ?? '-'}',
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.edit, color: Colors.blue),
                            onPressed: () => _editIngredient(item),
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete, color: Colors.red),
                            onPressed: () => _deleteIngredient(item['id']),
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
