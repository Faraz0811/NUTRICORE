import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class LeadRequestsPage extends StatefulWidget {
  const LeadRequestsPage({super.key});

  @override
  State<LeadRequestsPage> createState() => _LeadRequestsPageState();
}

class _LeadRequestsPageState extends State<LeadRequestsPage> {
  final _sb = Supabase.instance.client;

  bool _loading = true;
  String? _error;

  String _statusFilter = 'new'; // all | new | contacted | converted | archived
  String _search = '';

  List<Map<String, dynamic>> _rows = [];

  static const List<String> _statusOptions = [
    'new',
    'contacted',
    'converted',
    'archived',
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final data = await _sb
          .from('lead_requests')
          .select()
          .order('created_at', ascending: false);

      _rows = List<Map<String, dynamic>>.from(data as List);
    } catch (e) {
      _error = e.toString();
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _updateStatus(String id, String status) async {
    try {
      await _sb.from('lead_requests').update({'status': status}).eq('id', id);

      if (!mounted) return;
      setState(() {
        final idx = _rows.indexWhere((r) => r['id'].toString() == id);
        if (idx != -1) _rows[idx]['status'] = status;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Failed to update status: $e')));
    }
  }

  Future<void> _deleteLead(String id) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete lead?'),
        content: const Text('This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (ok != true) return;

    try {
      await _sb.from('lead_requests').delete().eq('id', id);

      if (!mounted) return;
      setState(() => _rows.removeWhere((r) => r['id'].toString() == id));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Failed to delete: $e')));
    }
  }

  Future<void> _copy(String label, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('$label copied')));
  }

  String _fmtTs(dynamic v) {
    if (v == null) return '';
    try {
      final dt = DateTime.parse(v.toString()).toLocal();
      String two(int n) => n.toString().padLeft(2, '0');
      return '${dt.year}-${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}';
    } catch (_) {
      return v.toString();
    }
  }

  Widget _kv(String label, dynamic v) {
    final s = (v ?? '').toString().trim();
    if (s.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          Expanded(child: SelectableText(s)),
        ],
      ),
    );
  }

  List<Map<String, dynamic>> get _filtered {
    Iterable<Map<String, dynamic>> out = _rows;

    if (_statusFilter != 'all') {
      out = out.where(
        (r) => (r['status'] ?? 'new').toString() == _statusFilter,
      );
    }

    final q = _search.trim().toLowerCase();
    if (q.isNotEmpty) {
      out = out.where((r) {
        final name = (r['full_name'] ?? '').toString().toLowerCase();
        final email = (r['email'] ?? '').toString().toLowerCase();
        final phone = (r['phone'] ?? '').toString().toLowerCase();
        return name.contains(q) || email.contains(q) || phone.contains(q);
      });
    }

    return out.toList();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Failed to load leads.\n\n$_error',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    final rows = _filtered;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              const Text(
                'Leads',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              const SizedBox(width: 12),
              DropdownButton<String>(
                value: _statusFilter,
                items: const [
                  DropdownMenuItem(value: 'all', child: Text('All')),
                  DropdownMenuItem(value: 'new', child: Text('New')),
                  DropdownMenuItem(
                    value: 'contacted',
                    child: Text('Contacted'),
                  ),
                  DropdownMenuItem(
                    value: 'converted',
                    child: Text('Converted'),
                  ),
                  DropdownMenuItem(value: 'archived', child: Text('Archived')),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  setState(() => _statusFilter = v);
                },
              ),
              const Spacer(),
              IconButton(
                tooltip: 'Refresh',
                onPressed: _load,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
        ),

        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Search name / email / phone...',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            onChanged: (v) => setState(() => _search = v),
          ),
        ),

        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: rows.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: const [
                      SizedBox(height: 80),
                      Center(child: Text('No leads found.')),
                    ],
                  )
                : ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    itemCount: rows.length,
                    itemBuilder: (_, i) {
                      final r = rows[i];

                      final id = r['id'].toString();
                      final name = (r['full_name'] ?? 'Unnamed').toString();
                      final email = (r['email'] ?? '').toString();
                      final phone = (r['phone'] ?? '').toString();
                      final status = (r['status'] ?? 'new').toString();
                      final created = _fmtTs(r['created_at']);

                      return Card(
                        margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                        child: ExpansionTile(
                          title: Text(name),
                          subtitle: Text(
                            [
                              if (email.isNotEmpty) email,
                              if (phone.isNotEmpty) phone,
                              if (created.isNotEmpty) '• $created',
                            ].join('  '),
                          ),
                          trailing: PopupMenuButton<String>(
                            tooltip: 'Actions',
                            onSelected: (v) {
                              if (v == 'delete') {
                                _deleteLead(id);
                              } else {
                                _updateStatus(id, v);
                              }
                            },
                            itemBuilder: (_) => [
                              for (final s in _statusOptions)
                                PopupMenuItem(
                                  value: s,
                                  child: Text(s == status ? '✓  $s' : s),
                                ),
                              const PopupMenuDivider(),
                              const PopupMenuItem(
                                value: 'delete',
                                child: Text(
                                  'Delete',
                                  style: TextStyle(color: Colors.red),
                                ),
                              ),
                            ],
                          ),
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _kv('Status', status),
                                  _kv('Email', email),
                                  _kv('Phone', phone),
                                  _kv('Age', r['age']),
                                  _kv('Height', r['height_cm']),
                                  _kv('Gender', r['gender']),
                                  _kv('Referral', r['referral']),
                                  _kv('City', r['city']),
                                  _kv('Address', r['address']),
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 10,
                                    runSpacing: 10,
                                    children: [
                                      OutlinedButton.icon(
                                        onPressed: email.isEmpty
                                            ? null
                                            : () => _copy('Email', email),
                                        icon: const Icon(Icons.copy),
                                        label: const Text('Copy email'),
                                      ),
                                      OutlinedButton.icon(
                                        onPressed: phone.isEmpty
                                            ? null
                                            : () => _copy('Phone', phone),
                                        icon: const Icon(Icons.copy),
                                        label: const Text('Copy phone'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }
}
