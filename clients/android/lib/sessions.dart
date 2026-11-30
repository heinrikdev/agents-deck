import 'dart:async';

import 'package:agents_deck_ui/agents_deck_ui.dart';
import 'package:flutter/widgets.dart';

import 'extras.dart';
import 'new_agent.dart';
import 'picker_parts.dart';

/// "continue a session", as "new agent" goes: pick a folder of ~/projetos,
/// then one of the Claude conversations that ran there (newest first). It
/// shows its last prompt and reply; "continue" opens it again as an agent,
/// in an iTerm tab on the Mac.
///
/// Typing in the search looks through every conversation too (in every
/// folder, or the one open): its title and what was said, with the spot
/// it was said lit up.
class SessionsPicker extends StatefulWidget {
  const SessionsPicker({
    super.key,
    required this.client,
    required this.onClose,
    this.folder,
  });

  final ExtrasClient client;
  final VoidCallback onClose;

  /// Open straight on this folder's history ("continue a session" from
  /// "new agent").
  final String? folder;

  @override
  State<SessionsPicker> createState() => _SessionsPickerState();
}

class _SessionsPickerState extends State<SessionsPicker> {
  late Future<List<Project>> _projects = widget.client.projects();

  /// The folder picked, and its sessions.
  late String? _folder = widget.folder;
  late Future<List<Session>>? _sessions = widget.folder == null
      ? null
      : widget.client.sessions(folder: widget.folder);
  final _query = TextEditingController();
  final _focus = FocusNode();

  /// The one shown, and its full text (loading meanwhile).
  Session? _picked;
  Future<Session>? _detail;
  bool _continuing = false;
  bool _starting = false;
  String? _note;

  /// What was said, searched on the Mac: the words, and what came back.
  String _searched = '';
  Future<List<Session>>? _hits;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _query.addListener(_typed);
  }

  void _typed() {
    setState(() {});
    final q = _query.text.trim();
    if (q == _searched) return;
    _debounce?.cancel();
    if (q.length < 2) {
      setState(() {
        _searched = '';
        _hits = null;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 250), _search);
  }

  void _search() {
    if (!mounted) return;
    final q = _query.text.trim();
    setState(() {
      _searched = q;
      _hits = q.length < 2 ? null : widget.client.search(q, folder: _folder);
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    _focus.dispose();
    super.dispose();
  }

  List<Session> _filter(List<Session> all) => [
    for (final s in all)
      if (matchesQuery(
        _query.text,
        '${s.title} ${s.folder} ${s.branch} ${s.lastPrompt}',
      ))
        s,
  ];

  void _open(Session s) {
    _focus.unfocus();
    setState(() {
      _picked = s;
      _detail = widget.client.session(s.id);
      _note = null;
    });
  }

  void _backToList() => setState(() {
    _picked = null;
    _detail = null;
    _note = null;
  });

  void _openFolder(Project p) {
    _focus.unfocus();
    _query.clear();
    setState(() {
      _folder = p.name;
      _sessions = widget.client.sessions(folder: p.name);
      _note = null;
    });
  }

  /// A new agent in the folder shown, without going back to "new agent".
  Future<void> _startHere(String folder) async {
    _focus.unfocus();
    setState(() {
      _starting = true;
      _note = null;
    });
    final (id, err) = await widget.client.startAgent(folder);
    if (!mounted) return;
    if (id == null) {
      setState(() {
        _starting = false;
        _note = err ?? 'failed';
      });
      return;
    }
    widget.onClose();
  }

  void _backToFolders() {
    _query.clear();
    setState(() {
      _folder = null;
      _sessions = null;
      _hits = null;
      _searched = '';
    });
  }

  Future<void> _continue(Session s) async {
    setState(() {
      _continuing = true;
      _note = null;
    });
    final (id, err) = await widget.client.resume(s.id);
    if (!mounted) return;
    if (id == null) {
      setState(() {
        _continuing = false;
        _note = err ?? 'failed';
      });
      return;
    }
    widget.onClose();
  }

  @override
  Widget build(BuildContext context) {
    final picked = _picked, folder = _folder;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 160),
      child: picked != null
          ? KeyedSubtree(
              key: Key('session-${picked.id}'),
              child: _detailView(picked),
            )
          : folder == null
          ? KeyedSubtree(key: const Key('sessions-folders'), child: _folders())
          : KeyedSubtree(key: Key('sessions-of-$folder'), child: _list(folder)),
    );
  }

  Widget _folders() {
    return PickerFrame(
      children: [
        PickerHeader(
          onBack: widget.onClose,
          title: 'continue a session',
          subtitle: 'pick the folder it ran in, or search what was said',
          pose: CritterPose.read,
        ),
        const SizedBox(height: 18),
        PickerSearch(controller: _query, focus: _focus),
        const SizedBox(height: 14),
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
              // Folders with conversations first, the newest on top.
              final list =
                  [
                    for (final p in snap.data!)
                      if (matchesQuery(_query.text, p.name)) p,
                  ]..sort((a, b) {
                    final ta = a.lastSession, tb = b.lastSession;
                    if (ta == null || tb == null) {
                      return (ta == null ? 1 : 0) - (tb == null ? 1 : 0);
                    }
                    return tb.compareTo(ta);
                  });
              if (_hits != null) return _withHits(folders: list);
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
                  final n = p.sessions;
                  return PickerRow(
                    key: Key('session-folder-${p.name}'),
                    title: p.name,
                    sub: n == 0
                        ? 'no sessions yet'
                        : [
                            n == 1 ? '1 session' : '$n sessions',
                            if (p.lastSession case final t?)
                              'last ${agoText(t)}',
                          ].join(' · '),
                    label: n == 0 ? 'empty' : 'history',
                    labelDim: n == 0,
                    onTap: () => _openFolder(p),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _list(String folder) {
    return PickerFrame(
      children: [
        PickerHeader(
          onBack: _backToFolders,
          title: folder,
          subtitle: 'claude conversations in ~/projetos/$folder',
          pose: CritterPose.read,
        ),
        const SizedBox(height: 18),
        PickerSearch(controller: _query, focus: _focus),
        const SizedBox(height: 14),
        Expanded(
          child: FutureBuilder<List<Session>>(
            future: _sessions,
            builder: (context, snap) {
              if (snap.hasError) {
                return EmptyNotice(
                  pose: CritterPose.error,
                  title: "couldn't reach the mac",
                  lines: ['tap to try again', '${snap.error}'],
                  onTap: () => setState(
                    () => _sessions = widget.client.sessions(folder: folder),
                  ),
                );
              }
              if (!snap.hasData) {
                return const EmptyNotice(
                  pose: CritterPose.think,
                  title: 'looking…',
                );
              }
              if (snap.data!.isEmpty) {
                return EmptyNotice(
                  title: 'no sessions here',
                  lines: ['nothing ran in $folder yet'],
                  action: ChamferButton(
                    key: const Key('start-here'),
                    label: _starting ? 'Starting…' : '+ New agent here',
                    onTap: _starting ? () {} : () => _startHere(folder),
                  ),
                );
              }
              if (_hits != null) return _withHits();
              final list = _filter(snap.data!);
              if (list.isEmpty) {
                return EmptyNotice(
                  title: 'nothing found',
                  lines: ['no session matches "${_query.text.trim()}"'],
                );
              }
              return ListView.separated(
                padding: EdgeInsets.zero,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                itemCount: list.length + 1,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, i) {
                  if (i == 0) {
                    return PickerRow(
                      key: const Key('start-here'),
                      title: '+ New session here',
                      sub: 'a fresh claude in ~/projetos/$folder',
                      label: _starting ? 'starting…' : 'start',
                      onTap: _starting ? null : () => _startHere(folder),
                    );
                  }
                  final s = list[i - 1];
                  return PickerRow(
                    key: Key('session-row-${s.id}'),
                    title: s.title,
                    sub: [
                      if (s.modified case final t?) agoText(t),
                      if (s.folder != folder) s.folder,
                      if (s.lastPrompt.isNotEmpty) s.lastPrompt,
                    ].join(' · '),
                    label: s.agent != null ? 'on the deck' : 'open',
                    labelDim: s.agent != null,
                    onTap: () => _open(s),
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

  /// The search's answer: the folders whose name matches (on the first
  /// screen), then the conversations, each with where the words were.
  Widget _withHits({List<Project> folders = const []}) {
    return FutureBuilder<List<Session>>(
      future: _hits,
      builder: (context, snap) {
        final hits = snap.data;
        final rows = <Widget>[
          for (final p in folders)
            PickerRow(
              key: Key('session-folder-${p.name}'),
              title: p.name,
              sub: p.sessions == 1 ? '1 session' : '${p.sessions} sessions',
              label: p.sessions == 0 ? 'empty' : 'history',
              labelDim: p.sessions == 0,
              onTap: () => _openFolder(p),
            ),
          Padding(
            padding: EdgeInsets.only(top: folders.isEmpty ? 0 : 14, bottom: 2),
            child: Text(
              snap.hasError
                  ? "COULDN'T SEARCH: ${snap.error}"
                  : hits == null
                  ? 'SEARCHING THE CONVERSATIONS…'
                  : hits.isEmpty
                  ? 'NOT SAID IN ANY CONVERSATION'
                  : (hits.length == 1
                        ? 'IN 1 CONVERSATION'
                        : 'IN ${hits.length} CONVERSATIONS'),
              style: DeckHud.rm(
                14,
                DeckHud.dim,
                weight: 600,
              ).copyWith(letterSpacing: 2.5),
            ),
          ),
          for (final s in hits ?? const <Session>[])
            _HitRow(
              key: Key('search-hit-${s.id}'),
              s: s,
              showFolder: _folder == null || s.folder != _folder,
              onTap: () => _open(s),
            ),
        ];
        return ListView.separated(
          padding: EdgeInsets.zero,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          itemCount: rows.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (context, i) => rows[i],
        );
      },
    );
  }

  Widget _detailView(Session s) {
    final label = DeckHud.rm(
      15,
      DeckHud.dim,
      weight: 600,
    ).copyWith(letterSpacing: 2.5);
    final when = s.agent != null
        ? 'ON THE DECK'
        : (s.modified == null ? 'ENDED' : agoText(s.modified!).toUpperCase());
    return PickerFrame(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CardBackButton(
              onTap: _backToList,
              size: 52,
              ink: DeckHud.ink,
              outline: DeckHud.dim,
              pressedFill: DeckHud.ink,
              pressedInk: DeckHud.bg,
            ),
            const SizedBox(width: 20),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      border: Border.all(color: DeckHud.dim, width: 2),
                    ),
                    child: Text(
                      when,
                      style: DeckHud.rm(
                        15,
                        DeckHud.ink,
                        weight: 600,
                      ).copyWith(letterSpacing: 2.5),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    s.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: DeckHud.serif(52, DeckHud.ink).copyWith(height: 1),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    [s.folder, if (s.branch.isNotEmpty) s.branch].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: DeckHud.mono(size: 17, color: DeckHud.dim),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 26),
        Expanded(
          child: FutureBuilder<Session>(
            future: _detail,
            builder: (context, snap) {
              if (snap.hasError) {
                return EmptyNotice(
                  pose: CritterPose.error,
                  title: "couldn't load it",
                  lines: ['tap to try again', '${snap.error}'],
                  onTap: () =>
                      setState(() => _detail = widget.client.session(s.id)),
                );
              }
              final d = snap.data;
              final prompt = d?.prompt ?? s.lastPrompt;
              return ListView(
                padding: EdgeInsets.zero,
                children: [
                  if (s.hit case final h?) ...[
                    Text(
                      h.who == 'you' ? 'YOU SAID' : 'CLAUDE SAID',
                      style: label,
                    ),
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(18),
                      decoration: const BoxDecoration(
                        color: DeckHud.panel,
                        border: Border(
                          left: BorderSide(color: DeckHud.accent, width: 3),
                        ),
                      ),
                      child: Text.rich(
                        _lit(h.parts, DeckHud.rm(18, DeckHud.ink)),
                        style: DeckHud.rm(
                          18,
                          DeckHud.ink,
                        ).copyWith(height: 1.45),
                      ),
                    ),
                    const SizedBox(height: 26),
                  ],
                  Text('LAST PROMPT', style: label),
                  const SizedBox(height: 10),
                  Text(
                    prompt.isEmpty ? '—' : prompt,
                    maxLines: 6,
                    overflow: TextOverflow.ellipsis,
                    style: DeckHud.rm(19, DeckHud.ink).copyWith(height: 1.4),
                  ),
                  const SizedBox(height: 26),
                  Text('LAST REPLY', style: label),
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(18),
                    color: DeckHud.panel,
                    child: Text(
                      d == null
                          ? 'loading…'
                          : (d.reply.isEmpty ? '—' : d.reply),
                      style: DeckHud.mono(
                        size: 16,
                        color: d == null ? DeckHud.dim : DeckHud.ink,
                      ).copyWith(height: 1.45),
                    ),
                  ),
                  if (s.open) ...[
                    const SizedBox(height: 16),
                    Text(
                      'written to a moment ago: it may still be open in '
                      'another terminal',
                      style: DeckHud.mono(size: 15, color: DeckHud.accent),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
        if (_note case final n?) PickerNote(n),
        const SizedBox(height: 18),
        Row(
          children: [
            CardBackButton(
              onTap: _backToList,
              square: true,
              ink: DeckHud.ink,
              outline: DeckHud.dim,
              pressedFill: DeckHud.ink,
              pressedInk: DeckHud.bg,
            ),
            const SizedBox(width: 20),
            Expanded(
              child: Pressable(
                key: const Key('session-continue'),
                onTap: _continuing ? null : () => _continue(s),
                builder: (context, pressed) => Container(
                  height: 68,
                  alignment: Alignment.center,
                  color: pressed || _continuing
                      ? DeckHud.dim
                      : const Color(0xFFE8E4DC),
                  child: Text(
                    _continuing
                        ? 'OPENING…'
                        : (s.agent != null ? 'FOCUS TERMINAL' : 'CONTINUE'),
                    style: DeckHud.rm(
                      22,
                      DeckHud.bg,
                      weight: 700,
                    ).copyWith(letterSpacing: 3),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// [before, found, after] with the found words lit up.
TextSpan _lit(List<String> parts, TextStyle base) => TextSpan(
  children: [
    TextSpan(text: parts[0]),
    TextSpan(
      text: parts[1],
      style: base.copyWith(
        color: DeckHud.bg,
        backgroundColor: DeckHud.accent,
        fontWeight: FontWeight.w700,
      ),
    ),
    TextSpan(text: parts[2]),
  ],
);

/// A conversation the search found: its title (lit up where it matched),
/// where and when, and the line it was said in.
class _HitRow extends StatelessWidget {
  const _HitRow({
    super.key,
    required this.s,
    required this.showFolder,
    required this.onTap,
  });

  final Session s;
  final bool showFolder;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      builder: (context, pressed) {
        final ink = pressed ? DeckHud.bg : DeckHud.ink;
        final dim = pressed ? DeckHud.bg : DeckHud.dim;
        final titleStyle = DeckHud.rm(20, ink, weight: 600);
        final textStyle = DeckHud.rm(16, ink).copyWith(height: 1.4);
        return Container(
          padding: const EdgeInsets.fromLTRB(20, 12, 16, 14),
          decoration: BoxDecoration(
            color: pressed ? DeckHud.ink : DeckHud.panel,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text.rich(
                      s.titleHit == null
                          ? TextSpan(text: s.title)
                          : _lit(s.titleHit!, titleStyle),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: titleStyle,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    s.agent != null ? 'on the deck' : 'open',
                    style: DeckHud.mono(
                      size: 16,
                      color: pressed
                          ? DeckHud.bg
                          : (s.agent != null ? DeckHud.dim : DeckHud.accent),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                [
                  if (showFolder) s.folder,
                  if (s.modified case final t?) agoText(t),
                  if (s.hits > 1) 'said ${s.hits} times',
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: DeckHud.mono(size: 14, color: dim),
              ),
              if (s.hit case final h?) ...[
                const SizedBox(height: 8),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: h.who == 'you' ? 'you: ' : 'claude: ',
                        style: DeckHud.mono(size: 14, color: dim),
                      ),
                      _lit(h.parts, textStyle),
                    ],
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: textStyle,
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
