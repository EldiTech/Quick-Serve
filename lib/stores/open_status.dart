import '../order/pickup.dart';
import 'store_data.dart';

/// The store is open at [now]: from opening (included) to closing (not), on
/// Manila's weekday, whatever the phone's time zone.
bool isOpenNow(Store store, DateTime now) {
  final wall = manilaWall(now);
  final today = store.hours?[wall.weekday];
  if (today == null) return false;
  final minute = wall.hour * 60 + wall.minute;
  return today.open <= minute && minute < today.close;
}

/// What a store card says about now: "Open · closes 9:00 PM", "Closed ·
/// opens 8:00 AM" (later today), "Closed · opens Tue 10:00 AM" (a later
/// day), "Not taking orders right now" (paused), or null without hours.
String? openStatus(Store store, DateTime now) {
  final hours = store.hours;
  if (hours == null) return null;
  if (store.paused) return 'Not taking orders right now';
  final wall = manilaWall(now);
  final today = DateTime.utc(wall.year, wall.month, wall.day);
  final minute = wall.hour * 60 + wall.minute;
  final todays = hours[wall.weekday];
  if (todays != null) {
    if (todays.open <= minute && minute < todays.close) {
      return 'Open · closes ${timeLabel(fromManila(today, todays.close))}';
    }
    if (minute < todays.open) {
      return 'Closed · opens ${timeLabel(fromManila(today, todays.open))}';
    }
  }
  for (var ahead = 1; ahead <= 7; ahead++) {
    final day = DateTime.utc(today.year, today.month, today.day + ahead);
    final open = hours[day.weekday];
    if (open == null) continue;
    return 'Closed · opens ${weekdayLabel(day.weekday)} '
        '${timeLabel(fromManila(day, open.open))}';
  }
  return null;
}
