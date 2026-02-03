import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:provider/provider.dart';

import 'auth/auth_gate.dart';
import 'app_session.dart';
import 'widgets/landing/landing_theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Supabase.initialize(
    url: 'https://nkxeziqgtxjawpauxxum.supabase.co',
    anonKey:
        'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Im5reGV6aXFndHhqYXdwYXV4eHVtIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NjA3NDQwMTcsImV4cCI6MjA3NjMyMDAxN30.dCljXDP9QRk_US7h93viB924Cc0R6EMnscTYp4u0Q7Y',
  );

  runApp(
    ChangeNotifierProvider(create: (_) => AppSession(), child: const MyApp()),
  );
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'NutriCore',
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: LandingTheme.brand,
        scaffoldBackgroundColor: LandingTheme.bg,
      ),
      home: const AuthGate(),
    );
  }
}
