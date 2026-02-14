import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class ProductionSummaryPage extends StatefulWidget {
  final List<String> dishIds;

  const ProductionSummaryPage({Key? key, required this.dishIds})
    : super(key: key);

  @override
  State<ProductionSummaryPage> createState() => _ProductionSummaryPageState();
}

class _ProductionSummaryPageState extends State<ProductionSummaryPage> {
  final SupabaseClient _sb = Supabase.instance.client;

  bool _loading = true;
  String? _error;

  // dishId -> name
  final Map<String, String> _dishNameById = {};

  // totals
  int _totalSteps = 0;
  double _totalMinutes = 0;

  // per dish: dishId -> {steps, minutes}
  final Map<String, _Agg> _perDish = {};

  // equipment/action summaries
  final Map<String, _Agg> _equipment = {};
  final Map<String, _Agg> _actions = {};

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  double _toDouble(dynamic v) {
    if (v == null) return 0;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? 0;
  }

  Map<String, dynamic>? _asMap(dynamic v) {
    if (v == null) return null;
    if (v is Map) return Map<String, dynamic>.from(v);
    if (v is List && v.isNotEmpty && v.first is Map) {
      return Map<String, dynamic>.from(v.first as Map);
    }
    return null;
  }

  String _pickNameFromJoin(dynamic joined, String fallbackText) {
    final m = _asMap(joined);
    final name = (m?['name'] ?? '').toString().trim();
    if (name.isNotEmpty) return name;
    final fb = fallbackText.trim();
    return fb.isNotEmpty ? fb : '(unspecified)';
  }

  Future<void> _loadAll() async {
    if (widget.dishIds.isEmpty) {
      setState(() {
        _loading = false;
        _error = null;
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    // reset
    _dishNameById.clear();
    _equipment.clear();
    _actions.clear();
    _perDish.clear();
    _totalSteps = 0;
    _totalMinutes = 0;

    try {
      // 1) Load dish names (so we can show per-dish breakdown nicely)
      final dishRows = await _sb
          .from('v_dishes_for_app')
          .select('id, name')
          .in_('id', widget.dishIds);

      for (final r in List<Map<String, dynamic>>.from(dishRows as List)) {
        final id = (r['id'] ?? '').toString();
        final name = (r['name'] ?? 'Unnamed').toString();
        if (id.isNotEmpty) _dishNameById[id] = name;
      }

      // 2) Load steps for those dishes + join action/equipment names
      final stepRows = await _sb
          .from('recipe_steps')
          .select(
            'dish_id, duration_minutes, '
            'action, equipment, '
            'recipe_actions!recipe_steps_action_id_fkey(name), '
            'recipe_equipment!recipe_steps_equipment_id_fkey(name)',
          )
          .in_('dish_id', widget.dishIds);

      final steps = List<Map<String, dynamic>>.from(stepRows as List);

      for (final s in steps) {
        final dishId = (s['dish_id'] ?? '').toString();
        if (dishId.isEmpty) continue;

        final minutes = _toDouble(s['duration_minutes']);
        _totalSteps += 1;
        _totalMinutes += minutes;

        // Per-dish
        _perDish.putIfAbsent(dishId, () => _Agg()).add(dishId, minutes);

        // Equipment (prefer FK join, fallback to old text column)
        final equipmentName = _pickNameFromJoin(
          s['recipe_equipment'],
          (s['equipment'] ?? '').toString(),
        );
        _equipment
            .putIfAbsent(equipmentName, () => _Agg())
            .add(dishId, minutes);

        // Action (prefer FK join, fallback to old text column)
        final actionName = _pickNameFromJoin(
          s['recipe_actions'],
          (s['action'] ?? '').toString(),
        );
        _actions.putIfAbsent(actionName, () => _Agg()).add(dishId, minutes);
      }

      if (!mounted) return;
      setState(() => _loading = false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Failed to load production summary: $e';
      });
    }
  }

  String _mins(double v) => v.toStringAsFixed(0);

  List<MapEntry<String, _Agg>> _sorted(Map<String, _Agg> m) {
    final list = m.entries.toList();
    list.sort((a, b) {
      // sort by dishes using desc, then steps desc, then minutes desc
      final d = b.value.dishes.length.compareTo(a.value.dishes.length);
      if (d != 0) return d;
      final s = b.value.steps.compareTo(a.value.steps);
      if (s != 0) return s;
      return b.value.minutes.compareTo(a.value.minutes);
    });
    return list;
  }

  List<MapEntry<String, _Agg>> _sortedDishes() {
    final list = _perDish.entries.toList();
    list.sort((a, b) => b.value.minutes.compareTo(a.value.minutes));
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final dishCount = widget.dishIds.length;

    return Scaffold(
      appBar: AppBar(
        title: Text('Production Summary ($dishCount dishes)'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: _loadAll,
          ),
        ],
      ),
      body: widget.dishIds.isEmpty
          ? const Center(
              child: Text("Today's menu is empty. Add dishes first."),
            )
          : _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text(_error!))
          : RefreshIndicator(
              onRefresh: _loadAll,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  // Overview
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Overview',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text('Dishes: $dishCount'),
                          Text('Steps: $_totalSteps'),
                          Text(
                            'Estimated total time: ${_mins(_totalMinutes)} min',
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Note: Total time is the sum of step durations. It does not account for parallel work.',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.black54,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 12),

                  // Per dish
                  _sectionHeader('Per-dish time'),
                  Card(
                    child: Column(
                      children: [
                        for (final e in _sortedDishes())
                          ListTile(
                            title: Text(_dishNameById[e.key] ?? e.key),
                            subtitle: Text(
                              '${e.value.steps} steps • ${_mins(e.value.minutes)} min',
                            ),
                          ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 12),

                  // Equipment
                  _sectionHeader('Equipment needed'),
                  Card(
                    child: Column(
                      children: [
                        for (final e in _sorted(_equipment))
                          ListTile(
                            title: Text(e.key),
                            subtitle: Text(
                              '${e.value.dishes.length} dishes • ${e.value.steps} steps • ${_mins(e.value.minutes)} min',
                            ),
                          ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 12),

                  // Actions
                  _sectionHeader('Actions performed'),
                  Card(
                    child: Column(
                      children: [
                        for (final a in _sorted(_actions))
                          ListTile(
                            title: Text(a.key),
                            subtitle: Text(
                              '${a.value.dishes.length} dishes • ${a.value.steps} steps • ${_mins(a.value.minutes)} min',
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _sectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
    );
  }
}

class _Agg {
  int steps = 0;
  double minutes = 0;
  final Set<String> dishes = <String>{};

  void add(String dishId, double mins) {
    steps += 1;
    minutes += mins;
    dishes.add(dishId);
  }
}
