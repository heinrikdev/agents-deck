import 'package:agents_deck_ui/agents_deck_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// The pieces the tablet's own screens share ("new agent", "continue a
/// session"): the header, the search box, list rows and the empty notice.

/// ‹ back, a critter and the title, with a line under it.
class PickerHeader extends StatelessWidget {
  const PickerHeader({
    super.key,
    required this.onBack,
    required this.title,
    required this.subtitle,
    this.pose = CritterPose.wait,
    this.action,
  });

  final VoidCallback onBack;
  final String title, subtitle;
  final CritterPose pose;

  /// At the right end of the title row (new agent's "+").
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            CardBackButton(
              onTap: onBack,
              size: 52,
              ink: DeckHud.ink,
              outline: DeckHud.dim,
              pressedFill: DeckHud.ink,
              pressedInk: DeckHud.bg,
            ),
            const SizedBox(width: 20),
            CritterSprite(
              pose: pose,
              width: 44,
              body: DeckHud.ink,
              cut: DeckHud.bg,
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: DeckHud.rm(30, DeckHud.ink, weight: 700, spacing: -0.3),
              ),
            ),
            ?action,
          ],
        ),
        const SizedBox(height: 8),
        Text(subtitle, style: DeckHud.mono(size: 15, color: DeckHud.dim)),
      ],
    );
  }
}

/// The search box: the whole box counts as the field (tapping it, or its ×,
/// keeps the keyboard); a tap anywhere else closes the keyboard.
class PickerSearch extends StatefulWidget {
  const PickerSearch({
    super.key,
    required this.controller,
    required this.focus,
    this.onSubmitted,
    this.hint = 'search',
    this.icon = '⌕',
  });

  final TextEditingController controller;
  final FocusNode focus;
  final VoidCallback? onSubmitted;

  /// What it says while empty, and the mark before it.
  final String hint, icon;

  @override
  State<PickerSearch> createState() => _PickerSearchState();
}

class _PickerSearchState extends State<PickerSearch> {
  void _changed() => setState(() {});

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
    widget.focus.addListener(_changed);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    widget.focus.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = widget.controller, focus = widget.focus;
    return TextFieldTapRegion(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: focus.requestFocus,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          decoration: BoxDecoration(
            color: DeckHud.panel,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: focus.hasFocus ? DeckHud.accent : DeckHud.panel,
            ),
          ),
          child: Row(
            children: [
              Text(widget.icon, style: DeckHud.rm(20, DeckHud.dim)),
              const SizedBox(width: 12),
              Expanded(
                child: Stack(
                  children: [
                    if (q.text.isEmpty)
                      IgnorePointer(
                        child: Text(
                          widget.hint,
                          style: DeckHud.rm(20, DeckHud.dim),
                        ),
                      ),
                    DeckField(
                      builder: (key) => EditableText(
                        key: key,
                        rendererIgnoresPointer: true,
                        controller: q,
                        focusNode: focus,
                        style: DeckHud.rm(20, DeckHud.ink),
                        cursorColor: DeckHud.accent,
                        backgroundCursorColor: DeckHud.dim,
                        autocorrect: false,
                        enableSuggestions: false,
                        textInputAction: widget.hint == 'search'
                            ? TextInputAction.search
                            : TextInputAction.go,
                        onTapOutside: (_) => focus.unfocus(),
                        onSubmitted: (_) => widget.onSubmitted?.call(),
                      ),
                    ),
                  ],
                ),
              ),
              if (q.text.isNotEmpty)
                Pressable(
                  onTap: q.clear,
                  builder: (context, pressed) => Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: Text(
                      '×',
                      style: DeckHud.rm(
                        22,
                        pressed ? DeckHud.ink : DeckHud.dim,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One row of a list: a name, a dim line under it, an orange word on the
/// right.
class PickerRow extends StatelessWidget {
  const PickerRow({
    super.key,
    required this.title,
    this.sub = '',
    required this.label,
    this.labelDim = false,
    required this.onTap,
  });

  final String title, sub, label;
  final bool labelDim;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      builder: (context, pressed) => Container(
        padding: const EdgeInsets.fromLTRB(20, 12, 16, 12),
        decoration: BoxDecoration(
          color: pressed ? DeckHud.ink : DeckHud.panel,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: DeckHud.rm(
                      20,
                      pressed ? DeckHud.bg : DeckHud.ink,
                      weight: 600,
                    ),
                  ),
                  if (sub.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DeckHud.mono(
                        size: 14,
                        color: pressed ? DeckHud.bg : DeckHud.dim,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              label,
              style: DeckHud.mono(
                size: 16,
                color: pressed
                    ? DeckHud.bg
                    : (labelDim ? DeckHud.dim : DeckHud.accent),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Nothing to show: a sleeping critter, a title and a line or two, as the
/// deck says "no agents running".
class EmptyNotice extends StatelessWidget {
  const EmptyNotice({
    super.key,
    required this.title,
    this.lines = const [],
    this.pose = CritterPose.idle,
    this.onTap,
    this.action,
  });

  final String title;
  final List<String> lines;
  final CritterPose pose;

  /// A button under the lines (e.g. start one here).
  final Widget? action;

  /// Tap anywhere to try again (after an error).
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CritterSprite(
              pose: pose,
              width: 110,
              body: DeckHud.dim,
              cut: DeckHud.bg,
              centerBody: true,
            ),
            const SizedBox(height: 24),
            Text(
              title,
              textAlign: TextAlign.center,
              style: DeckHud.rm(26, DeckHud.ink, weight: 700),
            ),
            for (final l in lines) ...[
              const SizedBox(height: 10),
              Text(
                l,
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: DeckHud.mono(size: 16, color: DeckHud.dim),
              ),
            ],
            if (action case final a?) ...[
              const SizedBox(height: 28),
              SizedBox(width: 320, child: a),
            ],
          ],
        ),
      ),
    );
  }
}

/// Lowercases and drops accents, for searching.
String foldText(String s) {
  const from = 'áàâãäéèêëíìîïóòôõöúùûüçñ';
  const to = 'aaaaaeeeeiiiiooooouuuucn';
  final b = StringBuffer();
  for (final ch in s.toLowerCase().split('')) {
    final i = from.indexOf(ch);
    b.write(i < 0 ? ch : to[i]);
  }
  return b.toString();
}

/// True when every word of [query] is somewhere in [hay].
bool matchesQuery(String query, String hay) {
  final q = foldText(query.trim());
  if (q.isEmpty) return true;
  final h = foldText(hay);
  return q.split(RegExp(r'\s+')).every(h.contains);
}

String agoText(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return 'just now';
  if (d.inHours < 1) return '${d.inMinutes}m ago';
  if (d.inDays < 1) return '${d.inHours}h ago';
  if (d.inDays < 30) return '${d.inDays}d ago';
  return '${d.inDays ~/ 30}mo ago';
}

/// An [EditableText] that also selects with the mouse and touch: drag to
/// select, double-click a word, triple-click a line, shift-click to extend.
/// (A bare EditableText only places the caret; there is no Material
/// TextField here.)
class DeckField extends StatefulWidget {
  const DeckField({super.key, required this.builder});

  /// Builds the field with this key and `rendererIgnoresPointer: true`.
  final EditableText Function(GlobalKey<EditableTextState> key) builder;

  @override
  State<DeckField> createState() => _DeckFieldState();
}

class _DeckFieldState extends State<DeckField>
    implements TextSelectionGestureDetectorBuilderDelegate {
  @override
  final editableTextKey = GlobalKey<EditableTextState>();

  @override
  bool get forcePressEnabled => false;

  @override
  bool get selectionEnabled => true;

  late final _gestures = TextSelectionGestureDetectorBuilder(delegate: this);

  @override
  Widget build(BuildContext context) => _gestures.buildGestureDetector(
    behavior: HitTestBehavior.translucent,
    child: widget.builder(editableTextKey),
  );
}
