import 'add_ingredient.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'view_ingredients.dart';
import 'add_dish.dart';
import 'add_dish_ingredients.dart';
import 'home_navigation.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Supabase.initialize(
    url: 'https://nkxeziqgtxjawpauxxum.supabase.co',
    anonKey:
        'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Im5reGV6aXFndHhqYXdwYXV4eHVtIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NjA3NDQwMTcsImV4cCI6MjA3NjMyMDAxN30.dCljXDP9QRk_US7h93viB924Cc0R6EMnscTYp4u0Q7Y',
  );

  runApp(MyApp());
}

class MyApp extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'NutriCore1',
      home:
          const HomeNavigation(), // 👈 New combined screen to add dish + ingredient, // 👈 This opens the ingredient form
    );
  }
}
