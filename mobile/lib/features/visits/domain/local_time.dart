/// Local date and time, "26.10.2026. 10:05". Times are UTC in the database
/// and local only in the UI.
String formatLocalDateTime(DateTime d) {
  final l = d.toLocal();
  return '${l.day}.${l.month}.${l.year}. ${formatLocalTime(l)}';
}

/// Local time of day, "10:05".
String formatLocalTime(DateTime d) {
  final l = d.toLocal();
  final mm = l.minute.toString().padLeft(2, '0');
  return '${l.hour}:$mm';
}

/// Local time of day with seconds, "10:05:09", for the time slider of a focal
/// follow (T094): a follow lasts only minutes.
String formatLocalTimeWithSeconds(DateTime d) {
  final seconds = d.toLocal().second.toString().padLeft(2, '0');
  return '${formatLocalTime(d)}:$seconds';
}
