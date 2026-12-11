// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// The files the sounds and effects need (lib/gruppechat/sounds.dart,
// effects.dart, made by scripts/gruppechat_sounds.py), and an effect's
// animation, which goes once it has played. How it looks and sounds can
// only be checked on a phone.

import 'dart:io';
import 'dart:math';

import 'package:collection/collection.dart';
import 'package:fluffychat/gruppechat/effects.dart';
import 'package:fluffychat/gruppechat/sounds.dart';
import 'package:fluffychat/gruppechat/swipe_back.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  // Synnøve: «enda mer fyrverkeri når noen skriver "gratulerer"», and «la
  // fyrverkerishowet til sammen vare i 3-4 sekunder»
  test('the fireworks for congratulations burst all through 3–4 seconds', () {
    final duration = gruppechatEffectDuration(GruppechatEffect.fireworks);
    expect(duration.inMilliseconds, inInclusiveRange(3000, 4000));
    expect(gruppechatFireworksBursts, greaterThanOrEqualTo(12));
    for (var seed = 0; seed < 20; seed++) {
      final starts = gruppechatFireworksStarts(
        gruppechatFireworksBursts,
        Random(seed),
      );
      // Something bursts at every moment of the show, and the last fade
      // by its end
      for (var progress = 0.02; progress < 0.98; progress += 0.04) {
        expect(
          starts.any(
            (start) =>
                progress >= start &&
                progress < start + gruppechatFireworksBurstLength,
          ),
          isTrue,
          reason: 'seed $seed at $progress',
        );
      }
      expect(
        starts.every((s) => s + gruppechatFireworksBurstLength <= 1),
        isTrue,
      );
    }
  });

  test('every sound is in the app, and Android has the notification ones', () {
    for (final sound in GruppechatSound.values) {
      expect(File(sound.asset).existsSync(), isTrue, reason: sound.asset);
      final raw = 'android/app/src/main/res/raw/${sound.file}.wav';
      expect(File(raw).existsSync(), isTrue, reason: raw);
      // Android's resource names allow only these
      expect(sound.file, matches(RegExp(r'^[a-z0-9_]+$')));
    }
    for (final effect in GruppechatEffect.values) {
      expect(File(effect.asset).existsSync(), isTrue, reason: effect.asset);
    }
    expect(File('assets/sounds/gc_received.wav').existsSync(), isTrue);
  });

  testWidgets('an effect plays over the chat, then goes', (tester) async {
    // Each effect, emojis floating up (lib/gruppechat/effects.dart,
    // gruppechatFloatingEmojisOf), and the quiet fireworks of
    // congratulations (gruppechatCongratulatesOf)
    final sounds = <String>[];
    GruppechatSounds.onPlay = (asset, _) => sounds.add(asset);
    addTearDown(() => GruppechatSounds.onPlay = null);
    for (final play in <GruppechatPlay>[
      for (final effect in GruppechatEffect.values)
        (effect: effect, emojis: [effect.emoji], chosen: true),
      (effect: null, emojis: ['🥰'], chosen: false),
      // Two side by side, as «🍆🍑» sends them
      (effect: null, emojis: ['🍆', '🍑'], chosen: false),
      (effect: GruppechatEffect.fireworks, emojis: ['🎆'], chosen: false),
    ]) {
      sounds.clear();
      var done = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Stack(
            children: [
              const Placeholder(),
              Positioned.fill(
                child: GruppechatEffectOverlay(
                  key: ValueKey(play),
                  play: play,
                  onDone: () => done = true,
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(CustomPaint), findsWidgets);
      expect(done, isFalse);
      await tester.pump(const Duration(seconds: 3));
      expect(done, isTrue, reason: play.emojis.join());
      // Only an effect the sender chose plays its sound
      expect(sounds, [
        if (play.chosen) play.effect!.asset,
      ], reason: play.emojis.join());
    }
  });

  // Synnøve: «Gjør det mulig å fange en eller to. Når man slipper den så
  // flyr den opp» (lib/gruppechat/emoji_catching.dart)
  testWidgets('a floating emoji can be caught, held and let go, and a touch '
      'elsewhere still reaches the chat', (tester) async {
    var done = 0;
    var chatTaps = 0;
    var backs = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: GruppechatSwipeBack(
          enabled: true,
          onBack: () => backs++,
          child: Stack(
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (_) => chatTaps++,
                child: const SizedBox.expand(),
              ),
              Positioned.fill(
                child: GruppechatEffectOverlay(
                  play: (effect: null, emojis: ['🥰'], chosen: false),
                  onDone: () => done++,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    final overlay = tester.renderObject(
      find
          .descendant(
            of: find.byType(GruppechatEffectOverlay),
            matching: find.byType(Listener),
          )
          .first,
    );
    bool onEmoji(Offset point) =>
        tester.hitTestOnBinding(point).path.any((e) => e.target == overlay);
    final points = [
      for (var y = 0.0; y < 600; y += 8)
        for (var x = 24.0; x < 560; x += 8) Offset(x, y),
    ];
    // Where they float is random: wait a few frames for one, if need be
    var emoji = points.firstWhereOrNull(onEmoji);
    for (var i = 0; emoji == null && i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      emoji = points.firstWhereOrNull(onEmoji);
    }
    final elsewhere = points.firstWhere((point) => !onEmoji(point));

    await tester.tapAt(elsewhere);
    expect(chatTaps, 1);

    final finger = await tester.startGesture(emoji!);
    expect(chatTaps, 1);
    // Held past the end of the effect, it stays
    await tester.pump(const Duration(seconds: 4));
    expect(done, 0);
    // Dragged sideways, it doesn't go back to the chat list
    for (var i = 0; i < 6; i++) {
      await finger.moveBy(const Offset(50, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await finger.up();
    expect(backs, 0);
    await tester.pump(const Duration(milliseconds: 100));
    // Let go, it flies up and off, and then the effect is done, once
    expect(done, 0);
    await tester.pump(const Duration(seconds: 2));
    expect(done, 1);
    await tester.pump(const Duration(seconds: 1));
    expect(done, 1);
  });

  // With gold glitter and snow (1.1.45) the list grew past the height a
  // bottom sheet gets on a small phone
  testWidgets('every effect can be picked on a small phone', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    GruppechatEffect? picked;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('nb'),
        localizationsDelegates: const [
          ...L10n.localizationsDelegates,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: L10n.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                picked = (await gruppechatPickSendStyle(context))?.effect,
            child: const Text('send'),
          ),
        ),
      ),
    );
    // The translations load first
    await tester.pumpAndSettle();
    await tester.tap(find.text('send'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final last = find.byKey(Key('effect_${GruppechatEffect.values.last.name}'));
    await tester.scrollUntilVisible(
      last,
      100,
      scrollable: find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(last);
    await tester.pumpAndSettle();
    expect(picked, GruppechatEffect.values.last);
  });
}
