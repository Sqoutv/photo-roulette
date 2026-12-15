import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'screens/home_screen.dart';
import 'services/game_controller.dart';
import 'services/startup_permissions_service.dart';
import 'theme/app_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
    ),
  );
  runApp(const PhotoRouletteApp());
}

class PhotoRouletteApp extends StatefulWidget {
  const PhotoRouletteApp({
    super.key,
    this.controller,
    this.requestPermissionsOnStart = true,
  });

  final GameController? controller;
  final bool requestPermissionsOnStart;

  @override
  State<PhotoRouletteApp> createState() => _PhotoRouletteAppState();
}

class _PhotoRouletteAppState extends State<PhotoRouletteApp> {
  late final GameController _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? GameController();
    unawaited(_controller.init());
    if (widget.requestPermissionsOnStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(StartupPermissionsService.requestAllOnFirstLaunch());
      });
    }
  }

  @override
  void dispose() {
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Photo Roulette',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme(),
      home: HomeScreen(controller: _controller),
    );
  }
}
