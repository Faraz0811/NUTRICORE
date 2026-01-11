import 'package:flutter/material.dart';

class DishCard extends StatelessWidget {
  final Map<String, dynamic> dish;

  final bool isClientMode;
  final bool showAdminActions;

  final void Function(Map<String, dynamic> dish, String rating)? onRate;
  final void Function(Map<String, dynamic> dish)? onEdit;
  final void Function(Map<String, dynamic> dish)? onDelete;

  const DishCard({
    super.key,
    required this.dish,
    required this.isClientMode,
    required this.showAdminActions,
    this.onRate,
    this.onEdit,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final name = (dish['name'] ?? dish['dish_name'] ?? 'Untitled').toString();
    final imageUrl = (dish['image_url'] ?? dish['imageUrl'] ?? '').toString();
    final calories = _num(dish['calories']);
    final protein = _num(dish['protein']);
    final carbs = _num(dish['carbs']);
    final fat = _num(dish['fat']);
    final price = dish['price'] ?? dish['cost'];

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Image
            SizedBox(
              height: 140,
              width: double.infinity,
              child: imageUrl.isEmpty
                  ? Container(
                      color: Colors.grey.shade200,
                      child: const Icon(
                        Icons.image,
                        size: 42,
                        color: Colors.grey,
                      ),
                    )
                  : Image.network(imageUrl, fit: BoxFit.cover),
            ),

            // Body
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Title + admin actions
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                      if (showAdminActions) ...[
                        IconButton(
                          tooltip: 'Edit',
                          onPressed: () => onEdit?.call(dish),
                          icon: const Icon(Icons.edit_outlined, size: 18),
                        ),
                        IconButton(
                          tooltip: 'Delete',
                          onPressed: () => onDelete?.call(dish),
                          icon: const Icon(
                            Icons.delete_outline,
                            size: 18,
                            color: Colors.redAccent,
                          ),
                        ),
                      ],
                    ],
                  ),

                  const SizedBox(height: 8),

                  // Calories + macros line
                  Wrap(
                    spacing: 10,
                    runSpacing: 6,
                    children: [
                      _statDot(
                        '🔥',
                        '${calories.toStringAsFixed(0)} kcal',
                        Colors.deepOrange,
                      ),
                      _macro('P', protein, Colors.pinkAccent),
                      _macro('C', carbs, Colors.amber),
                      _macro('F', fat, Colors.blueAccent),
                    ],
                  ),

                  const SizedBox(height: 10),

                  // Price row
                  if (price != null && !isClientMode)
                    Text(
                      'Rs ${price.toString()}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: Colors.green,
                      ),
                    ),

                  const SizedBox(height: 10),

                  // Macro bar (very simple)
                  _macroBar(protein, carbs, fat),

                  // Client rating buttons (client mode)
                  if (isClientMode) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Your rating',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 8),
                    _ratingRow(context),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _ratingRow(BuildContext context) {
    Widget btn(String label, String value, Color bg, Color fg) {
      return Expanded(
        child: OutlinedButton(
          style: OutlinedButton.styleFrom(
            backgroundColor: bg,
            foregroundColor: fg,
            shape: const StadiumBorder(),
            side: BorderSide(color: fg.withOpacity(0.25)),
            padding: const EdgeInsets.symmetric(vertical: 12),
          ),
          onPressed: () => onRate?.call(dish, value),
          child: Text(label),
        ),
      );
    }

    return Column(
      children: [
        Row(
          children: [
            btn(
              'Loved',
              'loved',
              const Color(0xFFE9F7EE),
              const Color(0xFF2E7D32),
            ),
            const SizedBox(width: 10),
            btn(
              'Liked',
              'liked',
              const Color(0xFFEAF2FF),
              const Color(0xFF1565C0),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            btn(
              'Disliked',
              'disliked',
              const Color(0xFFFFEFEF),
              const Color(0xFFC62828),
            ),
            const SizedBox(width: 10),
            btn(
              'Never again',
              'never',
              const Color(0xFFFFF2E8),
              const Color(0xFFEF6C00),
            ),
          ],
        ),
      ],
    );
  }

  Widget _macroBar(double p, double c, double f) {
    final total = (p + c + f);
    final pPct = total == 0 ? 0.0 : p / total;
    final cPct = total == 0 ? 0.0 : c / total;
    final fPct = total == 0 ? 0.0 : f / total;

    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: SizedBox(
        height: 6,
        child: Row(
          children: [
            Expanded(
              flex: (pPct * 1000).round().clamp(1, 1000),
              child: Container(color: Colors.pinkAccent),
            ),
            Expanded(
              flex: (cPct * 1000).round().clamp(1, 1000),
              child: Container(color: Colors.amber),
            ),
            Expanded(
              flex: (fPct * 1000).round().clamp(1, 1000),
              child: Container(color: Colors.blueAccent),
            ),
          ],
        ),
      ),
    );
  }

  Widget _statDot(String icon, String text, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(icon, style: TextStyle(color: color)),
        const SizedBox(width: 6),
        Text(
          text,
          style: TextStyle(color: color, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }

  Widget _macro(String label, double value, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          '$label ${value.toStringAsFixed(0)}g',
          style: TextStyle(color: Colors.black54),
        ),
      ],
    );
  }

  double _num(dynamic v) {
    if (v == null) return 0;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? 0;
  }
}
