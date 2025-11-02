import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class RecipeBuilderPage extends StatefulWidget {
  const RecipeBuilderPage({Key? key}) : super(key: key);

  @override
  State<RecipeBuilderPage> createState() => _RecipeBuilderPageState();
}

class _RecipeBuilderPageState extends State<RecipeBuilderPage> {
  final SupabaseClient _supabase = Supabase.instance.client;

  List<Map<String, dynamic>> _productionPlans = [];
  bool _loading = false;

  // For adding/editing
  final TextEditingController _servingsController = TextEditingController();
  DateTime? _selectedDate;
  String? _selectedMeal;
  String? _selectedDish;

  final List<String> _meals = ['Meal 1', 'Meal 2', 'Meal 3', 'Meal 4'];

  @override
  void initState() {
    super.initState();
    _fetchPlans();
  }

  // Fetch all plans
  Future<void> _fetchPlans() async {
    setState(() => _loading = true);
    final response = await _supabase
        .from('production_plan')
        .select('id, plan_date, dish_id, servings, dishes_new(name)')
        .order('plan_date', ascending: true);
    setState(() {
      _productionPlans = List<Map<String, dynamic>>.from(response);
      _loading = false;
    });
  }

  // Add new plan
  Future<void> _addPlan() async {
    if (_selectedDish == null ||
        _servingsController.text.isEmpty ||
        _selectedDate == null)
      return;
    await _supabase.from('production_plan').insert({
      'plan_date': _selectedDate!.toIso8601String(),
      'dish_id': _selectedDish,
      'servings': double.tryParse(_servingsController.text),
    });
    _clearForm();
    _fetchPlans();
  }

  void _clearForm() {
    _selectedDish = null;
    _selectedMeal = null;
    _selectedDate = null;
    _servingsController.clear();
  }

  // Delete a plan
  Future<void> _deletePlan(String id) async {
    await _supabase.from('production_plan').delete().eq('id', id);
    _fetchPlans();
  }

  // Date picker
  Future<void> _pickDate(BuildContext context) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime(2030),
    );
    if (picked != null) setState(() => _selectedDate = picked);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Recipe Builder')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ---------- ADD NEW PLAN FORM ----------
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade100,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Add New Dish to Plan',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 8),
                        DropdownButtonFormField<String>(
                          value: _selectedMeal,
                          hint: const Text('Select Meal Type (Meal 1–4)'),
                          onChanged: (val) =>
                              setState(() => _selectedMeal = val),
                          items: _meals
                              .map(
                                (m) =>
                                    DropdownMenuItem(value: m, child: Text(m)),
                              )
                              .toList(),
                        ),
                        const SizedBox(height: 8),
                        FutureBuilder<List<Map<String, dynamic>>>(
                          future: _supabase
                              .from('dishes_new')
                              .select('id, name'),
                          builder: (context, snapshot) {
                            if (!snapshot.hasData) {
                              return const CircularProgressIndicator();
                            }
                            final dishes = snapshot.data!;
                            return DropdownButtonFormField<String>(
                              value: _selectedDish,
                              hint: const Text('Select Dish'),
                              onChanged: (val) =>
                                  setState(() => _selectedDish = val),
                              items: dishes
                                  .map(
                                    (dish) => DropdownMenuItem(
                                      value: dish['id'].toString(),
                                      child: Text(dish['name']),
                                    ),
                                  )
                                  .toList(),
                            );
                          },
                        ),
                        const SizedBox(height: 8),
                        TextFormField(
                          controller: _servingsController,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Servings',
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              _selectedDate == null
                                  ? 'Select Date'
                                  : 'Date: ${_selectedDate!.toLocal().toString().split(" ")[0]}',
                            ),
                            TextButton(
                              onPressed: () => _pickDate(context),
                              child: const Text('Pick Date'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ElevatedButton(
                          onPressed: _addPlan,
                          child: const Text('Add Dish Plan'),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 20),

                  // ---------- EXISTING PLANS LIST ----------
                  const Text(
                    'Planned Dishes',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                  const SizedBox(height: 8),
                  ..._productionPlans.map((plan) {
                    final dishName = plan['dishes_new']?['name'] ?? 'Unknown';
                    final servings = plan['servings'] ?? '-';
                    final date = plan['plan_date']?.split('T').first ?? '-';
                    return Card(
                      child: ListTile(
                        title: Text(dishName),
                        subtitle: Text('Servings: $servings | Date: $date'),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete, color: Colors.red),
                          onPressed: () => _deletePlan(plan['id']),
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ),
    );
  }
}
