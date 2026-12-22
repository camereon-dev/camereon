import 'package:flutter/material.dart';

import '../../../core/detection/region_detector.dart';
import '../../../ui/glass_photo_chrome.dart';

/// 同じ位置に重なる枠も1つずつ選べるようにする。
Future<RegionCandidate?> chooseFrame(
  BuildContext context,
  List<RegionCandidate> frames, {
  required Set<RegionCandidate> selected,
  required bool stamping,
}) => showModalBottomSheet<RegionCandidate>(
  context: context,
  backgroundColor: Colors.transparent,
  useSafeArea: true,
  builder: (context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: PhotoGlass(
        radius: 28,
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final c in frames)
              ListTile(
                title: Text(
                  '${c.kind.label}を${stamping
                      ? '置き換える'
                      : selected.contains(c)
                      ? '表示する'
                      : '隠す'}',
                  style: const TextStyle(color: Colors.white),
                ),
                trailing: Icon(
                  selected.contains(c)
                      ? Icons.check_circle_rounded
                      : Icons.circle_outlined,
                  color: glassMint,
                ),
                onTap: () => Navigator.pop(context, c),
              ),
          ],
        ),
      ),
    ),
  ),
);

Future<bool?> confirmDiscard(BuildContext context) => showDialog<bool>(
  context: context,
  builder: (context) => AlertDialog(
    scrollable: true,
    title: const Text('編集を破棄しますか？'),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, false),
        child: const Text('編集を続ける'),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context, true),
        child: const Text('破棄する'),
      ),
    ],
  ),
);

/// 失敗した検出をやり直す場合は false、編集に戻る場合は null。
Future<bool?> confirmPartialSave(
  BuildContext context, {
  required bool retryAvailable,
}) => showDialog<bool>(
  context: context,
  builder: (context) => AlertDialog(
    scrollable: true,
    title: const Text('一部を検出できませんでした'),
    content: const Text('隠し忘れがないか確認してから保存してください。'),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, retryAvailable ? false : null),
        child: Text(retryAvailable ? 'もう一度検出' : '編集に戻る'),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context, true),
        child: const Text('このまま保存'),
      ),
    ],
  ),
);
