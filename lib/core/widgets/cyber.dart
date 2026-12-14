import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import '../services/library_service.dart';
import '../services/metadata_service.dart';
import '../theme/app_theme.dart';

/// "01 — TITLE" Swiss section marker.
class SectionLabel extends StatelessWidget {
  final String index;
  final String text;
  final Widget? trailing;
  final Color color;
  const SectionLabel(this.index, this.text,
      {super.key, this.trailing, this.color = AppTheme.primary});

  @override
  Widget build(BuildContext context) {
    return Row(children: [
      Text(index, style: AppTheme.label.copyWith(color: color)),
      const SizedBox(width: 8),
      Container(width: 18, height: 1, color: color),
      const SizedBox(width: 8),
      Expanded(
        child: Text(text.toUpperCase(),
            style: AppTheme.label.copyWith(color: AppTheme.ink70),
            maxLines: 1,
            overflow: TextOverflow.ellipsis),
      ),
      if (trailing != null) trailing!,
    ]);
  }
}

/// Sheet top: thin accent bar + title + optional subtitle.
class SheetHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  const SheetHeader(this.title, {super.key, this.subtitle});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(width: 28, height: 2, color: AppTheme.primary),
        const SizedBox(height: 10),
        Text(title,
            style: const TextStyle(
                color: AppTheme.ink,
                fontSize: 20,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.5),
            maxLines: 2,
            overflow: TextOverflow.ellipsis),
        if (subtitle != null) ...[
          const SizedBox(height: 4),
          Text(subtitle!.toUpperCase(),
              style: AppTheme.label.copyWith(color: AppTheme.ink38, fontSize: 10)),
        ],
      ]),
    );
  }
}

class SheetAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? hint;
  final VoidCallback onTap;
  final Color color;
  const SheetAction(
      {super.key,
      required this.icon,
      required this.label,
      required this.onTap,
      this.hint,
      this.color = AppTheme.primary});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: AppTheme.ink10))),
        child: Row(children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label,
                  style: const TextStyle(color: AppTheme.ink, fontSize: 15)),
              if (hint != null)
                Text(hint!,
                    style: const TextStyle(color: AppTheme.ink38, fontSize: 12)),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Resolves artwork: your picked image > embedded cover.
Future<String?> resolveArt(String path, {int size = 512}) async {
  try {
    final custom = Get.find<MetadataService>().artImagePath(path);
    if (custom != null && File(custom).existsSync()) return custom;
  } catch (_) {}
  if (!Get.isRegistered<LibraryService>()) return null;
  return Get.find<LibraryService>().artwork(path, size: size);
}

/// Square artwork with neon-outlined placeholder.
class ArtThumb extends StatefulWidget {
  final String path;
  final double size;
  final IconData icon;
  final bool active;
  final int decodeWidth;
  final bool cutCorner;
  const ArtThumb({
    super.key,
    required this.path,
    this.size = 44,
    this.icon = Icons.music_note_sharp,
    this.active = false,
    this.decodeWidth = 144,
    this.cutCorner = false,
  });

  @override
  State<ArtThumb> createState() => _ArtThumbState();
}

class _ArtThumbState extends State<ArtThumb> {
  Future<String?>? _future;
  String? _customSeen;

  String? _custom() {
    try {
      return Get.find<MetadataService>().artImagePath(widget.path);
    } catch (_) {
      return null;
    }
  }

  void _resolve() {
    _customSeen = _custom();
    _future = resolveArt(widget.path, size: widget.decodeWidth > 300 ? 720 : 256);
  }

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(ArtThumb old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path) _resolve();
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      if (_custom() != _customSeen) _resolve();
      return FutureBuilder<String?>(
        future: _future,
        builder: (_, snap) {
          final art = snap.data;
          final border = widget.active ? AppTheme.primary : AppTheme.ink24;
          final child = art != null
              ? Image.file(File(art),
                  key: ValueKey(art),
                  cacheWidth: widget.decodeWidth,
                  fit: BoxFit.cover,
                  width: widget.size,
                  height: widget.size,
                  gaplessPlayback: true,
                  errorBuilder: (_, __, ___) => _placeholder(border))
              : _placeholder(border);
          return SizedBox(
            width: widget.size,
            height: widget.size,
            child: widget.cutCorner
                ? ClipPath(
                    clipper: const ShapeBorderClipper(
                        shape: BeveledRectangleBorder(
                            borderRadius: BorderRadius.only(
                                topLeft: Radius.circular(18),
                                bottomRight: Radius.circular(18)))),
                    child: child)
                : DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(
                        border: Border.all(color: border, width: 1)),
                    child: child),
          );
        },
      );
    });
  }

  Widget _placeholder(Color border) => Container(
        width: widget.size,
        height: widget.size,
        color: AppTheme.surfaceHi,
        child: CustomPaint(
          painter: _GridPainter(),
          child: Center(
            child: Icon(widget.icon,
                color: widget.active ? AppTheme.primary : AppTheme.ink38,
                size: widget.size * 0.42),
          ),
        ),
      );
}

class _GridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = AppTheme.ink10
      ..strokeWidth = 1;
    final step = size.width / 4;
    for (var i = 1; i < 4; i++) {
      canvas.drawLine(Offset(step * i, 0), Offset(step * i, size.height), p);
      canvas.drawLine(Offset(0, step * i), Offset(size.width, step * i), p);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Hardware-style key: outline, fills neon when active, presses in.
/// Short vibrations so controls feel physical.
abstract final class Haptics {
  /// Pressing a key.
  static void tap() => HapticFeedback.lightImpact();

  /// Crossing a step: a skip, a seek, a swipe.
  static void tick() => HapticFeedback.selectionClick();

  /// A gesture that did something lasting: queued a song, favorited it.
  static void thud() => HapticFeedback.mediumImpact();
}

class CyberKey extends StatefulWidget {
  final IconData icon;
  final VoidCallback onTap;
  final double size;
  final bool active;
  final bool primary;
  final String? tooltip;
  const CyberKey({
    super.key,
    required this.icon,
    required this.onTap,
    this.size = 44,
    this.active = false,
    this.primary = false,
    this.tooltip,
  });

  @override
  State<CyberKey> createState() => _CyberKeyState();
}

class _CyberKeyState extends State<CyberKey> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final fill = widget.primary
        ? AppTheme.primary
        : widget.active
            ? AppTheme.primary.withValues(alpha: 0.14)
            : Colors.transparent;
    final border = widget.primary || widget.active ? AppTheme.primary : AppTheme.ink24;
    final iconColor = widget.primary
        ? AppTheme.onPrimary
        : widget.active
            ? AppTheme.primary
            : AppTheme.ink;
    final key = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) => setState(() => _down = false),
      onTap: () {
        Haptics.tap();
        widget.onTap();
      },
      child: AnimatedScale(
        scale: _down ? 0.92 : 1,
        duration: const Duration(milliseconds: 80),
        child: Container(
          width: widget.size,
          height: widget.size,
          decoration: ShapeDecoration(
            color: fill,
            shape: AppTheme.cutShape(
                border: border, corner: widget.size >= 60 ? 14 : 8),
            shadows: widget.primary
                ? [
                    BoxShadow(
                        color: AppTheme.primary.withValues(alpha: 0.45),
                        blurRadius: 22)
                  ]
                : null,
          ),
          child: Icon(widget.icon, color: iconColor, size: widget.size * 0.46),
        ),
      ),
    );
    return widget.tooltip == null ? key : Tooltip(message: widget.tooltip!, child: key);
  }
}

/// Vertical A–Z strip that jumps a fixed-extent list.
class AlphaScroller extends StatefulWidget {
  final List<String> keys;
  final ScrollController controller;
  final double itemExtent;
  const AlphaScroller(
      {super.key,
      required this.keys,
      required this.controller,
      required this.itemExtent});

  @override
  State<AlphaScroller> createState() => _AlphaScrollerState();
}

class _AlphaScrollerState extends State<AlphaScroller> {
  static const _letters = '#ABCDEFGHIJKLMNOPQRSTUVWXYZ';
  String? _active;

  static String letterOf(String text) {
    final t = text.trim();
    if (t.isEmpty) return '#';
    final c = t[0].toUpperCase();
    return _letters.contains(c) && c != '#' ? c : '#';
  }

  void _jump(double dy, double height) {
    final i = (dy / height * _letters.length).floor().clamp(0, _letters.length - 1);
    final letter = _letters[i];
    var target = -1;
    for (var k = 0; k < widget.keys.length; k++) {
      final l = letterOf(widget.keys[k]);
      if (l == letter || (_letters.indexOf(l) > i)) {
        target = k;
        break;
      }
    }
    if (target < 0) target = widget.keys.length - 1;
    if (target < 0 || !widget.controller.hasClients) return;
    final pos = widget.controller.position;
    widget.controller
        .jumpTo((target * widget.itemExtent).clamp(0, pos.maxScrollExtent));
    if (_active != letter) setState(() => _active = letter);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (_, box) {
      final h = box.maxHeight;
      return Stack(clipBehavior: Clip.none, children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragStart: (d) => _jump(d.localPosition.dy, h),
          onVerticalDragUpdate: (d) => _jump(d.localPosition.dy, h),
          onVerticalDragEnd: (_) => setState(() => _active = null),
          onTapDown: (d) => _jump(d.localPosition.dy, h),
          onTapUp: (_) => setState(() => _active = null),
          child: SizedBox(
            width: 22,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                for (final l in _letters.split(''))
                  Text(l,
                      style: TextStyle(
                          fontFamily: AppTheme.mono,
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                          color: _active == l ? AppTheme.primary : AppTheme.ink38)),
              ],
            ),
          ),
        ),
        if (_active != null)
          Positioned(
            right: 34,
            top: h / 2 - 36,
            child: Container(
              width: 72,
              height: 72,
              alignment: Alignment.center,
              decoration: AppTheme.panel(
                  color: AppTheme.surfaceHi, border: AppTheme.primary, glow: true),
              child: Text(_active!,
                  style: const TextStyle(
                      fontFamily: AppTheme.mono,
                      color: AppTheme.primary,
                      fontSize: 34,
                      fontWeight: FontWeight.w700)),
            ),
          ),
      ]);
    });
  }
}

String fmtDuration(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '$m:$s';
}

/// A row you can swipe right or left to run an action. The row springs back;
/// nothing is removed.
class SwipeActions extends StatelessWidget {
  final String id;
  final Widget child;
  final VoidCallback onRight;
  final VoidCallback onLeft;
  final String rightLabel;
  final String leftLabel;
  const SwipeActions({
    super.key,
    required this.id,
    required this.child,
    required this.onRight,
    required this.onLeft,
    this.rightLabel = 'PLAY NEXT',
    this.leftLabel = 'QUEUE',
  });

  Widget _bg(String label, IconData icon, Color color, Alignment align) =>
      Container(
        color: color.withValues(alpha: 0.18),
        alignment: align,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 8),
          Text(label, style: AppTheme.label.copyWith(color: color)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return Dismissible(
      key: ValueKey('swipe-$id'),
      direction: DismissDirection.horizontal,
      dismissThresholds: const {
        DismissDirection.startToEnd: 0.3,
        DismissDirection.endToStart: 0.3,
      },
      background: _bg(rightLabel, Icons.queue_play_next_sharp, AppTheme.cyan,
          Alignment.centerLeft),
      secondaryBackground: _bg(leftLabel, Icons.playlist_add_sharp,
          AppTheme.yellow, Alignment.centerRight),
      confirmDismiss: (dir) async {
        Haptics.thud();
        dir == DismissDirection.startToEnd ? onRight() : onLeft();
        return false;
      },
      child: child,
    );
  }
}

/// Leaves the current screen. Unlike `Get.back()`, an open toast doesn't
/// swallow the first press.
void closeScreen(BuildContext context) => Navigator.of(context).maybePop();
