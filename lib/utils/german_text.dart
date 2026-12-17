/// Formats a host's display name into a natural German possessive lobby title.
///
/// Examples:
/// - `Sophia` -> `Sophias Lobby`
/// - `Max` -> `Max’ Lobby`
/// - `Lukas` -> `Lukas’ Lobby`
String germanLobbyName(String hostName) {
  final trimmed = hostName.trim();
  if (trimmed.isEmpty) return 'Photo-Roulette-Lobby';
  final lower = trimmed.toLowerCase();
  if (lower.endsWith('s') ||
      lower.endsWith('ß') ||
      lower.endsWith('x') ||
      lower.endsWith('z') ||
      lower.endsWith('ce')) {
    return '$trimmed’ Lobby';
  }
  return '${trimmed}s Lobby';
}
