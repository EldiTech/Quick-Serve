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
  if (store.hours == null) return null;
  if (store.paused) return 'Not taking orders right now';
  final next = _nextChange(store, now);
  if (next == null) return null;
  return '${next.open ? 'Open' : 'Closed'} · ${next.verb} ${next.when}';
}

/// A store's state in two short parts for its card: a badge word ("Open",
/// "Closed", "Paused") and a line that fits one line ("Closes 9:00 PM",
/// "Opens Tue 10:00 AM", "Not taking orders").
typedef StoreBadge = ({bool open, String label, String detail});

/// What a store card shows about now, or null without hours (or when the
/// store never opens).
StoreBadge? storeBadge(Store store, DateTime now) {
  if (store.hours == null) return null;
  if (store.paused) {
    return (open: false, label: 'Paused', detail: 'Not taking orders');
  }
  final next = _nextChange(store, now);
  if (next == null) return null;
  final verb = '${next.verb[0].toUpperCase()}${next.verb.substring(1)}';
  return (
    open: next.open,
    label: next.open ? 'Open' : 'Closed',
    detail: '$verb ${next.when}',
  );
}

/// Whether the store is open at [now] and its next change: "closes" at
/// "9:00 PM", or "opens" at "Tue 10:00 AM". Null if it never opens.
({bool open, String verb, String when})? _nextChange(
  Store store,
  DateTime now,
) {
  final hours = store.hours;
  if (hours == null) return null;
  final wall = manilaWall(now);
  final today = DateTime.utc(wall.year, wall.month, wall.day);
  final minute = wall.hour * 60 + wall.minute;
  final todays = hours[wall.weekday];
  if (todays != null) {
    if (todays.open <= minute && minute < todays.close) {
      return (
        open: true,
        verb: 'closes',
        when: timeLabel(fromManila(today, todays.close)),
      );
    }
    if (minute < todays.open) {
      return (
        open: false,
        verb: 'opens',
        when: timeLabel(fromManila(today, todays.open)),
      );
    }
  }
  for (var ahead = 1; ahead <= 7; ahead++) {
    final day = DateTime.utc(today.year, today.month, today.day + ahead);
    final open = hours[day.weekday];
    if (open == null) continue;
    return (
      open: false,
      verb: 'opens',
      when:
          '${weekdayLabel(day.weekday)} ${timeLabel(fromManila(day, open.open))}',
    );
  }
  return null;
}
