import 'package:flutter/material.dart';

import '../../../core/detection/region_detector.dart';
import '../../camera/glass_photo_chrome.dart';
import 'editor_canvas.dart';
import 'eraser_icon.dart';

const _kindIcons = <CandidateKind, IconData>{
  CandidateKind.address: Icons.home_rounded,
  CandidateKind.phone: Icons.numbers_rounded,
  CandidateKind.face: Icons.face_rounded,
};

/// The controls under the photo: one chip per kind of frame (hide or show
/// them all), then the pen and eraser, undo and redo, and save or share.
/// A null callback disables its control.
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
  });

  final List<RegionCandidate> candidates;
  final Set<RegionCandidate> selected;
  final bool showChips;
  final EditTool tool;

  /// After saving, the primary action is sharing instead of saving.
  final bool saved;
  final ValueChanged<CandidateKind?>? onToggleKind;
  final ValueChanged<EditTool>? onTool;
  final VoidCallback? onUndo;
  final VoidCallback? onRedo;
  final VoidCallback? onSave;
  final VoidCallback? onShare;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (showChips && candidates.isNotEmpty) ...[
        PhotoGlass(
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: _KindChips(
              candidates: candidates,
              selected: selected,
              onToggle: onToggleKind,
            ),
          ),
        ),
        const SizedBox(height: 10),
      ],
      PhotoGlass(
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
      ),
    ],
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

/// One tap hides every frame of a kind (or all of them); tap again to show.
class _KindChips extends StatelessWidget {
  const _KindChips({
    required this.candidates,
    required this.selected,
    required this.onToggle,
  });

  final List<RegionCandidate> candidates;
  final Set<RegionCandidate> selected;
  final ValueChanged<CandidateKind?>? onToggle;

  @override
  Widget build(BuildContext context) {
    final counts = <CandidateKind?, (int, int)>{};
    counts[null] = (
      candidates.length,
      candidates.where(selected.contains).length,
    );
    for (final kind in CandidateKind.values) {
      final frames = candidates.where((c) => c.kind == kind);
      if (frames.isNotEmpty) {
        counts[kind] = (frames.length, frames.where(selected.contains).length);
      }
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          for (final entry in counts.entries)
            // "All" only when there is more than one kind.
            if (entry.key != null || counts.length > 2)
              _KindChip(
                kind: entry.key,
                total: entry.value.$1,
                hidden: entry.value.$2,
                onToggle: onToggle,
              ),
        ],
      ),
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

  final CandidateKind? kind;
  final int total;
  final int hidden;
  final ValueChanged<CandidateKind?>? onToggle;

  @override
  Widget build(BuildContext context) {
    final kind = this.kind;
    final all = hidden == total;
    final label = kind == null ? 'すべて' : kind.label;
    final color = all ? const Color(0xFF142A25) : Colors.white;
    return Padding(
      key: ValueKey('kind-chip-${kind?.name ?? 'all'}'),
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
            duration: const Duration(milliseconds: 220),
            constraints: const BoxConstraints(minHeight: 40, minWidth: 56),
            padding: const EdgeInsets.symmetric(horizontal: 12),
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
                  kind == null
                      ? Icons.select_all_rounded
                      : _kindIcons[kind] ?? Icons.crop_square_rounded,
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
