import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AddDishPage extends StatefulWidget {
  const AddDishPage({Key? key, this.dishId}) : super(key: key);
  final String? dishId; // null => create, non-null => edit

  @override
  State<AddDishPage> createState() => _AddDishPageState();
}

class _AddDishPageState extends State<AddDishPage> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _servingsCtrl = TextEditingController(text: '1');

  final _newCuisineCtrl = TextEditingController();

  final _client = Supabase.instance.client;

  bool _saving = false;
  String? _nameErr;

  // Multi-select state
  static const List<String> _mealTypeOptions = [
    'Breakfast',
    'Lunch',
    'Dinner',
    'Snack',
  ];
  // You can extend/trim this list anytime
  static const List<String> _cuisineSuggestions = [
    'Continental',
    'Italian',
    'Chinese',
    'Thai',
    'Mexican',
    'Middle Eastern',
    'Indian',
    'Pakistani',
    'BBQ',
    'Vegan',
    'Dessert',
    'Beverage',
  ];

  final Set<String> _selectedMeals = <String>{};
  final Set<String> _selectedCuisines = <String>{};

  @override
  void initState() {
    super.initState();
    if (widget.dishId != null) {
      _loadDish(widget.dishId!);
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _servingsCtrl.dispose();
    _newCuisineCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadDish(String id) async {
    final row = await _client
        .from('dishes_new')
        .select('name, total_servings, meal_types, cuisine_tags')
        .eq('id', id)
        .single();

    _nameCtrl.text = (row['name'] ?? '') as String;
    final s = row['total_servings'];
    _servingsCtrl.text = (s == null ? 1 : (s as num).toInt()).toString();

    final meals =
        (row['meal_types'] as List?)?.cast<String>() ?? const <String>[];
    final cuisines =
        (row['cuisine_tags'] as List?)?.cast<String>() ?? const <String>[];

    setState(() {
      _selectedMeals
        ..clear()
        ..addAll(meals);
      _selectedCuisines
        ..clear()
        ..addAll(cuisines);
    });
  }

  void _toggleMeal(String label) {
    setState(() {
      if (_selectedMeals.contains(label)) {
        _selectedMeals.remove(label);
      } else {
        _selectedMeals.add(label);
      }
    });
  }

  void _toggleCuisine(String label) {
    setState(() {
      if (_selectedCuisines.contains(label)) {
        _selectedCuisines.remove(label);
      } else {
        _selectedCuisines.add(label);
      }
    });
  }

  void _addCuisineFromText() {
    final t = _newCuisineCtrl.text.trim();
    if (t.isEmpty) return;
    setState(() {
      _selectedCuisines.add(t);
      _newCuisineCtrl.clear();
    });
  }

  void _bumpServings(int delta) {
    final cur = int.tryParse(_servingsCtrl.text.trim()) ?? 1;
    final next = (cur + delta).clamp(1, 9999);
    setState(() => _servingsCtrl.text = next.toString());
  }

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
    if (existing is List && existing.isNotEmpty) {
      // If editing, allow same row
      if (widget.dishId != null &&
          existing.any((e) => e['id'] == widget.dishId)) {
        setState(() => _nameErr = null);
      } else {
        setState(() => _nameErr = 'A dish with this name already exists');
      }
    } else {
      setState(() => _nameErr = null);
    }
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

    setState(() => _saving = true);
    try {
      if (widget.dishId == null) {
        // Create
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
              'meal_types': _selectedMeals.toList(),
              'cuisine_tags': _selectedCuisines.toList(),
            })
            .select('id')
            .single();
        final dishId = inserted['id'] as String;
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Created "$name"')));
        Navigator.pop(context, dishId);
      } else {
        // Update
        await _client
            .from('dishes_new')
            .update({
              'name': name,
              'total_servings': servings,
              'meal_types': _selectedMeals.toList(),
              'cuisine_tags': _selectedCuisines.toList(),
            })
            .eq('id', widget.dishId!);
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Updated "$name"')));
        Navigator.pop(context, widget.dishId!);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.dishId == null ? 'Add Dish' : 'Edit Dish'),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          child: ListView(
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

              const SizedBox(height: 16),
              Text('Meal types', style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _mealTypeOptions.map((m) {
                  final sel = _selectedMeals.contains(m);
                  return FilterChip(
                    label: Text(m),
                    selected: sel,
                    onSelected: (_) => _toggleMeal(m),
                  );
                }).toList(),
              ),

              const SizedBox(height: 16),
              Text('Cuisine tags', style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ..._cuisineSuggestions.map((c) {
                    final sel = _selectedCuisines.contains(c);
                    return FilterChip(
                      label: Text(c),
                      selected: sel,
                      onSelected: (_) => _toggleCuisine(c),
                    );
                  }),
                  if (_selectedCuisines.isNotEmpty) const SizedBox(width: 4),
                  ..._selectedCuisines
                      .where((c) => !_cuisineSuggestions.contains(c))
                      .map(
                        (c) => InputChip(
                          label: Text(c),
                          onDeleted: () {
                            setState(() => _selectedCuisines.remove(c));
                          },
                        ),
                      ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _newCuisineCtrl,
                decoration: InputDecoration(
                  hintText: 'Add a custom cuisine (press +)',
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.add),
                    onPressed: _addCuisineFromText,
                  ),
                  border: const OutlineInputBorder(),
                ),
                onSubmitted: (_) => _addCuisineFromText(),
              ),

              const SizedBox(height: 24),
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
                  label: Text(
                    _saving
                        ? 'Saving…'
                        : (widget.dishId == null ? 'Create Dish' : 'Save'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
