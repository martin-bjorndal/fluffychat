// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// Push notifications and muted channels. Carol registers a pusher like the
// app (lib/utils/background_push.dart); Synapse pushes through Caddy's push
// route to a stand-in for the push gateway, and her app fetches each pushed
// message and decides whether to show it, as the push helper does
// (lib/utils/push_helper.dart). A channel muted to mentions only still
// pushes encrypted messages through a wake rule
// (lib/gruppechat/channel_mute.dart), so @role mentions get through.

@Timeout(Duration(minutes: 3))
library;

import 'package:fluffychat/gruppechat/calls.dart';
import 'package:fluffychat/gruppechat/channel_mute.dart';
import 'package:fluffychat/gruppechat/matrix_group.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';

import 'utils/test_server.dart';

void main() {
  group('Push notifications', skip: skipWithoutTestServer, () {
    late Client alice;
    late Client bob;
    late Client carol;
    late TestGroup group;
    late String pushkey;
    Room channel(Client client, String name) =>
        client.getRoomById(group.channels[name]!)!;

    /// The pushed message, as carol's phone fetches it.
    Future<Event?> fetch(Map<String, Object?> push) =>
        carol.getEventByPushNotification(
          PushNotification.fromJson(
            push['notification'] as Map<String, Object?>,
          ),
          storeInDatabase: false,
        );

    /// What carol's phone does with a push: fetch the message and decide.
    Future<bool> notifies(Map<String, Object?> push) async {
      final event = await fetch(push);
      return event != null && gruppechatShouldNotify(event);
    }

    setUpAll(() async {
      alice = await logIn('alice');
      bob = await logIn('bob');
      carol = await logIn('carol');
      group = await newGroup(
        alice,
        [bob, carol],
        channels: ['general', 'spill'],
      );
      final roleId = await GruppechatGroup(
        alice.getRoomById(group.spaceId)!,
      ).createRole('Spillkveld');
      await GruppechatGroup(
        alice.getRoomById(group.spaceId)!,
      ).setMemberRoles(carol.userID!, {roleId});
      await eventually(
        'carol sees her role',
        () => GruppechatGroup(
          carol.getRoomById(group.spaceId)!,
        ).state.roleIdsOf(carol.userID!).isNotEmpty,
      );

      pushkey = await addPusher(carol);
    });
    tearDownAll(logOutEveryone);

    test('a message in a channel is pushed and notifies', () async {
      final eventId = await channel(alice, 'general').sendTextEvent('Hei alle');
      final push = await waitForPush(pushkey, eventId!);
      final notification = push['notification'] as Map<String, Object?>;
      expect(notification['room_id'], group.channels['general']);
      // event_id_only: the message itself never goes through Firebase
      expect(notification['content'], isNull);
      expect(await notifies(push), isTrue);
    });

    test('muting a channel to mentions only adds a wake rule', () async {
      await channel(
        carol,
        'spill',
      ).setPushRuleState(PushRuleState.mentionsOnly);
      await eventually(
        'carol sees the channel muted',
        () => channel(carol, 'spill').isMutedGroupChannel,
      );
      final wakeRules = GruppechatWakeRules(carol);
      await wakeRules.update();
      final rules = await carol.getPushRules();
      expect(
        rules.override?.map((rule) => rule.ruleId),
        contains(wakeRuleId(group.channels['spill']!)),
      );
      await eventually(
        'carol\'s app knows the wake rule',
        () =>
            carol.globalPushRules?.override?.any(
              (rule) => rule.ruleId == wakeRuleId(group.channels['spill']!),
            ) ??
            false,
      );
    });

    test('a muted channel stays quiet for ordinary messages', () async {
      final eventId = await channel(alice, 'spill').sendTextEvent('Bare prat');
      // The wake rule still pushes it, so the app can look for mentions
      final push = await waitForPush(pushkey, eventId!);
      expect(await notifies(push), isFalse);
    });

    test('and for calls starting in it', () async {
      final eventId = await channel(bob, 'spill').announceCall();
      final push = await waitForPush(pushkey, eventId!);
      expect(await notifies(push), isFalse);
    });

    test('but an @role mention in it notifies', () async {
      final eventId = await channel(
        alice,
        'spill',
      ).sendTextEvent('@spillkveld i kveld?');
      final push = await waitForPush(pushkey, eventId!);
      expect(await notifies(push), isTrue);
    });

    test('and so does @alle', () async {
      final eventId = await channel(
        bob,
        'spill',
      ).sendTextEvent('@alle møte i morgon');
      final push = await waitForPush(pushkey, eventId!);
      expect(await notifies(push), isTrue);
    });

    test(
      'with the app open, @alle in it notifies but chatter does not',
      () async {
        final timeline = await channel(carol, 'spill').getTimeline();
        await channel(bob, 'spill').sendTextEvent('Berre prat igjen');
        await channel(bob, 'spill').sendTextEvent('@alle kom no');
        final chatter = await arrives(
          timeline,
          'the chatter',
          (e) => e.body == 'Berre prat igjen',
        );
        final call = await arrives(
          timeline,
          'the @alle',
          (e) => e.body == '@alle kom no',
        );
        expect(gruppechatNotifiesLocally(chatter), isFalse);
        expect(gruppechatNotifiesLocally(call), isTrue);
      },
    );

    // Tor Helge: «🎉 foran melding i notification når jeg blir tagget,
    // enten meg spesifikt eller en tag for flere som @mannfolk eller @alle»
    test('a notification that tags her starts with 🎉', () async {
      final timeline = await channel(carol, 'general').getTimeline();
      final general = channel(bob, 'general');
      final plain = await general.sendTextEvent('Berre prat');
      final byName = await general.sendTextEvent('@carol kjem du?');
      final byRole = await general.sendTextEvent('@spillkveld no!');
      final all = await general.sendTextEvent('@alle middag');
      // A reply to her mentions her, but tags no one
      final bobsTimeline = await general.getTimeline();
      final hers = await channel(carol, 'general').sendTextEvent('Kven kjem?');
      final reply = await general.sendTextEvent(
        'Eg',
        inReplyTo: await arrives(
          bobsTimeline,
          'her message',
          (e) => e.eventId == hers,
        ),
      );
      final text = <String?, String>{};
      for (final id in [plain, byName, byRole, all, reply]) {
        final event = await arrives(timeline, id!, (e) => e.eventId == id);
        final body = event.calcUnlocalizedBody(hideReply: true);
        text[id] = gruppechatNotificationText(event, body);
      }
      expect(text[plain], 'Berre prat');
      expect(text[byName], '🎉 @carol kjem du?');
      expect(text[byRole], '🎉 @spillkveld no!');
      expect(text[all], '🎉 @alle middag');
      expect(text[reply], 'Eg');
    });

    test('unmuting removes the wake rule', () async {
      await channel(carol, 'spill').setPushRuleState(PushRuleState.notify);
      await eventually(
        'carol sees the channel unmuted',
        () => !channel(carol, 'spill').isMutedGroupChannel,
      );
      await GruppechatWakeRules(carol).update();
      final rules = await carol.getPushRules();
      expect(
        rules.override?.map((rule) => rule.ruleId),
        isNot(contains(wakeRuleId(group.channels['spill']!))),
      );
    });

    // A group chat outside any group, muted from the chat list, as people
    // do with busy chats: @alle in it must still wake the phone
    test('@alle notifies in a muted group chat outside a group', () async {
      final roomId = await alice.createGroupChat(
        groupName: 'Klassefest',
        enableEncryption: true,
        invite: [bob.userID!, carol.userID!],
      );
      final aliceRoom = await joined(alice, roomId);
      await accept(bob, roomId);
      final carolRoom = await accept(carol, roomId);
      await seesMembers(aliceRoom, [bob.userID!, carol.userID!]);
      await carolRoom.setPushRuleState(PushRuleState.mentionsOnly);
      addTearDown(() async {
        await carolRoom.setPushRuleState(PushRuleState.notify);
        await GruppechatWakeRules(carol).update();
      });
      await eventually(
        'carol sees the group chat muted',
        () => carolRoom.pushRuleState == PushRuleState.mentionsOnly,
      );
      await GruppechatWakeRules(carol).update();
      await eventually(
        'carol\'s app knows the wake rule',
        () =>
            carol.globalPushRules?.override?.any(
              (rule) => rule.ruleId == wakeRuleId(roomId),
            ) ??
            false,
      );

      final quietId = await aliceRoom.sendTextEvent('Kven tek med kake?');
      final quiet = await fetch(await waitForPush(pushkey, quietId!));
      // Read, so it is the mention check that keeps it quiet
      expect(quiet?.type, EventTypes.Message);
      expect(gruppechatShouldNotify(quiet!), isFalse);
      final eventId = await aliceRoom.sendTextEvent('@Alle festen er i morgon');
      expect(await notifies(await waitForPush(pushkey, eventId!)), isTrue);
    });

    test('a muted direct chat gets no wake rule', () async {
      final (dm, theirs) = await directChat(alice, carol);
      await theirs.setPushRuleState(PushRuleState.mentionsOnly);
      // The next test may get the same direct chat
      addTearDown(() async {
        await theirs.setPushRuleState(PushRuleState.notify);
        await eventually(
          'carol sees the direct chat unmuted',
          () => theirs.pushRuleState == PushRuleState.notify,
        );
      });
      await eventually(
        'carol sees the direct chat muted',
        () => theirs.pushRuleState == PushRuleState.mentionsOnly,
      );
      await GruppechatWakeRules(carol).update();
      final rules = await carol.getPushRules();
      expect(
        rules.override?.map((rule) => rule.ruleId),
        isNot(contains(wakeRuleId(dm.id))),
      );
    });

    test('a call in a direct chat rings', () async {
      final (dm, _) = await directChat(alice, carol);
      final eventId = await dm.announceCall();
      final push = await waitForPush(pushkey, eventId!);
      final event = await fetch(push);
      expect(event?.ringsAsCall, isTrue);
      expect(await notifies(push), isTrue);
    });

    test('a call in a channel notifies, whoever starts it', () async {
      for (final caller in [alice, bob]) {
        final eventId = await channel(caller, 'general').announceCall();
        final push = await waitForPush(pushkey, eventId!);
        expect(await notifies(push), isTrue, reason: caller.userID);
      }
    });

    test('a silenced channel gets no wake rule and no pushes', () async {
      await channel(carol, 'spill').setPushRuleState(PushRuleState.dontNotify);
      await eventually(
        'carol sees the channel silenced',
        () => channel(carol, 'spill').pushRuleState == PushRuleState.dontNotify,
      );
      await GruppechatWakeRules(carol).update();
      final quietId = await channel(alice, 'spill').sendTextEvent('Stille');
      // A message elsewhere shows that pushes still flow
      final loudId = await channel(alice, 'general').sendTextEvent('Hallo');
      await waitForPush(pushkey, loudId!);
      final pushes = await testServer.recorded('pushes');
      expect(pushes.where((push) => eventIdOfPush(push) == quietId), isEmpty);
    });

    test('and @alle stays quiet in a silenced channel', () async {
      final timeline = await channel(carol, 'spill').getTimeline();
      await channel(alice, 'spill').sendTextEvent('@alle stille no');
      final event = await arrives(
        timeline,
        'the @alle',
        (e) => e.body == '@alle stille no',
      );
      expect(event.mentionsAllInChat, isFalse);
      expect(gruppechatNotifiesLocally(event), isFalse);
    });
  });
}
