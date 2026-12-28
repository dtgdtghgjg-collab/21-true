import 'package:sqflite/sqflite.dart';

bool _validDay(String day) {
  if (day.length != 10) return false;
  final date = DateTime.tryParse('${day}T00:00:00Z');
  return date != null && date.toIso8601String().split('T').first == day;
}

List<(int, int)> _timeSegments(int start, int end) =>
    start < end ? [(start, end)] : [(start, 1440), if (end > 0) (0, end)];

/// Shared by normal rule editing and scratch backup preflight. Rules
/// operate on explicit local dates/minutes. No date recurrence is inferred.
Future<void> checkWallpaperSettingsIn(DatabaseExecutor tx,
    {String schema = 'main'}) async {
  final rules = await tx.rawQuery(
      'SELECT * FROM $schema.wallpaper_rules ORDER BY scope_key,kind,id');
  final timeByScope = <String, List<(int, int)>>{};
  final datesByScope = <String, List<(String, String)>>{};
  for (final row in rules) {
    final scope = row['scope_key'] as String, kind = row['kind'] as String;
    if (kind == 'time') {
      final start = row['start_minute'] as int, end = row['end_minute'] as int;
      if (start < 0 || start > 1439 || end < 0 || end > 1439 || start == end) {
        throw const FormatException('Неверный временной интервал обоев.');
      }
      final segments = _timeSegments(start, end);
      final existing = timeByScope.putIfAbsent(scope, () => []);
      if (segments.any((part) =>
          existing.any((other) => part.$1 < other.$2 && other.$1 < part.$2))) {
        throw const FormatException(
            'Временные интервалы обоев этой вкладки пересекаются.');
      }
      existing.addAll(segments);
    } else if (kind == 'holiday' || kind == 'season') {
      final start = row['first_day'] as String, end = row['last_day'] as String;
      if (!_validDay(start) || !_validDay(end) || start.compareTo(end) > 0) {
        throw const FormatException('Неверный календарный интервал обоев.');
      }
      final existing = datesByScope.putIfAbsent('$scope/$kind', () => []);
      if (existing.any((other) =>
          start.compareTo(other.$2) <= 0 && other.$1.compareTo(end) <= 0)) {
        throw const FormatException(
            'Календарные интервалы обоев этой вкладки пересекаются.');
      }
      existing.add((start, end));
    }
  }
}
