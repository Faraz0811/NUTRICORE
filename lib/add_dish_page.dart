import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AddDishPage extends StatefulWidget {
  const AddDishPage({Key? key}) : super(key: key);
  @override
  State<AddDishPage> createState() => _AddDishPageState();
}

class _AddDishPageState extends State<AddDishPage> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _servingsCtrl = TextEditingController(text: '1');
  final _cuisineCtrl = TextEditingController(); // comma-separated tags
  final _client = Supabase.instance.client;

  bool _saving = false;
  String? _nameErr;

  static const List<String> _mealOptions = [
    'breakfast',
    'lunch',
    'dinner',
    'snack',
  ];
  final Set<String> _selectedMeals = <String>{};

  @override
  void dispose() {
    _nameCtrl.dispose();
    _servingsCtrl.dispose();
    _cuisineCtrl.dispose();
    super.dispose();
  }

  List<String> _parseTags(String raw) => raw
      .split(RegExp(r'[,\n]'))
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toSet()
      .toList();

  Future<void> _checkDuplicateName() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _nameErr = 'Dish name is required');
      return;
    }
    final existing = await _client
        .from('dishes_new')
        .select('id')
        .eq('name', name);
    setState(
      () => _nameErr = (existing is List && existing.isNotEmpty)
          ? 'A dish with this name already exists'
          : null,
    );
  }

  void _bumpServings(int delta) {
    final cur = int.tryParse(_servingsCtrl.text.trim()) ?? 1;
    final next = (cur + delta).clamp(1, 9999);
    setState(() => _servingsCtrl.text = next.toString());
  }

  Future<void> _save() async {
    if (_saving) return;
    if (!_formKey.currentState!.validate()) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please fix the highlighted fields')),
      );
      return;
    }

    final name = _nameCtrl.text.trim();
    final servings = int.parse(_servingsCtrl.text.trim());
    final mealTypes = _selectedMeals.map((s) => s.toLowerCase()).toList();
    final cuisineTags = _parseTags(_cuisineCtrl.text);

    setState(() => _saving = true);
    try {
      final dup = await _client
          .from('dishes_new')
          .select('id')
          .eq('name', name);
      if (dup is List && dup.isNotEmpty) {
        setState(() => _nameErr = 'A dish with this name already exists');
        return;
      }
      final inserted = await _client
          .from('dishes_new')
          .insert({
            'name': name,
            'total_servings': servings,
            'meal_types': mealTypes,
            'cuisine_tags': cuisineTags,
          })
          .select('id')
          .single();

      final dishId = inserted['id'] as String;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Created "$name" ($servings servings)')),
      );
      Navigator.pop(context, dishId);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Failed to create dish: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Add Dish')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          child: Column(
            children: [
              TextFormField(
                controller: _nameCtrl,
                decoration: InputDecoration(
                  labelText: 'Dish name',
                  border: const OutlineInputBorder(),
                  errorText: _nameErr,
                  suffixIcon: IconButton(
                    tooltip: 'Check name',
                    icon: const Icon(Icons.search),
                    onPressed: _checkDuplicateName,
                  ),
                ),
                validator: (v) {
                  final t = (v ?? '').trim();
                  if (t.isEmpty) return 'Dish name is required';
                  if (t.length < 2) return 'Name is too short';
                  return null;
                },
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _servingsCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Default servings',
                        border: OutlineInputBorder(),
                      ),
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      validator: (v) {
                        final n = int.tryParse((v ?? '').trim());
                        if (n == null || n <= 0)
                          return 'Enter a positive number';
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    children: [
                      IconButton(
                        tooltip: 'Increase',
                        icon: const Icon(Icons.add_circle_outline),
                        onPressed: () => _bumpServings(1),
                      ),
                      IconButton(
                        tooltip: 'Decrease',
                        icon: const Icon(Icons.remove_circle_outline),
                        onPressed: () => _bumpServings(-1),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),

              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Meal type(s)',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: -8,
                children: _mealOptions.map((t) {
                  final sel = _selectedMeals.contains(t);
                  return FilterChip(
                    selected: sel,
                    label: Text(t[0].toUpperCase() + t.substring(1)),
                    onSelected: (v) {
                      setState(() {
                        if (v)
                          _selectedMeals.add(t);
                        else
                          _selectedMeals.remove(t);
                      });
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),

              TextFormField(
                controller: _cuisineCtrl,
                decoration: const InputDecoration(
                  labelText: 'Cuisine tags (comma separated)',
                  hintText: 'e.g. continental, pakistani, fast food',
                  border: OutlineInputBorder(),
                ),
              ),

              const Spacer(),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.check),
                  label: Text(_saving ? 'Saving…' : 'Create Dish'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
