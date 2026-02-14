import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:video_player/video_player.dart';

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

  // Lookup tables
  List<Map<String, dynamic>> _actions = [];
  List<Map<String, dynamic>> _equipment = [];

  // ======================================================
  // STEP VIDEO CLIPS (Storage + recipe_step_media)
  // ======================================================
  static const String _clipsBucket = 'recipe-step-clips';

  // step_id -> list of media rows
  final Map<String, List<Map<String, dynamic>>> _mediaByStepId = {};

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    await _loadLookups();
    await _loadSteps();
  }

  // ======================================================
  // LOAD LOOKUPS
  // ======================================================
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
      // Don't block page if lookups fail
    }
  }

  // ======================================================
  // LOAD STEPS
  // ======================================================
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

      // Load clip metadata for these steps (for clip count / indicators)
      final stepIds = _steps
          .map((s) => (s['id'] ?? '').toString())
          .where((id) => id.isNotEmpty)
          .toList();

      await _loadMediaForStepIds(stepIds);
    } catch (e) {
      _error = 'Failed to load steps: $e';
    } finally {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  // ======================================================
  // STEP MEDIA (VIDEO CLIPS)
  // ======================================================
  Future<void> _loadMediaForStepIds(List<String> stepIds) async {
    _mediaByStepId.clear();
    if (stepIds.isEmpty) return;

    try {
      final rows = await _sb
          .from('recipe_step_media')
          .select(
            'id, step_id, file_path, clip_order, caption, duration_seconds, created_at',
          )
          .in_('step_id', stepIds);

      final list = List<Map<String, dynamic>>.from(rows as List);

      for (final r in list) {
        final sid = (r['step_id'] ?? '').toString();
        if (sid.isEmpty) continue;
        _mediaByStepId.putIfAbsent(sid, () => []).add(r);
      }

      // Sort Clip 1 then Clip 2
      for (final sid in _mediaByStepId.keys) {
        _mediaByStepId[sid]!.sort(
          (a, b) => _asInt(a['clip_order']).compareTo(_asInt(b['clip_order'])),
        );
      }
    } catch (e) {
      debugPrint('Failed to load step media: $e');
      _mediaByStepId.clear();
    }
  }

  Future<List<Map<String, dynamic>>> _fetchStepMedia(String stepId) async {
    try {
      final rows = await _sb
          .from('recipe_step_media')
          .select(
            'id, step_id, file_path, clip_order, caption, duration_seconds, created_at',
          )
          .eq('step_id', stepId)
          .order('clip_order', ascending: true);

      return List<Map<String, dynamic>>.from(rows as List);
    } catch (e) {
      debugPrint('Failed to load media for step $stepId: $e');
      return [];
    }
  }

  String _publicClipUrl(String filePath) {
    // Assumes bucket is PUBLIC. If bucket is private, you must use signed URLs instead.
    return _sb.storage.from(_clipsBucket).getPublicUrl(filePath);
    // If your SDK returns an object instead of String, tell me the exact red error and I’ll adjust.
  }

  Future<void> _uploadClipForStep({
    required String stepId,
    required int clipOrder, // 1 or 2
  }) async {
    final pick = await FilePicker.platform.pickFiles(
      type: FileType.video,
      withData: true, // IMPORTANT for web
    );

    if (pick == null) return;
    final file = pick.files.single;

    final Uint8List? bytes = file.bytes;
    if (bytes == null) {
      _toast('Could not read file bytes. Try again.');
      return;
    }

    // Optional safety: keep clips small
    const maxBytes = 20 * 1024 * 1024; // 20 MB
    if (bytes.length > maxBytes) {
      _toast(
        'Clip too large (${(bytes.length / (1024 * 1024)).toStringAsFixed(1)} MB). '
        'Please keep it under 20 MB.',
      );
      return;
    }

    // Find existing clip file path (so we can delete old file after replace)
    String? oldPath;
    try {
      final existing = await _sb
          .from('recipe_step_media')
          .select('file_path')
          .eq('step_id', stepId)
          .eq('clip_order', clipOrder)
          .maybeSingle();

      if (existing != null) {
        final p = (existing['file_path'] ?? '').toString().trim();
        if (p.isNotEmpty) oldPath = p;
      }
    } catch (_) {
      // ignore
    }

    final ext = (file.extension ?? 'mp4').toLowerCase();
    final safeExt = ext.isEmpty ? 'mp4' : ext;

    final newPath =
        '${widget.dishId}/$stepId/clip_${clipOrder}_${DateTime.now().millisecondsSinceEpoch}.$safeExt';

    final contentType = _videoContentTypeFromExt(safeExt);

    try {
      // Upload to Storage (ONLY ONCE ✅)
      await _sb.storage
          .from(_clipsBucket)
          .uploadBinary(
            newPath,
            bytes,
            fileOptions: FileOptions(contentType: contentType, upsert: false),
          );

      // Save reference in DB (one clip per order)
      await _sb.from('recipe_step_media').upsert({
        'step_id': stepId,
        'clip_order': clipOrder,
        'file_path': newPath,
      }, onConflict: 'step_id,clip_order');

      // Remove old storage file if replaced
      if (oldPath != null && oldPath!.isNotEmpty && oldPath != newPath) {
        try {
          await _sb.storage.from(_clipsBucket).remove([oldPath!]);
        } catch (e) {
          debugPrint('Failed to remove old clip: $e');
        }
      }

      _toast('Clip $clipOrder uploaded');
    } catch (e) {
      _toast('Upload failed: $e');
    }
  }

  Future<void> _deleteClipForStep({
    required String stepId,
    required int clipOrder,
  }) async {
    final row = await _sb
        .from('recipe_step_media')
        .select('id, file_path')
        .eq('step_id', stepId)
        .eq('clip_order', clipOrder)
        .maybeSingle();

    if (row == null) return;

    final path = (row['file_path'] ?? '').toString().trim();

    // Remove storage file
    if (path.isNotEmpty) {
      try {
        await _sb.storage.from(_clipsBucket).remove([path]);
      } catch (e) {
        debugPrint('Failed to delete clip file: $e');
      }
    }

    // Delete DB row
    await _sb
        .from('recipe_step_media')
        .delete()
        .eq('step_id', stepId)
        .eq('clip_order', clipOrder);
  }

  Future<void> _deleteAllClipsForStep(String stepId) async {
    try {
      final rows = await _sb
          .from('recipe_step_media')
          .select('file_path')
          .eq('step_id', stepId);

      final paths = List<Map<String, dynamic>>.from(rows as List)
          .map((r) => (r['file_path'] ?? '').toString().trim())
          .where((p) => p.isNotEmpty)
          .toList();

      if (paths.isNotEmpty) {
        try {
          await _sb.storage.from(_clipsBucket).remove(paths);
        } catch (e) {
          debugPrint('Failed to remove clip files: $e');
        }
      }

      await _sb.from('recipe_step_media').delete().eq('step_id', stepId);
    } catch (e) {
      debugPrint('Failed to delete all clips for step: $e');
    }
  }

  Future<void> _openClipPlayer({
    required String title,
    required String url,
  }) async {
    await showDialog(
      context: context,
      builder: (_) => _VideoClipDialog(title: title, url: url),
    );
  }

  String _videoContentTypeFromExt(String ext) {
    final e = ext.trim().toLowerCase();
    switch (e) {
      case 'mp4':
        return 'video/mp4';
      case 'mov':
        return 'video/quicktime';
      case 'webm':
        return 'video/webm';
      case 'm4v':
        return 'video/x-m4v';
      case 'avi':
        return 'video/x-msvideo';
      case 'mkv':
        return 'video/x-matroska';
      default:
        return 'video/mp4'; // good default for most cases
    }
  }

  // ======================================================
  // HELPERS
  // ======================================================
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

  // ======================================================
  // CRUD: ADD / EDIT / DELETE
  // ======================================================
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

    final stepId = (step['id'] ?? '').toString();
    if (stepId.isEmpty) return;

    try {
      // Delete clips first (storage cleanup)
      await _deleteAllClipsForStep(stepId);

      // Delete step
      await _sb.from('recipe_steps').delete().eq('id', stepId);

      // Remove locally + re-save order
      _steps.removeWhere((s) => (s['id'] ?? '').toString() == stepId);
      _mediaByStepId.remove(stepId);

      await _persistCurrentOrder();
      await _loadSteps();

      _toast('Step deleted');
    } catch (e) {
      _toast('Failed to delete step: $e');
    }
  }

  // ======================================================
  // REORDER PERSIST
  // ======================================================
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

  // ======================================================
  // STEP DIALOG (with clips UI)
  // ======================================================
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

    final String? stepId = existing?['id']?.toString();
    List<Map<String, dynamic>> stepMedia = [];

    if (stepId != null && stepId.trim().isNotEmpty) {
      stepMedia = await _fetchStepMedia(stepId);
    }

    bool mediaBusy = false;

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setStateSB) {
          List<Widget> clipWidgets;

          if (existing == null) {
            clipWidgets = const [
              SizedBox(height: 12),
              Divider(),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Step video clips (optional)',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              SizedBox(height: 6),
              Text(
                'Save the step first, then edit it to upload clips.',
                style: TextStyle(fontSize: 12, color: Colors.black54),
              ),
            ];
          } else if (stepId == null || stepId.trim().isEmpty) {
            clipWidgets = const [
              SizedBox(height: 12),
              Divider(),
              Text(
                'Clips unavailable: step id not found.',
                style: TextStyle(fontSize: 12, color: Colors.red),
              ),
            ];
          } else {
            Map<int, Map<String, dynamic>> clipsByOrder() {
              final map = <int, Map<String, dynamic>>{};
              for (final r in stepMedia) {
                final o = _asInt(r['clip_order']);
                if (o > 0) map[o] = r;
              }
              return map;
            }

            Widget clipRow(int order) {
              final m = clipsByOrder()[order];
              final hasClip = m != null;
              final path = hasClip ? (m!['file_path'] ?? '').toString() : '';
              final fileLabel = hasClip
                  ? path.split('/').last
                  : 'No clip uploaded';

              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.black12),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Clip $order',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            fileLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.black54,
                            ),
                          ),
                        ],
                      ),
                    ),

                    TextButton.icon(
                      icon: const Icon(Icons.file_upload, size: 18),
                      label: Text(hasClip ? 'Replace' : 'Upload'),
                      onPressed: mediaBusy
                          ? null
                          : () async {
                              setStateSB(() => mediaBusy = true);
                              try {
                                await _uploadClipForStep(
                                  stepId: stepId!,
                                  clipOrder: order,
                                );

                                stepMedia = await _fetchStepMedia(stepId!);
                                _mediaByStepId[stepId!] = stepMedia;

                                if (mounted) setState(() {});
                                _toast('Clip $order saved');
                                setStateSB(() {});
                              } catch (e) {
                                _toast('Upload failed: $e');
                              } finally {
                                setStateSB(() => mediaBusy = false);
                              }
                            },
                    ),

                    if (hasClip)
                      IconButton(
                        tooltip: 'Play',
                        icon: const Icon(Icons.play_circle_fill),
                        onPressed: () async {
                          final url = _publicClipUrl(path);
                          await _openClipPlayer(
                            title: 'Step clip $order',
                            url: url,
                          );
                        },
                      ),

                    if (hasClip)
                      IconButton(
                        tooltip: 'Delete clip',
                        icon: const Icon(
                          Icons.delete_outline,
                          color: Colors.red,
                        ),
                        onPressed: mediaBusy
                            ? null
                            : () async {
                                setStateSB(() => mediaBusy = true);
                                try {
                                  await _deleteClipForStep(
                                    stepId: stepId!,
                                    clipOrder: order,
                                  );

                                  stepMedia = await _fetchStepMedia(stepId!);
                                  _mediaByStepId[stepId!] = stepMedia;

                                  if (mounted) setState(() {});
                                  _toast('Clip $order deleted');
                                  setStateSB(() {});
                                } catch (e) {
                                  _toast('Delete failed: $e');
                                } finally {
                                  setStateSB(() => mediaBusy = false);
                                }
                              },
                      ),
                  ],
                ),
              );
            }

            clipWidgets = [
              const SizedBox(height: 12),
              const Divider(),
              const Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Step video clips (optional)',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Uploads save immediately (even if you press Cancel).',
                style: TextStyle(fontSize: 12, color: Colors.black54),
              ),
              const SizedBox(height: 10),
              if (mediaBusy) const LinearProgressIndicator(),
              const SizedBox(height: 8),
              clipRow(1),
              clipRow(2),
            ];
          }

          return AlertDialog(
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

                    // Action dropdown + add button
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
                                setStateSB(() {
                                  selectedActionId = (created['id'] ?? '')
                                      .toString();
                                });
                              }
                            } catch (e) {
                              _toast('Failed to add action: $e');
                            }
                          },
                        ),
                      ],
                    ),

                    const SizedBox(height: 12),

                    // Equipment dropdown + add button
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
                                setStateSB(() {
                                  selectedEquipmentId = (created['id'] ?? '')
                                      .toString();
                                });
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

                    ...clipWidgets,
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

                  final actionName = (actionRow?['name'] ?? '')
                      .toString()
                      .trim();
                  final equipName = (equipRow?['name'] ?? '').toString().trim();

                  Navigator.pop(ctx, {
                    'instruction': instruction,
                    'action_id': selectedActionId,
                    'equipment_id': selectedEquipmentId,
                    'action': actionName.isEmpty ? null : actionName,
                    'equipment': equipName.isEmpty ? null : equipName,
                    'duration_minutes': duration,
                    'temperature_c': temp,
                  });
                },
                child: const Text('Save'),
              ),
            ],
          );
        },
      ),
    );

    instructionCtrl.dispose();
    durationCtrl.dispose();
    tempCtrl.dispose();

    return result;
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

  // ======================================================
  // UI
  // ======================================================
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

                              final sid = (step['id'] ?? '').toString();
                              final clips = (_mediaByStepId[sid]?.length ?? 0);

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
                                      if (clips > 0)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            top: 4,
                                          ),
                                          child: Text(
                                            '🎥 $clips clip${clips == 1 ? '' : 's'}',
                                            style: const TextStyle(
                                              fontSize: 12,
                                              color: Colors.deepPurple,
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

// ======================================================
// Video player dialog (plays a public clip URL)
// ======================================================
class _VideoClipDialog extends StatefulWidget {
  final String title;
  final String url;

  const _VideoClipDialog({Key? key, required this.title, required this.url})
    : super(key: key);

  @override
  State<_VideoClipDialog> createState() => _VideoClipDialogState();
}

class _VideoClipDialogState extends State<_VideoClipDialog> {
  VideoPlayerController? _controller;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final c = VideoPlayerController.network(widget.url);
      await c.initialize();
      c.setLooping(true);
      await c.play();

      if (!mounted) return;
      setState(() {
        _controller = c;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 520,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? Text('Failed to load video:\n$_error')
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AspectRatio(
                    aspectRatio: _controller!.value.aspectRatio == 0
                        ? (16 / 9)
                        : _controller!.value.aspectRatio,
                    child: VideoPlayer(_controller!),
                  ),
                  const SizedBox(height: 10),
                  VideoProgressIndicator(_controller!, allowScrubbing: true),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        tooltip: _controller!.value.isPlaying
                            ? 'Pause'
                            : 'Play',
                        icon: Icon(
                          _controller!.value.isPlaying
                              ? Icons.pause
                              : Icons.play_arrow,
                        ),
                        onPressed: () {
                          setState(() {
                            if (_controller!.value.isPlaying) {
                              _controller!.pause();
                            } else {
                              _controller!.play();
                            }
                          });
                        },
                      ),
                    ],
                  ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
