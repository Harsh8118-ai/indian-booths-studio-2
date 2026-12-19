import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:drift/drift.dart' show Variable;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../../app/providers/studio_providers.dart';
import '../../../core/storage/media_storage_service.dart';
import '../../../domain/processing/image_processor.dart';
import '../../../domain/templates/template_models.dart';
import '../../../domain/templates/template_overlay_assets.dart';

class PhotoEditorDialog extends ConsumerStatefulWidget {
  const PhotoEditorDialog({
    required this.eventId,
    required this.sessionId,
    required this.originalPath,
    super.key,
  });

  final String eventId;
  final String sessionId;
  final String originalPath;

  @override
  ConsumerState<PhotoEditorDialog> createState() => _PhotoEditorDialogState();
}

class _PhotoEditorDialogState extends ConsumerState<PhotoEditorDialog> {
  double _brightness = 0;
  double _contrast = 1;
  double _saturation = 1;
  double _warmth = 0;
  double _softening = 0;
  String _filter = 'none';
  bool _showOriginal = false;
  bool _saving = false;
  String? _error;

  EditRecipe get _recipe => EditRecipe(
    brightness: _brightness,
    contrast: _contrast,
    saturation: _saturation,
    warmth: _warmth,
    skinSmoothing: _softening,
    filterId: _filter,
  );

  Future<void> _save() async {
    if (_saving) return;
    setState(() { _saving = true; _error = null; });
    String? tempPath;
    try {
      final storage = ref.read(mediaStorageServiceProvider);
      final outputName = storage.generateUniqueFilename(
        prefix: 'edited_photo',
        extension: 'jpg',
      );
      final workspace = await storage.resolveEventWorkspacePath(widget.eventId);
      final relativeOriginal = p.relative(widget.originalPath, from: workspace);
      final sessionDir = p.dirname(relativeOriginal);
      final editedRelative = p.join(sessionDir, 'Edited', outputName);
      // Resolve the target through the event-scoped storage service before writing.
      await storage.resolveScopedFile(eventId: widget.eventId, relativePath: editedRelative);
      tempPath = p.join(Directory.systemTemp.path, 'ibs_edit_${const Uuid().v4()}.jpg');
      final output = await ref.read(imageProcessorProvider).applyRecipe(
        originalFilePath: widget.originalPath,
        outputFilePath: tempPath,
        recipe: _recipe,
      );
      final bytes = await File(output).readAsBytes();
      final stored = await storage.writeSessionMediaAtomically(
        eventId: widget.eventId,
        sessionId: widget.sessionId,
        folder: SessionMediaFolder.edited,
        fileName: outputName,
        bytes: bytes,
      );
      final db = ref.read(studioDatabaseProvider);
      await db.customStatement(
        'UPDATE captures SET edited_path = ?, edit_recipe_json = ?, updated_at = ? '
        'WHERE event_id = ? AND session_id = ? AND original_path = ? AND is_selected = 1',
        [
          stored.relativePath,
          _encodeRecipe(_recipe),
          DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000,
          widget.eventId,
          widget.sessionId,
          relativeOriginal,
        ],
      );

      // Rebuild the session composition from selected edited copies (falling
      // back to originals for captures that have not been edited).
      final sessionRows = await db.customSelect(
        'SELECT template_id FROM sessions WHERE id = ? AND event_id = ? LIMIT 1',
        variables: [
          Variable.withString(widget.sessionId),
          Variable.withString(widget.eventId),
        ],
      ).get();
      final templateId = sessionRows.isEmpty
          ? null
          : sessionRows.first.readNullable<String>('template_id');
      if (templateId != null) {
        final templates = await ref.read(templateRepositoryProvider).listForEvent(widget.eventId);
        TemplateDefinition? template;
        for (final candidate in templates) {
          if (candidate.id == templateId) template = candidate;
        }
        final captureRows = await db.customSelect(
          'SELECT original_path, edited_path FROM captures '
          'WHERE session_id = ? AND event_id = ? AND is_selected = 1 '
          'ORDER BY sequence_index ASC',
          variables: [
            Variable.withString(widget.sessionId),
            Variable.withString(widget.eventId),
          ],
        ).get();
        if (template != null && captureRows.length == template.photoSlots.length) {
          final previousTemp = File(tempPath);
          if (await previousTemp.exists()) await previousTemp.delete();
          tempPath = null;
          final photoPaths = <String>[];
          for (final row in captureRows) {
            final relative = row.readNullable<String>('edited_path') ??
                row.read<String>('original_path');
            final file = await storage.resolveScopedFile(
              eventId: widget.eventId,
              relativePath: relative,
            );
            photoPaths.add(file.path);
          }
          tempPath = p.join(
            Directory.systemTemp.path,
            'ibs_recompose_${const Uuid().v4()}.jpg',
          );
          final backgroundPath = await resolveTemplateBackgroundPath(
            storage: storage,
            eventId: widget.eventId,
            template: template,
          );
          final overlayPaths = await resolveTemplateOverlayPaths(
            storage: storage,
            eventId: widget.eventId,
            template: template,
          );
          final composition = await ref.read(templateCompositionServiceProvider).compose(
            template: template,
            photoPaths: photoPaths,
            outputPath: tempPath,
            backgroundPath: backgroundPath,
            overlayAssetPaths: overlayPaths,
          );
          final compositionBytes = await File(composition.outputPath).readAsBytes();
          final revised = await storage.writeSessionMediaAtomically(
            eventId: widget.eventId,
            sessionId: widget.sessionId,
            folder: SessionMediaFolder.finalOutput,
            fileName: storage.generateUniqueFilename(prefix: 'composition_edited', extension: 'jpg'),
            bytes: compositionBytes,
          );
          await db.customStatement(
            'UPDATE sessions SET final_composition_path = ?, updated_at = ? WHERE id = ? AND event_id = ?',
            [
              revised.relativePath,
              DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000,
              widget.sessionId,
              widget.eventId,
            ],
          );
        }
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (tempPath != null) {
        final temp = File(tempPath);
        if (await temp.exists()) await temp.delete();
      }
      if (mounted) setState(() => _saving = false);
    }
  }

  String _encodeRecipe(EditRecipe recipe) => jsonEncode(recipe.toJson());

  List<double> _previewColorMatrix() {
    // Base identity 4x5 matrix
    var r = 1.0, g = 1.0, b = 1.0;
    var sat = _saturation.clamp(0.0, 2.5);
    var con = _contrast.clamp(0.1, 2.5);
    var bri = _brightness.clamp(-1.0, 1.0) * 128.0;

    switch (_filter) {
      case 'vivid':
        sat *= 1.25;
        con *= 1.08;
      case 'warm':
        sat *= 1.08;
        bri += 8;
        r *= 1.08;
        b *= 0.92;
      case 'cool':
        sat *= 1.05;
        bri -= 4;
        r *= 0.92;
        b *= 1.08;
      case 'mono':
        sat = 0.0;
      case 'sepia':
        r *= 1.15;
        g *= 0.96;
        b *= 0.72;
        sat *= 0.35;
    }

    final warmth = _warmth.clamp(-1.0, 1.0) * 24.0;
    final invSat = 1.0 - sat;
    const lumR = 0.2126;
    const lumG = 0.7152;
    const lumB = 0.0722;
    final cOff = 128.0 * (1.0 - con) + bri;

    return <double>[
      (lumR * invSat + sat) * con * r, lumG * invSat * con * r, lumB * invSat * con * r, 0, cOff + warmth,
      lumR * invSat * con * g, (lumG * invSat + sat) * con * g, lumB * invSat * con * g, 0, cOff,
      lumR * invSat * con * b, lumG * invSat * con * b, (lumB * invSat + sat) * con * b, 0, cOff - warmth,
      0, 0, 0, 1, 0,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final preview = widget.originalPath;
    return AlertDialog(
      title: Row(
        children: [
          const Expanded(child: Text('Photo Editor')),
          TextButton.icon(
            onPressed: _saving ? null : () => setState(() => _showOriginal = !_showOriginal),
            icon: Icon(_showOriginal ? Icons.visibility : Icons.compare),
            label: Text(_showOriginal ? 'Show Edited' : 'Before / After'),
          ),
        ],
      ),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Stack(
                  alignment: Alignment.topRight,
                  children: [
                    ColorFiltered(
                      colorFilter: _showOriginal
                          ? const ColorFilter.mode(Colors.transparent, BlendMode.dst)
                          : ColorFilter.matrix(_previewColorMatrix()),
                      child: Image.file(
                        File(preview),
                        height: 260,
                        width: double.infinity,
                        fit: BoxFit.contain,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          _showOriginal ? 'ORIGINAL' : 'LIVE PREVIEW',
                          style: const TextStyle(color: Colors.white, fontSize: 10, letterSpacing: 1),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _filter,
                decoration: const InputDecoration(labelText: 'Preset'),
                items: const [
                  DropdownMenuItem(value: 'none', child: Text('Original')),
                  DropdownMenuItem(value: 'vivid', child: Text('Vivid')),
                  DropdownMenuItem(value: 'warm', child: Text('Warm')),
                  DropdownMenuItem(value: 'cool', child: Text('Cool')),
                  DropdownMenuItem(value: 'mono', child: Text('Monochrome')),
                  DropdownMenuItem(value: 'sepia', child: Text('Sepia')),
                ],
                onChanged: _saving ? null : (value) => setState(() => _filter = value ?? 'none'),
              ),
              _slider('Brightness', _brightness, -1, 1, (v) => setState(() => _brightness = v)),
              _slider('Contrast', _contrast, .1, 2.5, (v) => setState(() => _contrast = v)),
              _slider('Saturation', _saturation, 0, 2.5, (v) => setState(() => _saturation = v)),
              _slider('Warmth', _warmth, -1, 1, (v) => setState(() => _warmth = v)),
              _slider('Softening', _softening, 0, 1, (v) => setState(() => _softening = v)),
              if (_error != null) Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _saving ? null : () => setState(() {
          _brightness = 0; _contrast = 1; _saturation = 1; _warmth = 0; _softening = 0; _filter = 'none';
        }), child: const Text('Reset')),
        TextButton(onPressed: _saving ? null : () => Navigator.of(context).pop(false), child: const Text('Cancel')),
        FilledButton.icon(onPressed: _saving ? null : _save, icon: _saving
          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
          : const Icon(Icons.save_outlined), label: Text(_saving ? 'Saving…' : 'Save Edited Copy')),
      ],
    );
  }

  Widget _slider(String label, double value, double min, double max, ValueChanged<double> onChanged) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text(label),
          Text(value.toStringAsFixed(2)),
        ]),
        Slider(value: value.clamp(min, max), min: min, max: max, onChanged: _saving ? null : onChanged),
      ],
    );
  }
}
