// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// Catching the emojis that float up with a finger (lib/gruppechat/
// emoji_catching.dart): Synnøve's «Gjør det mulig å fange en eller to. Når
// man slipper den så flyr den opp». How it feels can only be checked on a
// phone.

import 'package:fluffychat/gruppechat/emoji_catching.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const s = Duration(seconds: 1);
  final flights = <Offset?>[
    const Offset(100, 300),
    const Offset(200, 300),
    null, // not on the screen, or shrinking away
  ];

  test('a finger catches the emoji under it, which follows the finger', () {
    final catcher = GruppechatEmojiCatcher();
    expect(catcher.catchAt(1, const Offset(150, 500), s, flights), isNull);
    expect(catcher.busyAt(s), isFalse);
    expect(catcher.catchAt(1, const Offset(190, 310), s, flights), 1);
    expect(catcher.busyAt(s * 10), isTrue);
    catcher.move(1, const Offset(50, 400));
    expect(catcher.centerOf(1, flights[1], s * 2), const Offset(50, 400));
    // The other still floats on its own flight
    expect(catcher.centerOf(0, const Offset(1, 2), s), const Offset(1, 2));
  });

  test('two fingers catch two, and each lets go of its own', () {
    final catcher = GruppechatEmojiCatcher();
    expect(catcher.catchAt(1, const Offset(100, 300), s, flights), 0);
    // The one already held can't be caught again
    expect(catcher.catchAt(2, const Offset(110, 300), s, flights), isNull);
    expect(catcher.catchAt(2, const Offset(200, 300), s, flights), 1);
    expect(catcher.heldPointers, unorderedEquals([1, 2]));
    catcher.release(1, s);
    expect(catcher.heldPointers, [2]);
    expect(catcher.centerOf(1, null, s * 3), const Offset(200, 300));
  });

  test('let go, it flies up and off the top', () {
    final catcher = GruppechatEmojiCatcher();
    catcher.catchAt(1, const Offset(100, 300), s, flights);
    catcher.release(1, s);
    final soon = catcher.centerOf(
      0,
      null,
      s + const Duration(milliseconds: 100),
    )!;
    expect(soon.dy, lessThan(300));
    expect(catcher.busyAt(s + const Duration(milliseconds: 100)), isTrue);
    // 300 px and the margin at its speed
    final gone =
        s +
        Duration(
          milliseconds:
              ((300 + GruppechatEmojiCatcher.margin) / catcher.speed * 1000)
                  .ceil() +
              10,
        );
    expect(catcher.centerOf(0, null, gone), isNull);
    expect(catcher.busyAt(gone), isFalse);
  });

  test('an emoji held too long flies off by itself', () {
    final catcher = GruppechatEmojiCatcher();
    catcher.catchAt(1, const Offset(100, 300), s, flights);
    catcher.letGoOfOld(s * 5);
    expect(catcher.heldPointers, [1]);
    catcher.letGoOfOld(s + catcher.longestHold);
    expect(catcher.heldPointers, isEmpty);
    expect(catcher.busyAt(s * 13), isFalse);
    // The finger moving on doesn't bring it back
    catcher.move(1, const Offset(5, 5));
    expect(catcher.centerOf(0, null, s * 13), isNull);
  });
}
