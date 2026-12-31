// Formatting shared across the app, so dates and counts read the same
// everywhere.

/// `2026-10-08  09:30`, in local time.
String formatDateTime(DateTime dt, {String gap = '  '}) {
  final t = dt.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)}$gap'
      '${two(t.hour)}:${two(t.minute)}';
}

/// `1 note`, `3 notes`.
String countOf(int n, String singular, String plural) =>
    '$n ${n == 1 ? singular : plural}';

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _weekdaysLong = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];
const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];
const _monthsLong = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// `Mon`.
String weekdayShort(DateTime day) => _weekdays[day.weekday - 1];

/// `Mon` for [weekday] 1 ([DateTime.monday]) to 7.
String weekdayName(int weekday) => _weekdays[weekday - 1];

/// `Monday` for [weekday] 1 ([DateTime.monday]) to 7.
String weekdayNameLong(int weekday) => _weekdaysLong[weekday - 1];

/// `Thu, 9 Oct` (with the year if it isn't [today]'s).
String formatDay(DateTime day, {required DateTime today}) =>
    '${weekdayShort(day)}, ${day.day} ${_months[day.month - 1]}'
    '${day.year == today.year ? '' : ' ${day.year}'}';

/// `Thursday 9 October 2026`, for screen readers.
String formatDayLong(DateTime day) => '${_weekdaysLong[day.weekday - 1]} '
    '${day.day} ${_monthsLong[day.month - 1]} ${day.year}';

/// The local date of [moment], at midnight.
DateTime dayOf(DateTime moment) =>
    DateTime(moment.year, moment.month, moment.day);

/// [day] moved by [days] calendar days (safe across daylight saving).
DateTime addDays(DateTime day, int days) =>
    DateTime(day.year, day.month, day.day + days);

/// Whole calendar days from [from] to [to].
int daysBetween(DateTime from, DateTime to) =>
    DateTime.utc(to.year, to.month, to.day)
        .difference(DateTime.utc(from.year, from.month, from.day))
        .inDays;

/// `Nov` for [month] 11.
String monthShort(int month) => _months[month - 1];

/// `11/26`: a card's expiry, its month and year as printed on
/// cards.
String formatCardMonth(DateTime month) =>
    '${month.month.toString().padLeft(2, '0')}/'
    '${(month.year % 100).toString().padLeft(2, '0')}';

/// `08:30` for minutes from midnight; 1440 is `24:00` (end of the day).
String formatMinutes(int minutes) =>
    '${(minutes ~/ 60).toString().padLeft(2, '0')}:'
    '${(minutes % 60).toString().padLeft(2, '0')}';

/// `24 October`, or `24 October 1995` with a [year] (a date
/// with its year not known).
String formatDayMonth(int day, int month, [int? year]) =>
    '$day ${_monthsLong[month - 1]}${year == null ? '' : ' $year'}';

/// A date as much as is known of it: `24 October 1995`, `24 October`, or
/// `1995`.
String formatKnownDate({int? day, int? month, int? year}) =>
    day == null || month == null
        ? '${year ?? ''}'
        : formatDayMonth(day, month, year);

/// `October 2026` (a month's title, e.g. on a calendar).
String formatMonth(DateTime month) =>
    '${_monthsLong[month.month - 1]} ${month.year}';

/// A file size for people: "820 KB", "12.4 MB", "1.2 GB".
String formatBytes(int bytes) {
  const kb = 1024, mb = 1024 * 1024, gb = 1024 * 1024 * 1024;
  if (bytes < mb) return '${(bytes / kb).ceil()} KB';
  String one(double v) =>
      v >= 100 ? v.round().toString() : v.toStringAsFixed(1);
  if (bytes < gb) return '${one(bytes / mb)} MB';
  return '${one(bytes / gb)} GB';
}

/// `3 Mar 2031`.
String formatShortDate(DateTime day) =>
    '${day.day} ${_months[day.month - 1]} ${day.year}';
