final RegExp _iso8601WithTimezonePattern = RegExp(
  r'^(\d{4})-(\d{2})-(\d{2})[Tt](\d{2}):(\d{2}):(\d{2})(\.\d{1,9})?(Z|z|[+-]\d{2}:?\d{2})$',
);

/// Parses a strict ISO 8601 date-time string that includes an explicit
/// timezone designator (`Z` or `±HH:MM` / `±HHMM`) into a UTC [DateTime].
///
/// Returns `null` when [raw] is null, blank, missing a timezone offset,
/// uses an out-of-range clock/offset value, or specifies an impossible
/// calendar date (such as `2026-02-30`).
DateTime? parseTimezoneAwareIso8601Utc(String? raw) {
  if (raw == null) return null;
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;

  final match = _iso8601WithTimezonePattern.firstMatch(trimmed);
  if (match == null) return null;

  final year = int.tryParse(match.group(1)!);
  final month = int.tryParse(match.group(2)!);
  final day = int.tryParse(match.group(3)!);
  final hour = int.tryParse(match.group(4)!);
  final minute = int.tryParse(match.group(5)!);
  final second = int.tryParse(match.group(6)!);

  if (year == null ||
      month == null ||
      day == null ||
      hour == null ||
      minute == null ||
      second == null) {
    return null;
  }

  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  if (hour > 23 || minute > 59 || second > 59) return null;

  final calendarCheck = DateTime.utc(year, month, day);
  if (calendarCheck.year != year ||
      calendarCheck.month != month ||
      calendarCheck.day != day) {
    return null;
  }

  final timezonePart = match.group(8)!;
  if (timezonePart != 'Z' && timezonePart != 'z') {
    final digits = timezonePart.substring(1).replaceAll(':', '');
    if (digits.length != 4) return null;
    final offsetHours = int.tryParse(digits.substring(0, 2));
    final offsetMinutes = int.tryParse(digits.substring(2, 4));
    if (offsetHours == null ||
        offsetMinutes == null ||
        offsetHours > 23 ||
        offsetMinutes > 59) {
      return null;
    }
  }

  final parsed = DateTime.tryParse(trimmed);
  if (parsed == null || !parsed.isUtc) return null;
  return parsed;
}
