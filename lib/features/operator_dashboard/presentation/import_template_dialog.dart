import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../../app/providers/studio_providers.dart';
import '../../../core/design_system/app_colors.dart';
import '../../../core/design_system/app_spacing.dart';
import '../../../domain/events/event_models.dart';
import '../../../domain/templates/template_catalog.dart';
import '../../../domain/templates/template_geometry.dart';
import '../../../domain/templates/template_models.dart';
import '../../../domain/templates/template_package_service.dart';

enum _DesignLayerMode { frameOverlay, background }

/// Imports either a custom PNG/JPG/WebP template design (with slot preset
/// pairing) or a full `.json` template package into the active event.
class ImportTemplateDialog extends ConsumerStatefulWidget {
  const ImportTemplateDialog({required this.event, super.key});

  final StudioEvent event;

  @override
  ConsumerState<ImportTemplateDialog> createState() =>
      _ImportTemplateDialogState();
}

class _ImportTemplateDialogState extends ConsumerState<ImportTemplateDialog> {
  final _uuid = const Uuid();
  final _nameController = TextEditingController();
  final _packageService = const TemplatePackageService();

  int _modeIndex = 0; // 0 = Design Image, 1 = Template Package (.json)
  _DesignLayerMode _layerMode = _DesignLayerMode.frameOverlay;
  Uint8List? _designBytes;
  String? _designFileName;
  String _designExt = 'png';
  int _canvasWidth = 1200;
  int _canvasHeight = 1800;
  PrintFormat _detectedFormat = PrintFormat.standard4x6;
  String? _selectedPresetId;
  bool _saving = false;
  String? _error;

  String? _packageJson;
  String? _packageFileName;
  String? _packageSummary;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  List<TemplateDefinition> _matchingPresets() {
    final isLandscape = _canvasWidth > _canvasHeight;
    final all = TemplateCatalog.allPresets();
    final exact = all.where(
      (preset) =>
          preset.printFormat == _detectedFormat &&
          preset.isLandscape == isLandscape,
    );
    return exact.isNotEmpty ? exact.toList() : all;
  }

  Future<void> _pickDesignImage() async {
    setState(() => _error = null);
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        allowMultiple: false,
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final picked = result.files.single;
      Uint8List? bytes = picked.bytes;
      if ((bytes == null || bytes.isEmpty) && picked.path != null) {
        bytes = await File(picked.path!).readAsBytes();
      }
      if (bytes == null || bytes.isEmpty) {
        throw const FormatException('Could not read the selected image file.');
      }
      if (bytes.length > TemplatePackageService.maxAssetBytes) {
        throw const FormatException('Design image must be smaller than 20 MB.');
      }
      final decoded = img.decodeImage(bytes);
      if (decoded == null) {
        throw const FormatException('Unsupported image. Choose PNG, JPG, or WebP.');
      }
      if (decoded.width > 12000 || decoded.height > 12000) {
        throw const FormatException('Image dimensions exceed 12,000 px limit.');
      }

      final longEdge =
          decoded.width > decoded.height ? decoded.width : decoded.height;
      final shortEdge =
          decoded.width > decoded.height ? decoded.height : decoded.width;
      final ratio = longEdge / shortEdge;
      final format =
          ratio >= 2.2 ? PrintFormat.strip2x6 : PrintFormat.standard4x6;
      final isLandscape = decoded.width > decoded.height;
      final canvasW =
          format == PrintFormat.strip2x6
              ? (isLandscape ? 1800 : 600)
              : (isLandscape ? 1800 : 1200);
      final canvasH =
          format == PrintFormat.strip2x6
              ? (isLandscape ? 600 : 1800)
              : (isLandscape ? 1200 : 1800);

      final ext = (picked.extension ?? p.extension(picked.name)).replaceAll('.', '').toLowerCase();
      final safeExt =
          const ['png', 'jpg', 'jpeg', 'webp'].contains(ext) ? ext : 'png';

      if (_nameController.text.trim().isEmpty) {
        _nameController.text = p.basenameWithoutExtension(picked.name);
      }

      setState(() {
        _designBytes = Uint8List.fromList(bytes!);
        _designFileName = picked.name;
        _designExt = safeExt;
        _detectedFormat = format;
        _canvasWidth = canvasW;
        _canvasHeight = canvasH;
        // Prefer PNG alpha frame overlay automatically when image is PNG.
        _layerMode = safeExt == 'png'
            ? _DesignLayerMode.frameOverlay
            : _DesignLayerMode.background;
        final presets = _matchingPresets();
        _selectedPresetId = presets.isNotEmpty ? presets.first.id : null;
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _pickPackageFile() async {
    setState(() => _error = null);
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['json'],
        allowMultiple: false,
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final picked = result.files.single;
      Uint8List? bytes = picked.bytes;
      if ((bytes == null || bytes.isEmpty) && picked.path != null) {
        bytes = await File(picked.path!).readAsBytes();
      }
      if (bytes == null || bytes.isEmpty) {
        throw const FormatException('Could not read the selected JSON package.');
      }
      final jsonText = utf8.decode(bytes);
      final map = jsonDecode(jsonText) as Map<String, dynamic>;
      final w = (map['canvasWidthPx'] as num?)?.round() ?? 0;
      final h = (map['canvasHeightPx'] as num?)?.round() ?? 0;
      final slots = (map['photoSlots'] as List?)?.length ?? 0;
      final overlays = (map['overlays'] as List?)?.length ?? 0;
      if (_nameController.text.trim().isEmpty && map['name'] is String) {
        _nameController.text = (map['name'] as String).trim();
      }
      setState(() {
        _packageJson = jsonText;
        _packageFileName = picked.name;
        _packageSummary =
            '$w × $h px • $slots photo slot(s) • $overlays overlay layer(s)';
      });
    } catch (error) {
      if (mounted) setState(() => _error = 'Invalid template package: $error');
    }
  }

  Future<void> _importAndActivate() async {
    if (_saving) return;
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a name for this template.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final storage = ref.read(mediaStorageServiceProvider);
      final repo = ref.read(templateRepositoryProvider);
      late final TemplateDefinition created;

      if (_modeIndex == 0) {
        final bytes = _designBytes;
        if (bytes == null) {
          throw StateError('Select a design image first.');
        }
        final presets = _matchingPresets();
        final basePreset = presets.firstWhere(
          (item) => item.id == _selectedPresetId,
          orElse: () => presets.first,
        );
        final stored = await storage.writeEventTemplateAssetAtomically(
          eventId: widget.event.id,
          fileName: 'design_${_uuid.v4()}.$_designExt',
          bytes: bytes,
        );
        created = TemplateDefinition(
          id: 'custom-${_uuid.v4()}',
          name: name,
          printFormat: _detectedFormat,
          canvasWidthPx: _canvasWidth,
          canvasHeightPx: _canvasHeight,
          dpi: 300,
          photoSlots: basePreset.photoSlots,
          backgroundAssetPath: _layerMode == _DesignLayerMode.background
              ? stored.relativePath
              : null,
          overlayLayers: _layerMode == _DesignLayerMode.frameOverlay
              ? [
                  TemplateOverlayLayer(
                    assetId: _uuid.v4(),
                    relativePath: stored.relativePath,
                    role: OverlayAssetRole.frame,
                    xPx: 0,
                    yPx: 0,
                    widthPx: _canvasWidth,
                    heightPx: _canvasHeight,
                    zIndex: 100,
                  ),
                ]
              : const [],
          eventId: widget.event.id,
          isBuiltin: false,
        );
        TemplateGeometry.validate(created);
      } else {
        final jsonText = _packageJson;
        if (jsonText == null) {
          throw StateError('Select a template package (.json) file first.');
        }
        created = await _packageService.importPackageJson(
          storage: storage,
          eventId: widget.event.id,
          jsonText: jsonText,
          nameOverride: name,
        );
      }

      await repo.saveForEvent(widget.event.id, created);
      await repo.setActive(widget.event.id, created.id);
      if (mounted) Navigator.of(context).pop(created);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = error.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final presets = _matchingPresets();
    final selectedPreset = presets.isEmpty
        ? null
        : presets.firstWhere(
            (p) => p.id == _selectedPresetId,
            orElse: () => presets.first,
          );

    return AlertDialog(
      title: const Text('Import Template Format & Design'),
      content: SizedBox(
        width: 520,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 620),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(
                      value: 0,
                      icon: Icon(Icons.image_outlined),
                      label: Text('Design Image'),
                    ),
                    ButtonSegment(
                      value: 1,
                      icon: Icon(Icons.data_object_outlined),
                      label: Text('Template Package'),
                    ),
                  ],
                  selected: {_modeIndex},
                  onSelectionChanged: _saving
                      ? null
                      : (selection) => setState(() {
                            _modeIndex = selection.first;
                            _error = null;
                          }),
                ),
                const SizedBox(height: AppSpacing.md),
                TextField(
                  controller: _nameController,
                  maxLength: 60,
                  decoration: const InputDecoration(
                    labelText: 'Template name',
                    hintText: 'e.g. Royal Wedding Frame',
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                if (_modeIndex == 0) ...[
                  OutlinedButton.icon(
                    onPressed: _saving ? null : _pickDesignImage,
                    icon: const Icon(Icons.upload_file),
                    label: Text(
                      _designFileName == null
                          ? 'Choose PNG, JPG, or WebP Design'
                          : 'Selected: $_designFileName',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (_designBytes != null) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      'Detected format: ${_canvasWidth > _canvasHeight ? 'Landscape' : 'Portrait'} '
                      '${_detectedFormat.label} ($_canvasWidth × $_canvasHeight px @ 300 DPI)',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    DropdownButtonFormField<_DesignLayerMode>(
                      initialValue: _layerMode,
                      decoration: const InputDecoration(labelText: 'Layer placement'),
                      items: const [
                        DropdownMenuItem(
                          value: _DesignLayerMode.frameOverlay,
                          child: Text('Foreground Frame Overlay (above photos, PNG alpha)'),
                        ),
                        DropdownMenuItem(
                          value: _DesignLayerMode.background,
                          child: Text('Background Design (behind photos)'),
                        ),
                      ],
                      onChanged: _saving
                          ? null
                          : (value) {
                              if (value != null) setState(() => _layerMode = value);
                            },
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    DropdownButtonFormField<String>(
                      initialValue: selectedPreset?.id,
                      decoration: const InputDecoration(
                        labelText: 'Photo slot layout',
                      ),
                      items: [
                        for (final preset in presets)
                          DropdownMenuItem(
                            value: preset.id,
                            child: Text(
                              '${preset.name} (${preset.photoSlots.length} shots)',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: _saving
                          ? null
                          : (value) => setState(() => _selectedPresetId = value),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    if (selectedPreset != null)
                      Center(
                        child: Container(
                          width: 220,
                          height: 220 / (_canvasWidth / _canvasHeight),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            border: Border.all(color: AppColors.hairlineBorder),
                          ),
                          clipBehavior: Clip.hardEdge,
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              final sx = constraints.maxWidth / _canvasWidth;
                              final sy = constraints.maxHeight / _canvasHeight;
                              return Stack(
                                fit: StackFit.expand,
                                children: [
                                  if (_layerMode == _DesignLayerMode.background)
                                    Image.memory(_designBytes!, fit: BoxFit.fill),
                                  for (final slot in selectedPreset.photoSlots)
                                    Positioned(
                                      left: slot.xPx * sx,
                                      top: slot.yPx * sy,
                                      width: slot.widthPx * sx,
                                      height: slot.heightPx * sy,
                                      child: Container(
                                        color: const Color(0xAA232421),
                                        alignment: Alignment.center,
                                        child: Text(
                                          '${slot.slotIndex + 1}',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ),
                                  if (_layerMode == _DesignLayerMode.frameOverlay)
                                    Image.memory(_designBytes!, fit: BoxFit.fill),
                                ],
                              );
                            },
                          ),
                        ),
                      ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'Tip: After importing, use "Manage Template Overlays" to fine-tune placement or add logos/stickers.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ] else ...[
                  OutlinedButton.icon(
                    onPressed: _saving ? null : _pickPackageFile,
                    icon: const Icon(Icons.file_open_outlined),
                    label: Text(
                      _packageFileName == null
                          ? 'Choose Exported Template Package (.json)'
                          : 'Selected: $_packageFileName',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (_packageSummary != null) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Container(
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      decoration: BoxDecoration(
                        color: AppColors.warmGreySurface,
                        borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                      ),
                      child: Text(
                        'Package ready: $_packageSummary',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Import a complete template bundle containing canvas size, DPI, photo slots, background, and overlay assets.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    _error!,
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          onPressed: _saving ? null : _importAndActivate,
          icon: _saving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.download_done_outlined),
          label: Text(_saving ? 'Importing…' : 'Import & Activate'),
        ),
      ],
    );
  }
}
