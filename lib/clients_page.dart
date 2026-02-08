// ======================================================
// CLIENTS PAGE — Phase 2.4 (Revised)
// ------------------------------------------------------
// - Multi-select Autocomplete for preferences (no packages)
// - Supabase-backed option sources (dishes/ingredients/categories/cuisines)
// - JSONB saves (liked/disliked/avoids + notes)
// - Card summary: ❤️ liked • ⚠️ risk • 🍽 avoid
// ======================================================

import 'package:flutter/material.dart';
import 'intake_wizard/client_form_wizard.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'dart:math';
import 'package:flutter/services.dart';
import 'auth/client_home_page.dart';

class ClientsPage extends StatefulWidget {
  const ClientsPage({Key? key}) : super(key: key);

  @override
  State<ClientsPage> createState() => _ClientsPageState();
}

class _ClientsPageState extends State<ClientsPage> {
  final _sb = Supabase.instance.client;

  List<Map<String, dynamic>> _clients = [];
  List<Map<String, dynamic>> _riders = [];

  // ⭐ Groups (many‑to‑many)
  List<Map<String, dynamic>> _clientGroups = []; // all groups
  // client_id -> set of group_ids
  final Map<String, Set<String>> _clientGroupIds = {};

  bool _loading = true;
  String? _error;

  // Autocomplete sources for preferences
  bool _prefSourcesLoading = false;
  List<String> _dishOptions = [];
  List<String> _ingredientOptions = [];
  List<String> _categoryOptions = [];
  List<String> _cuisineOptions = [];

  // Filters
  String? _searchQuery;
  String? _genderFilter;
  String? _riderFilter;
  String? _healthFilter;
  String? _groupFilter; // ⭐ NEW: filter by client group
  String? _statusFilter; // "Active" | "Inactive" | null (= All)

  // Select mode
  bool _selectMode = false;
  final Set<String> _selectedClients = {};

  // Controllers
  final _nameCtrl = TextEditingController();
  final _genderCtrl = TextEditingController();
  final _ageCtrl = TextEditingController();
  final _heightCtrl = TextEditingController();
  final _weightCtrl = TextEditingController();
  final _healthCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();

  String? _selectedRider;

  // Bulk edit
  String? _bulkGender;
  String? _bulkRider;
  String? _bulkHealth;
  List<String> _bulkGroupNames = []; // groups to ADD in bulk

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _ensurePrefSourcesLoaded();
    });

    _loadAllData();
  }

  String _makeInviteCode(String fullName) {
    final name = fullName.trim().isEmpty ? 'CLIENT' : fullName.trim();
    final first = name
        .split(' ')
        .first
        .toUpperCase()
        .replaceAll(RegExp(r'[^A-Z0-9]'), '');
    final rnd = Random();
    final suffix = (1000 + rnd.nextInt(9000)).toString(); // 4 digits
    return 'NC-$first-$suffix';
  }

  Future<void> _generateInviteForClient(Map<String, dynamic> client) async {
    final clientId = (client['id'] ?? '').toString();
    final clientName = (client['full_name'] ?? 'Client').toString();
    final alreadyLinked = (client['user_id'] ?? '').toString().isNotEmpty;

    if (clientId.isEmpty) {
      _toast('Client id missing');
      return;
    }

    if (alreadyLinked) {
      _toast('$clientName is already linked to a user');
      return;
    }

    final code = _makeInviteCode(clientName);

    try {
      // Keep only ONE active invite at a time: delete unused invites for this client
      await _sb
          .from('client_invites')
          .delete()
          .eq('client_id', clientId)
          .eq('used', false);

      // Create fresh invite
      await _sb.from('client_invites').insert({
        'client_id': clientId,
        'invite_code': code,
        'used': false,
      });

      if (!mounted) return;

      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Invite code generated'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Client: $clientName'),
              const SizedBox(height: 10),
              SelectableText(
                code,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Send this code to the client. They will use it once.',
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: code));
                Navigator.pop(ctx);
                _toast('Copied invite code');
              },
              child: const Text('Copy'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (e) {
      _toast('Failed to generate invite: $e');
    }
  }

  // ======================================================
  // LOAD AUTOCOMPLETE SOURCES
  // ======================================================
  Future<void> _ensurePrefSourcesLoaded() async {
    if (_prefSourcesLoading) return;
    setState(() => _prefSourcesLoading = true);

    try {
      print("🔄 Loading autocomplete sources…");

      // ---------------- DISHES ----------------
      final dishesRes = await _sb.from('dishes_new').select('name');

      _dishOptions =
          {
            for (final r in List<Map<String, dynamic>>.from(dishesRes as List))
              (r['name'] ?? '').toString().trim(),
          }.where((e) => e.isNotEmpty).toList()..sort(
            (a, b) => a.toLowerCase().compareTo(b.toLowerCase()),
          );

      // ---------------- INGREDIENTS ----------------
      final ingredientsRes = await _sb
          .from('ingredients_uuid')
          .select('ingredient_name');

      _ingredientOptions =
          {
              for (final r in List<Map<String, dynamic>>.from(
                ingredientsRes as List,
              ))
                (r['ingredient_name'] ?? '').toString().trim(),
            }.where((e) => e.isNotEmpty).toList()
            ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

      // ---------------- CATEGORIES (meal_types ARRAY) ----------------
      final catsRes = await _sb.from('dishes_new').select('meal_types');

      _categoryOptions =
          {
            for (final row in List<Map<String, dynamic>>.from(catsRes as List))
              ...List<String>.from(row['meal_types'] ?? []),
          }.map((e) => e.trim()).where((e) => e.isNotEmpty).toList()..sort(
            (a, b) => a.toLowerCase().compareTo(b.toLowerCase()),
          );

      // ---------------- CUISINES (cuisine_tags ARRAY) ----------------
      final cuisRes = await _sb.from('dishes_new').select('cuisine_tags');

      _cuisineOptions =
          {
            for (final row in List<Map<String, dynamic>>.from(cuisRes as List))
              ...List<String>.from(row['cuisine_tags'] ?? []),
          }.map((e) => e.trim()).where((e) => e.isNotEmpty).toList()..sort(
            (a, b) => a.toLowerCase().compareTo(b.toLowerCase()),
          );

      print("🍽 Loaded dishes: ${_dishOptions.length}");
      print("🥕 Loaded ingredients: ${_ingredientOptions.length}");
      print("📂 Loaded categories: ${_categoryOptions.length}");
      print("🌍 Loaded cuisines: ${_cuisineOptions.length}");
    } catch (e) {
      print("❌ ERROR loading autocomplete sources: $e");
      _toast("Failed loading autocomplete sources.");
    } finally {
      if (mounted) setState(() => _prefSourcesLoading = false);
    }
  }

  // ======================================================
  // HELPER — convert JSONB to List<String>
  // ======================================================
  List<String> _asStringList(dynamic v) {
    if (v == null) return [];
    if (v is List) return v.map((e) => e.toString()).toList();
    if (v is Map) return v.values.map((e) => e.toString()).toList();
    return [];
  }

  // ======================================================
  // LOAD CLIENTS + RIDERS
  // ======================================================
  Future<void> _loadAllData() async {
    setState(() => _loading = true);

    try {
      final clients = await _sb
          .from('clients')
          .select('''
        id, full_name, gender, age, height_cm, weight_kg,
        body_fat_percent, muscle_mass_kg, health_conditions,
        rider_id, address,
        liked_dishes, liked_ingredients,
        disliked_dishes, disliked_ingredients,
        avoided_ingredients, avoided_categories, avoided_cuisines,
  preference_notes, user_id, is_active      ''')
          .order('full_name');

      final riders = await _sb.from('riders').select('id, name').order('name');

      // ⭐ NEW: load groups + membership
      final groups = await _sb
          .from('client_groups')
          .select('id, name')
          .order('name');

      final members = await _sb
          .from('client_group_members')
          .select('client_id, group_id');

      _clients = List<Map<String, dynamic>>.from(clients as List);
      _riders = List<Map<String, dynamic>>.from(riders as List);

      _clientGroups = List<Map<String, dynamic>>.from(groups as List);

      // rebuild client -> groups map
      _clientGroupIds.clear();
      for (final row in members as List) {
        final cid = (row['client_id'] ?? '').toString();
        final gid = (row['group_id'] ?? '').toString();
        if (cid.isEmpty || gid.isEmpty) continue;
        _clientGroupIds.putIfAbsent(cid, () => <String>{}).add(gid);
      }

      _error = null;
    } catch (e) {
      _error = 'Load failed: $e';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // All distinct group names across all clients (sorted)
  // All group names from client_groups (sorted) – used by bulk edit autocomplete
  List<String> get _groupOptions {
    final list = _clientGroups
        .map((g) => (g['name'] ?? '').toString().trim())
        .where((name) => name.isNotEmpty)
        .toSet()
        .toList();

    list.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return list;
  }

  // ======================================================
  // FILTERED CLIENTS LIST
  // ======================================================
  List<Map<String, dynamic>> get _filteredClients {
    final q = (_searchQuery ?? '').trim().toLowerCase();

    return _clients.where((c) {
      final cid = c['id'].toString();

      // Gender filter
      final genderMatch =
          _genderFilter == null || (c['gender'] ?? '') == _genderFilter;

      // Rider filter
      final riderMatch =
          _riderFilter == null ||
          (c['rider_id'] ?? '').toString() == _riderFilter;

      // Health filter
      final healthMatch =
          _healthFilter == null ||
          (c['health_conditions'] ?? '').toString().toLowerCase().contains(
            _healthFilter!.toLowerCase(),
          );

      // Search filter
      final searchMatch =
          q.isEmpty ||
          (c['full_name'] ?? '').toString().toLowerCase().contains(q);

      // 🔹 Active / Inactive filter
      final bool isActive = c['is_active'] == true;
      final statusMatch =
          _statusFilter == null ||
          (_statusFilter == 'Active' && isActive) ||
          (_statusFilter == 'Inactive' && !isActive);

      // 🔹 Group filter — if set, client must belong to that group
      final groupIdsForClient = _clientGroupIds[cid] ?? const <String>{};
      final groupMatch =
          _groupFilter == null || groupIdsForClient.contains(_groupFilter);

      return genderMatch &&
          riderMatch &&
          healthMatch &&
          searchMatch &&
          statusMatch &&
          groupMatch;
    }).toList();
  }

  // ======================================================
  // BUILD UI  (FULLY REVISED – SAFE TO PASTE AS-IS)
  // ======================================================
  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    if (_error != null) {
      return Scaffold(
        appBar: AppBar(title: Text('Clients (${_clients.length})')),
        body: Center(child: Text(_error!)),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text('Clients (${_filteredClients.length}/${_clients.length})'),
        actions: [
          if (!_selectMode)
            IconButton(
              icon: const Icon(Icons.person_add_alt_1),
              onPressed: _openAddClientSheet,
            ),
          if (!_selectMode)
            IconButton(
              icon: const Icon(Icons.select_all),
              onPressed: () => setState(() => _selectMode = true),
            ),
          if (_selectMode)
            IconButton(
              icon: const Icon(Icons.close),
              onPressed: () => setState(() {
                _selectMode = false;
                _selectedClients.clear();
              }),
            ),
          IconButton(
            tooltip: 'Payments (date range)',
            icon: const Icon(Icons.receipt_long, color: Colors.green),
            onPressed: _openPaymentsOverviewDialog,
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () async {
              await _loadAllData();
              _toast("Refreshed.");
            },
          ),
        ],

        // ⭐ FIXED HEIGHT APPBAR (no overflow)
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(170),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 🔍 Search box
                TextField(
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: "Search by name…",
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() => _searchQuery = v),
                ),

                const SizedBox(height: 8),

                // FILTER ROW
                // FILTER ROW
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _buildFilterChip(
                        'Gender',
                        _genderFilter,
                        ['M', 'F', 'Other'],
                        (v) => setState(() => _genderFilter = v),
                      ),
                      const SizedBox(width: 8),
                      _buildFilterChip(
                        'Health',
                        _healthFilter,
                        ['Diabetic', 'Thyroid', 'Hypertension', 'Low Carb'],
                        (v) => setState(() => _healthFilter = v),
                      ),
                      const SizedBox(width: 8),
                      _buildStatusFilter(),
                      const SizedBox(width: 8),
                      _buildRiderFilter(),
                      const SizedBox(width: 8),

                      // 🔹 NEW: Group filter back in the row
                      _buildGroupFilter(),

                      const SizedBox(width: 12),
                      TextButton(
                        onPressed: () {
                          setState(() {
                            _genderFilter = null;
                            _healthFilter = null;
                            _statusFilter = null;
                            _riderFilter = null;
                            _groupFilter = null; // keep this
                            _searchQuery = null;
                          });
                        },
                        child: const Text("Clear Filters"),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),

                // ⭐ ALWAYS-VISIBLE SELECT TOOLBAR
                Row(
                  children: [
                    ElevatedButton.icon(
                      icon: const Icon(Icons.select_all),
                      label: const Text("Select All"),
                      onPressed: () {
                        setState(() {
                          _selectMode = true;
                          _selectedClients.clear();
                          _selectedClients.addAll(
                            _filteredClients.map((c) => c['id'].toString()),
                          );
                        });
                      },
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton.icon(
                      icon: const Icon(Icons.clear),
                      label: const Text("Clear"),
                      onPressed: () {
                        setState(() => _selectedClients.clear());
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),

      // ⭐ BODY (Stack + Refresh + List)
      body: Stack(
        children: [
          RefreshIndicator(
            onRefresh: _loadAllData,
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
              itemCount: _filteredClients.length,
              itemBuilder: (_, i) {
                final c = _filteredClients[i];
                final selected = _selectedClients.contains(c['id']);

                // ⭐ groups for this client
                final clientId = c['id'].toString();
                final Set<String> groupIds =
                    _clientGroupIds[clientId] ?? const <String>{};
                final List<String> groupNames = [];
                for (final gid in groupIds) {
                  final match = _clientGroups.firstWhere(
                    (g) => (g['id'] ?? '').toString() == gid,
                    orElse: () => <String, dynamic>{},
                  );
                  if (match.isNotEmpty) {
                    groupNames.add((match['name'] ?? '').toString());
                  }
                }
                groupNames.sort(
                  (a, b) => a.toLowerCase().compareTo(b.toLowerCase()),
                );

                final likedDishes = _asStringList(c['liked_dishes']);
                final likedIngredients = _asStringList(c['liked_ingredients']);
                final dislikedDishes = _asStringList(c['disliked_dishes']);
                final dislikedIngredients = _asStringList(
                  c['disliked_ingredients'],
                );
                final avoidedIngredients = _asStringList(
                  c['avoided_ingredients'],
                );
                final avoidedCategories = _asStringList(
                  c['avoided_categories'],
                );
                final avoidedCuisines = _asStringList(c['avoided_cuisines']);

                final totalLikes = likedDishes.length + likedIngredients.length;
                final totalRisk =
                    dislikedDishes.length +
                    dislikedIngredients.length +
                    avoidedIngredients.length;
                final totalAvoid =
                    avoidedCategories.length + avoidedCuisines.length;

                return Card(
                  color: selected
                      ? Colors.deepPurple.shade50
                      : Colors.grey.shade50,
                  child: ListTile(
                    onTap: () {
                      if (_selectMode) {
                        setState(() {
                          selected
                              ? _selectedClients.remove(c['id'])
                              : _selectedClients.add(c['id']);
                        });
                      }
                    },
                    onLongPress: () {
                      setState(() {
                        _selectMode = true;
                        _selectedClients.add(c['id']);
                      });
                    },

                    // ⭐ LEADING — checkbox only in select mode
                    leading: _selectMode
                        ? Checkbox(
                            value: selected,
                            onChanged: (_) {
                              setState(() {
                                selected
                                    ? _selectedClients.remove(c['id'])
                                    : _selectedClients.add(c['id']);
                              });
                            },
                          )
                        : null,

                    title: Text(
                      '${i + 1}. ${(c['full_name'] ?? 'Unnamed').toString()}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),

                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Gender: ${c['gender'] ?? '-'} • '
                          'Health: ${c['health_conditions'] ?? '-'} • '
                          'Rider: ${_riders.firstWhere((r) => r['id'] == c['rider_id'], orElse: () => {'name': '—'})['name']}',
                        ),

                        // ⭐ group chips
                        if (groupNames.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2.0),
                            child: Wrap(
                              spacing: 6,
                              runSpacing: -4,
                              children: groupNames
                                  .map(
                                    (name) => Chip(
                                      label: Text(
                                        name,
                                        style: const TextStyle(fontSize: 11),
                                      ),
                                      visualDensity: VisualDensity.compact,
                                      materialTapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    ),
                                  )
                                  .toList(),
                            ),
                          ),

                        if (totalLikes + totalRisk + totalAvoid > 0)
                          Padding(
                            padding: const EdgeInsets.only(top: 4.0),
                            child: Text(
                              '❤️ $totalLikes   ⚠️ $totalRisk   🍽 $totalAvoid',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.grey.shade800,
                              ),
                            ),
                          ),
                      ],
                    ),
                    // ⭐ TRAILING ALWAYS VISIBLE (Select mode or not)
                    // ⭐ TRAILING ALWAYS VISIBLE (Select mode or not)
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: Icon(
                            Icons.favorite,
                            color: totalLikes > 0
                                ? Colors.redAccent
                                : Colors.grey,
                          ),
                          tooltip: 'View / Edit Preferences',
                          onPressed: () => _openPreferencesDialog(c),
                        ),
                        IconButton(
                          icon: const Icon(Icons.edit, color: Colors.blue),
                          onPressed: () => _openSingleEditForm(c),
                        ),
                        // ⭐ NEW: edit groups for this client
                        IconButton(
                          icon: const Icon(Icons.group, color: Colors.teal),
                          tooltip: 'Edit groups',
                          onPressed: () => _openEditGroupsDialog(c),
                        ),
                        IconButton(
                          icon: const Icon(Icons.assignment),
                          tooltip: 'Diet Profile',
                          onPressed: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => ClientFormWizard(
                                  clientId: c['id'],
                                  startAtReview: true,
                                ),
                              ),
                            );
                          },
                        ),
                        IconButton(
                          tooltip: 'Open client portal (preview)',
                          icon: const Icon(
                            Icons.dashboard_customize,
                            color: Colors.deepPurple,
                          ),
                          onPressed: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => ClientHomePage(
                                  clientId: (c['id'] ?? '').toString(),
                                  clientName: (c['full_name'] ?? '').toString(),
                                ),
                              ),
                            );
                          },
                        ),
                        // ⭐ NEW: Dish ratings profile (for this client)
                        IconButton(
                          icon: const Icon(
                            Icons.bar_chart,
                            color: Colors.deepPurple,
                          ),
                          tooltip: 'Dish ratings profile',
                          onPressed: () => _openClientDishProfile(c),
                        ),
                        // ✅ NEW: Payments button
                        IconButton(
                          icon: const Icon(
                            Icons.attach_money,
                            color: Colors.green,
                          ),
                          tooltip: 'Payments',
                          onPressed: () => _openPaymentsDialog(c),
                        ),
                        IconButton(
                          icon: Icon(
                            Icons.key,
                            color: ((c['user_id'] ?? '').toString().isEmpty)
                                ? Colors.deepPurple
                                : Colors.grey,
                          ),
                          tooltip: ((c['user_id'] ?? '').toString().isEmpty)
                              ? 'Generate invite code'
                              : 'Already linked',
                          onPressed: ((c['user_id'] ?? '').toString().isEmpty)
                              ? () => _generateInviteForClient(c)
                              : null,
                        ),

                        Switch(
                          value: (c['is_active'] ?? true),
                          onChanged: (val) async {
                            try {
                              await _sb
                                  .from('clients')
                                  .update({'is_active': val})
                                  .eq('id', c['id']);
                              _loadAllData();
                            } catch (e) {
                              _toast("Failed to update active status");
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),

          // ⭐ BULK ACTIONS PANEL (bottom)
          if (_selectMode && _selectedClients.isNotEmpty)
            Positioned(
              left: 10,
              right: 10,
              bottom: 10,
              child: Card(
                elevation: 6,
                color: Colors.white,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      Text('${_selectedClients.length} selected'),
                      TextButton.icon(
                        icon: const Icon(Icons.edit_note),
                        label: const Text('Bulk Edit'),
                        onPressed: _openBulkEditDialog,
                      ),
                      TextButton.icon(
                        icon: const Icon(Icons.delete, color: Colors.red),
                        label: const Text('Delete'),
                        onPressed: _bulkDeleteClients,
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ======================================================
  // UI HELPERS  ✅ REPLACE THIS _buildFilterChip
  // ======================================================
  Widget _buildFilterChip(
    String label,
    String? value,
    List<String> options,
    void Function(String?) onSelected,
  ) {
    return DropdownButton<String?>(
      value: value,
      hint: Text('$label: All'),
      items: [
        DropdownMenuItem<String?>(value: null, child: Text('$label: All')),
        ...options.map(
          (o) => DropdownMenuItem<String?>(value: o, child: Text('$label: $o')),
        ),
      ],
      onChanged: onSelected,
    );
  }

  Widget _buildStatusFilter() {
    final items = <DropdownMenuItem<String?>>[
      const DropdownMenuItem<String?>(value: null, child: Text('Status: All')),
      const DropdownMenuItem<String?>(value: 'Active', child: Text('Active')),
      const DropdownMenuItem<String?>(
        value: 'Inactive',
        child: Text('Inactive'),
      ),
    ];

    return DropdownButton<String?>(
      value: _statusFilter,
      items: items,
      onChanged: (v) => setState(() => _statusFilter = v),
    );
  }

  Widget _buildRiderFilter() {
    final riderItems = [
      const DropdownMenuItem<String>(value: null, child: Text('Rider: All')),
      ..._riders.map(
        (r) => DropdownMenuItem<String>(
          value: (r['id'] ?? '').toString(),
          child: Text(r['name'] ?? ''),
        ),
      ),
    ];
    return DropdownButton<String>(
      value: _riderFilter,
      hint: const Text('Rider'),
      items: riderItems,
      onChanged: (v) => setState(() => _riderFilter = v),
    );
  }

  Widget _buildBulkGroupChips() {
    if (_clientGroups.isEmpty) {
      return const Text(
        'No groups yet. Use the group icon on a client to create some.',
        style: TextStyle(fontSize: 12, color: Colors.black54),
      );
    }

    final names =
        _clientGroups
            .map((g) => (g['name'] ?? '').toString())
            .where((n) => n.trim().isNotEmpty)
            .toList()
          ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

    return Wrap(
      spacing: 6,
      runSpacing: -4,
      children: names.map((name) {
        final selected = _bulkGroupNames.contains(name);
        return FilterChip(
          label: Text(name),
          selected: selected,
          onSelected: (v) {
            setState(() {
              if (v) {
                _bulkGroupNames.add(name);
              } else {
                _bulkGroupNames.remove(name);
              }
            });
          },
        );
      }).toList(),
    );
  }

  Widget _buildGroupFilter() {
    final items = <DropdownMenuItem<String?>>[
      const DropdownMenuItem<String?>(value: null, child: Text('Group: All')),
      ..._clientGroups.map(
        (g) => DropdownMenuItem<String?>(
          value: (g['id'] ?? '').toString(),
          child: Text((g['name'] ?? '').toString()),
        ),
      ),
    ];

    return DropdownButton<String?>(
      value: _groupFilter,
      items: items,
      onChanged: (v) => setState(() => _groupFilter = v),
    );
  }

  // ======================================================
  // CLIENT DISH PROFILE DIALOG HELPERS
  // ======================================================
  Widget _clientDishRatingGroupTile(String title, List<String> dishes) {
    if (dishes.isEmpty) {
      return Text(
        '$title: none',
        style: const TextStyle(fontSize: 13, color: Colors.black54),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$title (${dishes.length})',
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: -4,
          children: dishes
              .map(
                (name) => Chip(
                  label: Text(name),
                  backgroundColor: Colors.grey.shade100,
                  visualDensity: VisualDensity.compact,
                ),
              )
              .toList(),
        ),
      ],
    );
  }

  // ======================================================
  // CLIENT DISH PROFILE DIALOG
  // ======================================================
  Future<void> _openClientDishProfile(Map<String, dynamic> client) async {
    final clientId = (client['id'] ?? '').toString();
    final clientName = (client['full_name'] ?? 'Client').toString();

    try {
      // 1) Load this client's menu ratings
      final rows = await _sb
          .from('meal_ratings')
          .select('dish_id, rating')
          .eq('client_id', clientId)
          .eq('context', 'menu');

      final ratings = List<Map<String, dynamic>>.from(rows as List);

      if (ratings.isEmpty) {
        _toast('No menu ratings yet for $clientName.');
        return;
      }

      // 2) Collect distinct dish IDs
      final dishIds = ratings
          .map((r) => (r['dish_id'] ?? '').toString())
          .where((id) => id.isNotEmpty)
          .toSet()
          .toList();

      // 3) Fetch dish names
      final dishRows = await _sb
          .from('dishes_new')
          .select('id, name')
          .in_('id', dishIds);

      final dishMap = <String, String>{};
      for (final d in List<Map<String, dynamic>>.from(dishRows as List)) {
        final id = (d['id'] ?? '').toString();
        final name = (d['name'] ?? 'Unnamed').toString();
        dishMap[id] = name;
      }

      // 4) Group dishes by rating
      final Map<String, List<String>> ratingToDishes = {
        'loved': [],
        'liked': [],
        'neutral': [],
        'disliked': [],
        'never_again': [],
      };

      for (final r in ratings) {
        final dId = (r['dish_id'] ?? '').toString();
        final rating = (r['rating'] ?? '').toString();
        final dishName = dishMap[dId] ?? dId;
        if (ratingToDishes.containsKey(rating)) {
          ratingToDishes[rating]!.add(dishName);
        }
      }

      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Dish profile – $clientName'),
          content: SizedBox(
            width: 380,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _clientDishRatingGroupTile(
                    'Loved ❤️',
                    ratingToDishes['loved']!,
                  ),
                  const SizedBox(height: 8),
                  _clientDishRatingGroupTile(
                    'Liked 🙂',
                    ratingToDishes['liked']!,
                  ),
                  const SizedBox(height: 8),
                  _clientDishRatingGroupTile(
                    'Neutral 😐',
                    ratingToDishes['neutral']!,
                  ),
                  const SizedBox(height: 8),
                  _clientDishRatingGroupTile(
                    'Disliked ❌',
                    ratingToDishes['disliked']!,
                  ),
                  const SizedBox(height: 8),
                  _clientDishRatingGroupTile(
                    'Never again 🚫',
                    ratingToDishes['never_again']!,
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (e) {
      _toast('Failed to load dish profile: $e');
    }
  }

  // ======================================================
  // PREFERENCES DIALOG (with autocomplete)
  // ======================================================
  Future<void> _openPreferencesDialog(Map<String, dynamic> client) async {
    final id = client['id'];

    print("🍽 Dish options loaded: ${_dishOptions.length}");
    print("🥕 Ingredient options loaded: ${_ingredientOptions.length}");
    print("📂 Categories loaded: ${_categoryOptions.length}");
    print("🌍 Cuisines loaded: ${_cuisineOptions.length}");

    // Current selections
    List<String> likedDishes = _asStringList(client['liked_dishes']);
    List<String> likedIngredients = _asStringList(client['liked_ingredients']);
    List<String> dislikedDishes = _asStringList(client['disliked_dishes']);
    List<String> dislikedIngredients = _asStringList(
      client['disliked_ingredients'],
    );
    List<String> avoidedIngredients = _asStringList(
      client['avoided_ingredients'],
    );
    List<String> avoidedCategories = _asStringList(
      client['avoided_categories'],
    );
    List<String> avoidedCuisines = _asStringList(client['avoided_cuisines']);

    final notesCtrl = TextEditingController(
      text: client['preference_notes'] ?? "",
    );

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Preferences – ${client['full_name'] ?? ''}'),
        content: _prefSourcesLoading
            ? const SizedBox(
                width: 320,
                height: 120,
                child: Center(child: CircularProgressIndicator()),
              )
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    MultiSelectAutocomplete(
                      label: 'Liked dishes',
                      options: _dishOptions,
                      initial: likedDishes,
                      onChanged: (v) => likedDishes = v,
                    ),
                    const SizedBox(height: 10),
                    MultiSelectAutocomplete(
                      label: 'Liked ingredients',
                      options: _ingredientOptions,
                      initial: likedIngredients,
                      onChanged: (v) => likedIngredients = v,
                    ),
                    const SizedBox(height: 16),
                    MultiSelectAutocomplete(
                      label: 'Disliked dishes',
                      options: _dishOptions,
                      initial: dislikedDishes,
                      onChanged: (v) => dislikedDishes = v,
                    ),
                    const SizedBox(height: 10),
                    MultiSelectAutocomplete(
                      label: 'Disliked ingredients',
                      options: _ingredientOptions,
                      initial: dislikedIngredients,
                      onChanged: (v) => dislikedIngredients = v,
                    ),
                    const SizedBox(height: 16),
                    MultiSelectAutocomplete(
                      label: 'Avoid ingredients',
                      options: _ingredientOptions,
                      initial: avoidedIngredients,
                      onChanged: (v) => avoidedIngredients = v,
                    ),
                    const SizedBox(height: 10),
                    MultiSelectAutocomplete(
                      label: 'Avoid categories',
                      options: _categoryOptions,
                      initial: avoidedCategories,
                      onChanged: (v) => avoidedCategories = v,
                    ),
                    const SizedBox(height: 10),
                    MultiSelectAutocomplete(
                      label: 'Avoid cuisines',
                      options: _cuisineOptions,
                      initial: avoidedCuisines,
                      onChanged: (v) => avoidedCuisines = v,
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: notesCtrl,
                      decoration: const InputDecoration(labelText: 'Notes'),
                      maxLines: 3,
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
            onPressed: () async {
              final update = {
                'liked_dishes': likedDishes,
                'liked_ingredients': likedIngredients,
                'disliked_dishes': dislikedDishes,
                'disliked_ingredients': dislikedIngredients,
                'avoided_ingredients': avoidedIngredients,
                'avoided_categories': avoidedCategories,
                'avoided_cuisines': avoidedCuisines,
                'preference_notes': notesCtrl.text.trim(),
              };

              try {
                await _sb.from('clients').update(update).eq('id', id);
                await _loadAllData();
                if (mounted) Navigator.pop(ctx);
                _toast('Preferences saved');
              } catch (e) {
                _toast('Save failed: $e');
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  // ======================================================
  // SINGLE EDIT CLIENT FORM
  // ======================================================
  Future<void> _openSingleEditForm(Map<String, dynamic> client) async {
    _nameCtrl.text = client['full_name'] ?? '';
    _genderCtrl.text = client['gender'] ?? '';
    _ageCtrl.text = client['age']?.toString() ?? '';
    _heightCtrl.text = client['height_cm']?.toString() ?? '';
    _weightCtrl.text = client['weight_kg']?.toString() ?? '';
    _healthCtrl.text = client['health_conditions'] ?? '';
    _addressCtrl.text = client['address'] ?? '';
    _selectedRider = client['rider_id']?.toString();

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom + 16,
          left: 16,
          right: 16,
          top: 16,
        ),
        child: SingleChildScrollView(
          child: Column(
            children: [
              Text(
                'Edit Client',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),

              TextField(
                controller: _nameCtrl,
                decoration: const InputDecoration(labelText: 'Full Name'),
              ),
              TextField(
                controller: _genderCtrl,
                decoration: const InputDecoration(labelText: 'Gender'),
              ),
              TextField(
                controller: _ageCtrl,
                decoration: const InputDecoration(labelText: 'Age'),
                keyboardType: TextInputType.number,
              ),

              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _heightCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Height (cm)',
                      ),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _weightCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Weight (kg)',
                      ),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                    ),
                  ),
                ],
              ),

              TextField(
                controller: _healthCtrl,
                decoration: const InputDecoration(
                  labelText: 'Health Conditions',
                ),
              ),
              TextField(
                controller: _addressCtrl,
                decoration: const InputDecoration(labelText: 'Address'),
              ),

              // ⭐ RIDER DROPDOWN (CORRECTED)
              DropdownButtonFormField<String>(
                value: _selectedRider,
                decoration: const InputDecoration(labelText: 'Rider'),
                items: _riders
                    .map(
                      (r) => DropdownMenuItem<String>(
                        value: r['id'].toString(),
                        child: Text(r['name']),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  setState(() {
                    _selectedRider = v;
                  });
                },
              ),

              const SizedBox(height: 12),

              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () async {
                        try {
                          await _sb
                              .from('clients')
                              .update({
                                'full_name': _nameCtrl.text.trim(),
                                'gender': _genderCtrl.text.trim(),
                                'age': int.tryParse(_ageCtrl.text.trim()),
                                'height_cm': double.tryParse(
                                  _heightCtrl.text.trim(),
                                ),
                                'weight_kg': double.tryParse(
                                  _weightCtrl.text.trim(),
                                ),
                                'health_conditions': _healthCtrl.text.trim(),
                                'address': _addressCtrl.text.trim(),
                                'rider_id': _selectedRider, // ⭐ CORRECT VALUE
                              })
                              .eq('id', client['id']);

                          Navigator.pop(context);
                          _toast('Saved');
                          _loadAllData();
                        } catch (e) {
                          _toast('Save failed: $e');
                        }
                      },
                      child: const Text('Save'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ======================================================
  // GROUPS: EDIT MEMBERSHIP FOR ONE CLIENT
  // ======================================================
  Future<void> _openEditGroupsDialog(Map<String, dynamic> client) async {
    final clientId = client['id'].toString();

    // start from current membership
    final Set<String> current = {
      ...(_clientGroupIds[clientId] ?? const <String>{}),
    };

    final nameCtrl = TextEditingController();

    await showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setStateSB) {
            return AlertDialog(
              title: Text('Groups – ${client['full_name'] ?? ''}'),
              content: SizedBox(
                width: 360,
                height: 360,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Expanded(
                      child: ListView(
                        children: [
                          if (_clientGroups.isEmpty)
                            const ListTile(
                              title: Text(
                                'No groups yet. Use the field below to add one.',
                              ),
                            )
                          else
                            ..._clientGroups.map((g) {
                              final gid = (g['id'] ?? '').toString();
                              final gname = (g['name'] ?? 'Unnamed').toString();
                              final checked = current.contains(gid);
                              return CheckboxListTile(
                                dense: true,
                                value: checked,
                                title: Text(gname),
                                onChanged: (v) {
                                  setStateSB(() {
                                    if (v == true) {
                                      current.add(gid);
                                    } else {
                                      current.remove(gid);
                                    }
                                  });
                                },
                              );
                            }),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Add new group',
                        hintText: 'e.g. 1000 kcal, Dessert lovers',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        icon: const Icon(Icons.add),
                        label: const Text('Create group'),
                        onPressed: () async {
                          await _createGroupFromDialog(nameCtrl, setStateSB);
                        },
                      ),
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
                  onPressed: () async {
                    await _saveClientGroups(
                      clientId: clientId,
                      groupIds: current,
                    );
                    if (!mounted) return;
                    Navigator.pop(ctx);
                  },
                  child: const Text('Save'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _createGroupFromDialog(
    TextEditingController nameCtrl,
    void Function(void Function()) setStateSB,
  ) async {
    final raw = nameCtrl.text.trim();
    if (raw.isEmpty) return;

    try {
      final res = await _sb
          .from('client_groups')
          .insert({'name': raw})
          .select('id, name')
          .single();

      final newGroup = Map<String, dynamic>.from(res as Map);
      setState(() {
        _clientGroups.add(newGroup);
      });
      setStateSB(() {});
      nameCtrl.clear();
      _toast('Group "${newGroup['name']}" created');
    } catch (e) {
      _toast('Failed to create group: $e');
    }
  }

  Future<void> _saveClientGroups({
    required String clientId,
    required Set<String> groupIds,
  }) async {
    try {
      // remove existing membership
      await _sb.from('client_group_members').delete().eq('client_id', clientId);

      // insert new rows
      if (groupIds.isNotEmpty) {
        final rows = groupIds
            .map((gid) => {'client_id': clientId, 'group_id': gid})
            .toList();
        await _sb.from('client_group_members').insert(rows);
      }

      // update local cache
      setState(() {
        _clientGroupIds[clientId] = {...groupIds};
      });

      _toast('Groups updated');
    } catch (e) {
      _toast('Failed to update groups: $e');
    }
  }

  // ======================================================
  // BULK EDIT + DELETE
  // ======================================================

  Future<void> _openBulkEditDialog() async {
    // start fresh for each open
    _bulkGender = null;
    _bulkRider = null;
    _bulkHealth = null;
    _bulkGroupNames = [];

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Bulk Edit'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButtonFormField<String>(
                value: _bulkGender,
                items: const [
                  DropdownMenuItem(value: 'M', child: Text('M')),
                  DropdownMenuItem(value: 'F', child: Text('F')),
                  DropdownMenuItem(value: 'Other', child: Text('Other')),
                ],
                onChanged: (v) => setState(() => _bulkGender = v),
                decoration: const InputDecoration(labelText: 'Set Gender'),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: _bulkRider,
                items: [
                  ..._riders.map(
                    (r) => DropdownMenuItem<String>(
                      value: (r['id'] ?? '').toString(),
                      child: Text(r['name'] ?? ''),
                    ),
                  ),
                ],
                onChanged: (v) => setState(() => _bulkRider = v),
                decoration: const InputDecoration(labelText: 'Assign Rider'),
              ),
              const SizedBox(height: 8),
              TextField(
                decoration: const InputDecoration(
                  labelText: 'Set Health Condition (append)',
                ),
                onChanged: (v) => _bulkHealth = v,
              ),
              const SizedBox(height: 16),

              // 🔹 NEW: bulk add to groups via chips
              Text(
                'Add to groups',
                style: TextStyle(
                  fontSize: 13,
                  color: Colors.grey.shade800,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              _buildBulkGroupChips(),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await _applyBulkEdits();
            },
            child: const Text('Apply'),
          ),
        ],
      ),
    );
  }

  Future<void> _applyBulkEdits() async {
    if (_selectedClients.isEmpty) return;

    final updates = <String, dynamic>{};

    if (_bulkGender != null) updates['gender'] = _bulkGender;
    if (_bulkRider != null) updates['rider_id'] = _bulkRider;
    if ((_bulkHealth ?? '').trim().isNotEmpty) {
      updates['health_conditions'] = _bulkHealth!.trim();
    }

    final bool hasFieldUpdates = updates.isNotEmpty;
    final bool hasGroupUpdates = _bulkGroupNames.isNotEmpty;

    if (!hasFieldUpdates && !hasGroupUpdates) {
      _toast('No fields selected to update');
      return;
    }

    try {
      // 1) normal client-column updates
      if (hasFieldUpdates) {
        await _sb
            .from('clients')
            .update(updates)
            .in_('id', _selectedClients.toList());
      }

      // 2) group membership updates
      if (hasGroupUpdates) {
        await _bulkAddGroupsToSelectedClients();
      }

      _toast('Updated ${_selectedClients.length} clients');
      setState(() {
        _selectMode = false;
        _selectedClients.clear();
      });
      await _loadAllData();
    } catch (e) {
      _toast('Bulk update failed: $e');
    }
  }

  Future<void> _bulkAddGroupsToSelectedClients() async {
    if (_bulkGroupNames.isEmpty || _selectedClients.isEmpty) return;

    try {
      // Map existing group name -> id
      final Map<String, String> nameToId = {};
      for (final g in _clientGroups) {
        final name = (g['name'] ?? '').toString();
        final id = (g['id'] ?? '').toString();
        if (name.isEmpty || id.isEmpty) continue;
        nameToId[name] = id;
      }

      // Ensure every requested name has an id (create missing groups)
      final Set<String> groupIdsToAdd = {};
      for (final rawName in _bulkGroupNames) {
        final name = rawName.trim();
        if (name.isEmpty) continue;

        String? gid = nameToId[name];
        if (gid == null) {
          final res = await _sb
              .from('client_groups')
              .insert({'name': name})
              .select('id, name')
              .single();

          final newGroup = Map<String, dynamic>.from(res as Map);
          gid = (newGroup['id'] ?? '').toString();

          _clientGroups.add(newGroup);
          nameToId[name] = gid;
        }
        groupIdsToAdd.add(gid);
      }

      // For each selected client, merge new groups with existing ones
      for (final cid in _selectedClients) {
        final existing = _clientGroupIds[cid] ?? <String>{};
        final updated = {...existing, ...groupIdsToAdd};
        await _saveClientGroups(clientId: cid, groupIds: updated);
      }
    } catch (e) {
      _toast('Bulk group update failed: $e');
    }
  }

  Future<void> _bulkDeleteClients() async {
    if (_selectedClients.isEmpty) return;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Clients'),
        content: Text(
          'Are you sure you want to delete ${_selectedClients.length} client(s)?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (ok != true) return;

    try {
      await _sb.from('clients').delete().in_('id', _selectedClients.toList());

      _toast('Deleted ${_selectedClients.length} clients');
      setState(() {
        _selectMode = false;
        _selectedClients.clear();
      });
      _loadAllData();
    } catch (e) {
      _toast('Delete failed: $e');
    }
  }

  // ======================================================
  // ADD CLIENT
  // ======================================================

  Future<void> _openAddClientSheet() async {
    _nameCtrl.clear();
    _genderCtrl.clear();
    _ageCtrl.clear();
    _heightCtrl.clear();
    _weightCtrl.clear();
    _healthCtrl.clear();
    _addressCtrl.clear();

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom + 16,
          left: 16,
          right: 16,
          top: 16,
        ),
        child: SingleChildScrollView(
          child: Column(
            children: [
              Text('Add Client', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              TextField(
                controller: _nameCtrl,
                decoration: const InputDecoration(labelText: 'Full Name'),
              ),
              TextField(
                controller: _genderCtrl,
                decoration: const InputDecoration(labelText: 'Gender'),
              ),
              TextField(
                controller: _ageCtrl,
                decoration: const InputDecoration(labelText: 'Age'),
                keyboardType: TextInputType.number,
              ),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _heightCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Height (cm)',
                      ),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _weightCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Weight (kg)',
                      ),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () async {
                        try {
                          await _sb.from('clients').insert({
                            'full_name': _nameCtrl.text.trim(),
                            'gender': _genderCtrl.text.trim(),
                            'age': int.tryParse(_ageCtrl.text.trim()),
                            'height_cm': double.tryParse(
                              _heightCtrl.text.trim(),
                            ),
                            'weight_kg': double.tryParse(
                              _weightCtrl.text.trim(),
                            ),
                            'health_conditions': _healthCtrl.text.trim(),
                            'address': _addressCtrl.text.trim(),
                            'rider_id': _bulkRider, // ⭐ NEW for assigning rider
                          });

                          Navigator.pop(context);
                          _toast('Client added');
                          _loadAllData();
                        } catch (e) {
                          _toast('Add failed: $e');
                        }
                      },
                      child: const Text('Add'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ), // <-- closes SingleChildScrollView
      ), // <-- closes Padding
    ); // <-- closes showModalBottomSheet
  } // <-- END of _openAddClientSheet method
  // ======================================================
  // PAYMENTS (NEW)
  // ======================================================

  double _money(dynamic v) {
    if (v == null) return 0;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? 0;
  }

  String _fmtMoney(dynamic v) {
    final x = _money(v);
    // show integers cleanly, else 2 decimals
    return (x == x.roundToDouble())
        ? x.toStringAsFixed(0)
        : x.toStringAsFixed(2);
  }

  String _dateOnly(DateTime d) {
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }

  DateTime? _parseDate(dynamic v) {
    if (v == null) return null;
    final s = v.toString().trim();
    if (s.isEmpty) return null;
    return DateTime.tryParse(s);
  }

  Future<List<Map<String, dynamic>>> _fetchClientPayments(
    String clientId,
  ) async {
    final rows = await _sb
        .from('client_payments')
        .select(
          'id, client_id, status, amount, currency, due_date, received_date, note, created_at',
        )
        .eq('client_id', clientId)
        .order('created_at', ascending: false);

    return List<Map<String, dynamic>>.from(rows as List);
  }

  Future<void> _deletePayment(String paymentId) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete payment record?'),
        content: const Text(
          'This will permanently delete this payment record.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (ok != true) return;

    try {
      await _sb.from('client_payments').delete().eq('id', paymentId);
      _toast('Deleted');
    } catch (e) {
      _toast('Delete failed: $e');
    }
  }

  Future<void> _openAddPaymentDialog({
    required String clientId,
    required String status, // 'pending' | 'received'
  }) async {
    DateTime pickedDate = DateTime.now();
    final amountCtrl = TextEditingController();
    final noteCtrl = TextEditingController();

    final title = (status == 'pending')
        ? 'Add pending payment'
        : 'Add received payment';
    final dateLabel = (status == 'pending') ? 'Due date' : 'Received date';

    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setStateSB) => AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Amount
                TextField(
                  controller: amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Amount',
                    border: OutlineInputBorder(),
                    prefixText: 'Rs ',
                  ),
                ),
                const SizedBox(height: 10),

                // Date picker row
                InkWell(
                  onTap: () async {
                    final dt = await showDatePicker(
                      context: ctx,
                      initialDate: pickedDate,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2100),
                    );
                    if (dt == null) return;
                    setStateSB(() => pickedDate = dt);
                  },
                  child: InputDecorator(
                    decoration: InputDecoration(
                      labelText: dateLabel,
                      border: const OutlineInputBorder(),
                      suffixIcon: const Icon(Icons.calendar_today, size: 18),
                    ),
                    child: Text(_dateOnly(pickedDate)),
                  ),
                ),

                const SizedBox(height: 10),

                // Note
                TextField(
                  controller: noteCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Note (optional)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                final amt =
                    double.tryParse(
                      amountCtrl.text.trim().replaceAll(',', '.'),
                    ) ??
                    0;
                if (amt <= 0) {
                  _toast('Enter a valid amount');
                  return;
                }

                final payload = <String, dynamic>{
                  'client_id': clientId,
                  'status': status,
                  'amount': amt,
                  'note': noteCtrl.text.trim().isEmpty
                      ? null
                      : noteCtrl.text.trim(),
                  'updated_at': DateTime.now().toIso8601String(),
                };

                if (status == 'pending') {
                  payload['due_date'] = _dateOnly(pickedDate);
                  payload['received_date'] = null;
                } else {
                  payload['received_date'] = _dateOnly(pickedDate);
                  payload['due_date'] = null;
                }

                try {
                  await _sb.from('client_payments').insert(payload);
                  Navigator.pop(ctx, true);
                } catch (e) {
                  _toast('Failed to add payment: $e');
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    amountCtrl.dispose();
    noteCtrl.dispose();

    if (result == true) {
      _toast('Saved');
    }
  }

  Future<void> _openMarkReceivedDialog(Map<String, dynamic> payment) async {
    final paymentId = (payment['id'] ?? '').toString();
    if (paymentId.isEmpty) return;

    DateTime receivedDate = DateTime.now();
    final amountCtrl = TextEditingController(
      text: _fmtMoney(payment['amount']),
    );
    final noteCtrl = TextEditingController(
      text: (payment['note'] ?? '').toString(),
    );

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setStateSB) => AlertDialog(
          title: const Text('Mark as received'),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Received amount',
                    border: OutlineInputBorder(),
                    prefixText: 'Rs ',
                  ),
                ),
                const SizedBox(height: 10),

                InkWell(
                  onTap: () async {
                    final dt = await showDatePicker(
                      context: ctx,
                      initialDate: receivedDate,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2100),
                    );
                    if (dt == null) return;
                    setStateSB(() => receivedDate = dt);
                  },
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      labelText: 'Received date',
                      border: OutlineInputBorder(),
                      suffixIcon: Icon(Icons.calendar_today, size: 18),
                    ),
                    child: Text(_dateOnly(receivedDate)),
                  ),
                ),

                const SizedBox(height: 10),

                TextField(
                  controller: noteCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Note (optional)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                final amt =
                    double.tryParse(
                      amountCtrl.text.trim().replaceAll(',', '.'),
                    ) ??
                    0;
                if (amt <= 0) {
                  _toast('Enter a valid amount');
                  return;
                }

                try {
                  await _sb
                      .from('client_payments')
                      .update({
                        'status': 'received',
                        'amount': amt,
                        'received_date': _dateOnly(receivedDate),
                        'note': noteCtrl.text.trim().isEmpty
                            ? null
                            : noteCtrl.text.trim(),
                        'updated_at': DateTime.now().toIso8601String(),
                      })
                      .eq('id', paymentId);

                  Navigator.pop(ctx, true);
                } catch (e) {
                  _toast('Failed to mark received: $e');
                }
              },
              child: const Text('Mark received'),
            ),
          ],
        ),
      ),
    );

    amountCtrl.dispose();
    noteCtrl.dispose();

    if (ok == true) {
      _toast('Moved to received');
    }
  }

  Future<void> _openEditPaymentDialog(Map<String, dynamic> payment) async {
    final paymentId = (payment['id'] ?? '').toString();
    final status = (payment['status'] ?? '').toString();
    if (paymentId.isEmpty || (status != 'pending' && status != 'received'))
      return;

    DateTime dt =
        _parseDate(
          status == 'pending' ? payment['due_date'] : payment['received_date'],
        ) ??
        DateTime.now();

    final amountCtrl = TextEditingController(
      text: _fmtMoney(payment['amount']),
    );
    final noteCtrl = TextEditingController(
      text: (payment['note'] ?? '').toString(),
    );

    final title = status == 'pending'
        ? 'Edit pending payment'
        : 'Edit received payment';
    final dateLabel = status == 'pending' ? 'Due date' : 'Received date';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setStateSB) => AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Amount',
                    border: OutlineInputBorder(),
                    prefixText: 'Rs ',
                  ),
                ),
                const SizedBox(height: 10),
                InkWell(
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: ctx,
                      initialDate: dt,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2100),
                    );
                    if (picked == null) return;
                    setStateSB(() => dt = picked);
                  },
                  child: InputDecorator(
                    decoration: InputDecoration(
                      labelText: dateLabel,
                      border: const OutlineInputBorder(),
                      suffixIcon: const Icon(Icons.calendar_today, size: 18),
                    ),
                    child: Text(_dateOnly(dt)),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: noteCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Note (optional)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                final amt =
                    double.tryParse(
                      amountCtrl.text.trim().replaceAll(',', '.'),
                    ) ??
                    0;
                if (amt <= 0) {
                  _toast('Enter a valid amount');
                  return;
                }

                final patch = <String, dynamic>{
                  'amount': amt,
                  'note': noteCtrl.text.trim().isEmpty
                      ? null
                      : noteCtrl.text.trim(),
                  'updated_at': DateTime.now().toIso8601String(),
                };

                if (status == 'pending') {
                  patch['due_date'] = _dateOnly(dt);
                } else {
                  patch['received_date'] = _dateOnly(dt);
                }

                try {
                  await _sb
                      .from('client_payments')
                      .update(patch)
                      .eq('id', paymentId);
                  Navigator.pop(ctx, true);
                } catch (e) {
                  _toast('Update failed: $e');
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    amountCtrl.dispose();
    noteCtrl.dispose();

    if (ok == true) _toast('Updated');
  }

  Future<void> _openPaymentsDialog(Map<String, dynamic> client) async {
    final clientId = (client['id'] ?? '').toString();
    final clientName = (client['full_name'] ?? 'Client').toString();

    if (clientId.isEmpty) {
      _toast('Client id missing');
      return;
    }

    bool started = false;
    bool loading = true;
    List<Map<String, dynamic>> payments = [];

    Future<void> reload(void Function(void Function()) setStateSB) async {
      setStateSB(() => loading = true);
      try {
        payments = await _fetchClientPayments(clientId);
      } catch (e) {
        _toast('Failed to load payments: $e');
        payments = [];
      } finally {
        setStateSB(() => loading = false);
      }
    }

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setStateSB) {
          if (!started) {
            started = true;
            reload(setStateSB);
          }

          final pending =
              payments
                  .where((p) => (p['status'] ?? '').toString() == 'pending')
                  .toList()
                ..sort((a, b) {
                  final ad = (a['due_date'] ?? '9999-12-31').toString();
                  final bd = (b['due_date'] ?? '9999-12-31').toString();
                  return ad.compareTo(bd); // oldest due first
                });

          final received =
              payments
                  .where((p) => (p['status'] ?? '').toString() == 'received')
                  .toList()
                ..sort((a, b) {
                  final ad = (a['received_date'] ?? '0000-01-01').toString();
                  final bd = (b['received_date'] ?? '0000-01-01').toString();
                  return bd.compareTo(ad); // newest first
                });

          final pendingTotal = pending.fold<double>(
            0,
            (sum, p) => sum + _money(p['amount']),
          );
          final receivedTotal = received.fold<double>(
            0,
            (sum, p) => sum + _money(p['amount']),
          );

          return AlertDialog(
            title: Text('Payments — $clientName'),
            content: SizedBox(
              width: 720,
              height: 560,
              child: loading
                  ? const Center(child: CircularProgressIndicator())
                  : Column(
                      children: [
                        // Top buttons
                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton.icon(
                                icon: const Icon(Icons.schedule),
                                label: const Text('Add pending'),
                                onPressed: () async {
                                  await _openAddPaymentDialog(
                                    clientId: clientId,
                                    status: 'pending',
                                  );
                                  await reload(setStateSB);
                                },
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: ElevatedButton.icon(
                                icon: const Icon(Icons.check_circle_outline),
                                label: const Text('Add received'),
                                onPressed: () async {
                                  await _openAddPaymentDialog(
                                    clientId: clientId,
                                    status: 'received',
                                  );
                                  await reload(setStateSB);
                                },
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 10),

                        // Summary
                        Row(
                          children: [
                            Expanded(
                              child: Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  border: Border.all(
                                    color: Colors.orange.withOpacity(0.4),
                                  ),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  'Pending: Rs ${_fmtMoney(pendingTotal)} (${pending.length})',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  border: Border.all(
                                    color: Colors.green.withOpacity(0.4),
                                  ),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  'Received: Rs ${_fmtMoney(receivedTotal)} (${received.length})',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 12),
                        const Divider(),
                        const SizedBox(height: 6),

                        // Lists
                        Expanded(
                          child: SingleChildScrollView(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Pending',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 6),

                                if (pending.isEmpty)
                                  const Text(
                                    'No pending payments.',
                                    style: TextStyle(color: Colors.black54),
                                  )
                                else
                                  ...pending.map((p) {
                                    final id = (p['id'] ?? '').toString();
                                    final due = (p['due_date'] ?? '')
                                        .toString();
                                    final note = (p['note'] ?? '')
                                        .toString()
                                        .trim();
                                    final amt = _fmtMoney(p['amount']);

                                    bool overdue = false;
                                    final d = _parseDate(due);
                                    if (d != null) {
                                      final today = DateTime.now();
                                      final t0 = DateTime(
                                        today.year,
                                        today.month,
                                        today.day,
                                      );
                                      final d0 = DateTime(
                                        d.year,
                                        d.month,
                                        d.day,
                                      );
                                      overdue = d0.isBefore(t0);
                                    }

                                    return Card(
                                      child: ListTile(
                                        leading: Icon(
                                          Icons.schedule,
                                          color: overdue
                                              ? Colors.redAccent
                                              : Colors.orange,
                                        ),
                                        title: Text('Rs $amt'),
                                        subtitle: Text(
                                          'Due: $due${note.isEmpty ? '' : '\n$note'}',
                                        ),
                                        isThreeLine: note.isNotEmpty,
                                        trailing: Wrap(
                                          spacing: 4,
                                          children: [
                                            IconButton(
                                              tooltip: 'Edit',
                                              icon: const Icon(
                                                Icons.edit,
                                                color: Colors.blue,
                                              ),
                                              onPressed: () async {
                                                await _openEditPaymentDialog(p);
                                                await reload(setStateSB);
                                              },
                                            ),
                                            IconButton(
                                              tooltip: 'Mark received',
                                              icon: const Icon(
                                                Icons.check_circle,
                                                color: Colors.green,
                                              ),
                                              onPressed: () async {
                                                await _openMarkReceivedDialog(
                                                  p,
                                                );
                                                await reload(setStateSB);
                                              },
                                            ),
                                            IconButton(
                                              tooltip: 'Delete',
                                              icon: const Icon(
                                                Icons.delete,
                                                color: Colors.redAccent,
                                              ),
                                              onPressed: () async {
                                                await _deletePayment(id);
                                                await reload(setStateSB);
                                              },
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  }),

                                const SizedBox(height: 14),
                                const Divider(),
                                const SizedBox(height: 6),

                                const Text(
                                  'Received',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 6),

                                if (received.isEmpty)
                                  const Text(
                                    'No received payments yet.',
                                    style: TextStyle(color: Colors.black54),
                                  )
                                else
                                  ...received.map((p) {
                                    final id = (p['id'] ?? '').toString();
                                    final rec = (p['received_date'] ?? '')
                                        .toString();
                                    final note = (p['note'] ?? '')
                                        .toString()
                                        .trim();
                                    final amt = _fmtMoney(p['amount']);

                                    return Card(
                                      child: ListTile(
                                        leading: const Icon(
                                          Icons.check_circle,
                                          color: Colors.green,
                                        ),
                                        title: Text('Rs $amt'),
                                        subtitle: Text(
                                          'Received: $rec${note.isEmpty ? '' : '\n$note'}',
                                        ),
                                        isThreeLine: note.isNotEmpty,
                                        trailing: Wrap(
                                          spacing: 4,
                                          children: [
                                            IconButton(
                                              tooltip: 'Edit',
                                              icon: const Icon(
                                                Icons.edit,
                                                color: Colors.blue,
                                              ),
                                              onPressed: () async {
                                                await _openEditPaymentDialog(p);
                                                await reload(setStateSB);
                                              },
                                            ),
                                            IconButton(
                                              tooltip: 'Delete',
                                              icon: const Icon(
                                                Icons.delete,
                                                color: Colors.redAccent,
                                              ),
                                              onPressed: () async {
                                                await _deletePayment(id);
                                                await reload(setStateSB);
                                              },
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  }),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );
  }
  // ======================================================
  // PAYMENTS — GLOBAL DATE RANGE FILTER (NEW)
  // ======================================================

  Future<List<Map<String, dynamic>>> _fetchPaymentsInRange({
    required DateTime start,
    required DateTime end,
    required String status, // 'pending' | 'received'
  }) async {
    final startStr = _dateOnly(start);
    final endStr = _dateOnly(end);

    final dateCol = (status == 'pending') ? 'due_date' : 'received_date';

    final rows = await _sb
        .from('client_payments')
        .select(
          'id, client_id, status, amount, currency, due_date, received_date, note, created_at',
        )
        .eq('status', status)
        .gte(dateCol, startStr)
        .lte(dateCol, endStr)
        .order(dateCol, ascending: true);

    return List<Map<String, dynamic>>.from(rows as List);
  }

  Future<void> _openPaymentsOverviewDialog() async {
    // Default range = current month
    final now = DateTime.now();
    DateTime start = DateTime(now.year, now.month, 1);
    DateTime end = DateTime(now.year, now.month + 1, 0);

    // 'pending' | 'received' | 'both'
    String mode = 'pending';

    bool loading = true;
    bool started = false;

    List<Map<String, dynamic>> pending = [];
    List<Map<String, dynamic>> received = [];

    Map<String, String> buildClientNameById() {
      final map = <String, String>{};
      for (final c in _clients) {
        final id = (c['id'] ?? '').toString();
        final name = (c['full_name'] ?? '').toString();
        if (id.isNotEmpty) map[id] = name.isEmpty ? id : name;
      }
      return map;
    }

    bool isOverdue(String dueStr) {
      final d = DateTime.tryParse(dueStr);
      if (d == null) return false;
      final t = DateTime.now();
      final today = DateTime(t.year, t.month, t.day);
      final due = DateTime(d.year, d.month, d.day);
      return due.isBefore(today);
    }

    Future<void> reload(void Function(void Function()) setStateSB) async {
      setStateSB(() => loading = true);

      try {
        if (mode == 'pending' || mode == 'both') {
          pending = await _fetchPaymentsInRange(
            start: start,
            end: end,
            status: 'pending',
          );
        } else {
          pending = [];
        }

        if (mode == 'received' || mode == 'both') {
          received = await _fetchPaymentsInRange(
            start: start,
            end: end,
            status: 'received',
          );
        } else {
          received = [];
        }

        // Attach client_name using already-loaded clients list
        final nameById = buildClientNameById();
        for (final p in pending) {
          final cid = (p['client_id'] ?? '').toString();
          p['client_name'] = nameById[cid] ?? cid;
        }
        for (final p in received) {
          final cid = (p['client_id'] ?? '').toString();
          p['client_name'] = nameById[cid] ?? cid;
        }
      } catch (e) {
        _toast('Failed to load payments: $e');
        pending = [];
        received = [];
      } finally {
        setStateSB(() => loading = false);
      }
    }

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setStateSB) {
          if (!started) {
            started = true;
            reload(setStateSB);
          }

          final pendingTotal = pending.fold<double>(
            0,
            (sum, p) => sum + _money(p['amount']),
          );
          final receivedTotal = received.fold<double>(
            0,
            (sum, p) => sum + _money(p['amount']),
          );

          Future<void> pickStart() async {
            final picked = await showDatePicker(
              context: ctx,
              initialDate: start,
              firstDate: DateTime(2020),
              lastDate: DateTime(2100),
            );
            if (picked == null) return;

            setStateSB(() {
              start = picked;
              if (start.isAfter(end)) end = start;
            });

            await reload(setStateSB);
          }

          Future<void> pickEnd() async {
            final picked = await showDatePicker(
              context: ctx,
              initialDate: end,
              firstDate: DateTime(2020),
              lastDate: DateTime(2100),
            );
            if (picked == null) return;

            setStateSB(() {
              end = picked;
              if (end.isBefore(start)) start = end;
            });

            await reload(setStateSB);
          }

          Widget dateBox(String label, String value, VoidCallback onTap) {
            return SizedBox(
              width: 220,
              child: InkWell(
                onTap: onTap,
                child: InputDecorator(
                  decoration: InputDecoration(
                    labelText: label,
                    border: const OutlineInputBorder(),
                    isDense: true,
                    suffixIcon: const Icon(Icons.calendar_today, size: 18),
                  ),
                  child: Text(value),
                ),
              ),
            );
          }

          Widget modeChip(String label, String value, IconData icon) {
            final selected = mode == value;
            return ChoiceChip(
              avatar: Icon(
                icon,
                size: 16,
                color: selected ? Colors.white : Colors.black54,
              ),
              label: Text(label),
              selected: selected,
              onSelected: (_) async {
                setStateSB(() => mode = value);
                await reload(setStateSB);
              },
            );
          }

          Widget paymentTile(Map<String, dynamic> p) {
            final status = (p['status'] ?? '').toString();
            final isPending = status == 'pending';

            final cid = (p['client_id'] ?? '').toString();
            final cname = (p['client_name'] ?? cid).toString();
            final amt = _fmtMoney(p['amount']);

            final due = (p['due_date'] ?? '').toString();
            final rec = (p['received_date'] ?? '').toString();
            final note = (p['note'] ?? '').toString().trim();

            final dateLine = isPending ? 'Due: $due' : 'Received: $rec';
            final overdue = isPending && due.isNotEmpty && isOverdue(due);

            return Card(
              child: ListTile(
                leading: Icon(
                  isPending ? Icons.schedule : Icons.check_circle,
                  color: isPending
                      ? (overdue ? Colors.redAccent : Colors.orange)
                      : Colors.green,
                ),
                title: Text('$cname — Rs $amt'),
                subtitle: Text(note.isEmpty ? dateLine : '$dateLine\n$note'),
                isThreeLine: note.isNotEmpty,
                trailing: Wrap(
                  spacing: 4,
                  children: [
                    IconButton(
                      tooltip: 'Open client payments',
                      icon: const Icon(Icons.open_in_new),
                      onPressed: () async {
                        await _openPaymentsDialog({
                          'id': cid,
                          'full_name': cname,
                        });
                        await reload(setStateSB);
                      },
                    ),
                    IconButton(
                      tooltip: 'Edit',
                      icon: const Icon(Icons.edit, color: Colors.blue),
                      onPressed: () async {
                        await _openEditPaymentDialog(p);
                        await reload(setStateSB);
                      },
                    ),
                    if (isPending)
                      IconButton(
                        tooltip: 'Mark received',
                        icon: const Icon(
                          Icons.check_circle,
                          color: Colors.green,
                        ),
                        onPressed: () async {
                          await _openMarkReceivedDialog(p);
                          await reload(setStateSB);
                        },
                      ),
                    IconButton(
                      tooltip: 'Delete',
                      icon: const Icon(Icons.delete, color: Colors.redAccent),
                      onPressed: () async {
                        await _deletePayment((p['id'] ?? '').toString());
                        await reload(setStateSB);
                      },
                    ),
                  ],
                ),
              ),
            );
          }

          return AlertDialog(
            title: const Text('Payments — Date range filter'),
            content: SizedBox(
              width: 860,
              height: 620,
              child: loading
                  ? const Center(child: CircularProgressIndicator())
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            dateBox('Start', _dateOnly(start), pickStart),
                            dateBox('End', _dateOnly(end), pickEnd),
                            modeChip('Pending', 'pending', Icons.schedule),
                            modeChip(
                              'Received',
                              'received',
                              Icons.check_circle_outline,
                            ),
                            modeChip('Both', 'both', Icons.view_list),
                            IconButton(
                              tooltip: 'Refresh',
                              icon: const Icon(Icons.refresh),
                              onPressed: () => reload(setStateSB),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),

                        Row(
                          children: [
                            Expanded(
                              child: Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  border: Border.all(
                                    color: Colors.orange.withOpacity(0.4),
                                  ),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  'Pending: Rs ${_fmtMoney(pendingTotal)} (${pending.length})',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  border: Border.all(
                                    color: Colors.green.withOpacity(0.4),
                                  ),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  'Received: Rs ${_fmtMoney(receivedTotal)} (${received.length})',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 10),
                        const Divider(),
                        const SizedBox(height: 6),

                        Expanded(
                          child: ListView(
                            children: [
                              if (mode == 'pending' || mode == 'both') ...[
                                const Text(
                                  'Pending',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                if (pending.isEmpty)
                                  const Text(
                                    'No pending payments in this range.',
                                    style: TextStyle(color: Colors.black54),
                                  )
                                else
                                  ...pending.map(paymentTile),
                                const SizedBox(height: 14),
                                const Divider(),
                                const SizedBox(height: 6),
                              ],
                              if (mode == 'received' || mode == 'both') ...[
                                const Text(
                                  'Received',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                if (received.isEmpty)
                                  const Text(
                                    'No received payments in this range.',
                                    style: TextStyle(color: Colors.black54),
                                  )
                                else
                                  ...received.map(paymentTile),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );
  }

  // ======================================================
  // TOAST HELPER
  // ======================================================

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
    );
  }
}

/// ------------------------------------------------------
/// Simple multi-select autocomplete with chips (no packages)
/// ------------------------------------------------------
class MultiSelectAutocomplete extends StatefulWidget {
  final String label;
  final List<String> options;
  final List<String> initial;
  final ValueChanged<List<String>> onChanged;
  final String? hint;

  const MultiSelectAutocomplete({
    Key? key,
    required this.label,
    required this.options,
    required this.initial,
    required this.onChanged,
    this.hint,
  }) : super(key: key);

  @override
  State<MultiSelectAutocomplete> createState() =>
      _MultiSelectAutocompleteState();
}

class _MultiSelectAutocompleteState extends State<MultiSelectAutocomplete> {
  late List<String> _selected;
  final TextEditingController _ctrl = TextEditingController();
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _selected = [...widget.initial];
  }

  Iterable<String> _filter(String q) {
    final lower = q.toLowerCase().trim();
    return widget.options
        .where(
          (o) =>
              !_selected.contains(o) &&
              (lower.isEmpty || o.toLowerCase().contains(lower)),
        )
        .take(20);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: -8,
          children: _selected
              .map(
                (s) => InputChip(
                  label: Text(s),
                  onDeleted: () {
                    setState(() {
                      _selected.remove(s);
                      widget.onChanged(_selected);
                    });
                  },
                ),
              )
              .toList(),
        ),
        const SizedBox(height: 6),
        Autocomplete<String>(
          optionsBuilder: (te) => _filter(te.text),
          displayStringForOption: (o) => o,
          onSelected: (val) {
            setState(() {
              _selected.add(val);
              widget.onChanged(_selected);
              _ctrl.clear();
              _focus.requestFocus();
            });
          },
          fieldViewBuilder:
              (context, textController, focusNode, onFieldSubmitted) {
                return TextField(
                  controller: _ctrl,
                  focusNode: _focus,
                  decoration: InputDecoration(
                    labelText: widget.label,
                    hintText: widget.hint ?? 'Type to search…',
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (_) => setState(() {}),
                );
              },
          optionsViewBuilder: (context, onSelected, options) {
            final opts = options.toList();
            if (opts.isEmpty) return const SizedBox.shrink();

            return Align(
              alignment: Alignment.topLeft,
              child: Material(
                elevation: 4,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxHeight: 240,
                    maxWidth: 480,
                  ),
                  child: ListView.builder(
                    padding: EdgeInsets.zero,
                    itemCount: opts.length,
                    itemBuilder: (_, i) {
                      final o = opts[i];
                      return ListTile(
                        title: Text(o),
                        onTap: () => onSelected(o),
                      );
                    },
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}
