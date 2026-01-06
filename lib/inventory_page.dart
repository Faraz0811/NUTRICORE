import 'package:flutter/material.dart';
import 'package:flutter_typeahead/flutter_typeahead.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class InventoryPage extends StatefulWidget {
  const InventoryPage({Key? key}) : super(key: key);

  @override
  State<InventoryPage> createState() => _InventoryPageState();
}

class _InventoryPageState extends State<InventoryPage> {
  final _sb = Supabase.instance.client;

  bool _loading = true;
  String? _error;

  // On-hand list
  List<_InvItem> _items = [];
  bool _hideZero = true;
  String _query = '';

  // Ledger list
  List<_InvTxn> _txns = [];

  // ingredient uuid -> alt_name
  final Map<String, String> _nameByUuid = {};

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _loadAll() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      // 1) Load ingredients master list
      final ingRows = await _sb
          .from('ingredients')
          .select('uuid, alt_name, category')
          .order('category')
          .order('alt_name');

      final ingredients = List<Map<String, dynamic>>.from(ingRows as List);

      _nameByUuid.clear();
      for (final r in ingredients) {
        final uuid = (r['uuid'] ?? '').toString();
        final name = (r['alt_name'] ?? '').toString().trim();
        if (uuid.isNotEmpty) _nameByUuid[uuid] = name.isEmpty ? uuid : name;
      }

      // 2) Load on-hand map from view
      final onHandRows = await _sb
          .from('v_inventory_on_hand')
          .select('ingredient_uuid, on_hand');

      final onHandMap = <String, double>{};
      for (final r in List<Map<String, dynamic>>.from(onHandRows as List)) {
        final id = (r['ingredient_uuid'] ?? '').toString();
        final val = (r['on_hand'] ?? 0).toDouble();
        if (id.isNotEmpty) onHandMap[id] = val;
      }

      // 3) Merge into display list
      final items = <_InvItem>[];
      for (final r in ingredients) {
        final uuid = (r['uuid'] ?? '').toString();
        if (uuid.isEmpty) continue;

        final name = (r['alt_name'] ?? '').toString().trim();
        final category = (r['category'] ?? '').toString().trim();

        items.add(
          _InvItem(
            uuid: uuid,
            name: name.isEmpty ? uuid : name,
            category: category,
            onHand: onHandMap[uuid] ?? 0.0,
          ),
        );
      }

      // 4) Load transactions (ledger)
      final txnRows = await _sb
          .from('inventory_txns')
          .select('id, ingredient_uuid, qty, txn_type, note, created_at')
          .order('created_at', ascending: false)
          .limit(300);

      final txns = <_InvTxn>[];
      for (final r in List<Map<String, dynamic>>.from(txnRows as List)) {
        final ingredientUuid = (r['ingredient_uuid'] ?? '').toString();
        final name = _nameByUuid[ingredientUuid] ?? ingredientUuid;

        txns.add(
          _InvTxn(
            id: (r['id'] ?? '').toString(),
            ingredientUuid: ingredientUuid,
            ingredientName: name,
            qty: (r['qty'] ?? 0).toDouble(),
            txnType: (r['txn_type'] ?? '').toString(),
            note: (r['note'] ?? '').toString(),
            createdAt: (r['created_at'] ?? '').toString(),
          ),
        );
      }

      setState(() {
        _items = items;
        _txns = txns;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  // ------------------------------------------------------------
  // RECORD PURCHASE (works for ANY ingredient, even if not in plan)
  // ------------------------------------------------------------
  Future<void> _recordPurchaseDialog({String? presetUuid}) async {
    String? ingredientUuid = presetUuid;
    final ingredientCtrl = TextEditingController(
      text: presetUuid == null ? '' : (_nameByUuid[presetUuid] ?? ''),
    );
    final qtyCtrl = TextEditingController();
    final noteCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Record Purchase'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TypeAheadField<Map<String, dynamic>>(
              controller: ingredientCtrl,
              suggestionsCallback: (q) async {
                final query = q.trim();
                if (query.isEmpty) return [];
                final rows = await _sb
                    .from('ingredients')
                    .select('uuid, alt_name, category')
                    .ilike('alt_name', '%$query%')
                    .order('alt_name')
                    .limit(12);
                return List<Map<String, dynamic>>.from(rows as List);
              },
              builder: (context, controller, focusNode) => TextField(
                controller: controller,
                focusNode: focusNode,
                decoration: const InputDecoration(
                  hintText: 'Search ingredient…',
                  prefixIcon: Icon(Icons.search),
                ),
              ),
              itemBuilder: (_, r) {
                final title = (r['alt_name'] ?? '').toString();
                final cat = (r['category'] ?? '').toString();
                return ListTile(
                  title: Text(title.isEmpty ? '(no name)' : title),
                  subtitle: cat.isEmpty ? null : Text(cat),
                );
              },
              onSelected: (r) {
                ingredientUuid = (r['uuid'] ?? '').toString();
                ingredientCtrl.text = (r['alt_name'] ?? '').toString();
              },
            ),
            const SizedBox(height: 8),
            TextField(
              controller: qtyCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Quantity',
                hintText: 'e.g. 5000',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: noteCtrl,
              decoration: const InputDecoration(labelText: 'Note (optional)'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (ok != true) return;

    final qty = double.tryParse(qtyCtrl.text.trim());
    if (ingredientUuid == null || ingredientUuid!.isEmpty) {
      _toast('Select an ingredient');
      return;
    }
    if (qty == null || qty <= 0) {
      _toast('Enter a valid quantity');
      return;
    }

    try {
      await _sb.from('inventory_txns').insert({
        'ingredient_uuid': ingredientUuid,
        'qty': qty,
        'txn_type': 'purchase',
        'note': noteCtrl.text.trim().isEmpty ? null : noteCtrl.text.trim(),
      });

      _toast('Purchase recorded');
      await _loadAll();
    } catch (e) {
      _toast('Failed: $e');
    }
  }

  // ------------------------------------------------------------
  // UI
  // ------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    final filtered = _items.where((it) {
      if (_hideZero && it.onHand <= 0) return false;
      if (_query.trim().isEmpty) return true;

      final q = _query.toLowerCase().trim();
      return it.name.toLowerCase().contains(q) ||
          it.category.toLowerCase().contains(q);
    }).toList();

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Inventory'),
          actions: [
            IconButton(
              tooltip: 'Record purchase',
              icon: const Icon(Icons.add_shopping_cart),
              onPressed: _loading ? null : () => _recordPurchaseDialog(),
            ),
            IconButton(
              tooltip: 'Refresh',
              icon: const Icon(Icons.refresh),
              onPressed: _loading ? null : _loadAll,
            ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(text: 'On-hand'),
              Tab(text: 'Ledger'),
            ],
          ),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? Center(child: Text('Error:\n$_error'))
            : TabBarView(
                children: [
                  // -------------------------
                  // ON-HAND TAB
                  // -------------------------
                  Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
                        child: TextField(
                          decoration: const InputDecoration(
                            prefixIcon: Icon(Icons.search),
                            hintText: 'Search ingredient or category…',
                          ),
                          onChanged: (v) => setState(() => _query = v),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Row(
                          children: [
                            Switch(
                              value: _hideZero,
                              onChanged: (v) => setState(() => _hideZero = v),
                            ),
                            const SizedBox(width: 8),
                            const Text('Hide zero-stock'),
                          ],
                        ),
                      ),
                      const Divider(height: 1),
                      Expanded(
                        child: ListView.builder(
                          itemCount: filtered.length,
                          itemBuilder: (_, i) {
                            final it = filtered[i];
                            return ListTile(
                              title: Text(it.name),
                              subtitle: it.category.isEmpty
                                  ? null
                                  : Text(it.category),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    it.onHand.toStringAsFixed(1),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  IconButton(
                                    tooltip: 'Add purchase for this item',
                                    icon: const Icon(Icons.add),
                                    onPressed: () => _recordPurchaseDialog(
                                      presetUuid: it.uuid,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),

                  // -------------------------
                  // LEDGER TAB
                  // -------------------------
                  ListView.separated(
                    itemCount: _txns.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final t = _txns[i];

                      final date = t.createdAt.isEmpty
                          ? '-'
                          : t.createdAt.substring(0, 10);

                      String qtyLabel;
                      if (t.txnType == 'consume') {
                        qtyLabel = '-${t.qty.toStringAsFixed(1)}';
                      } else if (t.txnType == 'purchase') {
                        qtyLabel = '+${t.qty.toStringAsFixed(1)}';
                      } else {
                        qtyLabel = t.qty.toStringAsFixed(1);
                      }

                      final subtitleParts = <String>[
                        date,
                        if (t.txnType.isNotEmpty) t.txnType.toUpperCase(),
                        if (t.note.trim().isNotEmpty) t.note.trim(),
                      ];

                      return ListTile(
                        title: Text(t.ingredientName),
                        subtitle: Text(subtitleParts.join(' • ')),
                        trailing: Text(
                          qtyLabel,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      );
                    },
                  ),
                ],
              ),
      ),
    );
  }
}

// ------------------------------------------------------------
// MODELS
// ------------------------------------------------------------
class _InvItem {
  final String uuid;
  final String name;
  final String category;
  final double onHand;

  _InvItem({
    required this.uuid,
    required this.name,
    required this.category,
    required this.onHand,
  });
}

class _InvTxn {
  final String id;
  final String ingredientUuid;
  final String ingredientName;
  final double qty;
  final String txnType;
  final String note;
  final String createdAt;

  _InvTxn({
    required this.id,
    required this.ingredientUuid,
    required this.ingredientName,
    required this.qty,
    required this.txnType,
    required this.note,
    required this.createdAt,
  });
}
