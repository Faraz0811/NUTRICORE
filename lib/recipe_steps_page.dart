import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class RecipeStepsPage extends StatefulWidget {
  final String dishId;
  final String dishName;

  const RecipeStepsPage({
    Key? key,
    required this.dishId,
    required this.dishName,
  }) : super(key: key);

  @override
  State<RecipeStepsPage> createState() => _RecipeStepsPageState();
}

class _RecipeStepsPageState extends State<RecipeStepsPage> {
  final SupabaseClient _sb = Supabase.instance.client;

  bool _loading = true;
  bool _savingOrder = false;
  String? _error;

  List<Map<String, dynamic>> _steps = [];

  // NEW: lookup tables
  List<Map<String, dynamic>> _actions = [];
  List<Map<String, dynamic>> _equipment = [];

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    await _loadLookups();
    await _loadSteps();
  }

  Future<void> _loadLookups() async {
    try {
      final a = await _sb
          .from('recipe_actions')
          .select('id, name')
          .order('name', ascending: true);

      final e = await _sb
          .from('recipe_equipment')
          .select('id, name, category')
          .order('name', ascending: true);

      _actions = List<Map<String, dynamic>>.from(a as List);
      _equipment = List<Map<String, dynamic>>.from(e as List);

      if (mounted) setState(() {});
    } catch (err) {
      debugPrint('Failed to load lookups: $err');
      // We don't block the page; user can still use steps without action/equipment.
    }
  }

  Future<void> _loadSteps() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final res = await _sb
          .from('recipe_steps')
          .select(
            'id, dish_id, step_order, instruction, '
            'action_id, equipment_id, action, equipment, duration_minutes, temperature_c',
          )
          .eq('dish_id', widget.dishId)
          .order('step_order', ascending: true);

      _steps = List<Map<String, dynamic>>.from(res as List);
    } catch (e) {
      _error = 'Failed to load steps: $e';
    } finally {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  int _asInt(dynamic v) {
    if (v == null) return 0;
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse(v.toString()) ?? 0;
  }

  double _asDouble(dynamic v) {
    if (v == null) return 0;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? 0;
  }

  double? _asDoubleOrNull(String s) {
    final t = s.trim();
    if (t.isEmpty) return null;
    return double.tryParse(t.replaceAll(',', '.'));
  }

  int _nextOrder() {
    if (_steps.isEmpty) return 1;
    var maxOrder = 0;
    for (final s in _steps) {
      final o = _asInt(s['step_order']);
      if (o > maxOrder) maxOrder = o;
    }
    return maxOrder + 1;
  }

  Map<String, dynamic>? _findById(List<Map<String, dynamic>> list, String? id) {
    if (id == null || id.trim().isEmpty) return null;
    for (final r in list) {
      if ((r['id'] ?? '').toString() == id) return r;
    }
    return null;
  }

  Map<String, dynamic>? _findByName(
    List<Map<String, dynamic>> list,
    String? name,
  ) {
    final target = (name ?? '').trim().toLowerCase();
    if (target.isEmpty) return null;
    for (final r in list) {
      final n = (r['name'] ?? '').toString().trim().toLowerCase();
      if (n == target) return r;
    }
    return null;
  }

  Future<Map<String, dynamic>?> _upsertAction(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return null;

    final row = await _sb
        .from('recipe_actions')
        .upsert({'name': trimmed}, onConflict: 'name')
        .select('id, name')
        .single();

    return Map<String, dynamic>.from(row as Map);
  }

  Future<Map<String, dynamic>?> _upsertEquipment(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return null;

    final row = await _sb
        .from('recipe_equipment')
        .upsert({'name': trimmed}, onConflict: 'name')
        .select('id, name, category')
        .single();

    return Map<String, dynamic>.from(row as Map);
  }

  Future<String?> _promptNameDialog({
    required String title,
    required String label,
    String? hint,
  }) async {
    final ctrl = TextEditingController();

    final result = await showDialog<String?>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          decoration: InputDecoration(
            labelText: label,
            hintText: hint,
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    ctrl.dispose();
    final v = (result ?? '').trim();
    return v.isEmpty ? null : v;
  }

  Future<void> _addStep() async {
    final data = await _stepDialog();
    if (data == null) return;

    try {
      await _sb.from('recipe_steps').insert({
        'dish_id': widget.dishId,
        'step_order': _nextOrder(),
        'instruction': data['instruction'],
        'action_id': data['action_id'],
        'equipment_id': data['equipment_id'],
        // keep text fields too (nice for quick reads)
        'action': data['action'],
        'equipment': data['equipment'],
        'duration_minutes': data['duration_minutes'],
        'temperature_c': data['temperature_c'],
      });

      await _loadSteps();
      _toast('Step added');
    } catch (e) {
      _toast('Failed to add step: $e');
    }
  }

  Future<void> _editStep(Map<String, dynamic> step) async {
    final data = await _stepDialog(existing: step);
    if (data == null) return;

    try {
      await _sb
          .from('recipe_steps')
          .update({
            'instruction': data['instruction'],
            'action_id': data['action_id'],
            'equipment_id': data['equipment_id'],
            'action': data['action'],
            'equipment': data['equipment'],
            'duration_minutes': data['duration_minutes'],
            'temperature_c': data['temperature_c'],
          })
          .eq('id', step['id']);

      await _loadSteps();
      _toast('Step updated');
    } catch (e) {
      _toast('Failed to update step: $e');
    }
  }

  Future<void> _deleteStep(Map<String, dynamic> step) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete step?'),
        content: Text('Remove step "${_preview(step['instruction'])}" ?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );

    if (ok != true) return;

    try {
      await _sb.from('recipe_steps').delete().eq('id', step['id']);
      _steps.removeWhere((s) => s['id'] == step['id']);
      await _persistCurrentOrder();

      if (!mounted) return;
      setState(() {});
      _toast('Step deleted');
    } catch (e) {
      _toast('Failed to delete step: $e');
    }
  }

  Future<void> _persistCurrentOrder() async {
    if (_steps.isEmpty) return;

    setState(() => _savingOrder = true);

    try {
      // Two-pass update prevents unique index collisions on (dish_id, step_order)
      const int offset = 100000;

      // Pass 1: temporary orders
      for (int i = 0; i < _steps.length; i++) {
        await _sb
            .from('recipe_steps')
            .update({'step_order': offset + i + 1})
            .eq('id', _steps[i]['id']);
      }

      // Pass 2: final orders (1..N)
      for (int i = 0; i < _steps.length; i++) {
        await _sb
            .from('recipe_steps')
            .update({'step_order': i + 1})
            .eq('id', _steps[i]['id']);
        _steps[i]['step_order'] = i + 1;
      }
    } catch (e) {
      _toast('Failed to save order: $e');
    } finally {
      if (!mounted) return;
      setState(() => _savingOrder = false);
    }
  }

  Future<Map<String, dynamic>?> _stepDialog({
    Map<String, dynamic>? existing,
  }) async {
    final instructionCtrl = TextEditingController(
      text: existing?['instruction']?.toString() ?? '',
    );
    final durationCtrl = TextEditingController(
      text: existing?['duration_minutes']?.toString() ?? '',
    );
    final tempCtrl = TextEditingController(
      text: existing?['temperature_c']?.toString() ?? '',
    );

    // Selected IDs (prefer ids, fallback to name match)
    String? selectedActionId = existing?['action_id']?.toString();
    String? selectedEquipmentId = existing?['equipment_id']?.toString();

    final existingActionName = existing?['action']?.toString();
    final existingEquipmentName = existing?['equipment']?.toString();

    if (selectedActionId == null) {
      final m = _findByName(_actions, existingActionName);
      if (m != null) selectedActionId = (m['id'] ?? '').toString();
    }
    if (selectedEquipmentId == null) {
      final m = _findByName(_equipment, existingEquipmentName);
      if (m != null) selectedEquipmentId = (m['id'] ?? '').toString();
    }

    return showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setStateSB) => AlertDialog(
          title: Text(existing == null ? 'Add step' : 'Edit step'),
          content: SingleChildScrollView(
            child: SizedBox(
              width: 520,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: instructionCtrl,
                    maxLines: 4,
                    decoration: const InputDecoration(
                      labelText: 'Instruction',
                      hintText: 'e.g., Sauté onions until golden…',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // ACTION dropdown + add button
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String?>(
                          value: selectedActionId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Action (optional)',
                            border: OutlineInputBorder(),
                          ),
                          items: [
                            const DropdownMenuItem<String?>(
                              value: null,
                              child: Text('— None —'),
                            ),
                            ..._actions.map(
                              (a) => DropdownMenuItem<String?>(
                                value: (a['id'] ?? '').toString(),
                                child: Text((a['name'] ?? '').toString()),
                              ),
                            ),
                          ],
                          onChanged: (v) =>
                              setStateSB(() => selectedActionId = v),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        tooltip: 'Add new action',
                        icon: const Icon(Icons.add),
                        onPressed: () async {
                          final name = await _promptNameDialog(
                            title: 'Add action',
                            label: 'Action name',
                            hint: 'e.g., Bake / Sauté / Mix',
                          );
                          if (name == null) return;

                          try {
                            final created = await _upsertAction(name);
                            await _loadLookups();
                            if (created != null) {
                              setStateSB(
                                () => selectedActionId = (created['id'] ?? '')
                                    .toString(),
                              );
                            }
                          } catch (e) {
                            _toast('Failed to add action: $e');
                          }
                        },
                      ),
                    ],
                  ),

                  const SizedBox(height: 12),

                  // EQUIPMENT dropdown + add button
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String?>(
                          value: selectedEquipmentId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Equipment (optional)',
                            border: OutlineInputBorder(),
                          ),
                          items: [
                            const DropdownMenuItem<String?>(
                              value: null,
                              child: Text('— None —'),
                            ),
                            ..._equipment.map(
                              (e) => DropdownMenuItem<String?>(
                                value: (e['id'] ?? '').toString(),
                                child: Text((e['name'] ?? '').toString()),
                              ),
                            ),
                          ],
                          onChanged: (v) =>
                              setStateSB(() => selectedEquipmentId = v),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        tooltip: 'Add new equipment',
                        icon: const Icon(Icons.add),
                        onPressed: () async {
                          final name = await _promptNameDialog(
                            title: 'Add equipment',
                            label: 'Equipment name',
                            hint: 'e.g., Oven / Pan / Blender',
                          );
                          if (name == null) return;

                          try {
                            final created = await _upsertEquipment(name);
                            await _loadLookups();
                            if (created != null) {
                              setStateSB(
                                () => selectedEquipmentId =
                                    (created['id'] ?? '').toString(),
                              );
                            }
                          } catch (e) {
                            _toast('Failed to add equipment: $e');
                          }
                        },
                      ),
                    ],
                  ),

                  const SizedBox(height: 12),

                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: durationCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Duration (min)',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: tempCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Temp (°C)',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 8),
                  const Text(
                    'Tip: Actions & equipment are standardized so you can get production summaries later.',
                    style: TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                final instruction = instructionCtrl.text.trim();
                if (instruction.isEmpty) return;

                final duration = _asDoubleOrNull(durationCtrl.text);
                final temp = _asDoubleOrNull(tempCtrl.text);

                final actionRow = _findById(_actions, selectedActionId);
                final equipRow = _findById(_equipment, selectedEquipmentId);

                final actionName = (actionRow?['name'] ?? '').toString().trim();
                final equipName = (equipRow?['name'] ?? '').toString().trim();

                Navigator.pop(ctx, {
                  'instruction': instruction,
                  'action_id': selectedActionId,
                  'equipment_id': selectedEquipmentId,
                  // keep text columns too (canonical names)
                  'action': actionName.isEmpty ? null : actionName,
                  'equipment': equipName.isEmpty ? null : equipName,
                  'duration_minutes': duration,
                  'temperature_c': temp,
                });
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  String _preview(dynamic v) {
    final s = (v ?? '').toString().trim();
    if (s.length <= 40) return s;
    return '${s.substring(0, 40)}…';
  }

  String _metaLine(Map<String, dynamic> step) {
    final action = (step['action'] ?? '').toString().trim();
    final equip = (step['equipment'] ?? '').toString().trim();
    final dur = _asDouble(step['duration_minutes']);
    final temp = _asDouble(step['temperature_c']);

    final parts = <String>[];
    if (action.isNotEmpty) parts.add('Action: $action');
    if (equip.isNotEmpty) parts.add('Equip: $equip');
    if (dur > 0) parts.add('${dur.toStringAsFixed(0)} min');
    if (temp > 0) parts.add('${temp.toStringAsFixed(0)}°C');

    return parts.join(' • ');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Steps • ${widget.dishName}'),
        actions: [
          IconButton(
            tooltip: 'Add step',
            icon: const Icon(Icons.add),
            onPressed: _addStep,
          ),
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: () async {
              await _loadLookups();
              await _loadSteps();
            },
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text(_error!))
          : Column(
              children: [
                if (_savingOrder) const LinearProgressIndicator(),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: () async {
                      await _loadLookups();
                      await _loadSteps();
                    },
                    child: _steps.isEmpty
                        ? ListView(
                            children: const [
                              SizedBox(height: 40),
                              Center(
                                child: Text('No steps yet. Tap + to add.'),
                              ),
                            ],
                          )
                        : ReorderableListView.builder(
                            padding: const EdgeInsets.all(12),
                            itemCount: _steps.length,
                            buildDefaultDragHandles: false,
                            onReorder: (oldIndex, newIndex) async {
                              if (newIndex > oldIndex) newIndex -= 1;

                              final item = _steps.removeAt(oldIndex);
                              _steps.insert(newIndex, item);

                              if (!mounted) return;
                              setState(() {});

                              await _persistCurrentOrder();
                            },
                            itemBuilder: (context, index) {
                              final step = _steps[index];
                              final order = index + 1;
                              final instruction =
                                  step['instruction']?.toString() ?? '';
                              final meta = _metaLine(step);

                              return Card(
                                key: ValueKey(step['id']),
                                child: ListTile(
                                  leading: ReorderableDragStartListener(
                                    index: index,
                                    child: const Icon(Icons.drag_handle),
                                  ),
                                  title: Text('Step $order'),
                                  subtitle: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(instruction),
                                      if (meta.isNotEmpty)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            top: 4,
                                          ),
                                          child: Text(
                                            meta,
                                            style: const TextStyle(
                                              fontSize: 12,
                                              color: Colors.black54,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  onTap: () => _editStep(step),
                                  trailing: Wrap(
                                    spacing: 4,
                                    children: [
                                      IconButton(
                                        tooltip: 'Edit',
                                        icon: const Icon(
                                          Icons.edit,
                                          color: Colors.blue,
                                        ),
                                        onPressed: () => _editStep(step),
                                      ),
                                      IconButton(
                                        tooltip: 'Delete',
                                        icon: const Icon(
                                          Icons.delete,
                                          color: Colors.red,
                                        ),
                                        onPressed: () => _deleteStep(step),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ),
              ],
            ),
      floatingActionButton: FloatingActionButton(
        onPressed: _addStep,
        child: const Icon(Icons.add),
      ),
    );
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }
}
