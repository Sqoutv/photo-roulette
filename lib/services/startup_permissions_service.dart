import 'dart:async';
import 'dart:io';

import 'package:bonsoir/bonsoir.dart';
import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Requests gallery + local network permissions once on first app launch.
/// Camera permission is intentionally requested only when opening the QR scanner.
class StartupPermissionsService {
  static const String _prefsKey = 'pr_first_launch_permissions_v1';
  static bool _inFlight = false;

  static Future<void> requestAllOnFirstLaunch({bool force = false}) async {
    if (kIsWeb || _inFlight) return;
    _inFlight = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final alreadyPrompted = prefs.getBool(_prefsKey) ?? false;
      if (!force && alreadyPrompted) return;

      // 1. Photos & Videos permission
      try {
        await PhotoManager.requestPermissionExtend(
          requestOption: const PermissionRequestOption(
            iosAccessLevel: IosAccessLevel.readWrite,
          ),
        );
      } catch (e) {
        debugPrint('Foto-Berechtigung beim Start: $e');
      }

      // 2. Give iOS a brief moment after dismissing the Photos dialog before
      //    triggering the Local Network permission prompt.
      await Future<void>.delayed(const Duration(milliseconds: 650));
      await _triggerLocalNetworkPrompt();

      await prefs.setBool(_prefsKey, true);
    } catch (e) {
      debugPrint('StartupPermissionsService Fehler: $e');
    } finally {
      _inFlight = false;
    }
  }

  /// Requests camera permission only when the user actually wants to scan a QR code.
  static Future<bool> requestCameraPermission() async {
    if (kIsWeb) return false;
    if (!Platform.isIOS && !Platform.isAndroid) return true;
    try {
      final status = await Permission.camera.request();
      return status.isGranted || status.isLimited;
    } catch (e) {
      debugPrint('Kamera-Berechtigung Fehler: $e');
      return false;
    }
  }

  static Future<void> _triggerLocalNetworkPrompt() async {
    BonsoirDiscovery? discovery;
    try {
      discovery = BonsoirDiscovery(type: '_photoroulette._tcp');
      await discovery.initialize();
      await discovery.start();
    } catch (_) {}

    RawDatagramSocket? udp;
    try {
      udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      udp.broadcastEnabled = true;
      udp.send(
        const [0],
        InternetAddress('255.255.255.255'),
        45678,
      );
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          final parts = addr.address.split('.');
          if (parts.length == 4 && !addr.address.startsWith('169.254.')) {
            udp.send(
              const [0],
              InternetAddress('${parts[0]}.${parts[1]}.${parts[2]}.255'),
              45678,
            );
          }
        }
      }
    } catch (_) {}

    await Future<void>.delayed(const Duration(milliseconds: 1400));

    try {
      await discovery?.stop();
    } catch (_) {}
    try {
      udp?.close();
    } catch (_) {}
  }
}
