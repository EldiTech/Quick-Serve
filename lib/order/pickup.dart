import '../stores/store_data.dart';

/// Philippine time is always UTC+8: no daylight saving.
const _manilaOffset = Duration(hours: 8);

/// Slots are this far apart, in minutes.
const slotStep = 15;

/// The last slot is this long before closing, in minutes.
const lastSlotBeforeClose = 30;

/// Pickup can be booked up to this many days after the first allowed day.
const bookAheadDays = 7;

/// [instant] as Manila's wall clock, in a UTC [DateTime] (so its fields are
/// Manila's, whatever the phone's time zone).
DateTime manilaWall(DateTime instant) => instant.toUtc().add(_manilaOffset);

/// The instant at [minutes] after midnight, Manila time, on [day]'s date.
DateTime fromManila(DateTime day, int minutes) => DateTime.utc(
  day.year,
  day.month,
  day.day,
).add(Duration(minutes: minutes)).subtract(_manilaOffset);

/// One day a store can be picked up from, and its times.
class PickupDay {
  const PickupDay(this.day, this.slots);

  /// The Manila date, at 00:00 (UTC fields).
  final DateTime day;

  /// The times, as instants.
  final List<DateTime> slots;
}

/// "As soon as possible" works now: the store is open, needs no notice, and
/// won't close before the order is ready.
bool asapAvailable(Store store, DateTime now) {
  final hours = store.hours;
  if (hours == null || store.leadDays > 0) return false;
  final wall = manilaWall(now);
  final today = hours[wall.weekday];
  if (today == null) return false;
  final minute = wall.hour * 60 + wall.minute;
  return today.open <= minute && minute + store.prepMinutes <= today.close;
}

/// When an "as soon as possible" order should be ready.
DateTime asapTime(Store store, DateTime now) =>
    now.add(Duration(minutes: store.prepMinutes));

/// Every day and time the store can have an order ready: from today plus its
/// notice, for [bookAheadDays] more days, every [slotStep] minutes from
/// opening plus prep time to [lastSlotBeforeClose] before closing. Days
/// without a time are left out; empty when the store has no hours.
List<PickupDay> pickupDays(Store store, DateTime now) {
  final hours = store.hours;
  if (hours == null) return const [];
  final wall = manilaWall(now);
  final today = DateTime.utc(wall.year, wall.month, wall.day);
  final nowMinute = wall.hour * 60 + wall.minute;
  final days = <PickupDay>[];
  for (
    var offset = store.leadDays;
    offset <= store.leadDays + bookAheadDays;
    offset++
  ) {
    final day = DateTime.utc(today.year, today.month, today.day + offset);
    final open = hours[day.weekday];
    if (open == null) continue;
    var first = open.open + store.prepMinutes;
    if (offset == 0 && nowMinute + store.prepMinutes > first) {
      first = nowMinute + store.prepMinutes;
    }
    first = (first + slotStep - 1) ~/ slotStep * slotStep;
    final last = open.close - lastSlotBeforeClose;
    final slots = [
      for (var m = first; m <= last; m += slotStep) fromManila(day, m),
    ];
    if (slots.isNotEmpty) days.add(PickupDay(day, slots));
  }
  return days;
}

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// "Mon" for [DateTime.monday] (1) … "Sun" for [DateTime.sunday] (7).
String weekdayLabel(int weekday) => _weekdays[weekday - 1];

/// "Today", "Tomorrow", else "Tue 16 Dec", for a [PickupDay.day].
String dayLabel(DateTime day, DateTime now) {
  final wall = manilaWall(now);
  final today = DateTime.utc(wall.year, wall.month, wall.day);
  final diff = DateTime.utc(
    day.year,
    day.month,
    day.day,
  ).difference(today).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Tomorrow';
  return '${_weekdays[day.weekday - 1]} ${day.day} ${_months[day.month - 1]}';
}

/// "2:30 PM", in Manila time.
String timeLabel(DateTime instant) {
  final wall = manilaWall(instant);
  final hour = wall.hour % 12 == 0 ? 12 : wall.hour % 12;
  final minute = wall.minute.toString().padLeft(2, '0');
  return '$hour:$minute ${wall.hour < 12 ? 'AM' : 'PM'}';
}

/// The Manila date of [instant], at 00:00 (UTC fields), like
/// [PickupDay.day].
DateTime manilaDay(DateTime instant) {
  final wall = manilaWall(instant);
  return DateTime.utc(wall.year, wall.month, wall.day);
}

/// The instant today began in Manila.
DateTime manilaMidnight(DateTime now) => fromManila(manilaDay(now), 0);

/// "As soon as possible · about 2:45 PM" or "Tue 16 Dec · 2:30 PM".
String pickupLabel({
  required bool asap,
  required DateTime at,
  required DateTime now,
}) => asap
    ? 'As soon as possible · about ${timeLabel(at)}'
    : '${dayLabel(manilaDay(at), now)} · ${timeLabel(at)}';

/// A pickup time in a list: "2:30 PM" today, else "Tomorrow · 2:30 PM" or
/// "Fri 18 Dec · 2:30 PM".
String pickupShort(DateTime at, DateTime now) {
  final day = dayLabel(manilaDay(at), now);
  return day == 'Today' ? timeLabel(at) : '$day · ${timeLabel(at)}';
}
