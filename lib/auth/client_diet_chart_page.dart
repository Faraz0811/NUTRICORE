import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class ClientDietChartPage extends StatefulWidget {
  final String clientId; // clients.id (UUID)
  final String? clientName;

  const ClientDietChartPage({Key? key, required this.clientId, this.clientName})
    : super(key: key);

  @override
  State<ClientDietChartPage> createState() => _ClientDietChartPageState();
}

class _ClientDietChartPageState extends State<ClientDietChartPage> {
  final _sb = Supabase.instance.client;

  bool _loading = true;
  String? _error;

  // Default range: last 7 days to next 7 days
  late DateTime _from = DateTime(2023, 1, 1); // wide history
  late DateTime _to = DateTime(2035, 12, 31); // far future
  // dishId -> dish info
  final Map<String, Map<String, dynamic>> _dishById = {};

  // planDateStr -> mealNumber -> list of rows
  final Map<String, Map<int, List<Map<String, dynamic>>>> _plan = {};

  String _yyyyMmDd(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  @override
  void initState() {
    super.initState();
    _loadPlan();
  }

  Future<void> _loadPlan() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final fromStr = _yyyyMmDd(_from);
      final toStr = _yyyyMmDd(_to);

      // 1) Load this client's diet_chart rows for date range
      final rows = await _sb
          .from('diet_chart')
          .select(
            'plan_date, meal_number, dish_id, servings, preset, dish_index',
          )
          .eq('client_id', widget.clientId)
          .gte('plan_date', fromStr)
          .lte('plan_date', toStr)
          .order('plan_date')
          .order('meal_number')
          .order('dish_index');

      final list = List<Map<String, dynamic>>.from(rows as List);

      // 2) Collect dish IDs to fetch names/macros
      final dishIds = list
          .map((r) => (r['dish_id'] ?? '').toString())
          .where((id) => id.isNotEmpty)
          .toSet()
          .toList();

      _dishById.clear();
      if (dishIds.isNotEmpty) {
        final dishRows = await _sb
            .from('v_dishes_for_app')
            .select(
              'id, name, cal_per_serv, protein_per_serv, carbs_per_serv, fat_per_serv',
            )
            .in_('id', dishIds);

        for (final d in List<Map<String, dynamic>>.from(dishRows as List)) {
          _dishById[(d['id'] ?? '').toString()] = d;
        }
      }

      // 3) Group into _plan map
      _plan.clear();
      for (final r in list) {
        final dateStr = (r['plan_date'] ?? '').toString(); // 'YYYY-MM-DD'
        final meal = (r['meal_number'] as num?)?.toInt() ?? 1;

        _plan.putIfAbsent(dateStr, () => {});
        _plan[dateStr]!.putIfAbsent(meal, () => []);
        _plan[dateStr]![meal]!.add(r);
      }
    } catch (e) {
      _error = 'Failed to load diet chart: $e';
    } finally {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _pickRange() async {
    final fromPicked = await showDatePicker(
      context: context,
      initialDate: _from,
      firstDate: DateTime(2023),
      lastDate: DateTime(2035),
    );
    if (fromPicked == null) return;

    final toPicked = await showDatePicker(
      context: context,
      initialDate: _to.isBefore(fromPicked) ? fromPicked : _to,
      firstDate: fromPicked,
      lastDate: DateTime(2035),
    );
    if (toPicked == null) return;

    setState(() {
      _from = fromPicked;
      _to = toPicked;
    });

    await _loadPlan();
  }

  String _dishName(String dishId) {
    final d = _dishById[dishId];
    if (d == null) return 'Dish';
    return (d['name'] ?? 'Dish').toString();
  }

  @override
  Widget build(BuildContext context) {
    final titleName = (widget.clientName ?? 'My Diet Plan').trim();
    final dateKeys = _plan.keys.toList()..sort(); // ✅ sorted dates

    return Scaffold(
      appBar: AppBar(
        title: Text('Diet Chart • $titleName'),
        actions: [
          IconButton(
            tooltip: 'Pick date range',
            icon: const Icon(Icons.date_range),
            onPressed: _pickRange,
          ),
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: _loadPlan,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text(_error!))
          : _plan.isEmpty
          ? const Center(child: Text('No meals found in this date range.'))
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                // Date sections ✅
                for (final dateStr in dateKeys) ...[
                  Card(
                    child: ExpansionTile(
                      initiallyExpanded: dateStr == _yyyyMmDd(DateTime.now()),
                      title: Text(
                        dateStr,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      children: () {
                        final mealsMap = _plan[dateStr]!;
                        final mealNums = mealsMap.keys.toList()..sort();

                        return [
                          for (final mealNum in mealNums)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Meal $mealNum',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: Colors.deepPurple,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  ...mealsMap[mealNum]!.map((r) {
                                    final dishId = (r['dish_id'] ?? '')
                                        .toString();
                                    final servings =
                                        (r['servings'] as num?)?.toInt() ?? 1;
                                    final preset = (r['preset'] ?? 'Normal')
                                        .toString();

                                    return ListTile(
                                      dense: true,
                                      title: Text(_dishName(dishId)),
                                      subtitle: Text(
                                        'Servings: $servings • Preset: $preset',
                                      ),
                                    );
                                  }).toList(),
                                  const Divider(),
                                ],
                              ),
                            ),
                        ];
                      }(),
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}
