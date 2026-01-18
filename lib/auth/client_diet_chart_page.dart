import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _MacroTotals {
  final double kcal;
  final double protein;
  final double carbs;
  final double fats;

  const _MacroTotals({
    required this.kcal,
    required this.protein,
    required this.carbs,
    required this.fats,
  });

  const _MacroTotals.zero() : kcal = 0, protein = 0, carbs = 0, fats = 0;
}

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

  // Default range: wide history -> far future
  late DateTime _from = DateTime(2023, 1, 1);
  late DateTime _to = DateTime(2035, 12, 31);

  // dishId -> dish info (from v_dishes_for_app)
  final Map<String, Map<String, dynamic>> _dishById = {};

  // planDateStr -> mealNumber -> list of rows
  final Map<String, Map<int, List<Map<String, dynamic>>>> _plan = {};

  // ✅ NEW: dateStr -> totals (shown on collapsed date header)
  final Map<String, _MacroTotals> _dayTotals = {};

  // dishId -> rating key: loved/liked/disliked/never_again
  final Map<String, String> _dishRatings = {};

  // Keep these exact strings (must match DB)
  static const String _rLoved = 'loved';
  static const String _rLiked = 'liked';
  static const String _rDisliked = 'disliked';
  static const String _rNeverAgain = 'never_again';

  // dishId -> note text (context = 'menu')
  final Map<String, String> _dishNotes = {};

  // keep consistent with your dishes page notes context
  static const String _noteContext = 'menu';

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

      // 3) Load dish details (macros)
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

      // ✅ load dish ratings + notes for visible dishes
      await _loadDishFeedbackForVisibleDishes(dishIds);

      // 4) Group into _plan map
      _plan.clear();
      for (final r in list) {
        final dateStr = (r['plan_date'] ?? '').toString(); // 'YYYY-MM-DD'
        final meal = (r['meal_number'] as num?)?.toInt() ?? 1;

        _plan.putIfAbsent(dateStr, () => {});
        _plan[dateStr]!.putIfAbsent(meal, () => []);
        _plan[dateStr]![meal]!.add(r);
      }

      // ✅ Build daily totals for collapsed date headers
      _dayTotals.clear();

      for (final entry in _plan.entries) {
        final dateStr = entry.key;
        final mealsMap = entry.value;

        double kcal = 0;
        double p = 0;
        double c = 0;
        double f = 0;

        for (final rowsForMeal in mealsMap.values) {
          for (final r in rowsForMeal) {
            final dishId = (r['dish_id'] ?? '').toString();
            final servings = (r['servings'] as num?)?.toInt() ?? 1;

            final dish = _dishById[dishId];
            if (dish == null) continue;

            final calPer = (dish['cal_per_serv'] as num?)?.toDouble() ?? 0;
            final pPer = (dish['protein_per_serv'] as num?)?.toDouble() ?? 0;
            final cPer = (dish['carbs_per_serv'] as num?)?.toDouble() ?? 0;
            final fPer = (dish['fat_per_serv'] as num?)?.toDouble() ?? 0;

            kcal += calPer * servings;
            p += pPer * servings;
            c += cPer * servings;
            f += fPer * servings;
          }
        }

        _dayTotals[dateStr] = _MacroTotals(
          kcal: kcal,
          protein: p,
          carbs: c,
          fats: f,
        );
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

  Future<void> _loadDishFeedbackForVisibleDishes(List<String> dishIds) async {
    _dishRatings.clear();
    _dishNotes.clear();

    if (dishIds.isEmpty) return;

    // Ratings
    final ratingRows = await _sb
        .from('meal_ratings')
        .select('dish_id, rating')
        .eq('client_id', widget.clientId)
        .eq('context', _noteContext)
        .in_('dish_id', dishIds);

    for (final row in List<Map<String, dynamic>>.from(ratingRows as List)) {
      final id = (row['dish_id'] ?? '').toString();
      final rating = (row['rating'] ?? '').toString().trim();

      if (id.isNotEmpty &&
          (rating == _rLoved ||
              rating == _rLiked ||
              rating == _rDisliked ||
              rating == _rNeverAgain)) {
        _dishRatings[id] = rating;
      }
    }

    // Notes
    final noteRows = await _sb
        .from('dish_notes')
        .select('dish_id, note')
        .eq('client_id', widget.clientId)
        .eq('context', _noteContext)
        .in_('dish_id', dishIds);

    for (final row in List<Map<String, dynamic>>.from(noteRows as List)) {
      final id = (row['dish_id'] ?? '').toString();
      final note = (row['note'] ?? '').toString().trim();
      if (id.isNotEmpty && note.isNotEmpty) {
        _dishNotes[id] = note;
      }
    }
  }

  Future<void> _updateDishRating(String dishId, String? rating) async {
    try {
      if (rating == null) {
        await _sb.from('meal_ratings').delete().match({
          'client_id': widget.clientId,
          'dish_id': dishId,
          'context': _noteContext,
        });
      } else {
        await _sb.from('meal_ratings').upsert({
          'client_id': widget.clientId,
          'dish_id': dishId,
          'rating': rating,
          'context': _noteContext,
          'rated_by': 'client',
          'rated_at': DateTime.now().toIso8601String(),
        }, onConflict: 'client_id,dish_id,context');
      }

      if (!mounted) return;
      setState(() {
        if (rating == null) {
          _dishRatings.remove(dishId);
        } else {
          _dishRatings[dishId] = rating;
        }
      });
    } catch (e) {
      _toast('Failed to save rating: $e');
    }
  }

  Future<void> _saveDishNote({
    required String dishId,
    required String? note,
  }) async {
    try {
      final trimmed = (note ?? '').trim();

      if (trimmed.isEmpty) {
        await _sb.from('dish_notes').delete().match({
          'client_id': widget.clientId,
          'dish_id': dishId,
          'context': _noteContext,
        });
      } else {
        await _sb.from('dish_notes').upsert({
          'client_id': widget.clientId,
          'dish_id': dishId,
          'context': _noteContext,
          'note': trimmed,
          'updated_at': DateTime.now().toIso8601String(),
        }, onConflict: 'client_id,dish_id,context');
      }
    } catch (e) {
      _toast('Failed to save note: $e');
    }
  }

  Future<void> _openDishNoteDialog({
    required String dishId,
    required String dishName,
  }) async {
    final existing = _dishNotes[dishId] ?? '';
    final ctrl = TextEditingController(text: existing);

    final result = await showDialog<String?>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Note for $dishName'),
        content: TextField(
          controller: ctrl,
          maxLines: 5,
          decoration: const InputDecoration(
            hintText:
                'Type preference (e.g., less spicy, no onions, extra sauce...)',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, ''),
            child: const Text('Clear note'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    ctrl.dispose();
    if (result == null) return;

    final newNote = result.trim();

    if (!mounted) return;
    setState(() {
      if (newNote.isEmpty) {
        _dishNotes.remove(dishId);
      } else {
        _dishNotes[dishId] = newNote;
      }
    });

    await _saveDishNote(dishId: dishId, note: newNote.isEmpty ? null : newNote);
    _toast(newNote.isEmpty ? 'Note cleared' : 'Note saved');
  }

  // ========================= UI HELPERS =========================

  Widget _kcalStat(double kcal, {double fontSize = 14}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.local_fire_department,
          size: fontSize + 4,
          color: Colors.orange,
        ),
        const SizedBox(width: 6),
        Text(
          '${kcal.toStringAsFixed(0)} kcal',
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: FontWeight.w900,
            color: Colors.black87,
          ),
        ),
      ],
    );
  }

  Widget _macroStat(
    String label,
    double grams,
    Color dotColor, {
    double fontSize = 13,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: dotColor.withOpacity(0.85),
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 6),
        Text(
          '$label ${grams.toStringAsFixed(0)}g',
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: FontWeight.w800,
            color: Colors.black87,
          ),
        ),
      ],
    );
  }

  Widget _buildDateTitle(String dateStr) {
    final t = _dayTotals[dateStr] ?? const _MacroTotals.zero();
    final hasTotals = t.kcal > 0 || t.protein > 0 || t.carbs > 0 || t.fats > 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(dateStr, style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        if (hasTotals)
          Wrap(
            spacing: 14,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _kcalStat(t.kcal, fontSize: 12),
              _macroStat('Protein', t.protein, Colors.green, fontSize: 12),
              _macroStat('Carbs', t.carbs, Colors.blue, fontSize: 12),
              _macroStat('Fats', t.fats, Colors.purple, fontSize: 12),
            ],
          ),
      ],
    );
  }

  Widget _macroBar(double p, double c, double f) {
    final total = p + c + f;
    if (total <= 0.000001) return const SizedBox.shrink();

    int flexOf(double v) {
      if (v <= 0) return 0;
      final pct = (v / total) * 1000;
      return pct.round().clamp(1, 1000);
    }

    final segs = <Widget>[];
    final pFlex = flexOf(p);
    final cFlex = flexOf(c);
    final fFlex = flexOf(f);

    if (pFlex > 0)
      segs.add(
        Expanded(
          flex: pFlex,
          child: Container(height: 8, color: Colors.green.withOpacity(0.85)),
        ),
      );
    if (cFlex > 0)
      segs.add(
        Expanded(
          flex: cFlex,
          child: Container(height: 8, color: Colors.blue.withOpacity(0.85)),
        ),
      );
    if (fFlex > 0)
      segs.add(
        Expanded(
          flex: fFlex,
          child: Container(height: 8, color: Colors.purple.withOpacity(0.85)),
        ),
      );

    if (segs.isEmpty) return const SizedBox.shrink();

    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: Row(children: segs),
    );
  }

  Widget _ratingChip({
    required String label,
    required String value,
    required String current,
    required Color color,
    required String emoji,
    required VoidCallback onTap,
  }) {
    final selected = current == value;

    return ActionChip(
      onPressed: onTap,
      backgroundColor: selected
          ? color.withOpacity(0.85)
          : color.withOpacity(0.08),
      shape: StadiumBorder(
        side: BorderSide(
          color: selected ? color.withOpacity(0.9) : color.withOpacity(0.35),
        ),
      ),
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(emoji),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: selected ? Colors.white : color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDietDishCard({
    required String dishId,
    required int servings,
    required String preset,
  }) {
    final dish = _dishById[dishId] ?? {};
    final name = (dish['name'] ?? 'Dish').toString();

    final calPer = (dish['cal_per_serv'] as num?)?.toDouble() ?? 0;
    final pPer = (dish['protein_per_serv'] as num?)?.toDouble() ?? 0;
    final cPer = (dish['carbs_per_serv'] as num?)?.toDouble() ?? 0;
    final fPer = (dish['fat_per_serv'] as num?)?.toDouble() ?? 0;

    final cal = calPer * servings;
    final p = pPer * servings;
    final c = cPer * servings;
    final f = fPer * servings;

    final String currentRating = _dishRatings[dishId] ?? '';
    final note = _dishNotes[dishId] ?? '';
    final hasNote = note.trim().isNotEmpty;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    name,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.05),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'x$servings',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: Colors.black54,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Servings: $servings • Preset: $preset',
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
            const SizedBox(height: 10),

            // ✅ calories + macros (bigger + next to calories)
            Wrap(
              spacing: 16,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _kcalStat(cal, fontSize: 14),
                _macroStat('Protein', p, Colors.green, fontSize: 13),
                _macroStat('Carbs', c, Colors.blue, fontSize: 13),
                _macroStat('Fats', f, Colors.purple, fontSize: 13),
              ],
            ),

            const SizedBox(height: 8),
            _macroBar(p, c, f),
            const SizedBox(height: 12),

            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                _ratingChip(
                  label: 'Loved',
                  value: _rLoved,
                  current: currentRating,
                  color: Colors.redAccent,
                  emoji: '❤️',
                  onTap: () => _updateDishRating(
                    dishId,
                    currentRating == _rLoved ? null : _rLoved,
                  ),
                ),
                _ratingChip(
                  label: 'Liked',
                  value: _rLiked,
                  current: currentRating,
                  color: Colors.orange,
                  emoji: '🙂',
                  onTap: () => _updateDishRating(
                    dishId,
                    currentRating == _rLiked ? null : _rLiked,
                  ),
                ),
                _ratingChip(
                  label: 'Disliked',
                  value: _rDisliked,
                  current: currentRating,
                  color: Colors.blue,
                  emoji: '❌',
                  onTap: () => _updateDishRating(
                    dishId,
                    currentRating == _rDisliked ? null : _rDisliked,
                  ),
                ),
                _ratingChip(
                  label: 'Never again',
                  value: _rNeverAgain,
                  current: currentRating,
                  color: Colors.grey,
                  emoji: '🚫',
                  onTap: () => _updateDishRating(
                    dishId,
                    currentRating == _rNeverAgain ? null : _rNeverAgain,
                  ),
                ),
              ],
            ),

            const SizedBox(height: 6),

            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () =>
                    _openDishNoteDialog(dishId: dishId, dishName: name),
                icon: Icon(
                  hasNote ? Icons.edit_note : Icons.note_add_outlined,
                  size: 18,
                  color: Colors.deepPurple,
                ),
                label: Text(
                  hasNote ? 'Edit note' : 'Add note',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ),

            if (hasNote)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  'Note: ${note.trim()}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final titleName = (widget.clientName ?? 'My Diet Plan').trim();
    final dateKeys = _plan.keys.toList()..sort();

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
                for (final dateStr in dateKeys) ...[
                  Card(
                    child: ExpansionTile(
                      initiallyExpanded: dateStr == _yyyyMmDd(DateTime.now()),
                      title: _buildDateTitle(dateStr),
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
                                      fontWeight: FontWeight.w800,
                                      color: Colors.deepPurple,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  ...mealsMap[mealNum]!.map((r) {
                                    final dishId = (r['dish_id'] ?? '')
                                        .toString();
                                    final servings =
                                        (r['servings'] as num?)?.toInt() ?? 1;
                                    final preset = (r['preset'] ?? 'Normal')
                                        .toString();

                                    return _buildDietDishCard(
                                      dishId: dishId,
                                      servings: servings,
                                      preset: preset,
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
