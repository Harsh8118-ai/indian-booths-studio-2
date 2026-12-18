import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:drift/drift.dart' show Variable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers/studio_providers.dart';
import '../../events/application/event_controller.dart';

class SlideshowScreen extends ConsumerStatefulWidget {
  const SlideshowScreen({super.key});

  @override
  ConsumerState<SlideshowScreen> createState() => _SlideshowScreenState();
}

class _SlideshowScreenState extends ConsumerState<SlideshowScreen> {
  Timer? _timer;
  Timer? _refreshTimer;
  int _index = 0;
  bool _paused = false;
  String? _currentPath;
  int? _timerIntervalSeconds;
  int? _timerImageCount;

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _refreshTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!mounted) return;
      final event = ref.read(eventControllerProvider).activeEvent;
      if (event != null) {
        ref.invalidate(_approvedSlideshowImagesProvider(event.id));
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _refreshTimer?.cancel();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  void _startTimer(int intervalSeconds, int imageCount) {
    final interval = intervalSeconds.clamp(2, 60).toInt();
    if (_paused || imageCount < 2) {
      _timer?.cancel();
      _timer = null;
      _timerIntervalSeconds = null;
      _timerImageCount = null;
      return;
    }
    if (_timer != null &&
        _timerIntervalSeconds == interval &&
        _timerImageCount == imageCount) {
      return;
    }
    _timer?.cancel();
    _timerIntervalSeconds = interval;
    _timerImageCount = imageCount;
    _timer = Timer.periodic(Duration(seconds: interval), (_) {
      if (mounted) {
        setState(() => _index = (_index + 1) % imageCount);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final event = ref.watch(eventControllerProvider).activeEvent;
    if (event == null) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: Center(child: Text('No active event', style: TextStyle(color: Colors.white))),
      );
    }
    final settings = event.settings;
    final images = ref.watch(_approvedSlideshowImagesProvider(event.id));
    return Scaffold(
      backgroundColor: Colors.black,
      body: images.when(
        loading: () => const Center(child: CircularProgressIndicator(color: Colors.white)),
        error: (error, stack) => Center(
          child: Text('Unable to load slideshow: $error', style: const TextStyle(color: Colors.white)),
        ),
        data: (files) {
          if (files.isEmpty) {
            _timer?.cancel();
            return _SlideshowWaiting(eventName: event.name);
          }
          final previousPath = _currentPath;
          if (previousPath != null) {
            final refreshedIndex = files.indexWhere((file) => file.path == previousPath);
            if (refreshedIndex >= 0) {
              _index = refreshedIndex;
            } else if (_index >= files.length) {
              _index = 0;
            }
          } else if (_index >= files.length) {
            _index = 0;
          }
          _currentPath = files[_index].path;
          _startTimer(settings.slideshowIntervalSeconds, files.length);
          final file = files[_index];
          return Stack(
            fit: StackFit.expand,
            children: [
              Center(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 700),
                  child: Image.file(
                    file,
                    key: ValueKey(file.path),
                    fit: BoxFit.contain,
                    width: double.infinity,
                    height: double.infinity,
                    errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined, color: Colors.white54, size: 72),
                  ),
                ),
              ),
              Positioned(
                left: 28,
                right: 28,
                bottom: 22,
                child: SafeArea(
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          event.name,
                          style: const TextStyle(color: Colors.white70, fontSize: 14, letterSpacing: 1.1),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text('${_index + 1} / ${files.length}', style: const TextStyle(color: Colors.white70)),
                      const SizedBox(width: 14),
                      IconButton(
                        tooltip: _paused ? 'Resume slideshow' : 'Pause slideshow',
                        onPressed: () => setState(() {
                          _paused = !_paused;
                          _startTimer(settings.slideshowIntervalSeconds, files.length);
                        }),
                        icon: Icon(_paused ? Icons.play_arrow : Icons.pause, color: Colors.white),
                      ),
                      IconButton(
                        tooltip: 'Previous photo',
                        onPressed: () => setState(() => _index = (_index - 1 + files.length) % files.length),
                        icon: const Icon(Icons.skip_previous, color: Colors.white),
                      ),
                      IconButton(
                        tooltip: 'Next photo',
                        onPressed: () => setState(() => _index = (_index + 1) % files.length),
                        icon: const Icon(Icons.skip_next, color: Colors.white),
                      ),
                      IconButton(
                        tooltip: 'Exit slideshow',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close, color: Colors.white),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SlideshowWaiting extends StatelessWidget {
  const _SlideshowWaiting({required this.eventName});
  final String eventName;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.photo_library_outlined, color: Colors.white54, size: 72),
          const SizedBox(height: 20),
          Text(eventName, style: const TextStyle(color: Colors.white, fontSize: 24)),
          const SizedBox(height: 8),
          const Text('Waiting for operator-approved photos', style: TextStyle(color: Colors.white70)),
          const SizedBox(height: 12),
          TextButton.icon(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close),
            label: const Text('Exit slideshow'),
          ),
        ],
      ),
    );
  }
}

final _approvedSlideshowImagesProvider =
    FutureProvider.family<List<File>, String>((ref, eventId) async {
  final database = ref.watch(studioDatabaseProvider);
  final storage = ref.watch(mediaStorageServiceProvider);
  final rows = await database.customSelect(
    'SELECT final_composition_path FROM sessions '
    'WHERE event_id = ? AND approved_for_slideshow = 1 '
    'AND final_composition_path IS NOT NULL ORDER BY completed_at DESC, started_at DESC',
    variables: [Variable.withString(eventId)],
  ).get();
  final files = <File>[];
  for (final row in rows) {
    final relativePath = row.readNullable<String>('final_composition_path');
    if (relativePath == null || relativePath.isEmpty) continue;
    try {
      final file = await storage.resolveScopedFile(eventId: eventId, relativePath: relativePath);
      if (await file.exists()) files.add(file);
    } catch (_) {
      // Ignore stale media references while keeping the remaining slideshow usable.
    }
  }
  return files;
});
