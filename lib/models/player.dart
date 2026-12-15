import 'package:flutter/foundation.dart';

/// Represents a connected player (or local bot) in a Photo Roulette lobby.
@immutable
class Player {
  const Player({
    required this.id,
    required this.name,
    required this.emoji,
    required this.colorValue,
    required this.isHost,
    this.isBot = false,
    this.isReady = false,
    this.uploadedMediaCount = 0,
    this.totalMediaCount = 0,
    this.isConnected = true,
    this.totalScore = 0,
  });

  final String id;
  final String name;
  final String emoji;
  final int colorValue;
  final bool isHost;
  final bool isBot;
  final bool isReady;
  final int uploadedMediaCount;
  final int totalMediaCount;
  final bool isConnected;
  final int totalScore;

  Player copyWith({
    String? id,
    String? name,
    String? emoji,
    int? colorValue,
    bool? isHost,
    bool? isBot,
    bool? isReady,
    int? uploadedMediaCount,
    int? totalMediaCount,
    bool? isConnected,
    int? totalScore,
  }) {
    return Player(
      id: id ?? this.id,
      name: name ?? this.name,
      emoji: emoji ?? this.emoji,
      colorValue: colorValue ?? this.colorValue,
      isHost: isHost ?? this.isHost,
      isBot: isBot ?? this.isBot,
      isReady: isReady ?? this.isReady,
      uploadedMediaCount: uploadedMediaCount ?? this.uploadedMediaCount,
      totalMediaCount: totalMediaCount ?? this.totalMediaCount,
      isConnected: isConnected ?? this.isConnected,
      totalScore: totalScore ?? this.totalScore,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'emoji': emoji,
        'colorValue': colorValue,
        'isHost': isHost,
        'isBot': isBot,
        'isReady': isReady,
        'uploadedMediaCount': uploadedMediaCount,
        'totalMediaCount': totalMediaCount,
        'isConnected': isConnected,
        'totalScore': totalScore,
      };

  factory Player.fromJson(Map<String, dynamic> json) => Player(
        id: json['id'] as String,
        name: json['name'] as String,
        emoji: json['emoji'] as String? ?? '📸',
        colorValue: json['colorValue'] as int? ?? 0xFFFF4D6D,
        isHost: json['isHost'] as bool? ?? false,
        isBot: json['isBot'] as bool? ?? false,
        isReady: json['isReady'] as bool? ?? false,
        uploadedMediaCount: json['uploadedMediaCount'] as int? ?? 0,
        totalMediaCount: json['totalMediaCount'] as int? ?? 0,
        isConnected: json['isConnected'] as bool? ?? true,
        totalScore: json['totalScore'] as int? ?? 0,
      );
}
