// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';
import 'dart:ui';

/// Catching the emojis that float up over the chat (effects.dart) with a
/// finger, as Synnøve wished: «Gjør det mulig å fange en eller to. Når man
/// slipper den så flyr den opp». Each finger holds one emoji, which follows
/// it; let go, it flies up and off the top of the screen.
///
/// Emojis are known by their index; where each is in its own flight is
/// given by the caller, as `flights`, null where it can't be caught.
/// Times are how long the effect has played.
class GruppechatEmojiCatcher {
  /// How far from an emoji's middle a finger still catches it.
  final double reach;

  /// How fast a let-go emoji flies up, in pixels a second.
  final double speed;

  /// How long an emoji can be held before it flies off by itself, so a
  /// touch that never ends doesn't keep later effects waiting.
  final Duration longestHold;

  /// How far above the top an emoji has to be to be gone.
  static const double margin = 40;

  GruppechatEmojiCatcher({
    this.reach = 36,
    this.speed = 800,
    this.longestHold = const Duration(seconds: 10),
  });

  /// The emoji each held finger holds, and since when.
  final _held = <int, ({int emoji, Duration since})>{};

  /// Where each caught emoji was last held.
  final _at = <int, Offset>{};

  /// When each let-go emoji was let go.
  final _letGo = <int, Duration>{};

  /// The fingers holding an emoji.
  Iterable<int> get heldPointers => _held.keys;

  /// Whether [emoji] was ever caught: it no longer follows its own flight.
  bool isCaught(int emoji) => _at.containsKey(emoji);

  /// The free emoji nearest [point], within [reach], or null.
  int? nearest(Offset point, List<Offset?> flights) {
    int? best;
    var bestDistance = reach;
    for (var i = 0; i < flights.length; i++) {
      final flight = flights[i];
      if (flight == null || isCaught(i)) continue;
      final distance = (flight - point).distance;
      if (distance <= bestDistance) {
        best = i;
        bestDistance = distance;
      }
    }
    return best;
  }

  /// [pointer] goes down at [point]: it catches the nearest free emoji, if
  /// any, and that is returned.
  int? catchAt(int pointer, Offset point, Duration now, List<Offset?> flights) {
    if (_held.containsKey(pointer)) return null;
    final emoji = nearest(point, flights);
    if (emoji == null) return null;
    _held[pointer] = (emoji: emoji, since: now);
    _at[emoji] = point;
    return emoji;
  }

  /// [pointer] moved to [point]: what it holds follows.
  void move(int pointer, Offset point) {
    if (_held[pointer] case final held?) _at[held.emoji] = point;
  }

  /// [pointer] lifts: what it holds flies up from where it is.
  void release(int pointer, Duration now) {
    if (_held.remove(pointer) case final held?) _letGo[held.emoji] = now;
  }

  /// Lets go of what has been held for [longestHold], as if the finger had
  /// lifted then.
  void letGoOfOld(Duration now) {
    if (_held.isEmpty) return;
    for (final MapEntry(key: pointer, value: held) in _held.entries.toList()) {
      if (now - held.since >= longestHold) {
        _held.remove(pointer);
        _letGo[held.emoji] = held.since + longestHold;
      }
    }
  }

  /// Where [emoji] is at [now]: on its own [flight] until caught, then
  /// under the finger, then flying up, swaying a little; null once it has
  /// left the top.
  Offset? centerOf(int emoji, Offset? flight, Duration now) {
    final at = _at[emoji];
    if (at == null) return flight;
    final letGo = _letGo[emoji];
    if (letGo == null) return at;
    final seconds = (now - letGo).inMicroseconds / 1e6;
    final y = at.dy - speed * seconds;
    if (y < -margin) return null;
    return Offset(at.dx + sin(seconds * 7) * 8, y);
  }

  /// Whether something is still held, or let go and not yet off the top.
  bool busyAt(Duration now) =>
      _held.isNotEmpty ||
      _letGo.keys.any((emoji) => centerOf(emoji, null, now) != null);
}
