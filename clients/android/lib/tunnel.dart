import 'dart:async';
import 'dart:io';

/// The deck from anywhere, through a Cloudflare Tunnel on the Mac whose two
/// hostnames carry raw TCP to agentctl (:7341) and deck-extras (:7342):
/// cloudflared's `tcp://` ingress, the protocol of `cloudflared access tcp`
/// (the bytes in WebSocket binary frames).
///
/// Each hostname gets a port on 127.0.0.1 here, and the app's usual
/// connection runs through it: TLS with the pairing certificate, the Mac's
/// certificate pinned by fingerprint. Cloudflare only relays encrypted bytes,
/// and only a paired device gets past the Mac.
class TunnelBridge {
  TunnelBridge(this.deckHost, this.extrasHost);

  final String deckHost;
  final String extrasHost;

  /// The loopback ports, once [start] is done.
  int? deckPort;
  int? extrasPort;

  Future<void>? _starting;

  bool get ready => deckPort != null && extrasPort != null;

  Future<void> start() => _starting ??= () async {
    deckPort = await _bridge(deckHost);
    extrasPort = await _bridge(extrasHost);
  }();

  /// `tunnel.txt`: "deck-host,extras-host" (the `tunnel` extra on Android,
  /// copied in with devicectl on the iPhone).
  static TunnelBridge? fromFile(String path) {
    try {
      final parts = File(path).readAsStringSync().trim().split(',');
      final host = RegExp(r'^[A-Za-z0-9.-]{1,253}$');
      if (parts.length == 2 && parts.every(host.hasMatch)) {
        return TunnelBridge(parts[0], parts[1]);
      }
    } catch (_) {}
    return null;
  }

  static Future<int> _bridge(String host) async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((sock) async {
      final WebSocket ws;
      try {
        ws = await WebSocket.connect(
          'wss://$host',
        ).timeout(const Duration(seconds: 8));
      } catch (_) {
        sock.destroy();
        return;
      }
      void closeBoth() {
        sock.destroy();
        unawaited(ws.close());
      }

      sock.listen(
        (d) {
          try {
            ws.add(d);
          } catch (_) {
            closeBoth();
          }
        },
        onDone: closeBoth,
        onError: (_) => closeBoth(),
        cancelOnError: true,
      );
      ws.listen(
        (d) {
          if (d is! List<int>) return;
          try {
            sock.add(d);
          } catch (_) {
            closeBoth();
          }
        },
        onDone: closeBoth,
        onError: (_) => closeBoth(),
        cancelOnError: true,
      );
    });
    return server.port;
  }
}
