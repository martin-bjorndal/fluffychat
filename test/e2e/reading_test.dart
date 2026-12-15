// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// Opening a chat, as the chat page does (lib/pages/chat/chat.dart, with
// lib/gruppechat/chat_reading.dart): it opens at the newest message, marks
// the chat as read, and clears the chat's notification, which carol's phone
// showed from a push as the push helper does (lib/utils/push_helper.dart).
// The phone's notification shade is a stand-in (utils/notification_shade.dart).

@Timeout(Duration(minutes: 3))
library;

import 'dart:ui' show Locale;

import 'package:fluffychat/gruppechat/channel_mute.dart';
import 'package:fluffychat/gruppechat/chat_notifications.dart';
import 'package:fluffychat/gruppechat/chat_reading.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/push_helper.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'utils/notification_shade.dart';
import 'utils/test_server.dart';

/// What the chat page does as it opens [room]'s chat, at the newest message
/// and not scrolled up: the banner it shows, if any, and where it puts the
/// read marker, which it then sets.
Future<(NewMessagesBanner?, String?)> openChat(Room room, L10n l10n) async {
  final line = newMessagesLineEventId(room);
  final timeline = await room.getTimeline();
  try {
    final banner = await newMessagesBanner(timeline, line, historyCount: 100);
    final target = readMarkerTarget(room, timeline, scrolledUp: false);
    if (target != null) {
      await timeline.setReadMarker(eventId: target, public: true);
    }
    await clearChatNotification(room, l10n: l10n);
    return (banner, target);
  } finally {
    timeline.cancelSubscriptions();
  }
}

void main() {
  group('Opening a chat', skip: skipWithoutTestServer, () {
    late Client alice;
    late Client bob;
    late Client carol;
    late TestGroup group;
    late String pushkey;
    late L10n l10n;
    late NotificationShade shade;
    Room channel(Client client, String name) =>
        client.getRoomById(group.channels[name]!)!;

    setUpAll(() async {
      SharedPreferences.setMockInitialValues({});
      l10n = await lookupL10n(const Locale('nb'));
      shade = NotificationShade.install();
      alice = await logIn('alice');
      bob = await logIn('bob');
      carol = await logIn('carol');
      group = await newGroup(
        alice,
        [bob, carol],
        channels: ['general', 'spill'],
      );
      pushkey = await addPusher(carol);
    });
    tearDownAll(logOutEveryone);

    test('with many new messages marks it read straight away', () async {
      final room = channel(carol, 'general');
      // Carol has read up to bob's greeting
      final greeting = await channel(bob, 'general').sendTextEvent('Hei!');
      await eventually(
        'carol gets the greeting',
        () => room.lastEvent?.eventId == greeting,
      );
      await room.setReadMarker(greeting, mRead: greeting, public: true);
      await eventually(
        'carol has read the greeting',
        () => room.fullyRead == greeting && !room.hasNewMessages,
      );

      // Then bob writes more than fit on her screen
      for (var i = 1; i <= 12; i++) {
        await channel(bob, 'general').sendTextEvent('Melding $i');
      }
      await eventually(
        'carol gets all twelve',
        () =>
            room.lastEvent?.body == 'Melding 12' &&
            room.hasNewMessages &&
            room.notificationCount == 12,
      );

      final (banner, target) = await openChat(room, l10n);
      // The banner counts the new messages and jumps up to the first
      expect(banner?.count, 12);
      expect(banner?.eventId, greeting);
      // But she has seen the chat, so it is read
      expect(target, isNotNull, reason: 'opening the chat marks it read');
      await eventually(
        'the channel is no longer unread for carol',
        () => !room.hasNewMessages && room.notificationCount == 0,
      );
    });

    test('with a few new messages marks it read, without a banner', () async {
      final room = channel(carol, 'spill');
      await channel(bob, 'spill').sendTextEvent('Spill i kveld?');
      await eventually(
        'carol gets the question',
        () => room.lastEvent?.body == 'Spill i kveld?' && room.isUnread,
      );
      final (banner, target) = await openChat(room, l10n);
      expect(banner, isNull);
      expect(target, room.lastEvent?.eventId);
      await eventually(
        'the channel is no longer unread for carol',
        () => !room.hasNewMessages && room.notificationCount == 0,
      );
    });

    test('clears its notification, which was never tapped', () async {
      final room = channel(carol, 'general');
      final eventId = await channel(
        alice,
        'general',
      ).sendTextEvent('Er du der, Carol?');
      final push = await waitForPush(pushkey, eventId!);

      // Carol's phone shows the message, as the push helper does
      await pushHelper(
        PushNotification.fromJson(push['notification'] as Map<String, Object?>),
        clients: [carol],
        l10n: l10n,
        flutterLocalNotificationsPlugin: FlutterLocalNotificationsPlugin(),
      );
      final id = chatNotificationId(carol, room.id);
      expect(shade.notifications.keys, contains(id));
      expect(shade.notifications[id]?.body, 'Er du der, Carol?');

      // She opens the channel from the chat list instead
      await eventually(
        'carol gets the message',
        () => room.lastEvent?.eventId == eventId,
      );
      await openChat(room, l10n);
      expect(shade.notifications.keys, isNot(contains(id)));
    });

    test('leaves the notifications of other chats', () async {
      final eventId = await channel(alice, 'spill').sendTextEvent('Hallo?');
      final push = await waitForPush(pushkey, eventId!);
      await pushHelper(
        PushNotification.fromJson(push['notification'] as Map<String, Object?>),
        clients: [carol],
        l10n: l10n,
        flutterLocalNotificationsPlugin: FlutterLocalNotificationsPlugin(),
      );
      final id = chatNotificationId(carol, group.channels['spill']!);
      expect(shade.notifications.keys, contains(id));

      await openChat(channel(carol, 'general'), l10n);
      expect(shade.notifications.keys, contains(id));
    });
  });

  // Reported for 1.1.56 (on a PC, in Chrome): a chat stayed unread while it
  // was open, also after leaving and opening it again, and only "Mark as
  // read" helped. A message of carol's that could not be sent stays at the
  // bottom of the chat, and the read marker went on it, which the server
  // doesn't know, so nothing was marked.
  group('A message that failed to send', skip: skipWithoutTestServer, () {
    late Client bob;
    late Client carol;
    late TestGroup group;
    late L10n l10n;
    Room channel(Client client, String name) =>
        client.getRoomById(group.channels[name]!)!;

    /// Carol sends a message too big for the server, which stays at the
    /// bottom of her chat as not sent.
    Future<void> carolFailsToSend(Room room) async {
      final timeline = await room.getTimeline();
      try {
        try {
          // Without markdown, which takes minutes over so long a text
          await room.sendTextEvent(
            'x' * 70000,
            parseMarkdown: false,
            parseCommands: false,
          );
        } catch (_) {
          // Too big to send
        }
        await eventually(
          'her message is not sent',
          () => timeline.events.firstOrNull?.status.isError ?? false,
        );
      } finally {
        timeline.cancelSubscriptions();
      }
    }

    setUpAll(() async {
      SharedPreferences.setMockInitialValues({});
      l10n = await lookupL10n(const Locale('nb'));
      NotificationShade.install();
      bob = await logIn('bob');
      carol = await logIn('carol');
      group = await newGroup(bob, [carol], channels: ['general', 'spill']);
    });
    tearDownAll(logOutEveryone);

    test('does not keep the chat unread when it is opened', () async {
      final room = channel(carol, 'general');
      await carolFailsToSend(room);

      await channel(bob, 'general').sendTextEvent('Fekk du sendt det?');
      await eventually(
        'carol gets the question',
        () => room.lastEvent?.body == 'Fekk du sendt det?' && room.isUnread,
      );
      final timeline = await room.getTimeline();
      expect(
        timeline.events.first.status.isError,
        isTrue,
        reason: 'her message stays at the bottom of the chat',
      );
      timeline.cancelSubscriptions();
      final (_, target) = await openChat(room, l10n);
      expect(target, room.lastEvent?.eventId);
      await eventually(
        'the channel is no longer unread for carol',
        () => !room.hasNewMessages && room.notificationCount == 0,
      );
    });

    test('nor while the chat is open', () async {
      final room = channel(carol, 'general');
      final timeline = await room.getTimeline();
      try {
        await channel(bob, 'general').sendTextEvent('Hallo?');
        expect(
          timeline.events.first.status.isError,
          isTrue,
          reason: 'her message from before still could not be sent',
        );
        await eventually(
          'the message shows in carol\'s open chat',
          () =>
              timeline.events.any((event) => event.body == 'Hallo?') &&
              room.isUnread,
        );
        // As the chat page does on every update of the chat
        final target = readMarkerTarget(room, timeline, scrolledUp: false);
        expect(target, room.lastEvent?.eventId);
        await timeline.setReadMarker(eventId: target, public: true);
        await eventually(
          'the channel is no longer unread for carol',
          () => !room.hasNewMessages && room.notificationCount == 0,
        );
      } finally {
        timeline.cancelSubscriptions();
      }
    });

    test('"Mark as read" marks it read when it is the last', () async {
      final room = channel(carol, 'spill');
      await channel(bob, 'spill').sendTextEvent('Spel i kveld?');
      await eventually(
        'carol gets the question',
        () => room.lastEvent?.body == 'Spel i kveld?' && room.isUnread,
      );
      await carolFailsToSend(room);
      expect(room.lastEvent?.status.isError, isTrue);

      expect(offersMarkRead(room), isTrue);
      await markChatRead(room, l10n: l10n);
      await eventually(
        'the server counts nothing unread for carol',
        () => room.notificationCount == 0 && !room.isUnread,
      );
    });
  });

  // Reported in 1.1.17: notifications stayed after the chat was read, and
  // old ones came back 20 to 30 minutes after the messages were read and
  // answered. Pushes can come late, so a push is only shown while its
  // message is unread, and the app clears read chats when it comes back.
  group('A late push', skip: skipWithoutTestServer, () {
    late Client alice;
    late Client carol;
    late TestGroup group;
    late String pushkey;
    late L10n l10n;
    late NotificationShade shade;
    Room channel(Client client, String name) =>
        client.getRoomById(group.channels[name]!)!;

    /// What carol's phone does with [push], as the push helper does.
    Future<void> arrives(Map<String, Object?> push) => pushHelper(
      PushNotification.fromJson(push['notification'] as Map<String, Object?>),
      clients: [carol],
      l10n: l10n,
      flutterLocalNotificationsPlugin: FlutterLocalNotificationsPlugin(),
    );

    setUpAll(() async {
      SharedPreferences.setMockInitialValues({});
      l10n = await lookupL10n(const Locale('nb'));
      shade = NotificationShade.install();
      alice = await logIn('alice');
      carol = await logIn('carol');
      group = await newGroup(
        alice,
        [carol],
        channels: ['general', 'spill', 'musikk'],
      );
      pushkey = await addPusher(carol);
    });
    setUp(() => shade.notifications.clear());
    tearDownAll(logOutEveryone);

    test('for a message carol has read shows nothing', () async {
      final room = channel(carol, 'general');
      final eventId = await channel(
        alice,
        'general',
      ).sendTextEvent('Kommer du i kveld?');
      final push = await waitForPush(pushkey, eventId!);
      await eventually(
        'carol gets the message',
        () => room.lastEvent?.eventId == eventId,
      );
      // She reads it in the app before the push gets to her phone
      await openChat(room, l10n);
      await eventually(
        "carol's app knows she has read it",
        () => !room.hasNewMessages,
      );

      await arrives(push);
      expect(
        shade.notifications.keys,
        isNot(contains(chatNotificationId(carol, room.id))),
      );
    });

    test('nor for one she has answered', () async {
      final room = channel(carol, 'spill');
      final eventId = await channel(alice, 'spill').sendTextEvent('Pizza?');
      final push = await waitForPush(pushkey, eventId!);
      final answer = await room.sendTextEvent('Ja, gjerne!');
      await eventually(
        "carol's app has her answer",
        () => room.lastEvent?.eventId == answer,
      );

      await arrives(push);
      expect(
        shade.notifications.keys,
        isNot(contains(chatNotificationId(carol, room.id))),
      );
    });

    test(
      'for a message read elsewhere while the app was away shows nothing',
      () async {
        final room = channel(carol, 'spill');
        // Carol's phone is in her pocket: the app is off the screen, and
        // stops syncing as it does there
        setClientSyncing(carol, false);
        try {
          final eventId = await channel(
            alice,
            'spill',
          ).sendTextEvent('Hvem tar med kortstokken?');
          final push = await waitForPush(pushkey, eventId!);
          await eventually(
            'the phone has stopped syncing',
            () => !carol.syncPending,
          );

          // She reads it in the web app before the push gets to her phone
          final web = await logIn('carol');
          await eventually(
            'the web app has the message',
            () => web.getRoomById(room.id)?.lastEvent?.eventId == eventId,
          );
          await openChat(web.getRoomById(room.id)!, l10n);
          await eventually(
            'the web app knows she has read it',
            () => !web.getRoomById(room.id)!.hasNewMessages,
          );

          await arrives(push);
          expect(
            shade.notifications.keys,
            isNot(contains(chatNotificationId(carol, room.id))),
          );
        } finally {
          setClientSyncing(carol, true);
        }
      },
    );

    test('for an unread message still notifies', () async {
      final room = channel(carol, 'musikk');
      final eventId = await channel(
        alice,
        'musikk',
      ).sendTextEvent('Ny låt ute!');
      final push = await waitForPush(pushkey, eventId!);
      await arrives(push);
      final id = chatNotificationId(carol, room.id);
      expect(shade.notifications[id]?.body, 'Ny låt ute!');
    });

    test(
      'is cleared when the app comes back after reading elsewhere',
      () async {
        final room = channel(carol, 'musikk');
        final eventId = await channel(
          alice,
          'musikk',
        ).sendTextEvent('Hørt den?');
        final push = await waitForPush(pushkey, eventId!);
        await arrives(push);
        final id = chatNotificationId(carol, room.id);
        expect(shade.notifications.keys, contains(id));

        // Carol reads the channel in the web app, then picks up her phone
        final web = await logIn('carol');
        await eventually(
          'the web app has the message',
          () => web.getRoomById(room.id)?.lastEvent?.eventId == eventId,
        );
        await openChat(web.getRoomById(room.id)!, l10n);
        await eventually(
          'her phone knows the channel is read',
          () => !room.isUnreadOrInvited,
        );
        await clearReadChatNotificationsOnResume(carol);
        expect(shade.notifications.keys, isNot(contains(id)));
      },
    );
  });

  // Reported again for 1.1.38: notifications of chats read while the app
  // was open stayed in the shade, until the app left the screen and came
  // back. The app clears a chat's notification as soon as it knows the
  // chat is read, however it was read.
  group('A chat read while the app is open', skip: skipWithoutTestServer, () {
    late Client alice;
    late Client carol;
    late TestGroup group;
    late String pushkey;
    late L10n l10n;
    late NotificationShade shade;
    late ReadChatNotificationsWatcher watcher;
    Room channel(Client client, String name) =>
        client.getRoomById(group.channels[name]!)!;

    /// Alice writes in [name], and carol's phone shows it from the push.
    Future<int> notified(String name, String text) async {
      final eventId = await channel(alice, name).sendTextEvent(text);
      final push = await waitForPush(pushkey, eventId!);
      final room = channel(carol, name);
      await eventually(
        'carol gets the message',
        () => room.lastEvent?.eventId == eventId,
      );
      // The push came in the background, as it does on a phone
      await pushHelper(
        PushNotification.fromJson(push['notification'] as Map<String, Object?>),
        l10n: l10n,
        clients: [carol],
        appOnScreen: false,
        flutterLocalNotificationsPlugin: FlutterLocalNotificationsPlugin(),
      );
      final id = chatNotificationId(carol, room.id);
      expect(shade.notifications.keys, contains(id));
      return id;
    }

    /// Carol opens [name] in the web app, once it has the latest message.
    Future<void> readOnWeb(String name) async {
      final web = await logIn('carol');
      final webRoom = web.getRoomById(group.channels[name]!)!;
      await eventually(
        'the web app has the message',
        () =>
            webRoom.lastEvent?.eventId ==
            channel(carol, name).lastEvent?.eventId,
      );
      await openChat(webRoom, l10n);
    }

    setUpAll(() async {
      SharedPreferences.setMockInitialValues({});
      l10n = await lookupL10n(const Locale('nb'));
      shade = NotificationShade.install();
      alice = await logIn('alice');
      carol = await logIn('carol');
      group = await newGroup(alice, [carol], channels: ['general', 'spill']);
      pushkey = await addPusher(carol);
      // Carol's app is on screen
      watcher = ReadChatNotificationsWatcher(carol, l10n: l10n)..start();
    });
    tearDownAll(() async {
      watcher.cancel();
      await logOutEveryone();
    });

    test('clears its notification when read on another device', () async {
      final id = await notified('general', 'Ser du dette?');

      // Carol reads the channel in the web app, with her phone open
      await readOnWeb('general');

      await eventually(
        'the notification leaves the shade',
        () => !shade.notifications.containsKey(id),
      );
    });

    test('leaves the notification of a chat still unread', () async {
      final id = await notified('general', 'Kjem du?');
      // Carol reads another channel in the web app meanwhile
      final spillId = await notified('spill', 'Eg tek med kortstokken');
      await readOnWeb('spill');
      await eventually(
        'the read channel leaves the shade',
        () => !shade.notifications.containsKey(spillId),
      );
      expect(shade.notifications.keys, contains(id));
    });
  });
  // Reported in 1.1.61: in a muted chat the unread mark stayed after the
  // chat was opened.
  group('A muted chat', skip: skipWithoutTestServer, () {
    late Client bob;
    late Client carol;
    late TestGroup group;
    late L10n l10n;
    Room channel(Client client, String name) =>
        client.getRoomById(group.channels[name]!)!;

    setUpAll(() async {
      SharedPreferences.setMockInitialValues({});
      l10n = await lookupL10n(const Locale('nb'));
      NotificationShade.install();
      bob = await logIn('bob');
      carol = await logIn('carol');
      group = await newGroup(bob, [carol], channels: ['general', 'spill']);
    });
    tearDownAll(() async {
      // Carol's account is used again: no wake rules left behind
      for (final roomId in group.channels.values) {
        await carol.getRoomById(roomId)?.setPushRuleState(PushRuleState.notify);
      }
      await eventually(
        'carol sees the channels unmuted',
        () => group.channels.values.every(
          (id) => carol.getRoomById(id)?.isMutedGroupChannel == false,
        ),
      );
      await GruppechatWakeRules(carol).update();
      await logOutEveryone();
    });

    /// Carol mutes [name] as the chat list does, to mentions only, with the
    /// app's wake rule.
    Future<Room> carolMutes(String name) async {
      final room = channel(carol, name);
      await room.setPushRuleState(PushRuleState.mentionsOnly);
      await eventually('carol sees it muted', () => room.isMutedGroupChannel);
      await GruppechatWakeRules(carol).update();
      await eventually(
        'carol\'s app knows the wake rule',
        () =>
            carol.globalPushRules?.override?.any(
              (rule) => rule.ruleId == wakeRuleId(room.id),
            ) ??
            false,
      );
      return room;
    }

    Future<void> expectReadAfterOpening(Room room) async {
      await openChat(room, l10n);
      await eventually(
        'the chat is no longer unread for carol',
        () =>
            !room.hasNewMessages &&
            room.notificationCount == 0 &&
            !room.isUnread,
      );
    }

    test('is read once it is opened', () async {
      final room = await carolMutes('general');
      for (var i = 1; i <= 3; i++) {
        await channel(bob, 'general').sendTextEvent('Stille $i');
      }
      await eventually(
        'carol gets them',
        () => room.lastEvent?.body == 'Stille 3' && room.hasNewMessages,
      );
      await expectReadAfterOpening(room);
    });

    test('is read once it is opened after an older message was edited or got '
        'a reaction', () async {
      final room = await carolMutes('spill');
      final bobs = channel(bob, 'spill');
      final question = await bobs.sendTextEvent('Spel i kveld?');
      final later = await bobs.sendTextEvent('Eller i morgon?');
      await eventually(
        'carol gets both',
        () => room.lastEvent?.eventId == later,
      );
      await openChat(room, l10n);
      await eventually(
        'carol has read them',
        () => !room.hasNewMessages && room.notificationCount == 0,
      );

      // The chat list still shows the later message
      final edit = await bobs.sendTextEvent(
        '* Spel i kveld kl. 20?',
        editEventId: question,
      );
      final reaction = await bobs.sendReaction(question!, '👍');
      final timeline = await room.getTimeline();
      try {
        await eventually(
          'carol gets the edit and the reaction',
          () =>
              timeline.events.any((event) => event.eventId == edit) &&
              timeline.events.any((event) => event.eventId == reaction) &&
              room.notificationCount > 0,
        );
      } finally {
        timeline.cancelSubscriptions();
      }
      expect(room.lastEvent?.eventId, later);
      await expectReadAfterOpening(room);
    });
  });
}
