// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/gruppechat/delete_room.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';

import '../utils/test_client.dart';

void main() {
  late Client client;
  late Room space, chat;

  setUp(() async {
    client = await prepareTestClient();
    space = Room(id: '!space:example.invalid', client: client);
    space.setState(
      StrippedStateEvent(
        type: EventTypes.RoomCreate,
        content: {'type': RoomCreationTypes.mSpace},
        senderId: '@admin:example.invalid',
        stateKey: '',
      ),
    );
    space.setState(
      StrippedStateEvent(
        type: EventTypes.SpaceChild,
        content: {
          'via': ['example.invalid'],
        },
        senderId: '@admin:example.invalid',
        stateKey: '!channel:example.invalid',
      ),
    );
    // A group chat outside any space
    chat = Room(id: '!chat:example.invalid', client: client);
  });

  // Tor Helge: «Exception: Room is not a space!» when he went to change a
  // nickname in a group chat, from the delete tile in its settings, as a
  // change came in for another room
  test('a change in another room never fails for a chat that is no space', () {
    expect(
      gruppechatChangesDeleteRights(
        chat,
        '!other:example.invalid',
        EventTypes.RoomMember,
      ),
      isFalse,
    );
    expect(
      gruppechatChangesDeleteRights(chat, chat.id, EventTypes.RoomMember),
      isTrue,
    );
  });

  test('a space is concerned by its channels, and not by other rooms', () {
    for (final (roomId, type, concerns) in [
      ('!channel:example.invalid', EventTypes.RoomPowerLevels, true),
      ('!channel:example.invalid', EventTypes.Message, false),
      ('!other:example.invalid', EventTypes.RoomMember, false),
      (space.id, EventTypes.SpaceChild, true),
    ]) {
      expect(
        gruppechatChangesDeleteRights(space, roomId, type),
        concerns,
        reason: '$roomId $type',
      );
    }
  });
}
