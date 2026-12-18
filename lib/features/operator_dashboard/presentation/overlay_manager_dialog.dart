import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../app/providers/studio_providers.dart';
import '../../../core/design_system/app_spacing.dart';
import '../../../domain/events/event_models.dart';
import '../../../domain/templates/template_geometry.dart';
import '../../../domain/templates/template_models.dart';

class OverlayManagerDialog extends ConsumerStatefulWidget {
  const OverlayManagerDialog({
    required this.event,
    required this.template,
    super.key,
  });

  final StudioEvent event;
  final TemplateDefinition template;

  @override
  ConsumerState<OverlayManagerDialog> createState() => _OverlayManagerDialogState();
}

class _OverlayManagerDialogState extends ConsumerState<OverlayManagerDialog> {
  final _uuid = const Uuid();
  late List<TemplateOverlayLayer> _layers;
  final Map<String, File> _previewFiles = {};
  File? _backgroundFile;
  OverlayAssetRole _role = OverlayAssetRole.frame;
  bool _busy = false;
  String? _selectedAssetId;
  bool _lockAspectRatio = true;

  @override
  void initState() {
    super.initState();
    _layers = [...widget.template.overlayLayers];
    _loadPreviewFiles();
  }

  Future<void> _loadPreviewFiles() async {
    final storage = ref.read(mediaStorageServiceProvider);
    final bgPath = widget.template.backgroundAssetPath;
    if (bgPath != null && bgPath.isNotEmpty) {
      try {
        final file = await storage.resolveScopedFile(
          eventId: widget.event.id,
          relativePath: bgPath,
        );
        if (await file.exists() && mounted) {
          setState(() => _backgroundFile = file);
        }
      } catch (_) {}
    }
    for (final layer in _layers) {
      try {
        final file = await storage.resolveScopedFile(
          eventId: widget.event.id,
          relativePath: layer.relativePath,
        );
        if (await file.exists() && mounted) {
          setState(() => _previewFiles[layer.assetId] = file);
        }
      } catch (_) {
        // Keep the layer visible in the list even if its preview is unavailable.
      }
    }
  }

  Future<void> _importAsset() async {
    if (_busy) return;
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        allowMultiple: false,
        withData: true,
      );
      if (result == null || result.files.isEmpty || !mounted) return;
      final picked = result.files.single;
      final bytes = picked.bytes;
      if (bytes == null || bytes.isEmpty) {
        throw StateError('The selected image could not be read.');
      }
      if (bytes.length > 20 * 1024 * 1024) {
        throw StateError('Choose an image smaller than 20 MB.');
      }
      final decoded = img.decodeImage(bytes);
      if (decoded == null) {
        throw StateError('This image format is not supported. Choose PNG, JPG or WebP.');
      }
      if (decoded.width > 12000 || decoded.height > 12000) {
        throw StateError('Image dimensions are too large (maximum 12,000 px).');
      }
      setState(() => _busy = true);
      final extension = picked.extension?.toLowerCase() ?? 'png';
      final safeExtension = ['png', 'jpg', 'jpeg', 'webp'].contains(extension)
          ? extension
          : 'png';
      final filename = 'overlay_${_uuid.v4()}.$safeExtension';
      final stored = await ref.read(mediaStorageServiceProvider)
          .writeEventTemplateAssetAtomically(
        eventId: widget.event.id,
        fileName: filename,
        bytes: Uint8List.fromList(bytes),
      );
      final canvasW = widget.template.canvasWidthPx;
      final canvasH = widget.template.canvasHeightPx;
      final scale = (canvasW / decoded.width)
          .clamp(0.01, canvasH / decoded.height)
          .clamp(0.01, 1.0);
      final width = (decoded.width * scale).round().clamp(1, canvasW).toInt();
      final height = (decoded.height * scale).round().clamp(1, canvasH).toInt();
      final layer = TemplateOverlayLayer(
        assetId: _uuid.v4(),
        relativePath: stored.relativePath,
        role: _role,
        xPx: 0,
        yPx: 0,
        widthPx: width,
        heightPx: height,
        zIndex: _layers.length,
      );
      final file = await ref.read(mediaStorageServiceProvider).resolveScopedFile(
        eventId: widget.event.id,
        relativePath: stored.relativePath,
      );
      if (!mounted) return;
      setState(() {
        _layers.add(layer);
        _selectedAssetId = layer.assetId;
        _previewFiles[layer.assetId] = file;
        _busy = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not import overlay: $error')),
        );
      }
    }
  }

  void _updateLayer(int index, TemplateOverlayLayer updated) {
    setState(() {
      _layers[index] = updated;
      _selectedAssetId = updated.assetId;
    });
  }

  TemplateOverlayLayer _copyLayer(
    TemplateOverlayLayer layer, {
    int? xPx,
    int? yPx,
    int? widthPx,
    int? heightPx,
    double? opacity,
    double? rotationDegrees,
    int? zIndex,
  }) => TemplateOverlayLayer(
    assetId: layer.assetId,
    relativePath: layer.relativePath,
    role: layer.role,
    xPx: xPx ?? layer.xPx,
    yPx: yPx ?? layer.yPx,
    widthPx: widthPx ?? layer.widthPx,
    heightPx: heightPx ?? layer.heightPx,
    opacity: opacity ?? layer.opacity,
    rotationDegrees: rotationDegrees ?? layer.rotationDegrees,
    zIndex: zIndex ?? layer.zIndex,
  );

  void _moveLayerBy(int index, double dx, double dy, double scaleX, double scaleY) {
    final layer = _layers[index];
    _updateLayer(index, _copyLayer(
      layer,
      xPx: (layer.xPx + dx / scaleX).round().clamp(0, widget.template.canvasWidthPx - layer.widthPx),
      yPx: (layer.yPx + dy / scaleY).round().clamp(0, widget.template.canvasHeightPx - layer.heightPx),
    ));
  }

  void _resizeLayerBy(int index, double dx, double dy, double scaleX, double scaleY) {
    final layer = _layers[index];
    const minDimension = 16;
    final aspect = layer.widthPx / layer.heightPx;
    var width = (layer.widthPx + dx / scaleX).round()
        .clamp(minDimension, widget.template.canvasWidthPx - layer.xPx);
    var height = (layer.heightPx + dy / scaleY).round()
        .clamp(minDimension, widget.template.canvasHeightPx - layer.yPx);
    if (_lockAspectRatio) {
      width = (height * aspect).round()
          .clamp(minDimension, widget.template.canvasWidthPx - layer.xPx);
      height = (width / aspect).round()
          .clamp(minDimension, widget.template.canvasHeightPx - layer.yPx);
    }
    _updateLayer(index, _copyLayer(layer, widthPx: width, heightPx: height));
  }

  void _changeLayerOrder(int index, int direction) {
    final target = index + direction;
    if (target < 0 || target >= _layers.length) return;
    final layer = _layers[index];
    final other = _layers[target];
    setState(() {
      _layers[index] = _copyLayer(layer, zIndex: other.zIndex);
      _layers[target] = _copyLayer(other, zIndex: layer.zIndex);
      _layers.sort((a, b) => a.zIndex.compareTo(b.zIndex));
      _selectedAssetId = layer.assetId;
    });
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      final template = TemplateDefinition(
        id: widget.template.id,
        name: widget.template.name,
        printFormat: widget.template.printFormat,
        canvasWidthPx: widget.template.canvasWidthPx,
        canvasHeightPx: widget.template.canvasHeightPx,
        dpi: widget.template.dpi,
        photoSlots: widget.template.photoSlots,
        eventId: widget.event.id,
        backgroundAssetPath: widget.template.backgroundAssetPath,
        overlayAssetPath: widget.template.overlayAssetPath,
        overlayLayers: _layers,
        isBuiltin: widget.template.isBuiltin,
      );
      TemplateGeometry.validate(template);
      await ref.read(templateRepositoryProvider).saveForEvent(widget.event.id, template);
      final activeId = await ref.read(templateRepositoryProvider).activeTemplateId(widget.event.id);
      if (activeId == widget.template.id) {
        await ref.read(templateRepositoryProvider).setActive(widget.event.id, widget.template.id);
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not save overlay setup: $error')),
        );
      }
    }
  }

  Widget _canvasPreview() {
    const maxWidth = 320.0;
    const maxHeight = 420.0;
    final aspect = widget.template.canvasWidthPx / widget.template.canvasHeightPx;
    final width = (maxHeight * aspect).clamp(1.0, maxWidth).toDouble();
    final height = width / aspect;
    return Center(
      child: Container(
        width: width,
        height: height,
        clipBehavior: Clip.hardEdge,
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final scaleX = constraints.maxWidth / widget.template.canvasWidthPx;
            final scaleY = constraints.maxHeight / widget.template.canvasHeightPx;
            return Stack(
              clipBehavior: Clip.hardEdge,
              children: [
                if (_backgroundFile != null)
                  Positioned.fill(
                    child: Image.file(_backgroundFile!, fit: BoxFit.fill),
                  ),
                for (final slot in widget.template.photoSlots)
                  Positioned(
                    left: slot.xPx * scaleX,
                    top: slot.yPx * scaleY,
                    width: slot.widthPx * scaleX,
                    height: slot.heightPx * scaleY,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0xFFE9E7E1),
                        border: Border.all(color: const Color(0xFFB8B4AA)),
                      ),
                      child: const Center(
                        child: Icon(Icons.photo_outlined, color: Color(0xFF8D897F)),
                      ),
                    ),
                  ),
                for (final layer in [..._layers]..sort((a, b) => a.zIndex.compareTo(b.zIndex)))
                  if (_previewFiles[layer.assetId] != null)
                    Positioned(
                      left: layer.xPx * scaleX,
                      top: layer.yPx * scaleY,
                      width: layer.widthPx * scaleX,
                      height: layer.heightPx * scaleY,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(() => _selectedAssetId = layer.assetId),
                        onPanUpdate: _busy ? null : (details) {
                          final index = _layers.indexWhere((item) => item.assetId == layer.assetId);
                          if (index >= 0) {
                            _moveLayerBy(index, details.delta.dx, details.delta.dy, scaleX, scaleY);
                          }
                        },
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Positioned.fill(
                              child: Transform.rotate(
                                angle: layer.rotationDegrees * 3.141592653589793 / 180,
                                child: Opacity(
                                  opacity: layer.opacity,
                                  child: Image.file(_previewFiles[layer.assetId]!, fit: BoxFit.fill),
                                ),
                              ),
                            ),
                            if (_selectedAssetId == layer.assetId) ...[
                              Positioned.fill(
                                child: IgnorePointer(
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      border: Border.all(color: Theme.of(context).colorScheme.primary, width: 2),
                                    ),
                                  ),
                                ),
                              ),
                              Positioned(
                                right: -5,
                                bottom: -5,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onPanUpdate: _busy ? null : (details) {
                                    final index = _layers.indexWhere((item) => item.assetId == layer.assetId);
                                    if (index >= 0) {
                                      _resizeLayerBy(index, details.delta.dx, details.delta.dy, scaleX, scaleY);
                                    }
                                  },
                                  child: Container(
                                    width: 14,
                                    height: 14,
                                    decoration: BoxDecoration(
                                      color: Theme.of(context).colorScheme.primary,
                                      border: Border.all(color: Colors.white, width: 1.5),
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _layerEditor(int index) {
    final layer = _layers[index];
    final canvasW = widget.template.canvasWidthPx;
    final canvasH = widget.template.canvasHeightPx;
    final aspectRatio = layer.widthPx / layer.heightPx;
    final selected = _selectedAssetId == layer.assetId;
    return ExpansionTile(
      leading: Icon(selected ? Icons.layers : Icons.layers_outlined),
      title: Text(layer.relativePath.split('/').last),
      subtitle: Text(
        '${layer.role.name} • ${layer.widthPx} × ${layer.heightPx} px • Z ${layer.zIndex}',
      ),
      trailing: IconButton(
        tooltip: 'Remove layer',
        onPressed: _busy
            ? null
            : () => setState(() {
                  _layers.removeAt(index);
                  _previewFiles.remove(layer.assetId);
                  if (_selectedAssetId == layer.assetId) {
                    _selectedAssetId = _layers.isEmpty ? null : _layers.last.assetId;
                  }
                }),
        icon: const Icon(Icons.delete_outline),
      ),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: Wrap(
            spacing: AppSpacing.xs,
            children: [
              OutlinedButton.icon(
                onPressed: index == 0 ? null : () => _changeLayerOrder(index, -1),
                icon: const Icon(Icons.arrow_downward),
                label: const Text('Send backward'),
              ),
              OutlinedButton.icon(
                onPressed: index == _layers.length - 1 ? null : () => _changeLayerOrder(index, 1),
                icon: const Icon(Icons.arrow_upward),
                label: const Text('Bring forward'),
              ),
              TextButton(
                onPressed: () => setState(() => _selectedAssetId = layer.assetId),
                child: const Text('Select on canvas'),
              ),
            ],
          ),
        ),
        _sliderRow(
          label: 'Horizontal position',
          value: layer.xPx.toDouble(),
          max: (canvasW - layer.widthPx).toDouble().clamp(0, canvasW).toDouble(),
          suffix: 'px',
          onChanged: (value) => _updateLayer(
            index,
            TemplateOverlayLayer(
              assetId: layer.assetId, relativePath: layer.relativePath, role: layer.role,
              xPx: value.round(), yPx: layer.yPx, widthPx: layer.widthPx,
              heightPx: layer.heightPx, opacity: layer.opacity,
              rotationDegrees: layer.rotationDegrees, zIndex: layer.zIndex,
            ),
          ),
        ),
        _sliderRow(
          label: 'Vertical position',
          value: layer.yPx.toDouble(),
          max: (canvasH - layer.heightPx).toDouble().clamp(0, canvasH).toDouble(),
          suffix: 'px',
          onChanged: (value) => _updateLayer(
            index,
            TemplateOverlayLayer(
              assetId: layer.assetId, relativePath: layer.relativePath, role: layer.role,
              xPx: layer.xPx, yPx: value.round(), widthPx: layer.widthPx,
              heightPx: layer.heightPx, opacity: layer.opacity,
              rotationDegrees: layer.rotationDegrees, zIndex: layer.zIndex,
            ),
          ),
        ),
        _sliderRow(
          label: 'Width',
          value: layer.widthPx.toDouble(),
          min: 1,
          max: canvasW.toDouble(),
          suffix: 'px',
          onChanged: (value) {
            final newWidth = value.round().clamp(1, canvasW - layer.xPx);
            final newHeight = _lockAspectRatio
                ? (newWidth / aspectRatio).round().clamp(1, canvasH - layer.yPx)
                : layer.heightPx;
            _updateLayer(index, _copyLayer(layer, widthPx: newWidth, heightPx: newHeight));
          },
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Lock aspect ratio'),
            value: _lockAspectRatio,
            onChanged: (value) => setState(() => _lockAspectRatio = value),
          ),
        ),
        if (!_lockAspectRatio)
          _sliderRow(
            label: 'Height',
            value: layer.heightPx.toDouble(),
            min: 1,
            max: (canvasH - layer.yPx).toDouble(),
            suffix: 'px',
            onChanged: (value) => _updateLayer(
              index,
              _copyLayer(layer, heightPx: value.round().clamp(1, canvasH - layer.yPx)),
            ),
          ),
        _sliderRow(
          label: 'Opacity',
          value: layer.opacity,
          max: 1,
          suffix: '%',
          displayValue: '${(layer.opacity * 100).round()}%',
          onChanged: (value) => _updateLayer(index, TemplateOverlayLayer(
            assetId: layer.assetId, relativePath: layer.relativePath, role: layer.role,
            xPx: layer.xPx, yPx: layer.yPx, widthPx: layer.widthPx,
            heightPx: layer.heightPx, opacity: value,
            rotationDegrees: layer.rotationDegrees, zIndex: layer.zIndex,
          )),
        ),
        _sliderRow(
          label: 'Rotation',
          value: layer.rotationDegrees,
          min: -180,
          max: 180,
          suffix: '°',
          onChanged: (value) => _updateLayer(index, TemplateOverlayLayer(
            assetId: layer.assetId, relativePath: layer.relativePath, role: layer.role,
            xPx: layer.xPx, yPx: layer.yPx, widthPx: layer.widthPx,
            heightPx: layer.heightPx, opacity: layer.opacity,
            rotationDegrees: value, zIndex: layer.zIndex,
          )),
        ),
      ],
    );
  }

  Widget _sliderRow({
    required String label,
    required double value,
    required double max,
    required String suffix,
    required ValueChanged<double> onChanged,
    double min = 0,
    String? displayValue,
  }) {
    final safeValue = value.clamp(min, max).toDouble();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.xs),
      child: Row(
        children: [
          SizedBox(width: 112, child: Text(label, style: Theme.of(context).textTheme.bodySmall)),
          Expanded(
            child: Slider(
              value: safeValue,
              min: min,
              max: max <= min ? min + 1 : max,
              onChanged: _busy ? null : onChanged,
            ),
          ),
          SizedBox(
            width: 52,
            child: Text(
              displayValue ?? '${safeValue.round()}$suffix',
              textAlign: TextAlign.end,
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Template Overlay Editor'),
      content: SizedBox(
        width: 560,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 680),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${widget.template.name} • ${widget.event.name}'),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Drag a layer to move it. Select it to resize from the corner handle, or use precise controls below. All assets remain isolated to this event.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: AppSpacing.md),
              _canvasPreview(),
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<OverlayAssetRole>(
                      initialValue: _role,
                      decoration: const InputDecoration(labelText: 'New asset role'),
                      items: OverlayAssetRole.values.map((role) => DropdownMenuItem(
                        value: role,
                        child: Text(role.name[0].toUpperCase() + role.name.substring(1)),
                      )).toList(),
                      onChanged: _busy ? null : (value) {
                        if (value != null) setState(() => _role = value);
                      },
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  FilledButton.icon(
                    onPressed: _busy ? null : _importAsset,
                    icon: const Icon(Icons.add_photo_alternate_outlined),
                    label: const Text('Import'),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Expanded(
                child: _layers.isEmpty
                    ? const Center(child: Text('No overlay assets added yet.'))
                    : ListView.builder(
                        itemCount: _layers.length,
                        itemBuilder: (context, index) => _layerEditor(index),
                      ),
              ),
              if (_busy) const LinearProgressIndicator(),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: const Text('Save overlays'),
        ),
      ],
    );
  }
}
