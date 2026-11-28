import 'dart:async';

import 'package:agents_deck_ui/agents_deck_ui.dart';
import 'package:flutter/widgets.dart';

import 'extras.dart';
import 'picker_parts.dart';

/// "new agent": the folders of ~/projetos on the Mac, with a search box; the
/// one you tap gets a Claude agent (agentctl new), in [slot] when it came
/// from a free cell.
class NewAgentPicker extends StatefulWidget {
  const NewAgentPicker({
    super.key,
    required this.client,
    required this.source,
    required this.slot,
    required this.onClose,
    this.onContinue,
  });

  final ExtrasClient client;
  final AgentsSource source;
  final int? slot;
  final VoidCallback onClose;

  /// When set, a folder that has conversations asks first: a new session, or
  /// continue one (this, with the folder: its history).
  final ValueChanged<String>? onContinue;

  @override
  State<NewAgentPicker> createState() => _NewAgentPickerState();
}

class _NewAgentPickerState extends State<NewAgentPicker> {
  late Future<List<Project>> _projects = widget.client.projects();
  final _query = TextEditingController();
  final _focus = FocusNode();
  String? _starting;
  String? _note;

  /// The folder tapped, while it asks "new or continue".
  Project? _asking;

  void _tap(Project p) {
    if (widget.onContinue != null && p.sessions > 0) {
      _focus.unfocus();
      setState(() => _asking = p);
    } else {
      unawaited(_start(p));
    }
  }

  @override
  void initState() {
    super.initState();
    _query.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _query.dispose();
    _focus.dispose();
    super.dispose();
  }

  List<Project> _filter(List<Project> all) => [
    for (final p in all)
      if (matchesQuery(_query.text, p.name)) p,
  ];

  Future<void> _start(Project p) async {
    _focus.unfocus();
    setState(() {
      _starting = p.name;
      _note = null;
    });
    _asking = null;
    final (id, err) = await widget.client.startAgent(p.name);
    if (!mounted) return;
    if (id == null) {
      setState(() {
        _starting = null;
        _note = err ?? 'failed';
      });
      return;
    }
    // Put it in the cell it came from, once the deck has it.
    if (widget.slot case final slot? when id.isNotEmpty) {
      unawaited(moveWhenSeen(widget.source, id, slot));
    }
    widget.onClose();
  }

  @override
  Widget build(BuildContext context) {
    return PickerFrame(
      key: const Key('new-agent'),
      children: [
        PickerHeader(
          onBack: widget.onClose,
          title: 'new agent',
          subtitle: 'claude in a folder of ~/projetos',
        ),
        const SizedBox(height: 18),
        PickerSearch(
          controller: _query,
          focus: _focus,
          onSubmitted: () async {
            final list = _filter(await _projects);
            if (list.length == 1 && _starting == null) _tap(list.first);
          },
        ),
        const SizedBox(height: 14),
        if (_asking case final p?)
          Expanded(child: _ask(p))
        else
          Expanded(
            child: FutureBuilder<List<Project>>(
              future: _projects,
              builder: (context, snap) {
                if (snap.hasError) {
                  return EmptyNotice(
                    pose: CritterPose.error,
                    title: "couldn't reach the mac",
                    lines: ['tap to try again', '${snap.error}'],
                    onTap: () =>
                        setState(() => _projects = widget.client.projects()),
                  );
                }
                if (!snap.hasData) {
                  return const EmptyNotice(
                    pose: CritterPose.think,
                    title: 'looking…',
                  );
                }
                if (snap.data!.isEmpty) {
                  return const EmptyNotice(
                    title: 'no folders',
                    lines: ['nothing in ~/projetos yet'],
                  );
                }
                final list = _filter(snap.data!);
                if (list.isEmpty) {
                  return EmptyNotice(
                    title: 'nothing found',
                    lines: ['no folder matches "${_query.text.trim()}"'],
                  );
                }
                return ListView.separated(
                  padding: EdgeInsets.zero,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  itemCount: list.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, i) {
                    final p = list[i];
                    return PickerRow(
                      key: Key('project-${p.name}'),
                      title: p.name,
                      sub: [
                        if (p.git) 'git',
                        if (p.changed case final t?) agoText(t),
                      ].join(' · '),
                      label: _starting == p.name ? 'starting…' : 'start',
                      onTap: _starting != null ? null : () => _tap(p),
                    );
                  },
                );
              },
            ),
          ),
        if (_note case final n?) PickerNote(n),
      ],
    );
  }

  /// "New or continue?" for a folder that has conversations.
  Widget _ask(Project p) {
    final n = p.sessions;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 40),
        Text(
          p.name,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: DeckHud.serif(52, DeckHud.ink),
        ),
        const SizedBox(height: 10),
        Text(
          [
            '$n ${n == 1 ? 'session' : 'sessions'}',
            if (p.lastSession case final t?) 'last ${agoText(t)}',
          ].join(' · '),
          textAlign: TextAlign.center,
          style: DeckHud.mono(size: 16, color: DeckHud.dim),
        ),
        const Spacer(),
        Center(
          child: SizedBox(
            width: 360,
            child: ChamferButton(
              label: _starting == p.name ? 'starting…' : '+ New session',
              onTap: () => _start(p),
            ),
          ),
        ),
        const SizedBox(height: 18),
        Center(
          child: SizedBox(
            width: 360,
            child: Pressable(
              key: const Key('ask-continue'),
              onTap: () => widget.onContinue!(p.name),
              builder: (context, pressed) => Container(
                padding: const EdgeInsets.symmetric(vertical: 15),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: pressed ? DeckHud.ink : null,
                  border: Border.all(color: DeckHud.dim, width: 2),
                ),
                child: Text(
                  'continue a session',
                  style: DeckHud.rm(
                    20,
                    pressed ? DeckHud.bg : DeckHud.ink,
                    weight: 700,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 18),
        Center(
          child: Pressable(
            onTap: () => setState(() => _asking = null),
            builder: (context, pressed) => Padding(
              padding: const EdgeInsets.all(10),
              child: Text(
                'another folder',
                style: DeckHud.rm(16, pressed ? DeckHud.ink : DeckHud.dim),
              ),
            ),
          ),
        ),
        const Spacer(),
      ],
    );
  }
}

/// The page the tablet's screens sit on, over the deck.
class PickerFrame extends StatelessWidget {
  const PickerFrame({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: DeckHud.bg,
        borderRadius: BorderRadius.circular(26),
      ),
      padding: const EdgeInsets.fromLTRB(36, 30, 36, 26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }
}

/// Why something failed, in orange under the list.
class PickerNote extends StatelessWidget {
  const PickerNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Text(
      text,
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
      style: DeckHud.mono(size: 15, color: DeckHud.accent),
    ),
  );
}

/// Moves a new agent to [slot] once the deck has it.
Future<void> moveWhenSeen(AgentsSource source, String id, int slot) async {
  for (var i = 0; i < 20; i++) {
    final agents = source.snapshot.value.state?.agents ?? const [];
    if (agents.any((a) => a.id == id)) {
      await source.move(id, slot);
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 500));
  }
}
