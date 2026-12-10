// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';

import 'package:fluffychat/gruppechat/emoji_catching.dart';
import 'package:fluffychat/gruppechat/plus_lines.dart';
import 'package:fluffychat/gruppechat/sounds.dart';
import 'package:fluffychat/gruppechat/spoilers.dart';
import 'package:fluffychat/gruppechat/swipe_back.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// What a message can be sent with: an animation over the chat, with a
/// sound, for whoever has the chat open when it comes in or opens it
/// unread.
enum GruppechatEffect {
  confetti('🎉', 'gc_effect_konfetti'),
  hearts('❤️', 'gc_effect_hjerter'),
  balloons('🎈', 'gc_effect_ballonger'),
  fireworks('🎆', 'gc_effect_fyrverkeri'),
  cats('🐱', 'gc_effect_katter', floats: true),
  glitter('✨', 'gc_effect_glitter'),
  snow('❄️', 'gc_effect_sno');

  final String emoji;
  final String sound;

  /// Whether it is drawn as its [emoji] floating up, as a message of only
  /// a [gruppechatFloatingEmojis] emoji is.
  final bool floats;

  const GruppechatEffect(this.emoji, this.sound, {this.floats = false});

  String get asset => 'assets/sounds/$sound.wav';

  String label(L10n l10n) => switch (this) {
    confetti => l10n.gruppechatEffectConfetti,
    hearts => l10n.gruppechatEffectHearts,
    balloons => l10n.gruppechatEffectBalloons,
    fireworks => l10n.gruppechatEffectFireworks,
    cats => l10n.gruppechatEffectCats,
    glitter => l10n.gruppechatEffectGlitter,
    snow => l10n.gruppechatEffectSnow,
  };

  static GruppechatEffect? byName(Object? name) =>
      values.where((effect) => effect.name == name).firstOrNull;
}

/// Where in a message its effect is named. Other Matrix apps ignore it and
/// show the message as usual.
const gruppechatEffectKey = 'im.gruppechat.effect';

/// The effect [event] was sent with, if any.
GruppechatEffect? gruppechatEffectOf(Event event) =>
    event.type == EventTypes.Message && !event.redacted
    ? GruppechatEffect.byName(event.content[gruppechatEffectKey])
    : null;

/// The emojis that, sent on their own, float up over the chat as they do
/// in Messenger: hearts and loving faces.
const gruppechatFloatingEmojis = [
  '❤️‍🔥', '❤️', '🧡', '💛', '💚', '💙', '💜', '🖤', '🤍', '🤎', '🩷', '🩵', //
  '🩶', '💕', '💞', '💓', '💗', '💖', '💘', '💝', '💟', '🥰', '😍', '😘', '😻',
];

/// The emoji that floats up for [event]: a text message, not an edit and
/// without an effect, that is one to three of one of
/// [gruppechatFloatingEmojis] and nothing else. ❤ counts as ❤️, as some
/// keyboards leave out the variation selector.
String? gruppechatFloatingEmojiOf(Event event) {
  if (!_maySetOff(event, const {MessageTypes.Text})) return null;
  // Longer than three of any of them with spaces: not worth looking at
  if (event.body.length > 40) return null;
  final body = _bare(event.body);
  for (var n = 1; n <= 3; n++) {
    if (body.length % n != 0) continue;
    final one = body.substring(0, body.length ~/ n);
    if (one * n == body) {
      if (_floatingByBare[one] case final emoji?) return emoji;
    }
  }
  return null;
}

final _invisible = RegExp(r'[\s\uFE0F]');

String _bare(String text) => text.replaceAll(_invisible, '');

final _floatingByBare = {
  for (final emoji in gruppechatFloatingEmojis) _bare(emoji): emoji,
};

/// «Gratulerer» and «gratulere», «god jul» and «godt nyttår» (or «godt nytt
/// år»), in any case, as words of their own. Without a lookbehind, which
/// Safari before 16.4 can't read.
final _congratulations = RegExp(
  r'(^|[^\p{L}])(gratulerer?|god\s+jul|godt\s+nytt\s*år)(?!\p{L})',
  caseSensitive: false,
  unicode: true,
);

/// Whether [event] says congratulations, which sets off fireworks over the
/// chat: a text or /me message, not an edit and without an effect, with
/// «gratulerer», «god jul» or «godt nyttår» in it, not only in the message
/// it replies to.
bool gruppechatCongratulatesOf(Event event) {
  if (!_maySetOff(event, const {MessageTypes.Text, MessageTypes.Emote})) {
    return false;
  }
  // This runs for every message on each timeline update: the cheap check
  // first, on the body with the quote of a reply
  final body = event.body.toLowerCase();
  return (body.contains('gratuler') ||
          body.contains('jul') ||
          body.contains('nytt')) &&
      _congratulations.hasMatch(event.calcUnlocalizedBody(hideReply: true));
}

/// Whether [event] may set off something over the chat its sender didn't
/// choose: a message of one of [types], not deleted, not an edit and
/// without an effect.
bool _maySetOff(Event event, Set<String> types) =>
    event.type == EventTypes.Message &&
    !event.redacted &&
    types.contains(event.messageType) &&
    event.relationshipType != RelationshipTypes.edit &&
    event.content[gruppechatEffectKey] == null &&
    // A word in a spoiler would give it away
    !gruppechatHasSpoiler(event);

/// What [played] in [gruppechatEffectToPlay] knows a message by: the id
/// the sender's phone gave it, if it has one, as one's own message has
/// another id until the server has it.
String gruppechatPlayKey(Event event) => event.transactionId ?? event.eventId;

/// What plays over the chat for a message: an effect, if any, and the emoji
/// its animation shows; without an effect it is a burst of a
/// [gruppechatFloatingEmojiOf] emoji. [chosen] is whether the sender sent
/// it with the effect, which plays with its sound; what the message's own
/// words or emojis set off plays quietly.
typedef GruppechatPlay = ({
  GruppechatEffect? effect,
  String emoji,
  bool chosen,
});

/// What plays over the chat for [event], if anything: the effect it was
/// sent with, a floating emoji, or fireworks for congratulations
/// ([gruppechatCongratulatesOf]).
GruppechatPlay? gruppechatPlayOf(Event event) {
  if (gruppechatEffectOf(event) case final effect?) {
    return (effect: effect, emoji: effect.emoji, chosen: true);
  }
  if (gruppechatFloatingEmojiOf(event) case final emoji?) {
    return (effect: null, emoji: emoji, chosen: false);
  }
  if (gruppechatCongratulatesOf(event)) {
    const fireworks = GruppechatEffect.fireworks;
    return (effect: fireworks, emoji: fireworks.emoji, chosen: false);
  }
  return null;
}

/// Sends [text] to [room] with [effect], formatted and with its mentions
/// as Room.sendTextEvent sends a message.
Future<String?> gruppechatSendWithEffect(
  Room room,
  String text,
  GruppechatEffect effect, {
  Event? inReplyTo,
  String? threadRootEventId,
  String? threadLastEventId,
}) {
  final content = <String, Object?>{
    'msgtype': MessageTypes.Text,
    'body': text,
    gruppechatEffectKey: effect.name,
  };
  final mentions = <String>{
    for (final word in text.split(RegExp(r'\s+')))
      if (word.startsWith('@'))
        // Without the punctuation after a name, as in «@bob!»
        ?_mentioned(room, word.replaceFirst(RegExp(r'[.,!?;:)]+$'), '')),
    ?inReplyTo?.senderId,
  }..remove(room.client.userID);
  final mentionsRoom = text.split(RegExp(r'\s+')).contains('@room');
  if (mentions.isNotEmpty || mentionsRoom) {
    content['m.mentions'] = {
      if (mentionsRoom) 'room': true,
      if (mentions.isNotEmpty) 'user_ids': mentions.toList(),
    };
  }
  // With a «+» at the start of a line kept as text
  final html = gruppechatFormattedBody(room, text);
  if (html != null) {
    content['format'] = 'org.matrix.custom.html';
    content['formatted_body'] = html;
  }
  return room.sendEvent(
    content,
    inReplyTo: inReplyTo,
    threadRootEventId: threadRootEventId,
    threadLastEventId: threadLastEventId,
  );
}

String? _mentioned(Room room, String word) =>
    word.isValidMatrixIdStrict() ? word : room.getMention(word);

/// The message in [newestFirst], the chat's timeline, whose effect should
/// play now: the newest one with something to play ([gruppechatPlayOf])
/// not [played] yet that came in after the chat opened at [openedAt], or
/// was among the [unreadAtOpen] newest messages from others when it
/// opened. Of what the sender did not choose, only the newest floating
/// emoji and the newest congratulations play, so a row of hearts floats
/// once and a row of «gratulerer» sets off fireworks once. [played] holds
/// [gruppechatPlayKey]s.
Event? gruppechatEffectToPlay(
  List<Event> newestFirst, {
  required Set<String> played,
  required DateTime openedAt,
  required int unreadAtOpen,
}) {
  final ownId = newestFirst.firstOrNull?.room.client.userID;
  var fromOthers = 0;
  final newerUnchosen = <GruppechatEffect?>{};
  for (final event in newestFirst) {
    if (event.type != EventTypes.Message || event.status.isError) continue;
    final mine = event.senderId == ownId;
    final unread = !mine && fromOthers < unreadAtOpen;
    if (!mine) fromOthers++;
    final old = event.originServerTs.isBefore(openedAt);
    // Nothing older is new or unread either
    if (old && !unread && fromOthers >= unreadAtOpen) break;
    final play = gruppechatPlayOf(event);
    if (play == null) continue;
    // Floating emojis by null, congratulations by their fireworks
    if (!play.chosen && !newerUnchosen.add(play.effect)) continue;
    if (played.contains(gruppechatPlayKey(event))) continue;
    return event;
  }
  return null;
}

/// Plays [play] ([gruppechatPlayOf]) over whatever is under it, then
/// removes itself: its effect, with the effect's sound if the sender chose
/// it, or without one, its emoji floating up without a sound. Floating
/// emojis can be caught with a finger ([GruppechatEmojiCatcher]); it then
/// stays until the last one let go has flown off.
class GruppechatEffectOverlay extends StatefulWidget {
  final GruppechatPlay play;
  final VoidCallback onDone;

  const GruppechatEffectOverlay({
    required this.play,
    required this.onDone,
    super.key,
  });

  @override
  State<GruppechatEffectOverlay> createState() =>
      _GruppechatEffectOverlayState();
}

class _GruppechatEffectOverlayState extends State<GruppechatEffectOverlay>
    with SingleTickerProviderStateMixin {
  late final Duration _duration = gruppechatEffectDuration(widget.play.effect);

  /// How long it has played, as of the last frame.
  final _elapsed = ValueNotifier(Duration.zero);
  late final Ticker _ticker = createTicker(_tick);
  late final GruppechatEffect? _effect = widget.play.effect;

  late final bool _floats = _effect?.floats ?? true;
  late final List<_Particle> _particles = _Particle.many(_effect);
  final _catcher = GruppechatEmojiCatcher();

  /// The fingers kept from swiping back, until they lift.
  final _exempt = <int>{};

  /// Where the floating emojis can be caught, as last drawn.
  var _catchable = const <Offset?>[];

  /// Each particle's emoji, laid out once.
  late final List<TextPainter> _emojis = [
    if (_floats)
      for (final p in _particles)
        TextPainter(
          text: TextSpan(
            text: widget.play.emoji,
            style: TextStyle(fontSize: 30 * p.size),
          ),
          textDirection: TextDirection.ltr,
        )..layout(),
  ];

  double get _progress =>
      (_elapsed.value.inMicroseconds / _duration.inMicroseconds).clamp(
        0.0,
        1.0,
      );

  void _tick(Duration elapsed) {
    _elapsed.value = elapsed;
    _catcher.letGoOfOld(elapsed);
    if (elapsed >= _duration && !_catcher.busyAt(elapsed)) {
      _ticker.stop();
      widget.onDone();
    }
  }

  @override
  void initState() {
    super.initState();
    _ticker.start();
    if (_effect case final effect? when widget.play.chosen) {
      GruppechatSounds.play(effect.asset);
    }
  }

  @override
  void dispose() {
    // Fingers still down, also on an emoji let go after the longest hold
    _exempt.forEach(GruppechatSwipeBack.endExempt);
    _ticker.dispose();
    _elapsed.dispose();
    for (final emoji in _emojis) {
      emoji.dispose();
    }
    super.dispose();
  }

  void _down(PointerDownEvent event) {
    final caught = _catcher.catchAt(
      event.pointer,
      event.localPosition,
      _elapsed.value,
      _catchable,
    );
    if (caught == null) return;
    // Dragging it sideways doesn't go back to the chat list
    GruppechatSwipeBack.exemptPointer(event.pointer);
    _exempt.add(event.pointer);
    HapticFeedback.selectionClick();
  }

  void _up(PointerEvent event) {
    _catcher.release(event.pointer, _elapsed.value);
    if (_exempt.remove(event.pointer)) {
      GruppechatSwipeBack.endExempt(event.pointer);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.of(context).disableAnimations) {
      // Only the sound, if the sender chose it, for those who turned
      // animations off
      return const SizedBox.shrink();
    }
    if (!_floats) {
      return IgnorePointer(
        child: AnimatedBuilder(
          animation: _elapsed,
          builder: (context, _) => CustomPaint(
            size: Size.infinite,
            painter: _EffectPainter(_effect!, _particles, _progress),
          ),
        ),
      );
    }
    // Only a touch on an emoji is the overlay's ([_EmojiPainter.hitTest]);
    // any other goes through to the chat
    return Listener(
      onPointerDown: _down,
      onPointerMove: (event) =>
          _catcher.move(event.pointer, event.localPosition),
      onPointerUp: _up,
      onPointerCancel: _up,
      child: LayoutBuilder(
        builder: (context, constraints) => AnimatedBuilder(
          animation: _elapsed,
          builder: (context, _) {
            final size = constraints.biggest;
            final now = _elapsed.value;
            final progress = _progress;
            final catchable = <Offset?>[];
            final centers = <Offset?>[];
            final scales = <double>[];
            for (final (i, p) in _particles.indexed) {
              final life = p.lifeAt(progress);
              final flight = p.floatingAt(progress, size);
              // Not while it shrinks away
              catchable.add(life <= _Particle.ending ? flight : null);
              centers.add(_catcher.centerOf(i, flight, now));
              scales.add(_catcher.isCaught(i) ? 1.0 : _Particle.endingAt(life));
            }
            _catchable = catchable;
            return CustomPaint(
              size: Size.infinite,
              painter: _EmojiPainter(
                _emojis,
                centers,
                scales,
                hits: (point) => _catcher.nearest(point, catchable) != null,
              ),
            );
          },
        ),
      ),
    );
  }
}

/// How long [effect] plays, or a floating emoji for null. Fireworks for
/// «gratulerer» go on for a while: Synnøve wanted the show to last 3–4
/// seconds.
Duration gruppechatEffectDuration(GruppechatEffect? effect) =>
    effect == GruppechatEffect.fireworks
    ? const Duration(milliseconds: 3800)
    : const Duration(milliseconds: 3200);

/// How many rockets burst in the fireworks.
const gruppechatFireworksBursts = 16;

/// How long each burst lasts, as a share of the fireworks.
const gruppechatFireworksBurstLength = 0.28;

/// When each of [count] bursts goes off, as a share of the fireworks:
/// the first at once, the rest spread over the show a little at random, so
/// new ones keep coming until the last fade at the end.
List<double> gruppechatFireworksStarts(int count, Random random) {
  const last = 1 - gruppechatFireworksBurstLength;
  return [
    // The first right away
    for (var i = 0; i < count; i++)
      i == 0 ? 0.0 : ((i + random.nextDouble()) / count * last),
  ];
}

class _Particle {
  /// Where across the screen it starts, 0 to 1.
  final double x;

  /// When it starts, as a share of the animation.
  final double delay;
  final double size;
  final double spin;
  final double drift;
  final Color color;

  _Particle(this.x, this.delay, this.size, this.spin, this.drift, this.color);

  /// How far along its own flight it is at [progress], 0 to 1: to the end
  /// of the animation, or for [length] of it.
  double lifeAt(double progress, {double? length}) =>
      ((progress - delay) / (length ?? 1 - delay)).clamp(0.0, 1.0);

  /// Where it is as a floating emoji at [progress] on a screen of [size],
  /// rising from the bottom and swaying; null before it starts and after
  /// it ends.
  Offset? floatingAt(double progress, Size size) {
    final t = lifeAt(progress);
    if (t <= 0 || t >= 1) return null;
    return Offset(
      (x + drift * sin(t * 7)) * size.width,
      size.height + 30 - t * (size.height + 80),
    );
  }

  /// Where in its flight it starts to shrink (or fade) away.
  static const double ending = 0.8;

  /// 1, going to 0 over the last fifth of its flight [t]. Shrinking rather
  /// than fading a floating emoji: fading a picture would take a layer each.
  static double endingAt(double t) => t > ending ? (1 - t) / (1 - ending) : 1.0;

  static const _party = [
    Color(0xFFFF4F8B),
    Color(0xFFFFC93C),
    Color(0xFF4FC3F7),
    Color(0xFF7CDA6B),
    Color(0xFFB388FF),
    Color(0xFFFF8A50),
  ];

  /// The particles of [effect], or of a floating emoji for null.
  static List<_Particle> many(GruppechatEffect? effect) {
    final random = Random();
    final count = switch (effect) {
      GruppechatEffect.confetti => 90,
      GruppechatEffect.hearts => 28,
      GruppechatEffect.balloons => 14,
      GruppechatEffect.fireworks => gruppechatFireworksBursts,
      GruppechatEffect.glitter => 120,
      GruppechatEffect.snow => 70,
      GruppechatEffect.cats || null => 22,
    };
    final starts = effect == GruppechatEffect.fireworks
        ? gruppechatFireworksStarts(count, random)
        : null;
    return [
      for (var i = 0; i < count; i++)
        _Particle(
          random.nextDouble(),
          starts?[i] ?? random.nextDouble() * 0.35,
          0.6 + random.nextDouble() * 0.8,
          (random.nextDouble() - 0.5) * 12,
          (random.nextDouble() - 0.5) * 0.15,
          switch (effect) {
            GruppechatEffect.hearts => Color.lerp(
              const Color(0xFFFF4F8B),
              const Color(0xFFE0115F),
              random.nextDouble(),
            )!,
            // From deep gold to pale gold
            GruppechatEffect.glitter => Color.lerp(
              const Color(0xFFB8860B),
              gruppechatGlitterPaleGold,
              random.nextDouble(),
            )!,
            GruppechatEffect.snow => Colors.white,
            _ => _party[random.nextInt(_party.length)],
          },
        ),
    ];
  }
}

class _EffectPainter extends CustomPainter {
  final GruppechatEffect effect;
  final List<_Particle> particles;
  final double progress;

  _EffectPainter(this.effect, this.particles, this.progress);

  @override
  void paint(Canvas canvas, Size size) {
    // Shared by the particles, each setting its own colour
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final glint = Paint();
    final length = effect == GruppechatEffect.fireworks
        ? gruppechatFireworksBurstLength
        : null;
    for (final p in particles) {
      final t = p.lifeAt(progress, length: length);
      if (t <= 0 || t >= 1) continue;
      final fade = _Particle.endingAt(t);
      final paint = Paint()..color = p.color.withValues(alpha: fade);
      switch (effect) {
        case GruppechatEffect.confetti:
          // Falls from the top, turning
          final center = Offset(
            (p.x + p.drift * sin(t * 6)) * size.width,
            -20 + t * (size.height + 40),
          );
          canvas.save();
          canvas.translate(center.dx, center.dy);
          canvas.rotate(p.spin * t);
          canvas.drawRect(
            Rect.fromCenter(
              center: Offset.zero,
              width: 8 * p.size,
              height: 14 * p.size,
            ),
            paint,
          );
          canvas.restore();
        case GruppechatEffect.hearts:
          // Floats up from the bottom
          _heart(
            canvas,
            Offset(
              (p.x + p.drift * sin(t * 8)) * size.width,
              size.height + 30 - t * (size.height + 60),
            ),
            22 * p.size,
            paint,
          );
        case GruppechatEffect.balloons:
          final center = Offset(
            (p.x + p.drift * sin(t * 5)) * size.width,
            size.height + 60 - t * (size.height + 140),
          );
          final r = 26 * p.size;
          canvas.drawLine(
            center + Offset(0, r * 1.2),
            center + Offset(sin(t * 9) * 6, r * 3),
            Paint()
              ..color = paint.color.withValues(alpha: 0.6 * fade)
              ..strokeWidth = 1.5,
          );
          canvas.drawOval(
            Rect.fromCenter(center: center, width: r * 1.7, height: r * 2.1),
            paint,
          );
        case GruppechatEffect.fireworks:
          // Each rocket bursts into a ring of sparks
          final origin = Offset(
            (0.15 + p.x * 0.7) * size.width,
            (0.2 + p.drift.abs() * 2) * size.height,
          );
          const sparks = 24;
          for (var i = 0; i < sparks; i++) {
            final angle = 2 * pi * i / sparks + p.spin;
            final reach = Curves.easeOut.transform(t) * 120 * p.size;
            canvas.drawCircle(
              origin + Offset(cos(angle), sin(angle) + t * 0.6) * reach,
              3.2 * (1 - t) + 1,
              paint,
            );
          }
        case GruppechatEffect.glitter:
          // Falls slowly from the top, twinkling: each speck flares up and
          // nearly goes out as it turns
          final center = Offset(
            (p.x + p.drift * sin(t * 5)) * size.width,
            -10 + t * (size.height + 20),
          );
          final twinkle = 0.15 + 0.85 * (0.5 + 0.5 * sin(t * 18 + p.spin * 3));
          final r = 4.5 * p.size * twinkle;
          final star = gruppechatSparkle(center, r, p.spin * t * 0.3);
          canvas.drawPath(star, paint);
          // A dark gold edge, so pale gold shows on a light chat too
          canvas.drawPath(
            star,
            edge..color = gruppechatGlitterEdgeGold.withValues(alpha: fade),
          );
          canvas.drawCircle(
            center,
            r * 0.25,
            glint..color = Colors.white.withValues(alpha: fade * twinkle),
          );
        case GruppechatEffect.snow:
          // Snowflakes drifting down, with a grey edge so they show on a
          // light chat too
          final center = Offset(
            (p.x + p.drift * 2 * sin(t * 4 + p.spin)) * size.width,
            -15 + t * (size.height + 30),
          );
          final r = 5 * p.size;
          canvas.drawCircle(center, r, paint);
          canvas.drawCircle(
            center,
            r,
            edge..color = const Color(0xFF90A4AE).withValues(alpha: fade),
          );
        case GruppechatEffect.cats:
          // Floating 🐱, drawn by _EmojiPainter
          break;
      }
    }
  }

  void _heart(Canvas canvas, Offset c, double s, Paint paint) {
    final path = Path()
      ..moveTo(c.dx, c.dy + s * 0.35)
      ..cubicTo(
        c.dx - s,
        c.dy - s * 0.3,
        c.dx - s * 0.45,
        c.dy - s,
        c.dx,
        c.dy - s * 0.45,
      )
      ..cubicTo(
        c.dx + s * 0.45,
        c.dy - s,
        c.dx + s,
        c.dy - s * 0.3,
        c.dx,
        c.dy + s * 0.35,
      );
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_EffectPainter old) => old.progress != progress;
}

/// Emojis floating up from the bottom, swaying, and shrinking away at the
/// end, or where [GruppechatEmojiCatcher] has them.
class _EmojiPainter extends CustomPainter {
  final List<TextPainter> emojis;

  /// Where each is, null where it isn't on the screen.
  final List<Offset?> centers;
  final List<double> scales;

  /// Whether a touch at a point catches an emoji.
  final bool Function(Offset) hits;

  _EmojiPainter(this.emojis, this.centers, this.scales, {required this.hits});

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < centers.length; i++) {
      final center = centers[i];
      if (center == null || scales[i] <= 0) continue;
      final emoji = emojis[i];
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.scale(scales[i]);
      emoji.paint(canvas, Offset(-emoji.width / 2, -emoji.height / 2));
      canvas.restore();
    }
  }

  @override
  bool hitTest(Offset position) => hits(position);

  @override
  bool shouldRepaint(_EmojiPainter old) => true;
}

/// The send button in the chat: a tap sends, and a long press (a right
/// click with a mouse) asks how to send ([gruppechatPickSendStyle]).
class GruppechatSendButton extends StatelessWidget {
  final VoidCallback onSend;
  final VoidCallback onSendStyle;
  final Color? backgroundColor;
  final Color? foregroundColor;

  const GruppechatSendButton({
    required this.onSend,
    required this.onSendStyle,
    this.backgroundColor,
    this.foregroundColor,
    super.key,
  });

  // The tooltip sits outside: as the button's own tooltip it took the long
  // press on a phone, so the long press never got here (1.1.58). The name
  // and the long press for screen readers are set here instead.
  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    return Tooltip(
      message: l10n.send,
      excludeFromSemantics: true,
      // One node for screen readers: a button named «Send» that sends, with
      // the long press too
      child: Semantics(
        button: true,
        label: l10n.send,
        onTap: onSend,
        onLongPress: onSendStyle,
        onLongPressHint: l10n.gruppechatSendHow,
        excludeSemantics: true,
        child: GestureDetector(
          onLongPress: onSendStyle,
          onSecondaryTap: onSendStyle,
          child: IconButton(
            key: const Key('send_button'),
            onPressed: onSend,
            style: IconButton.styleFrom(
              backgroundColor: backgroundColor,
              foregroundColor: foregroundColor,
            ),
            icon: const Icon(Icons.send_outlined),
          ),
        ),
      ),
    );
  }
}

/// How the long press on the send button sends a message: with an effect,
/// or (never both) as a spoiler (lib/gruppechat/spoilers.dart).
typedef GruppechatSendStyle = ({GruppechatEffect? effect, bool spoiler});

/// Asks how to send a message, from the send button's long press: «Send as
/// spoiler» first, then the effects.
Future<GruppechatSendStyle?> gruppechatPickSendStyle(BuildContext context) {
  final l10n = L10n.of(context);
  return showModalBottomSheet<GruppechatSendStyle>(
    context: context,
    // As tall as its choices, and scrolls when they don't fit, as on a small
    // phone; by default a sheet stops at half the screen, which cut the last
    // effect off
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            title: Text(
              l10n.gruppechatSendHow,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          ListTile(
            key: const Key('send_as_spoiler'),
            leading: const Text('🙈', style: TextStyle(fontSize: 24)),
            title: Text(l10n.gruppechatSendAsSpoiler),
            onTap: () =>
                Navigator.of(context).pop((effect: null, spoiler: true)),
          ),
          for (final effect in GruppechatEffect.values)
            ListTile(
              key: Key('effect_${effect.name}'),
              leading: Text(effect.emoji, style: const TextStyle(fontSize: 24)),
              title: Text(effect.label(l10n)),
              onTap: () =>
                  Navigator.of(context).pop((effect: effect, spoiler: false)),
            ),
        ],
      ),
    ),
  );
}

/// The glitter's palest gold, and the dark gold edge that makes it show on
/// a light background; glitter rings use them too (avatar_ring.dart).
const gruppechatGlitterPaleGold = Color(0xFFFFE680);
const gruppechatGlitterEdgeGold = Color(0xFF8B6508);

/// A four-pointed star of radius [r] around [c], turned by [angle]: the
/// glitter of the effect, and of glitter rings (avatar_ring.dart).
Path gruppechatSparkle(Offset c, double r, double angle) {
  final path = Path();
  for (var i = 0; i < 8; i++) {
    final a = angle + pi * i / 4;
    final reach = i.isEven ? r : r * 0.3;
    final point = c + Offset(cos(a), sin(a)) * reach;
    i == 0 ? path.moveTo(point.dx, point.dy) : path.lineTo(point.dx, point.dy);
  }
  return path..close();
}
