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

  bool _loading = false;
  bool _saving = false;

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

  @override
  void dispose() {
    _ingredientNameController.dispose();
    _costController.dispose();
    _vendorController.dispose();
    super.dispose();
  }

  // ---------------- FETCH INGREDIENTS ----------------
  Future<void> _fetchIngredients() async {
    setState(() => _loading = true);
    try {
      // v1.x-safe: select() with NO column list → builder has .eq/.ilike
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

      final response = await query.order('ingredient_name', ascending: true);
      setState(() {
        _ingredients = List<Map<String, dynamic>>.from(response as List);
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Load failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // ---------------- ADD OR UPDATE INGREDIENT ----------------
  Future<void> _addOrUpdateIngredient() async {
    if (_saving) return;

    if (!_formKey.currentState!.validate()) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please fix the highlighted fields')),
      );
      return;
    }

    final name = _ingredientNameController.text.trim();
    final costText = _costController.text.trim().replaceAll(',', '.');
    final cost = costText.isEmpty ? null : double.tryParse(costText);
    final vendor = _vendorController.text.trim();

    final data = {
      'ingredient_name': name,
      'unit': _selectedUnit,
      'cost_per_unit': cost,
      'vendor_id': vendor.isEmpty ? null : vendor,
      'storage_type': _selectedStorage,
      'category': _selectedCategory,
    };

    setState(() => _saving = true);
    try {
      if (_editingId == null) {
        await Supabase.instance.client.from('ingredients_uuid').insert(data);
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('Ingredient added')));
        }
      } else {
        final id = _editingId!.trim();
        await Supabase.instance.client
            .from('ingredients_uuid')
            .update(data)
            .eq('id', id);
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('Ingredient updated')));
        }
      }

      _clearForm();
      await _fetchIngredients();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Save failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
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

  // ---------------- DELETE INGREDIENT (unlink then delete) ----------------
  Future<void> _deleteIngredient(String id) async {
    try {
      // 1) Where is this ingredient used?
      final refs = await Supabase.instance.client
          .from('dishes_recipe')
          .select('dish_id, dishes_new(name)')
          .eq('ingredient_id', id);

      final uses = List<Map<String, dynamic>>.from(
        refs as List? ?? const <Map<String, dynamic>>[],
      );
      final refCount = uses.length;

      final dishNames =
          uses
              .map((r) => (r['dishes_new']?['name'] ?? 'Unknown').toString())
              .toSet()
              .toList()
            ..sort();

      // 2) Confirm with the user
      final proceed =
          await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('Delete ingredient?'),
              content: refCount == 0
                  ? const Text(
                      'This ingredient is not used in any recipe. Delete it?',
                    )
                  : SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'This ingredient is used in $refCount recipe item(s). '
                            'It will be removed from these dishes:',
                          ),
                          const SizedBox(height: 8),
                          ...dishNames.take(10).map((n) => Text('• $n')),
                          if (dishNames.length > 10)
                            Text('…and ${dishNames.length - 10} more'),
                        ],
                      ),
                    ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Cancel'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Delete'),
                ),
              ],
            ),
          ) ??
          false;
      if (!proceed) return;

      // 3) Unlink from recipes first (so FK doesn't block us)
      if (refCount > 0) {
        await Supabase.instance.client
            .from('dishes_recipe')
            .delete()
            .eq('ingredient_id', id);
      }

      // 4) Delete the ingredient itself
      await Supabase.instance.client
          .from('ingredients_uuid')
          .delete()
          .eq('id', id);

      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Ingredient deleted')));
      }
      await _fetchIngredients();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Delete failed: $e')));
      }
    }
  }

  // ---------------- EDIT INGREDIENT ----------------
  void _editIngredient(Map<String, dynamic> ingredient) {
    setState(() {
      _editingId = ingredient['id']?.toString();
      _ingredientNameController.text = ingredient['ingredient_name'] ?? '';
      _selectedUnit = ingredient['unit']?.toString();
      final cp = ingredient['cost_per_unit'];
      _costController.text = (cp == null) ? '' : '$cp';
      _vendorController.text = ingredient['vendor_id']?.toString() ?? '';
      _selectedStorage = ingredient['storage_type']?.toString();
      _selectedCategory = ingredient['category']?.toString();
    });
  }

  // ---------------- UI ----------------
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Ingredients')),
      body: SafeArea(
        child: CustomScrollView(
          slivers: [
            // ---------- Filters + Form ----------
            SliverToBoxAdapter(
              child: Padding(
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
                                        (s) => DropdownMenuItem(
                                          value: s,
                                          child: Text(s),
                                        ),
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
                      autovalidateMode: AutovalidateMode.onUserInteraction,
                      child: Column(
                        children: [
                          TextFormField(
                            controller: _ingredientNameController,
                            decoration: const InputDecoration(
                              labelText: 'Ingredient Name',
                              border: OutlineInputBorder(),
                            ),
                            validator: (v) {
                              final t = (v ?? '').trim();
                              if (t.isEmpty) return 'Enter a name';
                              if (t.length < 2) return 'Name is too short';
                              return null;
                            },
                          ),
                          const SizedBox(height: 8),
                          DropdownButtonFormField<String>(
                            value: _selectedUnit,
                            hint: const Text('Select Unit'),
                            decoration: const InputDecoration(
                              border: OutlineInputBorder(),
                            ),
                            onChanged: (val) =>
                                setState(() => _selectedUnit = val),
                            validator: (v) =>
                                v == null ? 'Select a unit' : null,
                            items: _units
                                .map(
                                  (unit) => DropdownMenuItem(
                                    value: unit,
                                    child: Text(unit),
                                  ),
                                )
                                .toList(),
                          ),
                          const SizedBox(height: 8),
                          TextFormField(
                            controller: _costController,
                            decoration: const InputDecoration(
                              labelText: 'Cost per Unit (optional)',
                              border: OutlineInputBorder(),
                              helperText: 'Use . or , for decimals',
                            ),
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(
                                RegExp(r'^\d*[,.]?\d{0,2}$'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          TextFormField(
                            controller: _vendorController,
                            decoration: const InputDecoration(
                              labelText: 'Vendor (optional)',
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 8),
                          DropdownButtonFormField<String>(
                            value: _selectedCategory,
                            hint: const Text('Select Category (optional)'),
                            decoration: const InputDecoration(
                              border: OutlineInputBorder(),
                            ),
                            onChanged: (val) =>
                                setState(() => _selectedCategory = val),
                            items: _categories
                                .map(
                                  (cat) => DropdownMenuItem(
                                    value: cat,
                                    child: Text(cat),
                                  ),
                                )
                                .toList(),
                          ),
                          const SizedBox(height: 8),
                          DropdownButtonFormField<String>(
                            value: _selectedStorage,
                            hint: const Text('Select Storage Type (optional)'),
                            decoration: const InputDecoration(
                              border: OutlineInputBorder(),
                            ),
                            onChanged: (val) =>
                                setState(() => _selectedStorage = val),
                            items: _storageTypes
                                .map(
                                  (s) => DropdownMenuItem(
                                    value: s,
                                    child: Text(s),
                                  ),
                                )
                                .toList(),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              ElevatedButton(
                                onPressed: _saving
                                    ? null
                                    : _addOrUpdateIngredient,
                                child: Text(
                                  _editingId == null
                                      ? (_saving ? 'Saving…' : 'Add Ingredient')
                                      : (_saving
                                            ? 'Saving…'
                                            : 'Update Ingredient'),
                                ),
                              ),
                              if (_editingId != null)
                                TextButton(
                                  onPressed: _saving ? null : _clearForm,
                                  child: const Text('Cancel Edit'),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),

                    const Text(
                      'Ingredient List',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              ),
            ),

            // ---------- List (single scrollable with slivers) ----------
            if (_loading)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: CircularProgressIndicator()),
                ),
              )
            else if (_ingredients.isEmpty)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No ingredients found.'),
                ),
              )
            else
              SliverList(
                delegate: SliverChildBuilderDelegate((context, index) {
                  final item = _ingredients[index];
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                    child: Card(
                      child: ListTile(
                        title: Text(item['ingredient_name'] ?? ''),
                        subtitle: Text(
                          'Unit: ${item['unit'] ?? '-'}  •  '
                          'Cost: ${item['cost_per_unit'] ?? '-'}  •  '
                          'Vendor: ${item['vendor_id'] ?? '-'}  •  '
                          'Category: ${item['category'] ?? '-'}  •  '
                          'Storage: ${item['storage_type'] ?? '-'}',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.edit, color: Colors.blue),
                              onPressed: () => _editIngredient(item),
                              tooltip: 'Edit',
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete, color: Colors.red),
                              onPressed: () =>
                                  _deleteIngredient(item['id'].toString()),
                              tooltip: 'Delete',
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }, childCount: _ingredients.length),
              ),

            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ],
        ),
      ),
    );
  }
}
