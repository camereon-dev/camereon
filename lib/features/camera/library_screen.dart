import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../services/app_services.dart';
import '../../services/photo_library.dart';

/// What the user chose in [LibraryScreen].
sealed class LibraryChoice {
  const LibraryChoice();
}

/// A photo from the grid, with the thumbnail already on screen if loaded.
final class LibraryPick extends LibraryChoice {
  const LibraryPick(this.id, this.thumbnail);
  final String id;
  final Uint8List? thumbnail;
}

/// The system picker, for photos the app cannot list (limited access,
/// cloud storage, other folders).
final class LibraryPickElsewhere extends LibraryChoice {
  const LibraryPickElsewhere();
}

/// Newest-first grid of the photo library. One tap opens the editor.
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  static const _page = 120;

  late final PhotoLibrary _library = context.read<AppServices>().library;

  final _ids = <String>[];
  bool _loading = false;
  bool _done = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _loadMore();
  }

  Future<void> _loadMore() async {
    if (_loading || _done) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final page = await _library.recent(offset: _ids.length, limit: _page);
      if (!mounted) return;
      setState(() {
        _ids.addAll(page.ids);
        _done = page.ids.length < _page;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _pick(String id) {
    HapticFeedback.selectionClick();
    Navigator.of(context).pop(LibraryPick(id, _library.cachedThumbnail(id)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        leading: IconButton(
          tooltip: '閉じる',
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text('写真を選ぶ'),
        actions: [
          IconButton(
            tooltip: 'ほかの場所から選ぶ',
            icon: const Icon(Icons.folder_open_outlined),
            onPressed: () =>
                Navigator.of(context).pop(const LibraryPickElsewhere()),
          ),
        ],
      ),
      body: _ids.isEmpty && (_loading || _failed || _done)
          ? Center(
              child: _loading
                  ? const CircularProgressIndicator(strokeWidth: 2)
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _failed ? '写真を読み込めませんでした' : '写真がありません',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: Colors.white70,
                          ),
                        ),
                        if (_failed)
                          TextButton(
                            onPressed: _loadMore,
                            child: const Text('再試行'),
                          ),
                      ],
                    ),
            )
          : LayoutBuilder(
              builder: (context, constraints) {
                const columns = 4;
                final side = constraints.maxWidth / columns;
                final pixels = (side * MediaQuery.devicePixelRatioOf(context))
                    .round()
                    .clamp(96, 512);
                return GridView.builder(
                  padding: EdgeInsets.only(
                    bottom: MediaQuery.paddingOf(context).bottom,
                  ),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisSpacing: 2,
                    crossAxisSpacing: 2,
                  ),
                  itemCount: _ids.length,
                  itemBuilder: (context, index) {
                    if (index > _ids.length - 40 && !_loading && !_done) {
                      // Not during build: loading calls setState.
                      WidgetsBinding.instance.addPostFrameCallback(
                        (_) => _loadMore(),
                      );
                    }
                    final id = _ids[index];
                    return _Thumbnail(
                      key: ValueKey(id),
                      library: _library,
                      id: id,
                      pixels: pixels,
                      label: '写真 ${index + 1}',
                      onTap: () => _pick(id),
                    );
                  },
                );
              },
            ),
    );
  }
}

class _Thumbnail extends StatefulWidget {
  const _Thumbnail({
    super.key,
    required this.library,
    required this.id,
    required this.pixels,
    required this.label,
    required this.onTap,
  });

  final PhotoLibrary library;
  final String id;
  final int pixels;
  final String label;
  final VoidCallback onTap;

  @override
  State<_Thumbnail> createState() => _ThumbnailState();
}

class _ThumbnailState extends State<_Thumbnail> {
  late Uint8List? _bytes = widget.library.cachedThumbnail(widget.id);

  @override
  void initState() {
    super.initState();
    if (_bytes == null) {
      widget.library
          .thumbnail(widget.id, size: widget.pixels)
          .then((bytes) {
            if (mounted) setState(() => _bytes = bytes);
          })
          .catchError((Object _) {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    return Semantics(
      button: true,
      label: widget.label,
      child: GestureDetector(
        onTap: widget.onTap,
        child: ColoredBox(
          color: const Color(0xFF1C1F22),
          child: bytes == null
              ? null
              : Image.memory(
                  bytes,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  excludeFromSemantics: true,
                  frameBuilder: (context, child, frame, sync) => sync
                      ? child
                      : AnimatedOpacity(
                          opacity: frame == null ? 0 : 1,
                          duration: const Duration(milliseconds: 150),
                          child: child,
                        ),
                ),
        ),
      ),
    );
  }
}
