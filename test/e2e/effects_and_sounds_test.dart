// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// Effects and sounds: bob sends a message with confetti, as a long press on
// the send button does (pages/chat/chat.dart), and alice's open chat plays
// it, or plays it when she opens the chat with it unread
// (lib/gruppechat/effects.dart). alice gives the chat its own notification
// sound, which her other devices use too, and only she has
// (lib/gruppechat/sounds.dart). bob also sends gold glitter and Christmas
// snow, and congratulates alice, which sets off fireworks. What it looks
// and sounds like can only be checked on a phone.

@Timeout(Duration(minutes: 3))
library;

import 'package:fluffychat/gruppechat/effects.dart';
import 'package:fluffychat/gruppechat/sounds.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';

import 'utils/test_server.dart';

void main() {
  group('Effects and sounds', skip: skipWithoutTestServer, () {
    late Client alice;
    late Client bob;
    late Room aliceChat;
    late Room bobChat;
    late Timeline aliceTimeline;
    late DateTime aliceOpened;
    late Event confetti;
    late L10n l10n;

    setUpAll(() async {
      l10n = await lookupL10n(const Locale('nb'));
      alice = await logIn('alice');
      bob = await logIn('bob');
      (bobChat, aliceChat) = await directChat(bob, alice);
      // alice has the chat open
      aliceOpened = DateTime.now().subtract(const Duration(seconds: 5));
      aliceTimeline = await aliceChat.getTimeline();
    });
    tearDownAll(logOutEveryone);

    test('a message sent with confetti arrives with it', () async {
      final eventId = await gruppechatSendWithEffect(
        bobChat,
        '**Gratulerer**, ${alice.userID}!',
        GruppechatEffect.confetti,
      );
      confetti = await arrives(
        aliceTimeline,
        'the confetti message',
        (e) => e.eventId == eventId && e.type == EventTypes.Message,
      );
      expect(gruppechatEffectOf(confetti), GruppechatEffect.confetti);
      expect(confetti.body, '**Gratulerer**, ${alice.userID}!');
      expect(confetti.formattedText, contains('<strong>Gratulerer</strong>'));
      expect(confetti.content['m.mentions'], {
        'user_ids': [alice.userID],
      });
      // Like any message from someone else, it gets the sound of a message
      // coming in
      expect(gruppechatPlaysReceivedSound(confetti, aliceOpened), isTrue);
    });

    test('the open chat plays it once', () {
      final played = <String>{};
      final toPlay = gruppechatEffectToPlay(
        aliceTimeline.events,
        played: played,
        openedAt: aliceOpened,
        unreadAtOpen: 0,
      );
      expect(toPlay?.eventId, confetti.eventId);
      played.add(toPlay!.eventId);
      expect(
        gruppechatEffectToPlay(
          aliceTimeline.events,
          played: played,
          openedAt: aliceOpened,
          unreadAtOpen: 0,
        ),
        isNull,
      );
    });

    test('opening the chat later plays it only while it is unread', () {
      final later = DateTime.now().add(const Duration(minutes: 1));
      expect(
        gruppechatEffectToPlay(
          aliceTimeline.events,
          played: {},
          openedAt: later,
          unreadAtOpen: 1,
        )?.eventId,
        confetti.eventId,
      );
      expect(
        gruppechatEffectToPlay(
          aliceTimeline.events,
          played: {},
          openedAt: later,
          unreadAtOpen: 0,
        ),
        isNull,
      );
      // Nor does an old message make a sound when the chat opens
      expect(gruppechatPlaysReceivedSound(confetti, later), isFalse);
    });

    test(
      'a chat\'s own sound follows its owner to her other devices',
      () async {
        await gruppechatSetChatSound(aliceChat, GruppechatSound.bell);
        final otherPhone = await logIn('alice');
        final sameChat = await joined(otherPhone, aliceChat.id);
        await eventually(
          'the other phone knows the sound',
          () => gruppechatChatSound(sameChat) == GruppechatSound.bell,
        );
        final channel = gruppechatNotificationChannel(
          sameChat,
          usualId: 'usual',
          usualName: 'Meldinger',
          l10n: l10n,
        );
        expect(channel.id, 'gruppechat_sound_bell');
        expect(channel.name, 'Meldinger: Bjelle');
        expect(channel.sound, 'gc_bjelle');

        // Only alice's choice, not bob's
        expect(gruppechatChatSound(bobChat), isNull);

        await gruppechatSetChatSound(sameChat, null);
        await eventually(
          'back to the usual sound',
          () => gruppechatChatSound(aliceChat) == null,
        );
        expect(
          gruppechatNotificationChannel(
            aliceChat,
            usualId: 'usual',
            usualName: 'Meldinger',
            l10n: l10n,
          ).id,
          'usual',
        );
      },
    );

    test('a message that is only a loving emoji makes it float up', () async {
      Future<Event> send(String text) async {
        final eventId = await bobChat.sendTextEvent(text);
        return arrives(
          aliceTimeline,
          text,
          (e) => e.eventId == eventId && e.type == EventTypes.Message,
        );
      }

      final heart = await send('❤️');
      final hugs = await send('🥰 🥰');
      final thanks = await send('❤️ takk');
      final plainHeart = await send('❤');
      expect(gruppechatFloatingEmojiOf(heart), '❤️');
      expect(gruppechatFloatingEmojiOf(hugs), '🥰');
      expect(gruppechatFloatingEmojiOf(thanks), isNull);
      // Without the variation selector some keyboards leave out
      expect(gruppechatFloatingEmojiOf(plainHeart), '❤️');
      expect(gruppechatFloatingEmojiOf(confetti), isNull);

      // A row of hearts floats once, for the newest, not one after another
      final played = {gruppechatPlayKey(confetti)};
      final first = gruppechatEffectToPlay(
        aliceTimeline.events,
        played: played,
        openedAt: aliceOpened,
        unreadAtOpen: 0,
      );
      expect(first?.eventId, plainHeart.eventId);
      played.add(gruppechatPlayKey(first!));
      expect(
        gruppechatEffectToPlay(
          aliceTimeline.events,
          played: played,
          openedAt: aliceOpened,
          unreadAtOpen: 0,
        ),
        isNull,
      );
    });

    test('a heart you send floats once for you, not again when the server '
        'has it', () async {
      final bobTimeline = await bobChat.getTimeline();
      // After the cats bob sent earlier
      final bobOpened = DateTime.now();
      final eventId = await bobChat.sendTextEvent('😍');
      final sent = await arrives(
        bobTimeline,
        'bob\'s own heart',
        (e) => e.eventId == eventId,
      );
      // Played while it was still the phone's own copy, before the server
      // gave it its id
      final played = {sent.transactionId!};
      expect(gruppechatPlayKey(sent), sent.transactionId);
      expect(
        gruppechatEffectToPlay(
          bobTimeline.events,
          played: played,
          openedAt: bobOpened,
          unreadAtOpen: 0,
        ),
        isNull,
      );
      bobTimeline.cancelSubscriptions();
    });

    test('cats: a meowing effect and meowing notification sounds', () async {
      final eventId = await gruppechatSendWithEffect(
        bobChat,
        'Mjau!',
        GruppechatEffect.cats,
      );
      final cats = await arrives(
        aliceTimeline,
        'the cat message',
        (e) => e.eventId == eventId && e.type == EventTypes.Message,
      );
      expect(gruppechatEffectOf(cats), GruppechatEffect.cats);
      expect(
        gruppechatEffectToPlay(
          aliceTimeline.events,
          played: {},
          openedAt: aliceOpened,
          unreadAtOpen: 0,
        )?.eventId,
        cats.eventId,
      );

      for (final (sound, file) in [
        (GruppechatSound.meow, 'gc_mjau'),
        (GruppechatSound.kitten, 'gc_kattunge'),
      ]) {
        await gruppechatSetChatSound(aliceChat, sound);
        await eventually(
          'alice has chosen ${sound.name}',
          () => gruppechatChatSound(aliceChat) == sound,
        );
        expect(
          gruppechatNotificationChannel(
            aliceChat,
            usualId: 'usual',
            usualName: 'Meldinger',
            l10n: l10n,
          ).sound,
          file,
        );
      }
      expect(GruppechatSound.meow.label(l10n), 'Mjau');
      expect(GruppechatSound.kitten.label(l10n), 'Kattunge');
      expect(GruppechatEffect.cats.label(l10n), 'Katter');
      await gruppechatSetChatSound(aliceChat, null);
    });

    // "Eg vil ha gull glitter😆, og så hadde det vært gøy med noe med
    // juletema" (1.1.45)
    test('gold glitter and Christmas snow', () async {
      for (final (effect, text, label) in [
        (GruppechatEffect.glitter, 'Du er gull!', 'Gullglitter'),
        (GruppechatEffect.snow, 'God jul!', 'Snø'),
      ]) {
        final eventId = await gruppechatSendWithEffect(bobChat, text, effect);
        final message = await arrives(
          aliceTimeline,
          'the ${effect.name} message',
          (e) => e.eventId == eventId && e.type == EventTypes.Message,
        );
        expect(gruppechatEffectOf(message), effect);
        expect(message.body, text);
        expect(
          gruppechatEffectToPlay(
            aliceTimeline.events,
            played: {},
            openedAt: aliceOpened,
            unreadAtOpen: 0,
          )?.eventId,
          message.eventId,
        );
        expect(effect.label(l10n), label);
      }
    });

    // "Når noen skriver "gratulerer", gjør sånn at det kommer fyverkeri opp
    // på skjermen" (1.1.48)
    test('saying «gratulerer» sets off quiet fireworks, once for a row of '
        'them', () async {
      final opened = DateTime.now();
      Future<Event> send(Client from, String text, {Event? inReplyTo}) async {
        final chat = from == bob ? bobChat : aliceChat;
        final eventId = await chat.sendTextEvent(text, inReplyTo: inReplyTo);
        return arrives(
          aliceTimeline,
          text,
          (e) => e.eventId == eventId && e.type == EventTypes.Message,
        );
      }

      final congrats = await send(bob, 'Gratulerer med dagen, Alice! 🎂');
      expect(gruppechatCongratulatesOf(congrats), isTrue);
      expect(gruppechatPlayOf(congrats), (
        effect: GruppechatEffect.fireworks,
        emoji: '🎆',
        chosen: false,
      ));
      // An effect the sender chose plays instead, with its sound
      expect(gruppechatCongratulatesOf(confetti), isFalse);
      expect(gruppechatPlayOf(confetti)?.effect, GruppechatEffect.confetti);
      expect(gruppechatPlayOf(confetti)?.chosen, isTrue);

      // alice thanks bob: the «gratulerer» she replies to sets off nothing
      final thanks = await send(alice, 'Tusen takk!', inReplyTo: congrats);
      expect(thanks.body, contains('Gratulerer'));
      expect(gruppechatCongratulatesOf(thanks), isFalse);

      for (final (text, says) in [
        ('GRATULERE!!', true),
        ('gratulerer 🎉', true),
        ('Takk for gratulasjonane', false),
        ('Han gratulerte meg', false),
      ]) {
        expect(
          gruppechatCongratulatesOf(await send(bob, text)),
          says,
          reason: text,
        );
      }
      final last = await send(bob, 'Gratulerer frå meg òg');
      final heart = await send(alice, '❤️');

      // Of the row of «gratulerer» only the newest sets off fireworks, and
      // the heart after it does not take its place
      final played = <String>{};
      for (final expected in [heart, last]) {
        final next = gruppechatEffectToPlay(
          aliceTimeline.events,
          played: played,
          openedAt: opened,
          unreadAtOpen: 0,
        );
        expect(next?.eventId, expected.eventId, reason: expected.body);
        played.add(gruppechatPlayKey(next!));
      }
      expect(
        gruppechatEffectToPlay(
          aliceTimeline.events,
          played: played,
          openedAt: opened,
          unreadAtOpen: 0,
        ),
        isNull,
      );
    });

    // «Gratulerer-fyrverkeri ved god jul også» (Tor Helge) and «når noen
    // skriver "godt nyttår" så kommer det like mye fyrverkeri som når man
    // skriver "gratulerer"» (Synnøve)
    test('«god jul» and «godt nyttår» set off the same fireworks', () async {
      for (final (text, says) in [
        ('God jul!', true),
        ('god jul og godt nyttår 🎄', true),
        ('GODT NYTTÅR', true),
        ('Godt nytt år, alle saman', true),
        ('godt nyttår!!', true),
        ('Ha ein god julaften', false),
        ('Det var godt nytt', false),
        ('Julegaver er gøy', false),
      ]) {
        final eventId = await bobChat.sendTextEvent(text);
        final event = await arrives(
          aliceTimeline,
          text,
          (e) => e.eventId == eventId && e.type == EventTypes.Message,
        );
        expect(gruppechatCongratulatesOf(event), says, reason: text);
        if (says) {
          expect(gruppechatPlayOf(event), (
            effect: GruppechatEffect.fireworks,
            emoji: '🎆',
            chosen: false,
          ), reason: text);
        }
      }
    });
  });
}
