import 'package:flutter/material.dart';

import '../../../core/detection/region_detector.dart';
import '../../../ui/glass_photo_chrome.dart';
import 'editor_canvas.dart';
import 'eraser_icon.dart';

const _kindIcons = <CandidateKind, IconData>{
  CandidateKind.address: Icons.home_rounded,
  CandidateKind.phone: Icons.numbers_rounded,
  CandidateKind.email: Icons.email_rounded,
  CandidateKind.customWord: Icons.text_fields_rounded,
  CandidateKind.face: Icons.face_rounded,
};

/// 写真の下の操作。枠の種類ごとのチップ（まとめて隠す・表示する）と画像の置き換え、ペンと消しゴム、
/// 取り消しとやり直し、保存か共有。[stampTray] があればチップの代わりに出す。
/// コールバックが null の操作は押せない。
class EditorDock extends StatelessWidget {
  const EditorDock({
    super.key,
    required this.candidates,
    required this.selected,
    required this.showChips,
    required this.tool,
    required this.saved,
    required this.onToggleKind,
    required this.onTool,
    required this.onUndo,
    required this.onRedo,
    required this.onSave,
    required this.onShare,
    this.onOpenStamps,
    this.stampTray,
  });

  final List<RegionCandidate> candidates;
  final Set<RegionCandidate> selected;
  final bool showChips;
  final EditTool tool;

  /// 保存した後は、いちばん目立つ操作を保存から共有に変える。
  final bool saved;
  final ValueChanged<CandidateKind>? onToggleKind;
  final ValueChanged<EditTool>? onTool;
  final VoidCallback? onUndo;
  final VoidCallback? onRedo;
  final VoidCallback? onSave;
  final VoidCallback? onShare;

  /// 画像の置き換えを開く。候補が見つかったときだけチップを出す。
  final VoidCallback? onOpenStamps;

  /// 開いている画像の置き換え。
  final Widget? stampTray;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final choices =
          stampTray ??
          (showChips && candidates.isNotEmpty
              ? _KindChips(
                  candidates: candidates,
                  selected: selected,
                  onToggle: onToggleKind,
                  onOpenStamps: onOpenStamps,
                )
              : null);
      final tools = _tools();
      if (choices == null) return tools;
      final tray = PhotoGlass(
        child: Padding(padding: const EdgeInsets.all(4), child: choices),
      );
      // 横長のスマホでは操作を一段にまとめ、写真の高さを確保する。
      if (constraints.maxWidth >= 452 &&
          MediaQuery.sizeOf(context).height < 500) {
        return Row(
          children: [
            Expanded(child: tray),
            const SizedBox(width: 8),
            SizedBox(width: 268, child: tools),
          ],
        );
      }
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [tray, const SizedBox(height: 8), tools],
      );
    },
  );

  Widget _tools() => PhotoGlass(
    child: Padding(
      padding: const EdgeInsets.all(6),
      child: Row(
        children: [
          _ToolButton(
            tool: EditTool.pen,
            active: tool == EditTool.pen,
            label: 'ペンで隠す',
            icon: const Icon(Icons.brush_rounded, size: 22),
            onSelect: onTool,
          ),
          _ToolButton(
            tool: EditTool.eraser,
            active: tool == EditTool.eraser,
            label: '消しゴムで戻す',
            icon: const EraserIcon(),
            onSelect: onTool,
          ),
          const SizedBox(width: 4),
          Container(width: 1, height: 20, color: Colors.white12),
          const SizedBox(width: 4),
          GlassIconButton(
            label: '取り消す',
            icon: Icons.undo_rounded,
            onPressed: onUndo,
          ),
          GlassIconButton(
            label: 'やり直す',
            icon: Icons.redo_rounded,
            onPressed: onRedo,
          ),
          const Spacer(),
          if (saved)
            GlassIconButton(
              label: '共有',
              icon: Icons.ios_share_rounded,
              primary: true,
              onPressed: onShare,
            )
          else
            GlassIconButton(
              label: '写真に保存',
              icon: Icons.download_rounded,
              primary: true,
              onPressed: onSave,
            ),
        ],
      ),
    ),
  );
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({
    required this.tool,
    required this.active,
    required this.label,
    required this.icon,
    required this.onSelect,
  });

  final EditTool tool;
  final bool active;
  final String label;
  final Widget icon;
  final ValueChanged<EditTool>? onSelect;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: active,
    child: IconButton(
      tooltip: label,
      isSelected: active,
      onPressed: onSelect == null ? null : () => onSelect!(tool),
      style: IconButton.styleFrom(
        minimumSize: const Size(48, 48),
        backgroundColor: active
            ? Colors.white.withValues(alpha: .16)
            : Colors.transparent,
        foregroundColor: active ? glassMint : Colors.white,
        disabledForegroundColor: Colors.white30,
      ),
      icon: icon,
    ),
  );
}

/// 1回のタップで、その種類の枠をまとめて隠す。もう1回で表示に戻す。
class _KindChips extends StatelessWidget {
  const _KindChips({
    required this.candidates,
    required this.selected,
    required this.onToggle,
    required this.onOpenStamps,
  });

  final List<RegionCandidate> candidates;
  final Set<RegionCandidate> selected;
  final ValueChanged<CandidateKind>? onToggle;
  final VoidCallback? onOpenStamps;

  @override
  Widget build(BuildContext context) {
    final counts = <CandidateKind, (int, int)>{};
    for (final kind in CandidateKind.values) {
      final frames = candidates.where((c) => c.kind == kind);
      if (frames.isNotEmpty) {
        counts[kind] = (frames.length, frames.where(selected.contains).length);
      }
    }
    return Row(
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              children: [
                for (final entry in counts.entries)
                  _KindChip(
                    kind: entry.key,
                    total: entry.value.$1,
                    hidden: entry.value.$2,
                    onToggle: onToggle,
                  ),
              ],
            ),
          ),
        ),
        _StampChip(
          onOpen: onOpenStamps,
          facesOnly:
              counts.length == 1 && counts.containsKey(CandidateKind.face),
        ),
      ],
    );
  }
}

class _KindChip extends StatelessWidget {
  const _KindChip({
    required this.kind,
    required this.total,
    required this.hidden,
    required this.onToggle,
  });

  final CandidateKind kind;
  final int total;
  final int hidden;
  final ValueChanged<CandidateKind>? onToggle;

  @override
  Widget build(BuildContext context) {
    final all = hidden == total;
    final label = kind.label;
    final color = all ? const Color(0xFF142A25) : Colors.white;
    return Padding(
      key: ValueKey('kind-chip-${kind.name}'),
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Semantics(
        button: true,
        toggled: all,
        label: '$labelを${all ? '表示' : '隠す'}',
        excludeSemantics: true,
        child: InkWell(
          onTap: onToggle == null ? null : () => onToggle!(kind),
          borderRadius: BorderRadius.circular(24),
          child: AnimatedContainer(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 220),
            constraints: const BoxConstraints(minHeight: 48, minWidth: 52),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              color: all
                  ? glassMint.withValues(alpha: .9)
                  : hidden > 0
                  ? glassMint.withValues(alpha: .18)
                  : Colors.white.withValues(alpha: .08),
              border: Border.all(
                color: all
                    ? Colors.transparent
                    : Colors.white.withValues(alpha: .18),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  _kindIcons[kind] ?? Icons.crop_square_rounded,
                  size: 18,
                  color: color,
                ),
                const SizedBox(width: 6),
                Text(
                  hidden > 0 && !all ? '$hidden/$total' : '$total',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 枠を絵文字や写真に置き換える操作を開く。
class _StampChip extends StatelessWidget {
  const _StampChip({required this.onOpen, required this.facesOnly});
  final bool facesOnly;

  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) => Padding(
    key: const ValueKey('stamp-chip'),
    padding: const EdgeInsets.symmetric(horizontal: 2),
    child: Semantics(
      button: true,
      label: facesOnly ? '顔を置き換える' : '隠し方を選ぶ',
      excludeSemantics: true,
      child: InkWell(
        onTap: onOpen,
        borderRadius: BorderRadius.circular(24),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 52),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            color: Colors.white.withValues(alpha: .08),
            border: Border.all(color: Colors.white.withValues(alpha: .18)),
          ),
          child: Icon(
            Icons.add_reaction_outlined,
            size: 20,
            color: onOpen == null ? Colors.white30 : Colors.white,
          ),
        ),
      ),
    ),
  );
}
