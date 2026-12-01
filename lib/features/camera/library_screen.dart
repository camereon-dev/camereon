import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../services/app_services.dart';
import 'library_view_model.dart';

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
  late final _library = LibraryViewModel(context.read<AppServices>().library);

  @override
  void initState() {
    super.initState();
    _library.addListener(_changed);
    _library.loadMore();
  }

  @override
  void dispose() {
    _library
      ..removeListener(_changed)
      ..dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _pick(String id) {
    HapticFeedback.selectionClick();
    Navigator.of(context).pop(LibraryPick(id, _library.cachedThumbnail(id)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ids = _library.ids;
    final loading = _library.loading;
    final failed = _library.failed;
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
      body: ids.isEmpty && (loading || failed || _library.done)
          ? Center(
              child: loading
                  ? const CircularProgressIndicator(strokeWidth: 2)
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          failed ? '写真を読み込めませんでした' : '写真がありません',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: Colors.white70,
                          ),
                        ),
                        if (failed)
                          TextButton(
                            onPressed: _library.loadMore,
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
                  itemCount: ids.length,
                  itemBuilder: (context, index) {
                    if (_library.needsMore(index)) {
                      // Not during build: loading notifies, which rebuilds.
                      WidgetsBinding.instance.addPostFrameCallback(
                        (_) => _library.loadMore(),
                      );
                    }
                    final id = ids[index];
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

  final LibraryViewModel library;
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
      widget.library.thumbnail(widget.id, widget.pixels).then((bytes) {
        if (mounted && bytes != null) setState(() => _bytes = bytes);
      });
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
