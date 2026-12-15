import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../models/game_state.dart';
import '../models/lobby_settings.dart';
import '../models/media_item.dart';
import '../models/player.dart';
import '../models/protocol_message.dart';
import 'game_client.dart';
import 'host_server.dart';
import 'lan_discovery_service.dart';
import 'media_source_service.dart';

enum MediaDeckStatus {
  idle,
  loading,
  ready,
  permissionDenied,
  emptyGallery,
  error,
}

class GameController extends ChangeNotifier {
  GameController({
    MediaSourceService? gallerySource,
    MediaSourceService? demoSource,
    this._hostServer,
    GameClient? gameClient,
    LanDiscoveryService? discoveryService,
  })  : _gallerySource = gallerySource ?? GalleryMediaSource(),
        _demoSource = demoSource ?? DemoMediaSource(),
        _client = gameClient ?? GameClient(),
        _discovery = discoveryService ?? LanDiscoveryService() {
    _stateSub = _client.stateStream.listen((snapshot) {
      _snapshot = snapshot;
      notifyListeners();
    });
    _errorSub = _client.errorStream.listen((err) {
      _lastError = err;
      notifyListeners();
    });
  }

  static const int defaultDeckCount = 10;
  static const List<String> availableEmojis = [
    '📸',
    '🔥',
    '🦊',
    '😎',
    '🚀',
    '🪩',
    '🐼',
    '🍕',
    '🦄',
    '⚡',
    '🎭',
    '🌈',
  ];
  static const List<int> availableColors = [
    0xFFFF4D6D,
    0xFF38BDF8,
    0xFFFFB703,
    0xFF22C55E,
    0xFFA855F7,
    0xFFEC4899,
    0xFF14B8A6,
    0xFFF97316,
  ];

  final MediaSourceService _gallerySource;
  final MediaSourceService _demoSource;
  HostServer? _hostServer;
  final GameClient _client;
  final LanDiscoveryService _discovery;
  final Uuid _uuid = const Uuid();

  StreamSubscription<GameStateSnapshot>? _stateSub;
  StreamSubscription<String>? _errorSub;
  StreamSubscription<List<DiscoveredLobby>>? _discoverySub;

  // Profile
  String _playerId = const Uuid().v4();
  String _playerName = '';
  String _playerEmoji = '📸';
  int _playerColorValue = 0xFFFF4D6D;

  // Media deck before / outside round
  bool _usingDemoMedia = false;
  bool _includeVideos = true;
  MediaDeckStatus _deckStatus = MediaDeckStatus.idle;
  MediaPermissionResult _permissionResult = MediaPermissionResult.authorized;
  List<LocalMediaItem> _selectedDeck = [];
  String? _deckMessage;
  final Set<int> _rerollingIndices = {};

  // Lobby & network state
  bool _isHost = false;
  bool _isConnecting = false;
  bool _isUploading = false;
  int _uploadedCount = 0;
  int _uploadTotal = 0;
  String? _lastError;
  List<DiscoveredLobby> _discoveredLobbies = [];
  GameStateSnapshot _snapshot = const GameStateSnapshot();

  // Getters
  String get playerId => _playerId;
  String get playerName => _playerName;
  String get playerEmoji => _playerEmoji;
  int get playerColorValue => _playerColorValue;
  bool get hasValidProfile => _playerName.trim().isNotEmpty;

  bool get usingDemoMedia => _usingDemoMedia;
  bool get includeVideos => _includeVideos;
  MediaDeckStatus get deckStatus => _deckStatus;
  MediaPermissionResult get permissionResult => _permissionResult;
  List<LocalMediaItem> get selectedDeck => List.unmodifiable(_selectedDeck);
  String? get deckMessage => _deckMessage;
  bool isRerollingIndex(int index) => _rerollingIndices.contains(index);

  bool get isHost => _isHost;
  bool get isConnecting => _isConnecting;
  bool get isUploading => _isUploading;
  int get uploadedCount => _uploadedCount;
  int get uploadTotal => _uploadTotal;
  String? get lastError => _lastError;
  List<DiscoveredLobby> get discoveredLobbies =>
      List.unmodifiable(_discoveredLobbies);
  GameStateSnapshot get snapshot => _snapshot;
  bool get isConnected => _client.isConnected;
  int get estimatedServerNowMs => _client.estimatedServerNowMs;

  MediaSourceService get _activeMediaSource =>
      _usingDemoMedia ? _demoSource : _gallerySource;

  Player? get localPlayer {
    for (final p in _snapshot.players) {
      if (p.id == _playerId) return p;
    }
    return null;
  }

  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedId = prefs.getString('pr_player_id');
      if (savedId != null && savedId.isNotEmpty) {
        _playerId = savedId;
      } else {
        await prefs.setString('pr_player_id', _playerId);
      }
      _playerName = prefs.getString('pr_player_name') ?? '';
      _playerEmoji = prefs.getString('pr_player_emoji') ?? '📸';
      _playerColorValue = prefs.getInt('pr_player_color') ?? 0xFFFF4D6D;
      _includeVideos = prefs.getBool('pr_include_videos') ?? true;
    } catch (_) {
      // SharedPreferences unavailable in headless unit tests.
    }
    notifyListeners();
  }

  Future<void> updateProfile({
    String? name,
    String? emoji,
    int? colorValue,
  }) async {
    if (name != null) _playerName = name;
    if (emoji != null) _playerEmoji = emoji;
    if (colorValue != null) _playerColorValue = colorValue;
    notifyListeners();

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('pr_player_name', _playerName);
      await prefs.setString('pr_player_emoji', _playerEmoji);
      await prefs.setInt('pr_player_color', _playerColorValue);
    } catch (_) {}
  }

  void clearError() {
    _lastError = null;
    notifyListeners();
  }

  Future<void> toggleIncludeVideos(bool value) async {
    if (_includeVideos == value) return;
    _includeVideos = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('pr_include_videos', value);
    } catch (_) {}
    await loadRandomDeck(forceReload: true);
  }

  Future<void> useDemoMediaDeck() async {
    _usingDemoMedia = true;
    _deckMessage = null;
    notifyListeners();
    await loadRandomDeck(forceReload: true);
  }

  Future<void> useGalleryMediaDeck() async {
    _usingDemoMedia = false;
    _deckMessage = null;
    notifyListeners();
    await loadRandomDeck(forceReload: true);
  }

  Future<void> loadRandomDeck({bool forceReload = false}) async {
    if (!forceReload && _selectedDeck.isNotEmpty && _deckStatus == MediaDeckStatus.ready) {
      return;
    }

    _deckStatus = MediaDeckStatus.loading;
    _deckMessage = null;
    notifyListeners();

    try {
      final perm = await _activeMediaSource.requestPermission();
      _permissionResult = perm;
      if (perm == MediaPermissionResult.denied) {
        _selectedDeck = [];
        _deckStatus = MediaDeckStatus.permissionDenied;
        _deckMessage =
            'Zugriff auf die Galerie verweigert. Erlaube Foto-Zugriff oder nutze Demo-Medien zum Testen.';
        notifyListeners();
        return;
      }

      final picked = await _activeMediaSource.pickRandomDeck(
        count: defaultDeckCount,
        includeVideos: _includeVideos,
      );

      if (picked.isEmpty) {
        _selectedDeck = [];
        _deckStatus = MediaDeckStatus.emptyGallery;
        _deckMessage =
            'Keine passenden Fotos${_includeVideos ? ' oder Videos' : ''} in deiner Galerie gefunden.';
        notifyListeners();
        return;
      }

      _selectedDeck = picked;
      _deckStatus = MediaDeckStatus.ready;
      notifyListeners();
    } catch (e) {
      _deckStatus = MediaDeckStatus.error;
      _deckMessage = 'Medien konnten nicht geladen werden: $e';
      notifyListeners();
    }
  }

  Future<void> rerollAll() async {
    if (_deckStatus == MediaDeckStatus.loading) return;
    final currentAssetIds = _selectedDeck
        .map((e) => e.assetId)
        .whereType<String>()
        .toSet();

    _deckStatus = MediaDeckStatus.loading;
    notifyListeners();

    try {
      final picked = await _activeMediaSource.pickRandomDeck(
        count: defaultDeckCount,
        includeVideos: _includeVideos,
        excludeAssetIds: currentAssetIds,
      );
      if (picked.isNotEmpty) {
        _selectedDeck = picked;
        _deckStatus = MediaDeckStatus.ready;
      } else {
        _deckStatus = MediaDeckStatus.emptyGallery;
      }
    } catch (e) {
      _deckStatus = MediaDeckStatus.error;
      _deckMessage = 'Neu würfeln fehlgeschlagen: $e';
    }
    notifyListeners();
  }

  Future<void> rerollSingle(int index) async {
    if (index < 0 || index >= _selectedDeck.length) return;
    if (_rerollingIndices.contains(index)) return;

    _rerollingIndices.add(index);
    notifyListeners();

    try {
      final exclude = _selectedDeck
          .map((e) => e.assetId)
          .whereType<String>()
          .toSet();
      final replacement = await _activeMediaSource.pickSingleReplacement(
        includeVideos: _includeVideos,
        excludeAssetIds: exclude,
      );
      if (replacement != null && index < _selectedDeck.length) {
        final next = List<LocalMediaItem>.from(_selectedDeck);
        next[index] = replacement;
        _selectedDeck = next;
      }
    } catch (e) {
      _lastError = 'Einzelbild konnte nicht gewechselt werden: $e';
    } finally {
      _rerollingIndices.remove(index);
      notifyListeners();
    }
  }

  // LAN Discovery
  void startDiscovery() {
    _discoverySub?.cancel();
    _discoveredLobbies = [];
    _discoverySub = _discovery.listenForLobbies().listen((lobbies) {
      _discoveredLobbies = lobbies;
      notifyListeners();
    });
    notifyListeners();
  }

  Future<void> refreshDiscovery() => _discovery.triggerManualScan();

  Future<void> stopDiscovery() async {
    final sub = _discoverySub;
    _discoverySub = null;
    await _discovery.stopListening();
    await sub?.cancel();
  }

  // Host & Join
  Future<bool> createAndJoinHostLobby({bool enableLanBeacon = true}) async {
    await leaveLobby();
    _isConnecting = true;
    _isHost = true;
    _lastError = null;
    notifyListeners();

    try {
      final server = _hostServer ?? HostServer();
      _hostServer = server;
      final safeName =
          _playerName.trim().isEmpty ? 'Host' : _playerName.trim();

      await server.start(
        hostPlayerId: _playerId,
        hostName: safeName,
        lobbyName: '$safeName\'s Lobby',
        enableLanBeacon: enableLanBeacon,
      );

      await _connectAndUpload(hostIp: '127.0.0.1', port: server.port);
      _isConnecting = false;
      notifyListeners();
      return true;
    } catch (e) {
      _lastError = 'Lobby konnte nicht erstellt werden: $e';
      _isConnecting = false;
      _isHost = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> joinLobby({
    required String hostIp,
    required int port,
  }) async {
    await leaveLobby();
    _isConnecting = true;
    _isHost = false;
    _lastError = null;
    notifyListeners();

    try {
      await stopDiscovery();
      await _connectAndUpload(hostIp: hostIp.trim(), port: port);
      _isConnecting = false;
      notifyListeners();
      return true;
    } catch (e) {
      _lastError = 'Verbindung zu $hostIp:$port fehlgeschlagen: $e';
      _isConnecting = false;
      notifyListeners();
      return false;
    }
  }

  Future<void> _connectAndUpload({
    required String hostIp,
    required int port,
  }) async {
    final safeName = _playerName.trim().isEmpty ? 'Spieler' : _playerName.trim();
    await _client.connect(
      hostIp: hostIp,
      port: port,
      playerId: _playerId,
      name: safeName,
      emoji: _playerEmoji,
      colorValue: _playerColorValue,
      totalMediaCount: _selectedDeck.length,
    );

    unawaited(uploadSelectedDeck());
  }

  Future<void> uploadSelectedDeck() async {
    if (!_client.isConnected) return;
    _isUploading = true;
    _uploadedCount = 0;
    _uploadTotal = _selectedDeck.length;
    notifyListeners();

    try {
      await _client.uploadMediaList(
        items: _selectedDeck,
        source: _activeMediaSource,
        onProgress: (done, total) {
          _uploadedCount = done;
          _uploadTotal = total;
          notifyListeners();
        },
      );
      _client.setReady(
        isReady: true,
        totalMediaCount: _selectedDeck.length,
      );
    } catch (e) {
      _lastError = 'Medien-Upload fehlgeschlagen: $e';
    } finally {
      _isUploading = false;
      notifyListeners();
    }
  }

  void toggleReady() {
    final me = localPlayer;
    if (me == null) return;
    _client.setReady(isReady: !me.isReady);
  }

  void updateHostSettings(LobbySettings settings) {
    if (!_isHost) return;
    _client.updateSettings(settings);
  }

  void addTestBot() {
    if (!_isHost) return;
    _hostServer?.addBotPlayer();
  }

  void removeTestBots() {
    if (!_isHost) return;
    _hostServer?.removeBotPlayers();
  }

  void startGame() {
    if (!_isHost) return;
    _client.startGame();
  }

  void castVote(String targetPlayerId) {
    final round = _snapshot.activeRound;
    if (round == null) return;
    _client.castVote(
      roundIndex: round.roundIndex,
      targetPlayerId: targetPlayerId,
    );
  }

  void nextRound() {
    if (!_isHost) return;
    _client.nextRound();
  }

  void togglePauseReveal() {
    if (!_isHost) return;
    _client.togglePauseReveal();
  }

  void returnToLobby() {
    if (!_isHost) return;
    _client.returnToLobby();
  }

  Future<void> leaveLobby() async {
    _isHost = false;
    _isUploading = false;
    _uploadedCount = 0;
    _uploadTotal = 0;
    await _client.disconnect();
    await _hostServer?.stop();
    _hostServer = null;
    _snapshot = const GameStateSnapshot();
    notifyListeners();
  }

  /// Assigns a fresh client UUID (useful if resetting identity).
  void regeneratePlayerId() {
    _playerId = _uuid.v4();
    notifyListeners();
  }

  @visibleForTesting
  void setTestState({
    GameStateSnapshot? snapshot,
    bool? isHost,
    bool? isUploading,
  }) {
    if (snapshot != null) _snapshot = snapshot;
    if (isHost != null) _isHost = isHost;
    if (isUploading != null) _isUploading = isUploading;
    notifyListeners();
  }

  @override
  void dispose() {
    unawaited(_stateSub?.cancel());
    unawaited(_errorSub?.cancel());
    unawaited(_discoverySub?.cancel());
    unawaited(_discovery.dispose());
    unawaited(_client.dispose());
    unawaited(_hostServer?.stop());
    super.dispose();
  }
}
