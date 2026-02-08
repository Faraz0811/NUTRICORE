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

  @override
  void initState() {
    super.initState();
    _loadSteps();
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
            'id, dish_id, step_order, instruction, action, equipment, duration_minutes, temperature_c',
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

  Future<void> _addStep() async {
    final data = await _stepDialog();
    if (data == null) return;

    try {
      await _sb.from('recipe_steps').insert({
        'dish_id': widget.dishId,
        'step_order': _nextOrder(),
        'instruction': data['instruction'],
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
    final actionCtrl = TextEditingController(
      text: existing?['action']?.toString() ?? '',
    );
    final equipmentCtrl = TextEditingController(
      text: existing?['equipment']?.toString() ?? '',
    );
    final durationCtrl = TextEditingController(
      text: existing?['duration_minutes']?.toString() ?? '',
    );
    final tempCtrl = TextEditingController(
      text: existing?['temperature_c']?.toString() ?? '',
    );

    return showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'Add step' : 'Edit step'),
        content: SingleChildScrollView(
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
              const SizedBox(height: 10),
              TextField(
                controller: actionCtrl,
                decoration: const InputDecoration(
                  labelText: 'Action (optional)',
                  hintText: 'e.g., sauté / boil / bake',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: equipmentCtrl,
                decoration: const InputDecoration(
                  labelText: 'Equipment (optional)',
                  hintText: 'e.g., pan / oven / blender',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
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
                'Tip: You can keep it simple (just instructions) and add action/equipment later.',
                style: TextStyle(fontSize: 12, color: Colors.black54),
              ),
            ],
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

              final action = actionCtrl.text.trim();
              final equipment = equipmentCtrl.text.trim();
              final duration = _asDoubleOrNull(durationCtrl.text);
              final temp = _asDoubleOrNull(tempCtrl.text);

              Navigator.pop(ctx, {
                'instruction': instruction,
                'action': action.isEmpty ? null : action,
                'equipment': equipment.isEmpty ? null : equipment,
                'duration_minutes': duration,
                'temperature_c': temp,
              });
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  String _preview(dynamic v) {
    final s = (v ?? '').toString().trim();
    if (s.length <= 40) return s;
    return '${s.substring(0, 40)}…';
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
            onPressed: _loadSteps,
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
                    onRefresh: _loadSteps,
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

                              return Card(
                                key: ValueKey(step['id']),
                                child: ListTile(
                                  leading: ReorderableDragStartListener(
                                    index: index,
                                    child: const Icon(Icons.drag_handle),
                                  ),
                                  title: Text('Step $order'),
                                  subtitle: Text(instruction),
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
