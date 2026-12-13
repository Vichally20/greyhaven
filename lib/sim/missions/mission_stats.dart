/// How a mission ended.
enum MissionResult { win, down, civilian, timeout, escaped }

/// What the end screen shows: a short coloured eyebrow, a title line, and the stat rows
/// in the web game's order and wording (its `setStats`).
class MissionStats {
  const MissionStats({
    required this.result,
    required this.time,
    required this.eyebrow,
    required this.title,
    required this.rows,
    this.takenAlive = 0,
    this.killed = 0,
    this.shots = 0,
    this.hits = 0,
  });

  final MissionResult result;
  final double time;
  final String eyebrow, title;
  final List<(String, String)> rows;
  final int takenAlive, killed, shots, hits;

  bool get win => result == MissionResult.win;

  /// Hit rate in percent, 0 before any shot, rounded like the web game.
  static int accuracyOf(int shots, int hits) => shots == 0 ? 0 : (100 * hits / shots).round();
}
