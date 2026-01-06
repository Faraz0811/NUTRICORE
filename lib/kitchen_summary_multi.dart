import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class KitchenSummaryMultiPage extends StatefulWidget {
  final DateTime initialStart;
  final DateTime initialEnd;

  const KitchenSummaryMultiPage({
    super.key,
    required this.initialStart,
    required this.initialEnd,
  });

  @override
  State<KitchenSummaryMultiPage> createState() =>
      _KitchenSummaryMultiPageState();
}

class _KitchenSummaryMultiPageState extends State<KitchenSummaryMultiPage> {
  final _sb = Supabase.instance.client;

  late DateTime _fromDate;
  late DateTime _toDate;

  bool _loading = false;
  Map<String, double> _totals = {};

  @override
  void initState() {
    super.initState();
    _fromDate = widget.initialStart;
    _toDate = widget.initialEnd;
  }

  // ---------------------------------------------------------
  // DATE PICKERS
  // ---------------------------------------------------------
  Future<void> _pickFromDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _fromDate,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked != null) setState(() => _fromDate = picked);
  }

  Future<void> _pickToDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _toDate,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked != null) setState(() => _toDate = picked);
  }

  // ---------------------------------------------------------
  // GENERATE SUMMARY
  // ---------------------------------------------------------
  Future<void> _generateSummary() async {
    setState(() {
      _loading = true;
      _totals.clear();
    });

    final from = _fromDate.toIso8601String().substring(0, 10);
    final to = _toDate.toIso8601String().substring(0, 10);

    // Load all meals from date range
    final response = await _sb
        .from('diet_chart')
        .select('dish_id, servings')
        .gte('plan_date', from)
        .lte('plan_date', to);

    final List rows = response as List;

    final Map<String, double> totals = {};

    // For each row: lookup dish name + add servings
    for (final row in rows) {
      final dishId = row['dish_id'];
      final servings = (row['servings'] as int).toDouble();

      final dish = await _sb
          .from('dishes_new')
          .select('name')
          .eq('id', dishId)
          .maybeSingle();

      if (dish == null) continue;

      final name = dish['name'] ?? 'Unknown Dish';
      totals[name] = (totals[name] ?? 0) + servings;
    }

    setState(() {
      _totals = totals;
      _loading = false;
    });
  }

  // ---------------------------------------------------------
  // UI
  // ---------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("Multi-Day Kitchen Summary")),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            // FROM DATE
            Row(
              children: [
                const Text("From:", style: TextStyle(fontSize: 16)),
                const SizedBox(width: 16),
                ElevatedButton(
                  onPressed: _pickFromDate,
                  child: Text(_fromDate.toIso8601String().substring(0, 10)),
                ),
              ],
            ),

            const SizedBox(height: 20),

            // TO DATE
            Row(
              children: [
                const Text("To:", style: TextStyle(fontSize: 16)),
                const SizedBox(width: 36),
                ElevatedButton(
                  onPressed: _pickToDate,
                  child: Text(_toDate.toIso8601String().substring(0, 10)),
                ),
              ],
            ),

            const SizedBox(height: 30),

            // GENERATE BUTTON
            ElevatedButton.icon(
              onPressed: _loading ? null : _generateSummary,
              icon: const Icon(Icons.calculate),
              label: const Text("Generate Summary"),
            ),

            const SizedBox(height: 20),

            // RESULTS
            if (_loading) const CircularProgressIndicator(),

            if (!_loading)
              Expanded(
                child: ListView(
                  children: _totals.entries.map((entry) {
                    return ListTile(
                      title: Text(entry.key),
                      trailing: Text(
                        "${entry.value.toStringAsFixed(0)} servings",
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    );
                  }).toList(),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
