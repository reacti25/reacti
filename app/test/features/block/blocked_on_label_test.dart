// The line under a blocked person's name: a readable day, never the raw
// server timestamp.
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/block/presentation/block_screen.dart';

void main() {
  final now = DateTime(2026, 12, 5, 15);

  test('today and yesterday read as words', () {
    expect(blockedOnLabel('2026-12-05T09:00:00', now: now), 'Blocked today');
    expect(
      blockedOnLabel('2026-12-04T23:00:00', now: now),
      'Blocked yesterday',
    );
  });

  test('an older day reads as a date', () {
    expect(blockedOnLabel('2026-11-12T10:00:00', now: now), 'Blocked 12 Nov');
    expect(
      blockedOnLabel('2025-11-12T10:00:00', now: now),
      'Blocked 12 Nov 2025',
    );
  });

  test('a missing or unreadable timestamp leaves just "Blocked"', () {
    expect(blockedOnLabel(null, now: now), 'Blocked');
    expect(blockedOnLabel('2 days ago', now: now), 'Blocked');
  });
}
