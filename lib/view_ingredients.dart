import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class ViewIngredientsPage extends StatefulWidget {
  @override
  _ViewIngredientsPageState createState() => _ViewIngredientsPageState();
}

class _ViewIngredientsPageState extends State<ViewIngredientsPage> {
  final _formKey = GlobalKey<FormState>();
  String ingredientName = '';
  double quantity = 0;
  String unit = '';

  Future<List<Map<String, dynamic>>> fetchIngredients() async {
    final response = await Supabase.instance.client
        .from('ingredients_uuid')
        .select()
        .order('created_at', ascending: false); // optional: latest first
    return List<Map<String, dynamic>>.from(response);
  }

  late Future<List<Map<String, dynamic>>> _ingredients;

  @override
  void initState() {
    super.initState();
    _ingredients = fetchIngredients();
  }

  Future<void> _submitIngredient() async {
    try {
      await Supabase.instance.client.from('ingredients_uuid').insert({
        'ingredient_name': ingredientName,
        'quantity': quantity,
        'unit': unit,
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Ingredient added successfully ✅')),
      );

      // Reset form
      _formKey.currentState?.reset();
      ingredientName = '';
      quantity = 0;
      unit = '';

      // Refresh the list
      setState(() {
        _ingredients = fetchIngredients();
      });
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Insert failed: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Ingredients')),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            // Form section
            Form(
              key: _formKey,
              child: Column(
                children: [
                  TextFormField(
                    decoration: InputDecoration(labelText: 'Ingredient Name'),
                    onChanged: (value) => ingredientName = value,
                    validator: (value) =>
                        value == null || value.isEmpty ? 'Enter a name' : null,
                  ),
                  TextFormField(
                    decoration: InputDecoration(labelText: 'Quantity'),
                    keyboardType: TextInputType.number,
                    onChanged: (value) =>
                        quantity = double.tryParse(value) ?? 0,
                    validator: (value) => value == null || value.isEmpty
                        ? 'Enter quantity'
                        : null,
                  ),
                  TextFormField(
                    decoration: InputDecoration(
                      labelText: 'Unit (e.g. g, ml, pcs)',
                    ),
                    onChanged: (value) => unit = value,
                    validator: (value) =>
                        value == null || value.isEmpty ? 'Enter unit' : null,
                  ),
                  SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: () {
                      if (_formKey.currentState!.validate()) {
                        _submitIngredient();
                      }
                    },
                    child: Text('Add Ingredient'),
                  ),
                ],
              ),
            ),
            SizedBox(height: 20),

            // List section
            Expanded(
              child: FutureBuilder<List<Map<String, dynamic>>>(
                future: _ingredients,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting)
                    return Center(child: CircularProgressIndicator());
                  if (snapshot.hasError)
                    return Center(
                      child: Text('Error: ${snapshot.error.toString()}'),
                    );
                  if (!snapshot.hasData || snapshot.data!.isEmpty)
                    return Center(child: Text('No ingredients found.'));

                  final ingredients = snapshot.data!;
                  return ListView.builder(
                    itemCount: ingredients.length,
                    itemBuilder: (context, index) {
                      final item = ingredients[index];
                      return ListTile(
                        title: Text(item['ingredient_name']),
                        subtitle: Text(
                          'Quantity: ${item['quantity']} ${item['unit']}',
                        ),
                      );
                    },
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
