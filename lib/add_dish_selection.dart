// lib/add_dish_selection.dart
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'add_dish_page.dart'; // ✅ NEW: create-dish screen

class AddDishSelectionPage extends StatefulWidget {
  const AddDishSelectionPage({Key? key}) : super(key: key);

  @override
  State<AddDishSelectionPage> createState() => _AddDishSelectionPageState();
}

class _AddDishSelectionPageState extends State<AddDishSelectionPage> {
  List<Map<String, dynamic>> _dishes = [];

  @override
  void initState() {
    super.initState();
    _fetchDishesWithIngredients();
  }

  Future<void> _fetchDishesWithIngredients() async {
    final dishesResponse = await Supabase.instance.client
        .from('dishes_new')
        .select();

    final dishes = List<Map<String, dynamic>>.from(dishesResponse);

    for (final dish in dishes) {
      final recipeResponse = await Supabase.instance.client
          .from('dishes_recipe')
          .select('ingredient_id, quantity_required')
          .eq('dish_id', dish['id']);

      final recipeItems = List<Map<String, dynamic>>.from(recipeResponse);

      for (final item in recipeItems) {
        final ingredientResponse = await Supabase.instance.client
            .from('ingredients_uuid')
            .select('ingredient_name')
            .eq('id', item['ingredient_id']);

        final ingredientName = ingredientResponse.isNotEmpty
            ? ingredientResponse.first['ingredient_name']
            : 'Unknown';

        item['ingredient_name'] = ingredientName;
      }

      dish['ingredients'] = recipeItems;
    }

    setState(() {
      _dishes = dishes;
    });
  }

  Widget _buildDishCard(Map<String, dynamic> dish) {
    final ingredients = dish['ingredients'] as List<dynamic>?;

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              dish['name'] ?? 'Unnamed Dish',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text("Total Servings: ${dish['total_servings']}"),
            const SizedBox(height: 8),
            if (ingredients != null && ingredients.isNotEmpty)
              ...ingredients.map(
                (ingredient) => Text(
                  "${ingredient['ingredient_name']}: ${ingredient['quantity_required']}",
                  style: const TextStyle(fontSize: 14),
                ),
              ),
            if (ingredients == null || ingredients.isEmpty)
              const Text(
                "No ingredients assigned yet.",
                style: TextStyle(
                  fontStyle: FontStyle.italic,
                  color: Colors.grey,
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Dishes'), centerTitle: true),

      // ✅ NEW: Add-dish FAB that opens the form and refreshes after return
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: const Text('Add dish'),
        onPressed: () async {
          final newDishId = await Navigator.push<String>(
            context,
            MaterialPageRoute(builder: (_) => const AddDishPage()),
          );
          if (newDishId != null) {
            await _fetchDishesWithIngredients(); // refresh list
          }
        },
      ),

      body: _dishes.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : ListView.builder(
              itemCount: _dishes.length,
              itemBuilder: (context, index) {
                return _buildDishCard(_dishes[index]);
              },
            ),
    );
  }
}
