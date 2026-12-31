/// The English month names, January first.
///
/// [GlassPickerStrings.months] defaults to these; pass your own to a
/// [GlassCalendar], [GlassDatePicker] or [GlassTimePicker] to localize.
const List<String> glassMonthNames = [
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

/// The English weekday names, Monday first, as [DateTime.weekday] counts them.
const List<String> glassWeekdayNames = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

/// The words the date and time pickers show and announce.
///
/// Every control here takes one, and never formats a date itself: give it a
/// set of names for another language, or extend this and override
/// [monthTitle] and [describeDay] for another word order entirely.
class GlassPickerStrings {
  /// Creates the words, English unless said otherwise.
  const GlassPickerStrings({
    this.months = glassMonthNames,
    this.weekdays = glassWeekdayNames,
    this.month = 'Month',
    this.day = 'Day',
    this.year = 'Year',
    this.hour = 'Hour',
    this.minute = 'Minute',
    this.period = 'AM or PM',
    this.am = 'AM',
    this.pm = 'PM',
    this.previousMonth = 'Previous month',
    this.nextMonth = 'Next month',
  });

  /// The twelve month names, January first. Keep it twelve.
  final List<String> months;

  /// The seven weekday names, Monday first. Keep it seven.
  final List<String> weekdays;

  /// Names the month wheel.
  final String month;

  /// Names the day wheel.
  final String day;

  /// Names the year wheel.
  final String year;

  /// Names the hour wheel.
  final String hour;

  /// Names the minute wheel.
  final String minute;

  /// Names the wheel that picks between [am] and [pm].
  final String period;

  /// The morning half of the day, for a 12-hour clock.
  final String am;

  /// The afternoon half of the day, for a 12-hour clock.
  final String pm;

  /// Names the button that shows the month before.
  final String previousMonth;

  /// Names the button that shows the month after.
  final String nextMonth;

  /// The calendar's header for [month], such as "March 2027".
  String monthTitle(DateTime month) => '${months[month.month - 1]} ${month.year}';

  /// How assistive technology reads [day], such as "Monday, 15 March 2027".
  String describeDay(DateTime day) => '${weekdays[day.weekday - 1]}, ${day.day} ${months[day.month - 1]} ${day.year}';

  /// Half of the day, for a 12-hour clock: [am] before noon, [pm] after.
  String halfOfDay(bool afternoon) => afternoon ? pm : am;
}
