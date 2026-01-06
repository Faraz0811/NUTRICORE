import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../add_dish_selection.dart';
import '../intake_wizard/client_form_wizard.dart';
import '../add_ingredient.dart';
import 'client_diet_chart_page.dart';
import 'client_progress_page.dart';

class ClientHomePage extends StatelessWidget {
  final String clientId;
  final String? clientName;
  final bool adminPreview;

  const ClientHomePage({
    Key? key,
    required this.clientId,
    this.clientName,
    this.adminPreview = false,
  }) : super(key: key);
  @override
  Widget build(BuildContext context) {
    final sb = Supabase.instance.client;

    return Scaffold(
      appBar: AppBar(
        leading: adminPreview
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: () => Navigator.pop(context),
              )
            : null,
        title: Text(
          clientName == null || clientName!.trim().isEmpty
              ? 'My Nutrition'
              : 'My Nutrition • ${clientName!.trim()}',
        ),
        actions: [
          // ✅ Only real clients should see Logout
          if (!adminPreview)
            IconButton(
              icon: const Icon(Icons.logout),
              onPressed: () async => sb.auth.signOut(),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (adminPreview)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  Icon(Icons.lock, color: Colors.deepPurple.shade700, size: 18),
                  const SizedBox(width: 8),
                  Text(
                    'Admin preview (locked to this client)',
                    style: TextStyle(
                      color: Colors.deepPurple.shade700,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),

          ListTile(
            leading: const Icon(Icons.restaurant_menu),
            title: const Text('My Dishes'),
            subtitle: const Text('Rate and review dishes'),
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => AddDishSelectionPage(
                    clientLock: true,
                    lockedClientId: clientId,
                  ),
                ),
              );
            },
          ),

          ListTile(
            leading: const Icon(Icons.spa),
            title: const Text('My Ingredients'),
            subtitle: const Text('Set ingredient preferences & allergies'),
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => AddIngredientPage(
                    clientLock: true,
                    lockedClientId: clientId,
                  ),
                ),
              );
            },
          ),

          ListTile(
            leading: const Icon(Icons.assignment),
            title: const Text('My Intake Form'),
            subtitle: const Text('Update preferences & health info'),
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ClientFormWizard(
                    clientId: clientId,
                    clientName: clientName,
                    startAtReview: true, // ✅ nice default for client portal
                  ),
                ),
              );
            },
          ),

          ListTile(
            leading: const Icon(Icons.calendar_month),
            title: const Text('My Diet Chart'),
            subtitle: const Text('View your meals (past & upcoming)'),
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ClientDietChartPage(
                    clientId: clientId,
                    clientName: clientName,
                  ),
                ),
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.trending_up),
            title: const Text('My Progress'),
            subtitle: const Text('Weight, cheat meals, skipped meals'),
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ClientProgressPage(
                    clientId: clientId,
                    clientName: clientName,
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
