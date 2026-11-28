import 'dart:async';
import 'dart:io' show Platform;

import 'package:agents_deck_ui/agents_deck_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'extras.dart';
import 'new_agent.dart';
import 'picker_parts.dart';

/// An agent's conversation, as in its terminal: your prompts, Claude's
/// replies and the tools it ran, newest at the bottom (scroll up for older),
/// and a box to send it a message. While it works, a message waits in its
/// queue and goes in when the turn ends.
class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.client,
    required this.source,
    required this.agentId,
    required this.onClose,
  });

  final ExtrasClient client;
  final AgentsSource source;
  final String agentId;
  final VoidCallback onClose;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _messages = <ChatMessage>[];
  final _input = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();

  /// Bytes of the transcript loaded: [_start, _end).
  int _start = 0, _end = 0;
  bool _more = false;
  bool _loaded = false, _loadingOlder = false, _sending = false;
  String? _error, _note;
  Timer? _poll;

  Agent? get _agent {
    for (final a
        in widget.source.snapshot.value.state?.agents ?? const <Agent>[]) {
      if (a.id == widget.agentId) return a;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    widget.source.snapshot.addListener(_changed);
    _scroll.addListener(_maybeOlder);
    unawaited(_first());
    // On the Mac, ready to type: autofocus loses to the agent's page under
    // this one, so ask for the focus once the chat is up.
    if (Platform.isMacOS) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
    _poll = Timer.periodic(const Duration(seconds: 2), (_) => _newer());
  }

  @override
  void dispose() {
    _poll?.cancel();
    widget.source.snapshot.removeListener(_changed);
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _first() async {
    try {
      final p = await widget.client.chat(widget.agentId);
      if (!mounted) return;
      setState(() {
        _messages
          ..clear()
          ..addAll(p.messages);
        _start = p.start;
        _end = p.end;
        _more = p.more;
        _loaded = true;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _newer() async {
    if (!_loaded) return;
    try {
      final p = await widget.client.chat(widget.agentId, from: _end);
      if (!mounted || p.end == _end) return;
      setState(() {
        _messages.addAll(p.messages);
        _end = p.end;
      });
    } catch (_) {
      // Keep what's on screen; the next tick tries again.
    }
  }

  /// Scrolled up to the oldest message loaded: the page before it.
  void _maybeOlder() {
    if (!_more || _loadingOlder) return;
    if (_scroll.position.pixels < _scroll.position.maxScrollExtent - 400) {
      return;
    }
    _loadingOlder = true;
    unawaited(() async {
      try {
        final p = await widget.client.chat(widget.agentId, before: _start);
        if (!mounted) return;
        setState(() {
          _messages.insertAll(0, p.messages);
          _start = p.start;
          _more = p.more;
        });
      } catch (_) {
      } finally {
        _loadingOlder = false;
      }
    }());
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() {
      _sending = true;
      _note = null;
    });
    final busy = _agent?.status == AgentStatus.running;
    final (id, err) = await widget.client.prompt(widget.agentId, text);
    if (!mounted) return;
    setState(() {
      _sending = false;
      if (id == null) {
        _note = err ?? 'failed';
      } else {
        _input.clear();
        _note = busy ? 'queued: it goes in when this turn ends' : null;
      }
    });
    _focus.requestFocus();
    if (_scroll.hasClients) {
      unawaited(
        _scroll.animateTo(
          0,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = _agent;
    final working = a?.status == AgentStatus.running;
    final status = switch (a?.status) {
      AgentStatus.running => 'working',
      AgentStatus.waiting => 'needs you',
      AgentStatus.idle => 'idle',
      AgentStatus.exited => 'ended',
      null => 'not on the deck',
      _ => a!.status.name,
    };
    return PickerFrame(
      key: const Key('chat'),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: PickerHeader(
                onBack: widget.onClose,
                title: a?.title ?? widget.agentId,
                subtitle: [
                  status,
                  if (a != null && a.folder.isNotEmpty) a.folder,
                ].join(' · '),
                pose: working ? CritterPose.think : CritterPose.wait,
              ),
            ),
            const SizedBox(width: 16),
            Pressable(
              onTap: () => widget.source.focus(widget.agentId),
              builder: (context, pressed) => Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Text(
                  'focus terminal ↗',
                  style: DeckHud.rm(
                    15,
                    pressed ? DeckHud.ink : DeckHud.accent,
                    weight: 700,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Expanded(child: _list(working)),
        const SizedBox(height: 12),
        _composer(working),
        if (_note case final n?) PickerNote(n),
      ],
    );
  }

  Widget _list(bool working) {
    if (_error != null && !_loaded) {
      return EmptyNotice(
        pose: CritterPose.error,
        title: "couldn't load the conversation",
        lines: ['tap to try again', _error!],
        onTap: () {
          setState(() => _error = null);
          unawaited(_first());
        },
      );
    }
    if (!_loaded) {
      return const EmptyNotice(pose: CritterPose.think, title: 'loading…');
    }
    if (_messages.isEmpty) {
      return const EmptyNotice(
        title: 'nothing said yet',
        lines: ['send it the first message below'],
      );
    }
    // Reversed: the newest at the bottom, where the list starts.
    final items = _messages.reversed.toList();
    return ListView.builder(
      controller: _scroll,
      reverse: true,
      padding: EdgeInsets.zero,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount: items.length + (working ? 1 : 0) + (_more ? 1 : 0),
      itemBuilder: (context, i) {
        if (working) {
          if (i == 0) return const _Working();
          i -= 1;
        }
        if (i == items.length) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Text(
              'scroll up for older messages…',
              textAlign: TextAlign.center,
              style: DeckHud.rm(14, DeckHud.dim),
            ),
          );
        }
        return _Bubble(items[i]);
      },
    );
  }

  Widget _composer(bool working) {
    return TextFieldTapRegion(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _focus.requestFocus,
              child: ListenableBuilder(
                listenable: Listenable.merge([_input, _focus]),
                builder: (context, _) => Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    color: DeckHud.panel,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: _focus.hasFocus ? DeckHud.accent : DeckHud.panel,
                    ),
                  ),
                  child: Stack(
                    children: [
                      if (_input.text.isEmpty)
                        IgnorePointer(
                          child: Text(
                            working
                                ? 'message (goes in when it finishes)'
                                : 'message',
                            style: DeckHud.rm(18, DeckHud.dim),
                          ),
                        ),
                      // Enter sends; shift+enter is a new line.
                      Focus(
                        onKeyEvent: (node, e) {
                          if (e is KeyDownEvent &&
                              e.logicalKey == LogicalKeyboardKey.enter &&
                              !HardwareKeyboard.instance.isShiftPressed) {
                            unawaited(_send());
                            return KeyEventResult.handled;
                          }
                          return KeyEventResult.ignored;
                        },
                        child: DeckField(
                          builder: (key) => EditableText(
                            key: key,
                            rendererIgnoresPointer: true,
                            controller: _input,
                            focusNode: _focus,
                            // On the Mac, ready to type as soon as it opens;
                            // on the tablet no keyboard pops up by itself.
                            autofocus: Platform.isMacOS,
                            style: DeckHud.rm(18, DeckHud.ink),
                            cursorColor: DeckHud.accent,
                            backgroundCursorColor: DeckHud.dim,
                            minLines: 1,
                            maxLines: 5,
                            keyboardType: TextInputType.multiline,
                            textInputAction: TextInputAction.newline,
                            onTapOutside: (_) => _focus.unfocus(),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 120,
            child: ChamferButton(
              label: _sending ? '…' : (working ? 'queue' : 'send'),
              onTap: _send,
            ),
          ),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.m);

  final ChatMessage m;

  @override
  Widget build(BuildContext context) {
    switch (m.role) {
      case 'user':
        return Padding(
          padding: const EdgeInsets.only(top: 18, bottom: 6, left: 80),
          child: Align(
            alignment: Alignment.centerRight,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: DeckHud.panel,
                borderRadius: BorderRadius.circular(12),
                border: const Border(
                  right: BorderSide(color: DeckHud.accent, width: 3),
                ),
              ),
              child: Text(m.text, style: DeckHud.rm(17, DeckHud.ink)),
            ),
          ),
        );
      case 'tool':
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Text(
            '▸ ${m.text}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: DeckHud.mono(size: 14, color: DeckHud.dim),
          ),
        );
      default:
        return Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 6, right: 40),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 4, right: 10),
                child: Text('●', style: DeckHud.rm(12, DeckHud.accent)),
              ),
              Expanded(
                child: Text(
                  m.text,
                  style: DeckHud.rm(17, DeckHud.ink).copyWith(height: 1.4),
                ),
              ),
            ],
          ),
        );
    }
  }
}

/// The agent is on a turn: a quiet line at the bottom.
class _Working extends StatelessWidget {
  const _Working();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Row(
      children: [
        CritterSprite(
          pose: CritterPose.think,
          width: 24,
          body: DeckHud.accent,
          cut: DeckHud.bg,
        ),
        const SizedBox(width: 10),
        Text('working…', style: DeckHud.rm(15, DeckHud.dim)),
      ],
    ),
  );
}
