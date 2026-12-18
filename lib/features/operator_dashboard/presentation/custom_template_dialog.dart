import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../app/providers/studio_providers.dart';
import '../../../core/design_system/app_spacing.dart';
import '../../../domain/events/event_models.dart';
import '../../../domain/templates/template_geometry.dart';
import '../../../domain/templates/template_models.dart';

enum _LayoutStyle { balanced, vertical, horizontal, hero }

class CustomTemplateDialog extends ConsumerStatefulWidget {
  const CustomTemplateDialog({required this.event, super.key});
  final StudioEvent event;

  @override
  ConsumerState<CustomTemplateDialog> createState() => _CustomTemplateDialogState();
}

class _CustomTemplateDialogState extends ConsumerState<CustomTemplateDialog> {
  final _nameController = TextEditingController();
  _LayoutStyle _style = _LayoutStyle.balanced;
  late List<PhotoSlotSpec> _slots;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _slots = _buildSlots();
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  List<PhotoSlotSpec> _buildSlots() {
    final format = widget.event.settings.printFormat;
    final count = widget.event.settings.photosPerSession;
    final width = format.widthPx;
    final height = format.heightPx;
    final margin = format == PrintFormat.standard4x6 ? 54 : 30;
    final gap = format == PrintFormat.standard4x6 ? 24 : 18;
    final usableW = width - margin * 2;
    final usableH = height - margin * 2;
    final slots = <PhotoSlotSpec>[];

    void add(int index, int x, int y, int w, int h) {
      slots.add(PhotoSlotSpec(slotIndex: index, xPx: x, yPx: y,
        widthPx: w, heightPx: h, fitMode: PhotoSlotFitMode.cover));
    }

    switch (_style) {
      case _LayoutStyle.balanced:
        final columns = format == PrintFormat.standard4x6 && count > 1 ? 2 : 1;
        final rows = (count + columns - 1) ~/ columns;
        final cellW = (usableW - gap * (columns - 1)) ~/ columns;
        final cellH = (usableH - gap * (rows - 1)) ~/ rows;
        for (var i = 0; i < count; i++) {
          add(i, margin + (i % columns) * (cellW + gap),
            margin + (i ~/ columns) * (cellH + gap), cellW, cellH);
        }
      case _LayoutStyle.vertical:
        final cellH = (usableH - gap * (count - 1)) ~/ count;
        for (var i = 0; i < count; i++) {
          add(i, margin, margin + i * (cellH + gap), usableW, cellH);
        }
      case _LayoutStyle.horizontal:
        final cellW = (usableW - gap * (count - 1)) ~/ count;
        for (var i = 0; i < count; i++) {
          add(i, margin + i * (cellW + gap), margin, cellW, usableH);
        }
      case _LayoutStyle.hero:
        if (count == 1) {
          add(0, margin, margin, usableW, usableH);
        } else {
          final heroW = (usableW * 0.62).round() - gap ~/ 2;
          final sideW = usableW - heroW - gap;
          final sideCount = count - 1;
          final cellH = (usableH - gap * (sideCount - 1)) ~/ sideCount;
          add(0, margin, margin, heroW, usableH);
          for (var i = 1; i < count; i++) {
            add(i, margin + heroW + gap,
              margin + (i - 1) * (cellH + gap), sideW, cellH);
          }
        }
    }

    return slots;
  }

  void _updateSlot(int index, PhotoSlotSpec slot) {
    setState(() => _slots[index] = slot);
  }

  TemplateDefinition _buildTemplate() {
    final format = widget.event.settings.printFormat;
    final template = TemplateDefinition(
      id: 'custom-${const Uuid().v4()}',
      name: _nameController.text.trim(),
      printFormat: format,
      canvasWidthPx: format.widthPx,
      canvasHeightPx: format.heightPx,
      dpi: 300,
      photoSlots: _slots,
      eventId: widget.event.id,
      isBuiltin: false,
    );
    TemplateGeometry.validate(template);
    return template;
  }

  Widget _slotPreview() {
    final format = widget.event.settings.printFormat;
    final aspect = format.widthPx / format.heightPx;
    return Center(
      child: Container(
        width: 260,
        height: 260 / aspect,
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        ),
        clipBehavior: Clip.hardEdge,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final sx = constraints.maxWidth / format.widthPx;
            final sy = constraints.maxHeight / format.heightPx;
            return Stack(children: [
              for (final slot in _slots)
                Positioned(
                  left: slot.xPx * sx,
                  top: slot.yPx * sy,
                  width: slot.widthPx * sx,
                  height: slot.heightPx * sy,
                  child: Container(
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primaryContainer,
                      border: Border.all(color: Theme.of(context).colorScheme.primary, width: 1.5),
                    ),
                    alignment: Alignment.center,
                    child: Text('PHOTO ${slot.slotIndex + 1}',
                      style: Theme.of(context).textTheme.labelSmall),
                  ),
                ),
            ]);
          },
        ),
      ),
    );
  }

  Widget _slotControls(int index) {
    final slot = _slots[index];
    final format = widget.event.settings.printFormat;
    Widget slider(String label, int value, int min, int max, ValueChanged<int> changed) {
      final safeMax = max > min ? max : min + 1;
      return Row(children: [
        SizedBox(width: 64, child: Text(label, style: Theme.of(context).textTheme.bodySmall)),
        Expanded(child: Slider(
          value: value.clamp(min, safeMax).toDouble(),
          min: min.toDouble(),
          max: safeMax.toDouble(),
          onChanged: _saving ? null : (next) => changed(next.round()),
        )),
        SizedBox(width: 48, child: Text('$value px', textAlign: TextAlign.end,
          style: Theme.of(context).textTheme.labelSmall)),
      ]);
    }

    return ExpansionTile(
      title: Text('Photo slot ${index + 1}'),
      subtitle: Text('${slot.widthPx} × ${slot.heightPx} px • X ${slot.xPx}, Y ${slot.yPx}'),
      childrenPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
      children: [
        slider('X', slot.xPx, 0, format.widthPx - slot.widthPx, (value) =>
          _updateSlot(index, PhotoSlotSpec(slotIndex: slot.slotIndex, xPx: value, yPx: slot.yPx,
            widthPx: slot.widthPx, heightPx: slot.heightPx, rotationDegrees: slot.rotationDegrees,
            fitMode: slot.fitMode))),
        slider('Y', slot.yPx, 0, format.heightPx - slot.heightPx, (value) =>
          _updateSlot(index, PhotoSlotSpec(slotIndex: slot.slotIndex, xPx: slot.xPx, yPx: value,
            widthPx: slot.widthPx, heightPx: slot.heightPx, rotationDegrees: slot.rotationDegrees,
            fitMode: slot.fitMode))),
        slider('Width', slot.widthPx, 1, format.widthPx, (value) {
          final width = value.clamp(1, format.widthPx);
          final x = slot.xPx.clamp(0, format.widthPx - width);
          _updateSlot(index, PhotoSlotSpec(slotIndex: slot.slotIndex, xPx: x, yPx: slot.yPx,
            widthPx: width, heightPx: slot.heightPx, rotationDegrees: slot.rotationDegrees,
            fitMode: slot.fitMode));
        }),
        slider('Height', slot.heightPx, 1, format.heightPx, (value) {
          final height = value.clamp(1, format.heightPx);
          final y = slot.yPx.clamp(0, format.heightPx - height);
          _updateSlot(index, PhotoSlotSpec(slotIndex: slot.slotIndex, xPx: slot.xPx, yPx: y,
            widthPx: slot.widthPx, heightPx: height, rotationDegrees: slot.rotationDegrees,
            fitMode: slot.fitMode));
        }),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: _saving ? null : () => _updateSlot(index, PhotoSlotSpec(
              slotIndex: slot.slotIndex, xPx: slot.xPx, yPx: slot.yPx,
              widthPx: slot.widthPx, heightPx: slot.heightPx,
              rotationDegrees: slot.rotationDegrees,
              fitMode: slot.fitMode == PhotoSlotFitMode.cover
                ? PhotoSlotFitMode.contain : PhotoSlotFitMode.cover,
            )),
            child: Text('Image fit: ${slot.fitMode.name} (change)'),
          ),
        ),
      ],
    );
  }

  Future<void> _create() async {
    if (_nameController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a name for this template.')));
      return;
    }
    setState(() => _saving = true);
    try {
      final template = _buildTemplate();
      final repository = ref.read(templateRepositoryProvider);
      await repository.saveForEvent(widget.event.id, template);
      await repository.setActive(widget.event.id, template.id);
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not create template: $error')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.event.settings.photosPerSession;
    final format = widget.event.settings.printFormat;
    return AlertDialog(
      title: const Text('Create Custom Template'),
      content: SizedBox(
        width: 440,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 680),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(controller: _nameController, autofocus: true, maxLength: 40,
              decoration: const InputDecoration(labelText: 'Template name',
                hintText: 'e.g. Wedding Signature Layout')),
            const SizedBox(height: AppSpacing.sm),
            Text('Layout style', style: Theme.of(context).textTheme.labelLarge),
            RadioGroup<_LayoutStyle>(
              groupValue: _style,
              onChanged: (value) {
                if (!_saving && value != null) {
                  setState(() {
                    _style = value;
                    _slots = _buildSlots();
                  });
                }
              },
              child: Column(
                children: _LayoutStyle.values.map((style) {
                  final title = switch (style) {
                _LayoutStyle.balanced => 'Balanced grid',
                _LayoutStyle.vertical => 'Vertical stack',
                _LayoutStyle.horizontal => 'Horizontal row',
                _LayoutStyle.hero => 'Hero + supporting photos',
              };
              final subtitle = switch (style) {
                _LayoutStyle.balanced => 'Evenly sized photo slots',
                _LayoutStyle.vertical => 'One photo below another',
                _LayoutStyle.horizontal => 'Photos arranged side by side',
                _LayoutStyle.hero => 'One large photo with smaller supporting frames',
              };
                  return RadioListTile<_LayoutStyle>(
                    value: style,
                    enabled: !_saving,
                    title: Text(title), subtitle: Text(subtitle),
                    dense: true, contentPadding: EdgeInsets.zero);
                }).toList(),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Text('Layout preview', style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: AppSpacing.xs),
            _slotPreview(),
            const SizedBox(height: AppSpacing.sm),
            Text('Fine-tune photo slots', style: Theme.of(context).textTheme.labelLarge),
            ..._slots.asMap().entries.map((entry) => _slotControls(entry.key)),
            const SizedBox(height: AppSpacing.sm),
            Text('${format.label} • $count photo slots • 300 DPI • ${format.widthPx} × ${format.heightPx} px',
              style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ),
      ),
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel')),
        FilledButton(onPressed: _saving ? null : _create,
          child: _saving ? const SizedBox(width: 18, height: 18,
            child: CircularProgressIndicator(strokeWidth: 2))
            : const Text('Create & Activate')),
      ],
    );
  }
}
