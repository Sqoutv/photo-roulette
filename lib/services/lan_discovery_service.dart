import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bonsoir/bonsoir.dart';
import 'package:flutter/foundation.dart';

import '../models/protocol_message.dart';

/// Multi-layer LAN lobby broadcaster & listener so players on the same Wi-Fi
/// network discover active Photo Roulette lobbies reliably across iOS/Android/macOS:
///   1. Native Bonjour / mDNS (`_photoroulette._tcp`) via `bonsoir`
///   2. UDP broadcast (255.255.255.255 + directed /24 subnet + multicast + 127.0.0.1)
///   3. Fast parallel HTTP `/health` subnet probe fallback
class LanDiscoveryService {
  static const int discoveryPort = 45678;
  static const int defaultHostPort = 8765;
  static const String bonsoirType = '_photoroulette._tcp';
  static const String multicastGroup = '239.255.42.99';
  static const Duration broadcastInterval = Duration(milliseconds: 1200);
  static const Duration lobbyTimeout = Duration(seconds: 7);

  RawDatagramSocket? _broadcastSocket;
  Timer? _broadcastTimer;
  BonsoirBroadcast? _bonsoirBroadcast;

  RawDatagramSocket? _listenSocket;
  BonsoirDiscovery? _bonsoirDiscovery;
  StreamSubscription<BonsoirDiscoveryEvent>? _bonsoirSub;
  Timer? _pruneTimer;
  Timer? _subnetScanTimer;
  StreamController<List<DiscoveredLobby>>? _lobbiesController;
  final StreamController<bool> _localNetworkBlockedController =
      StreamController<bool>.broadcast();
  final Map<String, DiscoveredLobby> _discovered = {};
  int _listenGeneration = 0;
  bool _subnetScanRunning = false;
  bool _localNetworkBlocked = false;

  bool get localNetworkLikelyBlocked => _localNetworkBlocked;
  Stream<bool> get localNetworkBlockedStream =>
      _localNetworkBlockedController.stream;

  void _setLocalNetworkBlocked(bool blocked) {
    if (_localNetworkBlocked == blocked) return;
    _localNetworkBlocked = blocked;
    if (!_localNetworkBlockedController.isClosed) {
      _localNetworkBlockedController.add(blocked);
    }
  }

  static bool isVirtualOrTunnelInterface(String name) {
    final lower = name.toLowerCase();
    return lower.startsWith('utun') ||
        lower.startsWith('awdl') ||
        lower.startsWith('llw') ||
        lower.startsWith('pdp_ip') ||
        lower.startsWith('bridge') ||
        lower.startsWith('lo') ||
        lower.startsWith('ipsec') ||
        lower.startsWith('tun') ||
        lower.startsWith('tap');
  }

  /// Returns the most likely local Wi-Fi IPv4 address for LAN peers to reach.
  static Future<String> resolveLocalIpv4() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );

      String? primaryWifi;
      String? otherLan;
      String? fallback;
      for (final iface in interfaces) {
        final lowerName = iface.name.toLowerCase();
        if (isVirtualOrTunnelInterface(lowerName)) continue;
        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (addr.isLoopback || ip.startsWith('169.254.')) continue;
          if (!_isPrivateIpv4(ip)) continue;
          if (lowerName == 'en0' || lowerName == 'wlan0') {
            primaryWifi ??= ip;
          } else if (lowerName.startsWith('en') || lowerName.startsWith('wlan')) {
            otherLan ??= ip;
          } else {
            fallback ??= ip;
          }
        }
      }
      if (primaryWifi != null) return primaryWifi;
      if (otherLan != null) return otherLan;
      if (fallback != null) return fallback;
    } catch (_) {}
    return '127.0.0.1';
  }

  static Future<List<String>> _allPrivateIpv4Addresses() async {
    final ips = <String>[];
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in interfaces) {
        if (isVirtualOrTunnelInterface(iface.name)) continue;
        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (!addr.isLoopback && !ip.startsWith('169.254.') && _isPrivateIpv4(ip)) {
            ips.add(ip);
          }
        }
      }
    } catch (_) {}
    return ips;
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
    final initial = beaconBuilder();

    // Layer 1: Native Bonjour / mDNS service broadcast
    try {
      final service = BonsoirService(
        name: '${initial.hostName}-${initial.lobbyId.substring(0, 4)}',
        type: bonsoirType,
        port: initial.port,
        attributes: {
          'id': initial.lobbyId,
          'ip': initial.hostIp,
          'port': initial.port.toString(),
          'name': initial.lobbyName,
        },
      );
      final broadcast = BonsoirBroadcast(service: service);
      _bonsoirBroadcast = broadcast;
      await broadcast.initialize();
      await broadcast.start();
    } catch (e) {
      debugPrint('Bonsoir Broadcast Hinweis: $e');
    }

    // Layer 2: UDP Broadcast (global + directed /24 subnet + multicast + loopback)
    try {
      final socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        0,
        reuseAddress: true,
      );
      socket.broadcastEnabled = true;
      _broadcastSocket = socket;

      final localIps = await _allPrivateIpv4Addresses();
      final subnetBroadcasts = <InternetAddress>{};
      for (final ip in localIps) {
        final parts = ip.split('.');
        if (parts.length == 4) {
          subnetBroadcasts.add(
            InternetAddress('${parts[0]}.${parts[1]}.${parts[2]}.255'),
          );
        }
      }

      void sendNow() {
        final s = _broadcastSocket;
        if (s == null) return;
        try {
          final payload = utf8.encode(jsonEncode(beaconBuilder().toBeaconJson()));
          s.send(payload, InternetAddress('255.255.255.255'), discoveryPort);
          for (final target in subnetBroadcasts) {
            s.send(payload, target, discoveryPort);
          }
          s.send(payload, InternetAddress(multicastGroup), discoveryPort);
          s.send(payload, InternetAddress('127.0.0.1'), discoveryPort);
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
    final b = _bonsoirBroadcast;
    _bonsoirBroadcast = null;
    if (b != null) {
      try {
        await b.stop();
      } catch (_) {}
    }
  }

  Stream<List<DiscoveredLobby>> listenForLobbies() {
    _stopListeningSync();
    _setLocalNetworkBlocked(false);
    final gen = _listenGeneration;
    final controller = StreamController<List<DiscoveredLobby>>.broadcast();
    _lobbiesController = controller;

    unawaited(_startUdpListener(gen));
    unawaited(_startBonsoirListener(gen));
    unawaited(_scanSubnetForHosts(gen));

    _subnetScanTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      unawaited(_scanSubnetForHosts(gen));
    });

    _pruneTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (gen != _listenGeneration) return;
      final cutoff =
          DateTime.now().millisecondsSinceEpoch - lobbyTimeout.inMilliseconds;
      final before = _discovered.length;
      _discovered.removeWhere((_, v) => v.lastSeenMs < cutoff);
      if (_discovered.length != before) {
        _emitLobbies();
      }
    });

    return controller.stream;
  }

  Future<void> triggerManualScan() async {
    final gen = _listenGeneration;
    await _scanSubnetForHosts(gen);
  }

  Future<void> _startBonsoirListener(int gen) async {
    try {
      final discovery = BonsoirDiscovery(type: bonsoirType);
      if (gen != _listenGeneration) return;
      _bonsoirDiscovery = discovery;
      await discovery.initialize();
      if (gen != _listenGeneration) {
        await discovery.stop();
        return;
      }

      _bonsoirSub = discovery.eventStream?.listen((event) {
        if (gen != _listenGeneration) return;
        if (event is BonsoirDiscoveryServiceFoundEvent) {
          discovery.serviceResolver.resolveService(event.service);
        } else if (event is BonsoirDiscoveryServiceResolvedEvent ||
            event is BonsoirDiscoveryServiceUpdatedEvent) {
          final service = event.service;
          if (service != null) {
            unawaited(_handleResolvedBonsoirService(service, gen));
          }
        } else if (event is BonsoirDiscoveryServiceLostEvent) {
          final lobbyId = event.service.attributes['id'];
          if (lobbyId != null && _discovered.remove(lobbyId) != null) {
            _emitLobbies();
          }
        }
      });

      await discovery.start();
    } catch (e) {
      debugPrint('Bonsoir Discovery Hinweis: $e');
    }
  }

  Future<void> _handleResolvedBonsoirService(
    BonsoirService service,
    int gen,
  ) async {
    if (gen != _listenGeneration) return;
    final port = int.tryParse(service.attributes['port'] ?? '') ?? service.port;
    final candidates = <String>[
      ...service.hostAddresses.where((ip) => !ip.contains(':')),
      if ((service.attributes['ip'] ?? '').isNotEmpty) service.attributes['ip']!,
    ];

    var sawPermissionOrRouteError = false;
    for (final ip in candidates.toSet()) {
      final result = await _probeHealth(ip, port, gen);
      if (result.reachable) return;
      if (result.likelyBlocked) {
        sawPermissionOrRouteError = true;
      }
    }

    final fallbackIp = candidates.firstOrNull;
    final lobbyId = service.attributes['id'];
    if (sawPermissionOrRouteError &&
        fallbackIp != null &&
        lobbyId != null &&
        gen == _listenGeneration) {
      _upsertLobby(
        DiscoveredLobby(
          lobbyId: lobbyId,
          lobbyName: service.attributes['name'] ?? service.name,
          hostName: service.name,
          hostIp: fallbackIp,
          port: port,
          playerCount: 1,
          roundCount: 10,
          roundDurationSeconds: 10,
          inGame: false,
          lastSeenMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );
    }
  }

  Future<void> _startUdpListener(int gen) async {
    try {
      final socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        discoveryPort,
        reuseAddress: true,
        reusePort: !Platform.isAndroid && !Platform.isWindows,
      );
      if (gen != _listenGeneration) {
        socket.close();
        return;
      }
      socket.broadcastEnabled = true;
      try {
        socket.joinMulticast(InternetAddress(multicastGroup));
      } catch (_) {}

      _listenSocket = socket;
      socket.listen((event) {
        if (gen != _listenGeneration || event != RawSocketEvent.read) return;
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
          if (lobby != null) {
            _upsertLobby(lobby);
          }
        } catch (_) {}
      });
    } catch (e) {
      debugPrint('LAN-Discovery UDP Listener Fehler: $e');
    }
  }

  Future<void> _scanSubnetForHosts(int gen) async {
    if (_subnetScanRunning || gen != _listenGeneration) return;
    _subnetScanRunning = true;
    try {
      final targets = <String>{'127.0.0.1'};
      final localIps = await _allPrivateIpv4Addresses();
      for (final ip in localIps) {
        final parts = ip.split('.');
        if (parts.length == 4) {
          final prefix = '${parts[0]}.${parts[1]}.${parts[2]}';
          for (var host = 1; host <= 254; host++) {
            targets.add('$prefix.$host');
          }
        }
      }

      final targetList = targets.toList();
      const batchSize = 36;
      for (var i = 0; i < targetList.length; i += batchSize) {
        if (gen != _listenGeneration) return;
        final batch = targetList.sublist(
          i,
          (i + batchSize).clamp(0, targetList.length),
        );
        await Future.wait(
          batch.map((ip) => _probeHealth(ip, defaultHostPort, gen)),
        );
      }
    } finally {
      _subnetScanRunning = false;
    }
  }

  Future<({bool reachable, bool likelyBlocked})> _probeHealth(
    String ip,
    int port,
    int gen,
  ) async {
    if (gen != _listenGeneration) {
      return (reachable: false, likelyBlocked: false);
    }
    HttpClient? client;
    try {
      client = HttpClient()
        ..connectionTimeout = const Duration(milliseconds: 500);
      final req = await client
          .get(ip, port, '/health')
          .timeout(const Duration(milliseconds: 600));
      final resp =
          await req.close().timeout(const Duration(milliseconds: 600));
      if (resp.statusCode != HttpStatus.ok) {
        await resp.drain<void>();
        return (reachable: false, likelyBlocked: false);
      }
      final body = await utf8.decodeStream(resp);
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        return (reachable: false, likelyBlocked: false);
      }
      final lobby = DiscoveredLobby.tryFromBeaconJson(
        decoded,
        fallbackIp: ip,
        nowMs: DateTime.now().millisecondsSinceEpoch,
      );
      if (lobby != null && gen == _listenGeneration) {
        _setLocalNetworkBlocked(false);
        // Use the reachable IP if host advertised loopback or another adapter.
        final reachableLobby =
            (ip != '127.0.0.1' && lobby.hostIp != ip)
                ? lobby.copyWith(hostIp: ip)
                : lobby;
        _upsertLobby(reachableLobby);
        return (reachable: true, likelyBlocked: false);
      }
    } on SocketException catch (e) {
      final code = e.osError?.errorCode;
      if (code == 1 || code == 51 || code == 64 || code == 65) {
        _setLocalNetworkBlocked(true);
        return (reachable: false, likelyBlocked: true);
      }
    } catch (_) {
    } finally {
      client?.close(force: true);
    }
    return (reachable: false, likelyBlocked: false);
  }

  void _upsertLobby(DiscoveredLobby lobby) {
    _discovered[lobby.lobbyId] = lobby;
    _emitLobbies();
  }

  void _emitLobbies() {
    final controller = _lobbiesController;
    if (controller == null || controller.isClosed) return;
    final list = _discovered.values.toList()
      ..sort((a, b) => b.lastSeenMs.compareTo(a.lastSeenMs));
    controller.add(list);
  }

  void _stopListeningSync() {
    _listenGeneration++;
    _pruneTimer?.cancel();
    _pruneTimer = null;
    _subnetScanTimer?.cancel();
    _subnetScanTimer = null;
    _listenSocket?.close();
    _listenSocket = null;
    unawaited(_bonsoirSub?.cancel());
    _bonsoirSub = null;
    final bonsoir = _bonsoirDiscovery;
    _bonsoirDiscovery = null;
    if (bonsoir != null) {
      unawaited(bonsoir.stop().catchError((_) {}));
    }
    _discovered.clear();
    final oldController = _lobbiesController;
    _lobbiesController = null;
    if (oldController != null && !oldController.isClosed) {
      unawaited(oldController.close());
    }
  }

  Future<void> stopListening() async {
    _stopListeningSync();
  }

  Future<void> dispose() async {
    await stopBroadcasting();
    await stopListening();
    await _localNetworkBlockedController.close();
  }
}
