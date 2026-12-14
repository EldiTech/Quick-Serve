import 'package:flutter_test/flutter_test.dart';
import 'package:quickserve/store_side/owner_repository.dart';

void main() {
  test('an invite code may be typed with spaces, dashes and lowercase', () {
    expect(normalizeInviteCode(' abcd-2345 '), 'ABCD2345');
    expect(normalizeInviteCode('ab cd 23 45'), 'ABCD2345');
  });

  test('a code that is not 8 characters of the alphabet is no code', () {
    expect(normalizeInviteCode('ABCD234'), isNull); // 7
    expect(normalizeInviteCode('ABCD23456'), isNull); // 9
    expect(normalizeInviteCode('ABCD2340'), isNull); // 0 isn't used
    expect(normalizeInviteCode('ABCD2341'), isNull); // nor 1
    expect(normalizeInviteCode('IOIO2345'), isNull); // nor I or O
    expect(normalizeInviteCode(''), isNull);
  });
}
