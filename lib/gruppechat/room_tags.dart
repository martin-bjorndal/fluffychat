// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// Another group chat tagged with @, as in «Sjå @[Fotballgjengen]»: the
// message field suggests the group chats you are in after «@», the tag is
// sent as a link to the room, and opening the link accepts an invite to it.

import 'package:matrix/matrix.dart';
import 'package:slugify/slugify.dart';

/// A tag being typed at the end of the message field, as «@kjø»: the
/// search after «@».
final gruppechatTagSearch = RegExp(
  r'(?:\s|^)@([-\p{L}\p{N}_]+)$',
  unicode: true,
);

/// The «@…» or «#…» being typed that a picked suggestion replaces.
final gruppechatTypedTag = RegExp(
  r'(\s|^)([@#][-\p{L}\p{N}_]+)$',
  unicode: true,
);

/// The group chats [client] is in that can be tagged: not direct chats,
/// spaces (groups) or chats that have moved on to a new room.
Iterable<Room> _taggableRooms(Client client) => client.rooms.where(
  (r) =>
      r.membership == Membership.join &&
      !r.isDirectChat &&
      !r.isSpace &&
      r.getState(EventTypes.RoomTombstone) == null,
);

/// A group chat tagged by name, `@[` name `]`: what the SDK's MentionSyntax
/// (matrix markdown.dart) reads as a tag, no `]` or `:` in the name, nor
/// `<` or `>`, which markdown escapes first.
final _roomTag = RegExp(r'@\[([^\]:<>]+)\]');

/// The tag for [target] in [room]: `@[Name]` when no other taggable chat
/// has that name ([nameCounts], how many taggable chats have each name) and
/// no member of [room] is tagged that way, else the room's alias or id,
/// which the SDK also turns into a link.
String _tagFor(Room room, Room target, Map<String, int> nameCounts) {
  // Only a name the chat was given: one made up from the members is in
  // English here and changes as people come and go
  final name = target.name;
  final tag = '@[$name]';
  if (name.trim().isNotEmpty &&
      _roomTag.matchAsPrefix(tag)?.end == tag.length &&
      nameCounts[name] == 1 &&
      !_tagsMember(room, name)) {
    return tag;
  }
  return target.canonicalAlias.isNotEmpty ? target.canonicalAlias : target.id;
}

/// Whether a member of [room] is called [name], tagged as @[Name] or, for
/// one word, @Name.
bool _tagsMember(Room room, String name) =>
    room.getMention('@[$name]') != null || room.getMention('@$name') != null;

/// Input bar suggestions for group chats matching [search] after «@» in
/// [room], by name or the name without spaces and accents.
Iterable<Map<String, String?>> gruppechatRoomSuggestions(
  Room room,
  String search,
) sync* {
  search = search.toLowerCase();
  final rooms = _taggableRooms(
    room.client,
  ).where((r) => r.id != room.id).toList();
  final nameCounts = <String, int>{};
  for (final r in rooms) {
    nameCounts.update(r.name, (n) => n + 1, ifAbsent: () => 1);
  }
  for (final target in rooms) {
    final displayname = target.getLocalizedDisplayname();
    final name = displayname.toLowerCase();
    if (!name.contains(search) && !slugify(name).contains(search)) continue;
    yield {
      'type': 'room',
      'mxid': target.id,
      'mention': _tagFor(room, target, nameCounts),
      'displayname': displayname,
      'avatar_url': target.avatar?.toString(),
    };
  }
}

/// The room an `@[Name]` [mention] in [room] tags, or null: when a member
/// of [room] is tagged that way, or no single group chat has that name.
String? gruppechatTaggedRoomId(Room room, String mention) {
  final match = _roomTag.matchAsPrefix(mention);
  if (match == null || match.end != mention.length) return null;
  final name = match[1]!;
  if (_tagsMember(room, name)) return null;
  final matches = _taggableRooms(
    room.client,
  ).where((r) => r.id != room.id && r.name == name).take(2).toList();
  return matches.length == 1 ? matches.single.id : null;
}

/// What markdown turns a tag in [room] into a link to: a member, as
/// before, or else a group chat ([gruppechatTaggedRoomId]).
String? Function(String) gruppechatGetMention(Room room) =>
    (mention) =>
        room.getMention(mention) ?? gruppechatTaggedRoomId(room, mention);

/// Whether [text] tags a group chat, so it must be sent with
/// [gruppechatGetMention] for the link to be made.
bool gruppechatHasRoomTag(Room room, String text) => _roomTag
    .allMatches(text)
    .any((m) => gruppechatTaggedRoomId(room, m[0]!) != null);

/// Joins [room] when [room]'s client is invited to it, and waits until the
/// join comes in, so the chat opens joined.
Future<void> gruppechatAcceptInvite(Room room) async {
  if (room.membership != Membership.invite) return;
  final joined = room.client.waitForRoomInSync(room.id, join: true);
  await room.join();
  await joined;
}
