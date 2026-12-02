import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agents_deck_ui/agents_deck_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'battery.dart';

/// What deck-extras.py on the Mac serves on :7342: Claude usage (the week and
/// the per-model weeks, Fable on Max) and the Mac's CPU, memory, disk and the
/// time worked today.
@immutable
class Extras {
  const Extras({
    this.plan = '',
    this.week,
    this.fable,
    this.aiStale = false,
    this.aiAsOf,
    this.cpu,
    this.cpuHistory = const [],
    this.memUsed,
    this.memTotal,
    this.pressure,
    this.diskFree,
    this.diskTotal,
    this.workedSeconds,
    this.workedFirst,
    this.workedSessions,
    this.today,
    this.goal,
    this.fableToday,
    this.fableGoal,
    required this.fetchedAt,
  });

  final String plan;
  final Usage? week, fable;
  final bool aiStale;
  final DateTime? aiAsOf;
  final double? cpu;
  final List<double> cpuHistory;
  final int? memUsed, memTotal, pressure;
  final int? diskFree, diskTotal;

  /// Time today with a Claude agent running, when that began, and in how
  /// many sessions.
  final int? workedSeconds;
  final DateTime? workedFirst;
  final int? workedSessions;

  /// How much of the week went today, and the day's goal (what is left,
  /// spread over the days until the week resets, to end it at 100%).
  final int? today, goal;

  /// The same for Fable's week (Max only).
  final int? fableToday, fableGoal;
  final DateTime fetchedAt;

  static Map<String, dynamic> _obj(Object? v) =>
      v is Map ? v.cast<String, dynamic>() : const <String, dynamic>{};

  static DateTime? _epoch(Object? v) =>
      v is num ? DateTime.fromMillisecondsSinceEpoch((v * 1000).round()) : null;

  static Extras fromJson(Map<String, dynamic> j) {
    final ai = j['ai'] is Map ? _obj(j['ai']) : null;
    final mac = _obj(j['mac']);
    final mem = _obj(mac['mem']);
    final disk = _obj(mac['disk']);
    final worked = _obj(mac['worked']);
    Usage? fable;
    if (ai?['models'] case final List models) {
      for (final m in models) {
        if (m is Map && '${m['name']}'.toLowerCase().contains('fable')) {
          fable = Usage.fromJson(_obj(m));
        }
      }
    }
    return Extras(
      plan: ai?['plan'] is String ? ai!['plan'] as String : '',
      week: ai?['week'] is Map ? Usage.fromJson(_obj(ai!['week'])) : null,
      fable: fable,
      aiStale: ai?['stale'] == true,
      aiAsOf: _epoch(ai?['asOf']),
      cpu: (mac['cpu'] as num?)?.toDouble(),
      cpuHistory: [
        if (mac['cpuHistory'] case final List h)
          for (final v in h)
            if (v is num) v.toDouble(),
      ],
      memUsed: (mem['used'] as num?)?.toInt(),
      memTotal: (mem['total'] as num?)?.toInt(),
      pressure: (mem['pressure'] as num?)?.toInt(),
      diskFree: (disk['free'] as num?)?.toInt(),
      diskTotal: (disk['total'] as num?)?.toInt(),
      workedSeconds: (worked['seconds'] as num?)?.toInt(),
      workedFirst: _epoch(worked['first']),
      workedSessions: (worked['sessions'] as num?)?.toInt(),
      today: (_obj(ai?['today'])['percent'] as num?)?.round(),
      goal: (_obj(ai?['today'])['goal'] as num?)?.round(),
      fableToday: (_obj(ai?['fableToday'])['percent'] as num?)?.round(),
      fableGoal: (_obj(ai?['fableToday'])['goal'] as num?)?.round(),
      fetchedAt: DateTime.now(),
    );
  }
}

@immutable
class Usage {
  const Usage({this.percent, this.resetsAt});

  final int? percent;
  final DateTime? resetsAt;

  static Usage fromJson(Map<String, dynamic> j) => Usage(
    percent: (j['percent'] as num?)?.round(),
    resetsAt: j['resetsAt'] is String
        ? DateTime.tryParse(j['resetsAt'] as String)
        : null,
  );
}

/// Polls deck-extras every few seconds, with the tablet's own pairing
/// certificate, over the same route as the deck (USB cable or Wi-Fi).
class ExtrasClient {
  ExtrasClient(this.loadConfig, {int Function()? port})
    : _port = port ?? (() => ExtrasClient.port);

  final (AgentsConfig?, String?) Function() loadConfig;

  /// deck-extras' port on the deck's host for the current route (another
  /// one through the tunnel's bridge).
  final int Function() _port;
  final extras = ValueNotifier<Extras?>(null);

  static const port = 7342;

  HttpClient? _client;
  String? _clientKey;
  bool _busy = false;

  void start() {
    unawaited(_tick());
    Timer.periodic(const Duration(seconds: 4), (_) => _tick());
  }

  Future<void> _tick() async {
    if (_busy) return;
    _busy = true;
    try {
      final (cfg, _) = loadConfig();
      if (cfg == null) return;
      final uri = _uri(cfg, '/v1/extras');
      final req = await _clientFor(
        cfg,
      ).getUrl(uri).timeout(const Duration(seconds: 5));
      final res = await req.close().timeout(const Duration(seconds: 5));
      if (res.statusCode != 200) {
        debugPrint('extras: HTTP ${res.statusCode}');
        await res.drain<void>();
        return;
      }
      final body = await res.transform(utf8.decoder).join();
      final j = jsonDecode(body);
      if (j is Map<String, dynamic>) extras.value = Extras.fromJson(j);
    } catch (e) {
      // Keep the last numbers; the panels say how old they are.
      debugPrint('extras: $e');
    } finally {
      _busy = false;
    }
  }

  /// `GET /v1/projects`: the folders of ~/projetos, most recently changed
  /// first.
  Future<List<Project>> projects() async {
    final (cfg, why) = loadConfig();
    if (cfg == null) throw StateError(why ?? 'not paired');
    final req = await _clientFor(cfg)
        .getUrl(cfg.url.replace(port: _port(), path: '/v1/projects'))
        .timeout(const Duration(seconds: 5));
    final res = await req.close().timeout(const Duration(seconds: 5));
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode != 200) throw StateError('HTTP ${res.statusCode}');
    final j = jsonDecode(body);
    return [
      if (j is Map && j['projects'] is List)
        for (final p in j['projects'] as List)
          if (p is Map && p['name'] is String)
            Project(
              name: p['name'] as String,
              git: p['git'] == true,
              sessions: (p['sessions'] as num?)?.toInt() ?? 0,
              lastSession: p['lastSession'] is num
                  ? DateTime.fromMillisecondsSinceEpoch(
                      ((p['lastSession'] as num) * 1000).round(),
                    )
                  : null,
              changed: p['changed'] is num
                  ? DateTime.fromMillisecondsSinceEpoch(
                      ((p['changed'] as num) * 1000).round(),
                    )
                  : null,
            ),
    ];
  }

  /// `POST /v1/new {"name"}`: starts Claude in `~/projetos/<name>`; the new
  /// agent's id, or why it didn't start.
  /// With [create], makes the folder first (a new project).
  Future<(String? id, String? error)> startAgent(
    String name, {
    bool create = false,
  }) => _post('/v1/new', {'name': name, if (create) 'create': true});

  /// `GET <path>` on deck-extras, decoded.
  Future<Object?> _get(String path, [Map<String, String>? query]) async {
    final (cfg, why) = loadConfig();
    if (cfg == null) throw StateError(why ?? 'not paired');
    final req = await _clientFor(
      cfg,
    ).getUrl(_uri(cfg, path, query)).timeout(const Duration(seconds: 5));
    final res = await req.close().timeout(const Duration(seconds: 10));
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode != 200) throw StateError('HTTP ${res.statusCode}');
    return jsonDecode(body);
  }

  /// `POST <path>` with a JSON body: the agent's id, or why not.
  Future<(String? id, String? error)> _post(
    String path,
    Map<String, Object?> body,
  ) async {
    try {
      final (cfg, why) = loadConfig();
      if (cfg == null) return (null, why ?? 'not paired');
      final req = await _clientFor(
        cfg,
      ).postUrl(_uri(cfg, path)).timeout(const Duration(seconds: 5));
      // With its length (not chunked): deck-extras reads Content-Length.
      final bytes = utf8.encode(jsonEncode(body));
      req.headers.contentType = ContentType.json;
      req.contentLength = bytes.length;
      req.add(bytes);
      final res = await req.close().timeout(const Duration(seconds: 40));
      final text = await res.transform(utf8.decoder).join();
      Object? j;
      try {
        j = jsonDecode(text);
      } catch (_) {}
      if (res.statusCode == 200) {
        return (j is Map && j['id'] is String ? j['id'] as String : '', null);
      }
      return (
        null,
        j is Map && j['error'] is String
            ? j['error'] as String
            : 'HTTP ${res.statusCode}',
      );
    } catch (e) {
      return (null, '$e');
    }
  }

  /// `GET /v1/sessions`: Claude's conversations on the Mac, newest first;
  /// with [folder], every one of that folder of ~/projetos.
  Future<List<Session>> sessions({String? folder}) async {
    final j = await _get('/v1/sessions', {'folder': ?folder});
    return [
      if (j is Map && j['sessions'] is List)
        for (final x in j['sessions'] as List)
          if (x is Map) Session.fromJson(x.cast<String, dynamic>()),
    ];
  }

  /// `GET /v1/search?q=`: conversations whose title or what was said has
  /// [query] (accents and case aside), in every folder or only [folder].
  Future<List<Session>> search(String query, {String? folder}) async {
    final j = await _get('/v1/search', {'q': query, 'folder': ?folder});
    return [
      if (j is Map && j['sessions'] is List)
        for (final x in j['sessions'] as List)
          if (x is Map) Session.fromJson(x.cast<String, dynamic>()),
    ];
  }

  /// `GET /v1/sessions/<id>`: one, with its last prompt and reply.
  Future<Session> session(String id) async {
    final j = await _get('/v1/sessions/$id');
    if (j is! Map) throw StateError('bad answer');
    return Session.fromJson(j.cast<String, dynamic>());
  }

  /// `POST /v1/resume {"id"}`: continues a conversation as an agent.
  Future<(String? id, String? error)> resume(String id) =>
      _post('/v1/resume', {'id': id});

  /// `GET /v1/chat/<agent>`: its conversation, the latest page; [from]: only
  /// what came after that byte (polling), [before]: the page before it.
  Future<ChatPage> chat(String agentId, {int? from, int? before}) async {
    final j = await _get('/v1/chat/$agentId', {
      'from': ?from?.toString(),
      'before': ?before?.toString(),
    });
    if (j is! Map) throw StateError('bad answer');
    return ChatPage.fromJson(j.cast<String, dynamic>());
  }

  /// `POST /v1/rename {"id", "name"}`: renames an agent with Claude's
  /// /rename, checking it took.
  Future<(String? id, String? error)> rename(String agentId, String name) =>
      _post('/v1/rename', {'id': agentId, 'name': name});

  /// `POST /v1/prompt {"id", "text"}`: sends the agent a message (typed in
  /// now, or queued until its turn ends).
  Future<(String? id, String? error)> prompt(String agentId, String text) =>
      _post('/v1/prompt', {'id': agentId, 'text': text});

  /// `POST /v1/focus {"id"}`: brings an agent's terminal up on the Mac, or
  /// opens an iTerm tab for one no terminal shows.
  Future<(String? id, String? error)> focus(String agentId) =>
      _post('/v1/focus', {'id': agentId});

  /// `POST /v1/stop {"id"}`: stops an agent (the deck's dismiss wants admin,
  /// which the tablet doesn't have).
  Future<(String? id, String? error)> stop(String agentId) =>
      _post('/v1/stop', {'id': agentId});

  /// deck-extras' address: next to agentctl on this Mac (its unix socket,
  /// extras.sock beside agentd.sock), else port 7342 of the deck's host.
  Uri _uri(AgentsConfig cfg, String path, [Map<String, String>? query]) =>
      cfg.isLocal
      ? Uri(
          scheme: 'http',
          host: 'localhost',
          path: path,
          queryParameters: query,
        )
      : cfg.url.replace(port: _port(), path: path, queryParameters: query);

  HttpClient _clientFor(AgentsConfig cfg) {
    final key = cfg.socketPath ?? '${cfg.cert}${cfg.key}';
    if (_client != null && key == _clientKey) return _client!;
    _client?.close(force: true);
    _clientKey = key;
    if (cfg.socketPath case final agentd?) {
      final sock = '${File(agentd).parent.path}/extras.sock';
      return _client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 4)
        ..connectionFactory = (uri, proxyHost, proxyPort) =>
            Socket.startConnect(
              InternetAddress(sock, type: InternetAddressType.unix),
              0,
            );
    }
    final ctx = SecurityContext(withTrustedRoots: false)
      ..setTrustedCertificatesBytes(utf8.encode(cfg.ca))
      ..useCertificateChainBytes(utf8.encode(cfg.cert))
      ..usePrivateKeyBytes(utf8.encode(cfg.key));
    // The Mac answers with the deck listener's certificate: the same pin as
    // the deck itself.
    return _client = HttpClient(context: ctx)
      ..connectionTimeout = const Duration(seconds: 4)
      ..badCertificateCallback = (cert, host, port) {
        final fp = cfg.fingerprint;
        return fp != null && fingerprintMatches(cert.der, fp);
      };
  }
}

/// A Claude conversation on the Mac.
@immutable
class Session {
  const Session({
    required this.id,
    this.title = '',
    this.folder = '',
    this.branch = '',
    this.lastPrompt = '',
    this.modified,
    this.agent,
    this.open = false,
    this.prompt = '',
    this.reply = '',
    this.titleHit,
    this.hit,
    this.hits = 0,
  });

  final String id, title, folder, branch, lastPrompt;

  /// From a search: the title cut around the words found ([before, found,
  /// after]), when they're in it.
  final List<String>? titleHit;

  /// From a search: where they were said last.
  final SearchHit? hit;

  /// From a search: how many times they were said.
  final int hits;
  final DateTime? modified;

  /// The agent running it on the deck now, if any.
  final String? agent;

  /// Written to in the last couple of minutes: maybe open somewhere else.
  final bool open;

  /// Its last prompt and reply in full (only from `session`).
  final String prompt, reply;

  static Session fromJson(Map<String, dynamic> j) => Session(
    id: '${j['id'] ?? ''}',
    title: '${j['title'] ?? ''}',
    folder: '${j['folder'] ?? ''}',
    branch: '${j['branch'] ?? ''}',
    lastPrompt: '${j['lastPrompt'] ?? ''}',
    modified: j['modified'] is num
        ? DateTime.fromMillisecondsSinceEpoch(
            ((j['modified'] as num) * 1000).round(),
          )
        : null,
    agent: j['agent'] is String ? j['agent'] as String : null,
    open: j['open'] == true,
    prompt: '${j['prompt'] ?? ''}',
    reply: '${j['reply'] ?? ''}',
    titleHit: _three(j['titleHit']),
    hit: j['hit'] is Map
        ? SearchHit.fromJson((j['hit'] as Map).cast<String, dynamic>())
        : null,
    hits: j['hits'] is int ? j['hits'] as int : 0,
  );
}

List<String>? _three(Object? x) =>
    x is List && x.length == 3 ? [for (final p in x) '$p'] : null;

/// Where a search found its words in a conversation: who said it, and the
/// text around it ([before, found, after]).
@immutable
class SearchHit {
  const SearchHit({required this.who, required this.parts});

  /// "you" or "claude".
  final String who;
  final List<String> parts;

  static SearchHit? fromJson(Map<String, dynamic> j) {
    final parts = _three(j['parts']);
    if (parts == null) return null;
    return SearchHit(who: '${j['who'] ?? ''}', parts: parts);
  }
}

/// A folder of ~/projetos on the Mac.
@immutable
class Project {
  const Project({
    required this.name,
    this.git = false,
    this.changed,
    this.sessions = 0,
    this.lastSession,
  });

  final String name;
  final bool git;
  final DateTime? changed;

  /// Claude conversations that ran in it, and when the newest one did.
  final int sessions;
  final DateTime? lastSession;
}

// --- The side panels -------------------------------------------------------

const _muted = Color(0xFF9A968C);
const _segOff = Color(0xFF2A2925);
const _gib = 1024 * 1024 * 1024;

Color _level(num? p) => p != null && p >= 80 ? DeckHud.accent : DeckHud.ink;

String _hhmm(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// "resets today 16:30", "resets wed 12:00".
String _renews(DateTime? t) {
  if (t == null) return '';
  final l = t.toLocal();
  final now = DateTime.now();
  const days = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];
  final sameDay =
      l.year == now.year && l.month == now.month && l.day == now.day;
  return 'resets ${sameDay ? 'today' : days[l.weekday - 1]} ${_hhmm(l)}';
}

/// "5h 12m", "38m", "—".
String _duration(int? s) {
  if (s == null) return '—';
  final h = s ~/ 3600, m = (s % 3600) ~/ 60;
  return h > 0 ? '${h}h ${m.toString().padLeft(2, '0')}m' : '${m}m';
}

String _gb(int? bytes) => bytes == null ? '—' : '${(bytes / _gib).round()} GB';

TextStyle get _label =>
    DeckHud.rm(14, _muted, weight: 700).copyWith(letterSpacing: 2.2);
TextStyle get _sub => DeckHud.mono(size: 14, color: _muted);

/// A big number over a 20-segment bar (optional), with a line under it.
class _Meter extends StatelessWidget {
  const _Meter({
    required this.label,
    required this.value,
    this.percent,
    this.sub = '',
    this.graph,
    this.bar = true,
    this.tint,
  });

  final String label, value, sub;
  final num? percent;
  final Widget? graph;
  final bool bar;

  /// The colour instead of grey/orange by [percent].
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final p = percent?.clamp(0, 100);
    final on = p == null ? 0 : (p / 5).round();
    final color = tint ?? _level(percent);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label.toUpperCase(), style: _label),
        const SizedBox(height: 4),
        Text(
          value,
          style: DeckHud.rm(38, value == '—' ? _muted : color, weight: 700),
        ),
        const SizedBox(height: 6),
        if (graph != null) ...[graph!, const SizedBox(height: 6)],
        if (bar) ...[
          Row(
            children: [
              for (var i = 0; i < 20; i++) ...[
                if (i > 0) const SizedBox(width: 2),
                Expanded(
                  child: Container(height: 10, color: i < on ? color : _segOff),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
        ],
        Text(sub, style: _sub, maxLines: 1, overflow: TextOverflow.ellipsis),
      ],
    );
  }
}

/// Today's share of a week, against the day's goal: the bar is the way to
/// the goal, orange once past it (at that pace the week runs out before it
/// resets).
Widget _today(String label, int? today, int? goal, {String empty = ''}) =>
    _Meter(
      label: label,
      value: today == null ? '—' : '$today%',
      percent: today == null || (goal ?? 0) <= 0 ? null : today * 100 / goal!,
      tint: today != null && goal != null && today > goal
          ? DeckHud.accent
          : DeckHud.ink,
      sub: today == null
          ? empty
          : goal == null
          ? ''
          : 'daily goal $goal%',
    );

class _Panel extends StatelessWidget {
  const _Panel({
    required this.title,
    this.chip,
    required this.children,
    this.footer = '',
  });

  final String title, footer;
  final String? chip;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(26, 40, 26, 34),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                title,
                style: DeckHud.rm(
                  16,
                  DeckHud.ink,
                  weight: 700,
                ).copyWith(letterSpacing: 2.5),
              ),
              const Spacer(),
              if (chip case final c? when c.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  color: DeckHud.accent,
                  child: Text(
                    c.toUpperCase(),
                    style: DeckHud.rm(12, DeckHud.bg, weight: 700),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 30),
          ...children,
          const Spacer(),
          // One line: a long one (the battery while charging) shrinks a bit.
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(footer, style: _sub, maxLines: 1, softWrap: false),
          ),
        ],
      ),
    );
  }
}

String _age(Extras? x) {
  if (x == null) return 'connecting to the mac…';
  if (DateTime.now().difference(x.fetchedAt).inSeconds > 20) {
    return 'offline since ${_hhmm(x.fetchedAt)}';
  }
  return '';
}

/// Left: Claude's week and Fable's week.
class AiPanel extends StatelessWidget {
  const AiPanel({super.key, required this.extras, required this.battery});

  final ValueListenable<Extras?> extras;

  /// This device's battery: the footer, in place of when usage was read.
  final ValueListenable<Battery?> battery;

  @override
  Widget build(BuildContext context) {
    return _Ticker(
      child: ValueListenableBuilder<Extras?>(
        valueListenable: _Both(extras, battery),
        builder: (context, x, _) {
          final week = x?.week, fable = x?.fable;
          final max = (x?.plan ?? '').toLowerCase().contains('max');
          var footer = _age(x);
          final b = battery.value;
          if (footer.isEmpty && b != null) {
            footer = b.text;
          } else if (footer.isEmpty && x != null) {
            footer = x.aiStale
                ? 'usage at ${x.aiAsOf == null ? '–' : _hhmm(x.aiAsOf!)} (stale)'
                : x.aiAsOf == null
                ? 'no active claude login'
                : 'usage at ${_hhmm(x.aiAsOf!)}';
          }
          return _Panel(
            title: 'CLAUDE',
            chip: x?.plan,
            footer: footer,
            children: [
              _today('today', x?.today, x?.goal),
              const SizedBox(height: 30),
              _Meter(
                label: 'week',
                value: week?.percent == null ? '—' : '${week!.percent}%',
                percent: week?.percent,
                sub: _renews(week?.resetsAt),
              ),
              const SizedBox(height: 30),
              _today(
                'fable today',
                x?.fableToday,
                x?.fableGoal,
                empty: max ? 'no limit reported' : 'shows on the max plan',
              ),
              const SizedBox(height: 30),
              _Meter(
                label: 'fable week',
                value: fable?.percent == null ? '—' : '${fable!.percent}%',
                percent: fable?.percent,
                sub: fable != null
                    ? _renews(fable.resetsAt)
                    : max
                    ? 'no limit reported'
                    : 'shows on the max plan',
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Right: the Mac's CPU (with the last minutes), memory, free disk and the
/// time Claude worked today.
class MacPanel extends StatelessWidget {
  const MacPanel({
    super.key,
    required this.extras,
    this.onNewAgent,
    this.onContinue,
  });

  final ValueListenable<Extras?> extras;

  /// The "+ New agent" button under the time worked; null hides it.
  final VoidCallback? onNewAgent;

  /// The "or continue a session" link under it; null hides it.
  final VoidCallback? onContinue;

  @override
  Widget build(BuildContext context) {
    return _Ticker(
      child: ValueListenableBuilder<Extras?>(
        valueListenable: extras,
        builder: (context, x, _) {
          final used = x?.memUsed, total = x?.memTotal;
          final memPct = used != null && total != null && total > 0
              ? used * 100 / total
              : null;
          final free = x?.diskFree, disk = x?.diskTotal;
          return _Panel(
            title: 'MAC',
            footer: _age(x),
            children: [
              _Meter(
                label: 'cpu',
                value: x?.cpu == null ? '—' : '${x!.cpu!.round()}%',
                percent: x?.cpu,
                graph: SizedBox(
                  height: 44,
                  width: double.infinity,
                  child: CustomPaint(
                    painter: _Spark(x?.cpuHistory ?? const []),
                  ),
                ),
                sub: 'last few minutes',
              ),
              const SizedBox(height: 24),
              _Meter(
                label: 'memory',
                value: _gb(used),
                percent: memPct,
                sub: total == null
                    ? ''
                    : 'of ${_gb(total)}'
                          '${x?.pressure == null ? '' : ' · pressure ${x!.pressure}%'}',
              ),
              const SizedBox(height: 24),
              _Meter(
                label: 'free disk',
                value: _gb(free),
                // The bar fills with what's used: orange from 80% full.
                percent: free == null || disk == null || disk == 0
                    ? null
                    : 100 - free * 100 / disk,
                sub: disk == null ? '' : 'of ${_gb(disk)}',
              ),
              const SizedBox(height: 24),
              _Meter(
                label: 'worked today',
                value: _duration(x?.workedSeconds),
                bar: false,
                sub: x?.workedFirst == null
                    ? 'ai running'
                    : 'ai since ${_hhmm(x!.workedFirst!)}',
              ),
              if (onNewAgent case final tap?) ...[
                const SizedBox(height: 26),
                ChamferButton(
                  key: const Key('new-agent-button'),
                  label: '+ New agent',
                  onTap: tap,
                ),
              ],
              if (onContinue case final tap?) ...[
                const SizedBox(height: 12),
                _QuietLink(
                  key: const Key('continue-button'),
                  lead: 'or ',
                  action: 'continue a session',
                  onTap: tap,
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// The quieter choice under a button: dim words, the action in orange
/// ("or continue a session").
class _QuietLink extends StatelessWidget {
  const _QuietLink({
    super.key,
    required this.lead,
    required this.action,
    required this.onTap,
  });

  final String lead, action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      builder: (context, pressed) => Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 8),
        alignment: Alignment.center,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: lead, style: DeckHud.rm(15, _muted)),
                TextSpan(
                  text: action,
                  style: DeckHud.rm(
                    15,
                    pressed ? DeckHud.ink : DeckHud.accent,
                    weight: 700,
                  ),
                ),
              ],
            ),
            maxLines: 1,
          ),
        ),
      ),
    );
  }
}

/// A button shaped like Raiget's: a thin outline with the top-right and
/// bottom-left corners cut.
class ChamferButton extends StatelessWidget {
  const ChamferButton({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      builder: (context, pressed) => CustomPaint(
        painter: _Chamfer(
          fill: pressed ? DeckHud.accent : const Color(0xFF14110F),
          stroke: DeckHud.accent,
        ),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 12),
          alignment: Alignment.center,
          // One line always: a long label shrinks a little instead.
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              maxLines: 1,
              style: DeckHud.rm(
                17,
                pressed ? DeckHud.bg : DeckHud.ink,
                weight: 700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A box with its top-right and bottom-left corners cut at 45°.
class _Chamfer extends CustomPainter {
  _Chamfer({required this.fill, required this.stroke});

  final Color fill, stroke;
  static const cut = 12.0;
  static const width = 2.0;

  @override
  void paint(Canvas canvas, Size size) {
    const h = width / 2;
    final w = size.width, ht = size.height;
    final path = Path()
      ..moveTo(h, h)
      ..lineTo(w - cut, h)
      ..lineTo(w - h, cut)
      ..lineTo(w - h, ht - h)
      ..lineTo(cut, ht - h)
      ..lineTo(h, ht - cut)
      ..close();
    canvas.drawPath(path, Paint()..color = fill);
    canvas.drawPath(
      path,
      Paint()
        ..color = stroke
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeJoin = StrokeJoin.miter,
    );
  }

  @override
  bool shouldRepaint(_Chamfer old) => old.fill != fill || old.stroke != stroke;
}

/// CPU history, newest at the right, 0 to 100%.
class _Spark extends CustomPainter {
  _Spark(this.values);

  final List<double> values;
  static const slots = 90;

  @override
  void paint(Canvas canvas, Size size) {
    final base = Paint()
      ..color = _segOff
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(0, size.height),
      Offset(size.width, size.height),
      base,
    );
    if (values.length < 2) return;
    final dx = size.width / (slots - 1);
    Offset at(int i) => Offset(
      size.width - (values.length - 1 - i) * dx,
      size.height * (1 - values[i].clamp(0, 100) / 100),
    );
    final line = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < values.length; i++) {
      line.lineTo(at(i).dx, at(i).dy);
    }
    final fill = Path.from(line)
      ..lineTo(size.width, size.height)
      ..lineTo(at(0).dx, size.height)
      ..close();
    final color = _level(values.last);
    canvas.drawPath(fill, Paint()..color = color.withValues(alpha: 0.14));
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_Spark old) => old.values != values;
}

/// Rebuilds its child every 10 s, so "offline since" shows up even when
/// nothing new arrives.
class _Ticker extends StatefulWidget {
  const _Ticker({required this.child});

  final Widget child;

  @override
  State<_Ticker> createState() => _TickerState();
}

class _TickerState extends State<_Ticker> {
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 10), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      KeyedSubtree(key: UniqueKey(), child: widget.child);
}

/// [extras]' value, notifying when either it or [other] changes.
class _Both extends ChangeNotifier implements ValueListenable<Extras?> {
  _Both(this.extras, this.other);

  final ValueListenable<Extras?> extras;
  final Listenable other;

  @override
  Extras? get value => extras.value;

  @override
  void addListener(VoidCallback listener) {
    extras.addListener(listener);
    other.addListener(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    extras.removeListener(listener);
    other.removeListener(listener);
  }
}

/// One message of an agent's conversation: yours ("user"), Claude's reply
/// ("assistant"), or a tool it ran ("tool", one line).
@immutable
class ChatMessage {
  const ChatMessage({required this.role, required this.text, this.at});

  factory ChatMessage.fromJson(Map<String, dynamic> j) => ChatMessage(
    role: j['role'] as String? ?? 'assistant',
    text: j['text'] as String? ?? '',
    at: DateTime.tryParse(j['ts'] as String? ?? '')?.toLocal(),
  );

  final String role;
  final String text;
  final DateTime? at;
}

/// A page of the conversation: bytes [start, end) of the transcript.
@immutable
class ChatPage {
  const ChatPage({
    required this.messages,
    required this.start,
    required this.end,
    required this.more,
  });

  factory ChatPage.fromJson(Map<String, dynamic> j) => ChatPage(
    messages: [
      for (final m in (j['messages'] as List? ?? const []))
        if (m is Map) ChatMessage.fromJson(m.cast<String, dynamic>()),
    ],
    start: (j['start'] as num?)?.toInt() ?? 0,
    end: (j['end'] as num?)?.toInt() ?? 0,
    more: j['more'] == true,
  );

  final List<ChatMessage> messages;
  final int start;
  final int end;

  /// Older messages before [start].
  final bool more;
}
