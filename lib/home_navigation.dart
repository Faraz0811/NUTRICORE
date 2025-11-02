// lib/home_navigation.dart
import 'package:flutter/material.dart';

// Tabs
import 'add_ingredient.dart'; // Ingredients library (CRUD)
import 'add_dish_selection.dart'; // Dishes library (list of dishes)
import 'add_dish.dart'; // Recipe Builder (assign ingredients)  ✅ Supabase version
import 'recipe_builder.dart'; // Meal Planner (production_plan)

// Bottom navigation shell for the app
class HomeNavigation extends StatefulWidget {
  const HomeNavigation({Key? key}) : super(key: key);

  @override
  State<HomeNavigation> createState() => _HomeNavigationState();
}

class _HomeNavigationState extends State<HomeNavigation> {
  int _selectedIndex = 0;

  // Main pages (order matches the nav bar)
  final List<Widget> _pages = const [
    AddIngredientPage(), // 0: Ingredients
    AddDishSelectionPage(), // 1: Dishes
    AddDishIngredientPage(), // 2: Recipe Builder (Supabase)
    RecipeBuilderPage(), // 3: Meal Planner
  ];

  // Bottom navigation items
  static const List<BottomNavigationBarItem> _navBarItems = [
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

  void _onItemTapped(int index) => setState(() => _selectedIndex = index);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // IndexedStack keeps each tab's state alive when switching
      body: IndexedStack(index: _selectedIndex, children: _pages),
      bottomNavigationBar: BottomNavigationBar(
        items: _navBarItems,
        currentIndex: _selectedIndex,
        selectedItemColor: Colors.purple,
        unselectedItemColor: Colors.grey,
        onTap: _onItemTapped,
        type: BottomNavigationBarType.fixed, // keep 4 icons visible
        showUnselectedLabels: true,
      ),
    );
  }
}
