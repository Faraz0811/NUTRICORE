import 'package:flutter/material.dart';

import 'add_ingredient.dart'; // Ingredients form
import 'add_dish_selection.dart'; // Dishes page (view/filter/edit servings)
import 'add_dish_ingredients.dart'; // Recipe Builder page (assign ingredients)
import 'recipe_builder.dart'; // Daily Meal Planner page

class HomeNavigation extends StatefulWidget {
  const HomeNavigation({Key? key}) : super(key: key);

  @override
  State<HomeNavigation> createState() => _HomeNavigationState();
}

class _HomeNavigationState extends State<HomeNavigation> {
  int _selectedIndex = 0;

  // ✅ Main pages for bottom navigation
  final List<Widget> _pages = [
    const AddIngredientPage(), // Ingredients tab
    const AddDishSelectionPage(), // Dishes tab
    AddDishIngredientPage(), // Recipe Builder (assign ingredients)
    const RecipeBuilderPage(), // Daily Meal Planner
  ];

  // ✅ Bottom Navigation Bar Items
  final List<BottomNavigationBarItem> _navBarItems = const [
    BottomNavigationBarItem(icon: Icon(Icons.kitchen), label: 'Ingredients'),
    BottomNavigationBarItem(icon: Icon(Icons.fastfood), label: 'Dishes'),
    BottomNavigationBarItem(
      icon: Icon(Icons.assignment),
      label: 'Recipe Builder',
    ),
    BottomNavigationBarItem(
      icon: Icon(Icons.calendar_today),
      label: 'Meal Planner',
    ),
  ];

  // ✅ Handle navigation tap
  void _onItemTapped(int index) {
    setState(() {
      _selectedIndex = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _pages[_selectedIndex],
      bottomNavigationBar: BottomNavigationBar(
        items: _navBarItems,
        currentIndex: _selectedIndex,
        selectedItemColor: Colors.purple,
        unselectedItemColor: Colors.grey,
        onTap: _onItemTapped,
        type: BottomNavigationBarType.fixed, // ✅ Keeps 4 icons visible
      ),
    );
  }
}
