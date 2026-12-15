// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// Wish for 1.1.62 (martin): tag another group chat with @, as a link to it.
// Alice and bob share a group chat; alice makes «Fotballgjengen» and invites
// bob. She types «@fotb» in the shared chat, picks the room, and sends; bob
// gets a link to the room, and opening it accepts his invite. Tapping the
// link on a phone is only checked there.

@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:fluffychat/gruppechat/plus_lines.dart';
import 'package:fluffychat/gruppechat/room_tags.dart';
import 'package:fluffychat/pages/chat/input_bar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Visibility;
import 'package:matrix/matrix.dart';

import 'utils/test_server.dart';

void main() {
  group('Tagging a group chat with @', skip: skipWithoutTestServer, () {
    late Client alice;
    late Client bob;
    late Room aliceShared;
    late Room bobShared;
    late String footballId;

    setUpAll(() async {
      HttpOverrides.global = null;
      alice = await logIn('alice');
      bob = await logIn('bob');
      final group = await newGroup(alice, [bob], name: 'Taggruppe');
      aliceShared = await joined(alice, group.firstChannel);
      bobShared = await joined(bob, group.firstChannel);
      footballId = await alice.createGroupChat(
        visibility: Visibility.private,
        preset: CreateRoomPreset.privateChat,
        groupName: 'Fotballgjengen',
        initialState: [],
      );
      await joined(alice, footballId);
      await alice.getRoomById(footballId)!.invite(bob.userID!);
      await valueOf(
        'bob is invited to Fotballgjengen',
        () => bob.getRoomById(footballId)?.membership == Membership.invite
            ? true
            : null,
      );
    });
    tearDownAll(logOutEveryone);

    // The message field in alice's shared chat, with [text] typed
    InputBar inputBar(String text) => InputBar(
      room: aliceShared,
      decoration: const InputDecoration(),
      suggestionEmojis: const [],
      controller: TextEditingController(text: text)
        ..selection = TextSelection.collapsed(offset: text.length),
    );

    test('@ suggests group chats, and picking one tags it by name', () {
      final bar = inputBar('Sjå @fotb');
      final suggestions = bar.getSuggestions(bar.controller!.value);
      final football = suggestions.singleWhere(
        (s) => s['type'] == 'room' && s['mxid'] == footballId,
      );
      expect(football['displayname'], 'Fotballgjengen');
      expect(bar.insertSuggestion(football), 'Sjå @[Fotballgjengen] ');
    });

    test(
      'the chat itself, direct chats and groups are not suggested',
      () async {
        final (direct, _) = await directChat(alice, bob);
        final ids = gruppechatRoomSuggestions(
          aliceShared,
          '',
        ).map((s) => s['mxid']).toSet();
        expect(ids, contains(footballId));
        expect(ids, isNot(contains(aliceShared.id)));
        expect(ids, isNot(contains(direct.id)));
        expect(
          ids.where((id) => alice.getRoomById(id!)?.isSpace ?? false),
          isEmpty,
        );
      },
    );

    test(
      'bob gets a link to the room, and tapping it accepts the invite',
      () async {
        final timeline = await bobShared.getTimeline();
        final eventId = await gruppechatSendText(
          aliceShared,
          'Sjå @[Fotballgjengen] i kveld',
        );
        final message = await arrives(
          timeline,
          'the tag',
          (e) => e.eventId == eventId,
        );
        expect(message.body, 'Sjå @[Fotballgjengen] i kveld');
        expect(
          message.formattedText,
          contains('href="https://matrix.to/#/$footballId"'),
        );
        // Nobody is mentioned by a room tag
        expect(message.content['m.mentions'], isNull);

        // Tapping the link: UrlLauncher.openMatrixToUrl finds the room the
        // link names, and accepts the invite to it before opening it
        final href = RegExp(
          r'href="([^"]+)"',
        ).firstMatch(message.formattedText)![1]!;
        final linked = href.parseIdentifierIntoParts()!.primaryIdentifier;
        final room = bob.getRoomById(linked)!;
        expect(room.membership, Membership.invite);
        await gruppechatAcceptInvite(room);
        expect(bob.getRoomById(footballId)!.membership, Membership.join);
      },
    );

    test('people are still tagged as before', () {
      final mention = aliceShared
          .unsafeGetUserFromMemoryOrFallback(bob.userID!)
          .mention;
      expect(gruppechatGetMention(aliceShared)(mention), bob.userID);
      expect(
        gruppechatGetMention(aliceShared)('@[Fotballgjengen]'),
        footballId,
      );
      expect(gruppechatGetMention(aliceShared)('@[Finst ikkje]'), isNull);
    });

    test(
      'a name markdown cannot tag, or a member is called, is not used',
      () async {
        Future<String> newChat(String name) async {
          final id = await alice.createGroupChat(
            visibility: Visibility.private,
            preset: CreateRoomPreset.privateChat,
            groupName: name,
            initialState: [],
          );
          await valueOf(
            'alice sees $name',
            () => alice.getRoomById(id)?.getLocalizedDisplayname() == name
                ? true
                : null,
          );
          return id;
        }

        // «:» ends a tag in markdown, so the room is tagged by its id
        final meetingId = await newChat('Møte 18:00');
        // Typed with «ø», as people write
        final bar = inputBar('Når er @møt');
        final meeting = bar
            .getSuggestions(bar.controller!.value)
            .singleWhere((s) => s['mxid'] == meetingId);
        expect(meeting['mention'], meetingId);
        expect(bar.insertSuggestion(meeting), 'Når er $meetingId ');

        // A one-word member name is tagged as @Name, so @[Name] would clash
        final bobName = aliceShared
            .unsafeGetUserFromMemoryOrFallback(bob.userID!)
            .calcDisplayname();
        final namesakeId = await newChat(bobName);
        expect(gruppechatTaggedRoomId(aliceShared, '@[$bobName]'), isNull);
        final namesake = gruppechatRoomSuggestions(
          aliceShared,
          bobName.toLowerCase(),
        ).singleWhere((s) => s['mxid'] == namesakeId);
        expect(namesake['mention'], namesakeId);
      },
    );
  });
}
