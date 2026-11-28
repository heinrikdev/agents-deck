import 'dart:async';

import 'package:agents_deck_ui/agents_deck_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'extras.dart';
import 'new_agent.dart';
import 'picker_parts.dart';

/// Renames an agent (tap its name on its page). It goes through Claude
/// Code's own `/rename`, typed into the agent like a message: the session
/// keeps the name, and agents deck shows it everywhere (a name set with
/// /rename wins over the one Claude made up). A busy agent gets it when its
/// turn ends.
class RenameScreen extends StatefulWidget {
  const RenameScreen({
    super.key,
    required this.client,
    required this.agent,
    required this.onClose,
  });

  final ExtrasClient client;
  final Agent agent;
  final VoidCallback onClose;

  @override
  State<RenameScreen> createState() => _RenameScreenState();
}

class _RenameScreenState extends State<RenameScreen> {
  late final _name = TextEditingController(text: widget.agent.title)
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.agent.title.length,
    );
  final _focus = FocusNode();
  bool _saving = false;
  String? _note;

  @override
  void initState() {
    super.initState();
    // autofocus loses to the agent's page under this one, which holds the
    // focus: ask for it once this screen is up, with the name selected.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focus.requestFocus();
      _name.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _name.text.length,
      );
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    // One line, no control characters, a sane length.
    final name = _name.text
        .replaceAll(RegExp(r'[\x00-\x1F\x7F]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (name.isEmpty || _saving) return;
    if (name == widget.agent.title) {
      widget.onClose();
      return;
    }
    // agents deck ignores a /rename that is just the folder's name (older
    // launches set that as the title): it would look like nothing happened.
    if (name == widget.agent.folder) {
      setState(
        () => _note =
            'the same as its folder: agents deck ignores that name. '
            'Add something, like "$name ·" or "$name app"',
      );
      return;
    }
    if (name.length > 80) {
      setState(() => _note = 'at most 80 characters');
      return;
    }
    setState(() {
      _saving = true;
      _note = null;
    });
    final (id, err) = await widget.client.rename(widget.agent.id, name);
    if (!mounted) return;
    if (id == null) {
      setState(() {
        _saving = false;
        _note = err ?? 'failed';
      });
      return;
    }
    widget.onClose();
  }

  @override
  Widget build(BuildContext context) {
    final busy = widget.agent.status == AgentStatus.running;
    return PickerFrame(
      key: const Key('rename'),
      children: [
        PickerHeader(
          onBack: widget.onClose,
          title: 'rename',
          subtitle: busy
              ? 'it is working: the new name goes in when it finishes'
              : 'the new name shows on the deck, the Mac and the tablet',
        ),
        const SizedBox(height: 28),
        TextFieldTapRegion(
          child: ListenableBuilder(
            listenable: _focus,
            builder: (context, _) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
              decoration: BoxDecoration(
                color: DeckHud.panel,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: _focus.hasFocus ? DeckHud.accent : DeckHud.panel,
                ),
              ),
              child: DeckField(
                builder: (key) => EditableText(
                  key: key,
                  rendererIgnoresPointer: true,
                  controller: _name,
                  focusNode: _focus,
                  autofocus: true,
                  style: DeckHud.serif(40, DeckHud.ink),
                  cursorColor: DeckHud.accent,
                  backgroundCursorColor: DeckHud.dim,
                  selectionColor: DeckHud.accent.withValues(alpha: 0.35),
                  maxLines: 1,
                  textInputAction: TextInputAction.done,
                  inputFormatters: [LengthLimitingTextInputFormatter(80)],
                  onSubmitted: (_) => unawaited(_save()),
                  onTapOutside: (_) => _focus.unfocus(),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'sent to Claude as /rename',
          style: DeckHud.mono(size: 14, color: DeckHud.dim),
        ),
        const Spacer(),
        if (_note case final n?) ...[PickerNote(n), const SizedBox(height: 12)],
        Row(
          children: [
            const Spacer(),
            SizedBox(
              width: 220,
              child: ChamferButton(
                label: _saving
                    ? 'renaming…'
                    : (busy ? 'queue rename' : 'rename'),
                onTap: _save,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
