import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models/protocol_message.dart';

/// UDP LAN beacon broadcaster & listener so players on the same Wi-Fi network
/// discover active Photo Roulette lobbies automatically without typing IPs.
class LanDiscoveryService {
  static const int discoveryPort = 45678;
  static const String multicastGroup = '239.255.42.99';
  static const Duration broadcastInterval = Duration(milliseconds: 1200);
  static const Duration lobbyTimeout = Duration(seconds: 5);

  RawDatagramSocket? _broadcastSocket;
  Timer? _broadcastTimer;

  RawDatagramSocket? _listenSocket;
  Timer? _pruneTimer;
  StreamController<List<DiscoveredLobby>>? _lobbiesController;
  final Map<String, DiscoveredLobby> _discovered = {};

  /// Returns the most likely local Wi-Fi IPv4 address for LAN peers to reach.
  static Future<String> resolveLocalIpv4() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );

      String? fallback;
      for (final iface in interfaces) {
        final lowerName = iface.name.toLowerCase();
        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (addr.isLoopback || ip.startsWith('169.254.')) continue;
          // Prefer typical Wi-Fi / LAN interface names.
          if (lowerName.startsWith('en') || lowerName.startsWith('wlan')) {
            if (_isPrivateIpv4(ip)) return ip;
          }
          if (_isPrivateIpv4(ip)) {
            fallback ??= ip;
          }
        }
      }
      if (fallback != null) return fallback;
    } catch (_) {}
    return '127.0.0.1';
  }

  static bool _isPrivateIpv4(String ip) {
    if (ip.startsWith('192.168.') || ip.startsWith('10.')) return true;
    final parts = ip.split('.');
    if (parts.length == 4 && parts[0] == '172') {
      final second = int.tryParse(parts[1]) ?? -1;
      if (second >= 16 && second <= 31) return true;
    }
    return false;
  }

  Future<void> startBroadcasting(DiscoveredLobby Function() beaconBuilder) async {
    await stopBroadcasting();
    try {
      final socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        0,
        reuseAddress: true,
      );
      socket.broadcastEnabled = true;
      _broadcastSocket = socket;

      void sendNow() {
        final s = _broadcastSocket;
        if (s == null) return;
        try {
          final payload = utf8.encode(jsonEncode(beaconBuilder().toBeaconJson()));
          s.send(payload, InternetAddress('255.255.255.255'), discoveryPort);
          s.send(payload, InternetAddress(multicastGroup), discoveryPort);
        } catch (_) {}
      }

      sendNow();
      _broadcastTimer = Timer.periodic(broadcastInterval, (_) => sendNow());
    } catch (e) {
      debugPrint('LAN-Broadcast konnte nicht gestartet werden: $e');
    }
  }

  Future<void> stopBroadcasting() async {
    _broadcastTimer?.cancel();
    _broadcastTimer = null;
    _broadcastSocket?.close();
    _broadcastSocket = null;
  }

  Stream<List<DiscoveredLobby>> listenForLobbies() {
    unawaited(stopListening());
    _discovered.clear();
    _lobbiesController = StreamController<List<DiscoveredLobby>>.broadcast();
    unawaited(_startListenSocket());
    return _lobbiesController!.stream;
  }

  Future<void> _startListenSocket() async {
    try {
      final socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        discoveryPort,
        reuseAddress: true,
        reusePort: !Platform.isAndroid && !Platform.isWindows,
      );
      socket.broadcastEnabled = true;
      try {
        socket.joinMulticast(InternetAddress(multicastGroup));
      } catch (_) {}

      _listenSocket = socket;
      socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final dg = socket.receive();
        if (dg == null) return;
        try {
          final raw = utf8.decode(dg.data);
          final json = jsonDecode(raw);
          if (json is! Map<String, dynamic>) return;
          final lobby = DiscoveredLobby.tryFromBeaconJson(
            json,
            fallbackIp: dg.address.address,
            nowMs: DateTime.now().millisecondsSinceEpoch,
          );
          if (lobby == null) return;
          _discovered[lobby.lobbyId] = lobby;
          _emitLobbies();
        } catch (_) {}
      });

      _pruneTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        final cutoff = DateTime.now().millisecondsSinceEpoch -
            lobbyTimeout.inMilliseconds;
        final before = _discovered.length;
        _discovered.removeWhere((_, v) => v.lastSeenMs < cutoff);
        if (_discovered.length != before) {
          _emitLobbies();
        }
      });
    } catch (e) {
      debugPrint('LAN-Discovery Listener Fehler: $e');
    }
  }

  void _emitLobbies() {
    final controller = _lobbiesController;
    if (controller == null || controller.isClosed) return;
    final list = _discovered.values.toList()
      ..sort((a, b) => b.lastSeenMs.compareTo(a.lastSeenMs));
    controller.add(list);
  }

  Future<void> stopListening() async {
    _pruneTimer?.cancel();
    _pruneTimer = null;
    _listenSocket?.close();
    _listenSocket = null;
    _discovered.clear();
    await _lobbiesController?.close();
    _lobbiesController = null;
  }

  Future<void> dispose() async {
    await stopBroadcasting();
    await stopListening();
  }
}
