import 'package:flutter/foundation.dart';

@immutable
class QrJoinTarget {
  const QrJoinTarget({
    required this.hostIp,
    required this.port,
  });

  final String hostIp;
  final int port;
}

class QrJoinParser {
  static String format(String hostIp, int port) => 'photoroulette://$hostIp:$port';

  static QrJoinTarget? parse(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    String normalized = trimmed;
    if (normalized.startsWith('photoroulette://')) {
      normalized = normalized.substring('photoroulette://'.length);
    } else if (normalized.startsWith('http://')) {
      normalized = normalized.substring('http://'.length);
    } else if (normalized.startsWith('https://')) {
      normalized = normalized.substring('https://'.length);
    }

    // Strip optional trailing path/query
    final slashIdx = normalized.indexOf('/');
    if (slashIdx != -1) {
      normalized = normalized.substring(0, slashIdx);
    }

    final colonIdx = normalized.lastIndexOf(':');
    if (colonIdx <= 0 || colonIdx == normalized.length - 1) {
      return null;
    }

    final host = normalized.substring(0, colonIdx).trim();
    final portStr = normalized.substring(colonIdx + 1).trim();
    final port = int.tryParse(portStr);

    if (host.isEmpty || host.contains(' ') || port == null) {
      return null;
    }
    if (port < 1 || port > 65535) {
      return null;
    }

    return QrJoinTarget(hostIp: host, port: port);
  }
}
