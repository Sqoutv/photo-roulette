import 'dart:async';
import 'dart:io';

import 'package:bonsoir/bonsoir.dart';
import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Requests all required runtime permissions once on first app launch:
/// 1. Photos & Videos gallery access
/// 2. Camera access (for QR code scanning)
/// 3. iOS Local Network permission prompt (triggered via Bonjour/UDP probe)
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

      // 2. Camera permission (iOS / Android)
      if (Platform.isIOS || Platform.isAndroid) {
        try {
          await Permission.camera.request();
        } catch (e) {
          debugPrint('Kamera-Berechtigung beim Start: $e');
        }
      }

      // 3. Local Network prompt (iOS triggers system prompt when browsing mDNS/UDP)
      await _triggerLocalNetworkPrompt();

      await prefs.setBool(_prefsKey, true);
    } catch (e) {
      debugPrint('StartupPermissionsService Fehler: $e');
    } finally {
      _inFlight = false;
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
    } catch (_) {}

    await Future<void>.delayed(const Duration(milliseconds: 500));

    try {
      await discovery?.stop();
    } catch (_) {}
    try {
      udp?.close();
    } catch (_) {}
  }
}
