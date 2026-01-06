import 'package:flutter/material.dart';

class KitchenSummaryPage extends StatelessWidget {
  final DateTime date;
  final Map<String, double> totals;

  const KitchenSummaryPage({
    super.key,
    required this.date,
    required this.totals,
  });

  @override
  Widget build(BuildContext context) {
    final sorted = totals.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));

    return Scaffold(
      appBar: AppBar(
        title: Text("Kitchen Summary – ${date.toString().substring(0, 10)}"),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          for (final entry in sorted)
            ListTile(
              title: Text(entry.key),
              trailing: Text(
                "${entry.value.toStringAsFixed(0)} servings",
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          const Divider(),
          Text(
            "TOTAL: ${totals.values.fold<double>(0, (sum, v) => sum + v).toStringAsFixed(0)} servings",
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }
}
