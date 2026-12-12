// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:matrix/matrix.dart';
import 'package:slugify/slugify.dart';

import 'group_state.dart';
import 'screenshot_block.dart';
import 'text_replacements.dart';

/// The quote of what a reply answers, in its formatted_body.
final gruppechatReplyQuoteHtml = RegExp(
  r'<mx-reply>.*</mx-reply>',
  dotAll: true,
);

/// State the app keeps in memory even for rooms that were never opened: our
/// event types, plus the power levels every permission check depends on. The
/// SDK doesn't keep power levels loaded by default, so without this a group
/// whose space room was never opened can't even be set up. A chat's
/// screenshot block too, so the chat list knows it (screenshot_block.dart),
/// and a group's text replacements, read in its channels
/// (text_replacements.dart).
const Set<String> gruppechatImportantStateEvents = {
  ...GruppechatEventTypes.all,
  EventTypes.RoomPowerLevels,
  gruppechatScreenshotsType,
  gruppechatTextReplacementsType,
};

/// Reads group state straight from a room's state events.
class RoomStateReader implements GroupStateReader {
  final Room room;

  const RoomStateReader(this.room);

  @override
  Map<String, Object?>? content(String type, [String stateKey = '']) =>
      room.getState(type, stateKey)?.content;

  @override
  String? sender(String type, [String stateKey = '']) =>
      room.getState(type, stateKey)?.senderId;

  @override
  Iterable<String> stateKeys(String type) =>
      room.states[type]?.keys ?? const <String>[];
}

/// A group chat: a Matrix space whose rooms are its channels, or a single
/// group chat that isn't in a space. All shared data (roles, nicknames,
/// background) lives in the state of [space].
class GruppechatGroup {
  /// The room holding the group's shared state: the space, or the chat
  /// itself when it isn't in a space.
  final Room space;

  const GruppechatGroup(this.space);

  /// The group [room] belongs to: the room itself if it is a space,
  /// otherwise the first joined space that lists it as a child. A group chat
  /// outside any space is its own group. Direct chats, and channels of a
  /// space the user hasn't joined, have no group.
  static GruppechatGroup? of(Room room) {
    if (room.isSpace) return GruppechatGroup(room);
    final client = room.client;
    final parents = room.spaceParents;
    for (final parent in parents) {
      final parentId = parent.roomId;
      if (parentId == null) continue;
      final space = client.getRoomById(parentId);
      if (space != null && _isJoinedSpace(space)) return GruppechatGroup(space);
    }
    for (final candidate in client.rooms) {
      if (_isJoinedSpace(candidate) &&
          candidate.spaceChildren.any((child) => child.roomId == room.id)) {
        return GruppechatGroup(candidate);
      }
    }
    if (parents.isNotEmpty || room.isDirectChat) return null;
    return GruppechatGroup(room);
  }

  static bool _isJoinedSpace(Room room) =>
      room.isSpace && room.membership == Membership.join;

  Client get _client => space.client;

  GroupState get state => GroupState(RoomStateReader(space));

  Map<String, Object?>? get _powerLevels =>
      space.getState(EventTypes.RoomPowerLevels)?.content;

  /// True until the space's power levels mention the custom event types.
  bool get needsSetup => !hasGroupPowerLevels(_powerLevels);

  bool get canSetUp => space.canChangePowerLevel;

  bool get canManageRoles =>
      space.canChangeStateEvent(GruppechatEventTypes.role) &&
      space.canChangeStateEvent(GruppechatEventTypes.memberRoles);

  bool get canSetNicknames =>
      space.canChangeStateEvent(GruppechatEventTypes.nickname);

  bool get canSetMemberAvatars =>
      space.canChangeStateEvent(GruppechatEventTypes.avatar);

  bool get canSetBackground =>
      space.canChangeStateEvent(GruppechatEventTypes.background);

  bool get canSetChatColor =>
      space.canChangeStateEvent(GruppechatEventTypes.chatColor);

  /// Whether this account may change the group's text replacements: only
  /// moderators and admins, as their list is the only one that counts.
  bool get canSetTextReplacements =>
      space.canChangeStateEvent(gruppechatTextReplacementsType) &&
      space.ownPowerLevel.level >= textReplacementsPowerLevel;

  /// The group's text replacements: its own list, or the defaults while it
  /// has none. A list set by someone below [textReplacementsPowerLevel]
  /// doesn't count; in group chats made before the list existed, everyone
  /// may still set it on the server.
  List<TextReplacement> get textReplacements {
    final event = space.getState(gruppechatTextReplacementsType);
    if (event == null ||
        space.getPowerLevelByUserId(event.senderId).level <
            textReplacementsPowerLevel) {
      return defaultTextReplacements;
    }
    return parseTextReplacements(event.content);
  }

  /// Sets the group's text replacements to [rules], or back to the defaults
  /// when [rules] is null.
  Future<void> setTextReplacements(List<TextReplacement>? rules) =>
      _client.setRoomStateWithKey(
        space.id,
        gruppechatTextReplacementsType,
        '',
        rules == null ? <String, Object?>{} : textReplacementsContent(rules),
      );

  /// Adds the custom event types to the space's power levels.
  Future<void> setUp() async {
    final powerLevels = _powerLevels;
    if (powerLevels == null) {
      throw StateError('This group has no power levels to extend.');
    }
    await _client.setRoomStateWithKey(
      space.id,
      EventTypes.RoomPowerLevels,
      '',
      withGroupPowerLevels(powerLevels),
    );
  }

  static final Set<String> _setUpTried = {};

  /// Sets up group features the first time someone who may do it opens one
  /// of the group's chats, so the defaults apply: everyone can set
  /// nicknames and backgrounds, moderators manage roles. Groups made before
  /// group features existed only let moderators do any of it. Tried once
  /// per group while the app runs.
  Future<void> setUpIfNeeded() async {
    if (!needsSetup || !canSetUp || !_setUpTried.add(space.id)) return;
    try {
      await setUp();
    } catch (e, s) {
      Logs().w('Could not set up group features in ${space.id}', e, s);
    }
  }

  /// Sets [userId]'s group-wide nickname. An empty [name] removes it.
  Future<void> setNickname(String userId, String name) =>
      _client.setRoomStateWithKey(
        space.id,
        GruppechatEventTypes.nickname,
        userStateKey(userId),
        name.trim().isEmpty
            ? <String, Object?>{}
            : GroupNickname.contentFor(name),
      );

  /// Sets [userId]'s picture in the group to [url], an uploaded `mxc://`
  /// picture, or with null removes it. Their own profile stays as it is.
  Future<void> setMemberAvatar(String userId, Uri? url) =>
      _setAvatarAt(userStateKey(userId), url);

  /// Sets [userId]'s picture in [chat], one of the group's channels, which
  /// shows there instead of their group picture; null removes it, and the
  /// group picture shows there again. Kept in the space like a channel's
  /// own background, so whoever may set group pictures may set it.
  Future<void> setMemberChatAvatar(Room chat, String userId, Uri? url) =>
      _setAvatarAt(chatAvatarStateKey(chat.id, userId), url);

  Future<void> _setAvatarAt(String stateKey, Uri? url) =>
      _client.setRoomStateWithKey(
        space.id,
        GruppechatEventTypes.avatar,
        stateKey,
        url == null ? <String, Object?>{} : {'url': url.toString()},
      );

  /// The picture [userId] shows with in [room]: their picture in that
  /// channel, else their group picture, or null for their own profile
  /// picture.
  Uri? memberAvatarIn(Room room, String userId) {
    final state = this.state;
    return (room.id == space.id ? null : state.chatAvatarOf(room.id, userId)) ??
        state.avatarOf(userId);
  }

  /// Stops (or allows) other people from renaming the current user, or
  /// giving them a picture. The
  /// state key is the user's own ID, so only they can change it.
  Future<void> setOwnNicknameLocked(bool locked) => _client.setRoomStateWithKey(
    space.id,
    GruppechatEventTypes.nicknameLock,
    _client.userID!,
    {'locked': locked},
  );

  Future<String> createRole(String name) async {
    final id = roleIdFromName(
      name,
      RoomStateReader(space).stateKeys(GruppechatEventTypes.role),
    );
    await _client.setRoomStateWithKey(
      space.id,
      GruppechatEventTypes.role,
      id,
      GroupRole(id: id, name: name.trim()).toContent(),
    );
    return id;
  }

  Future<void> renameRole(GroupRole role, String name) =>
      _client.setRoomStateWithKey(
        space.id,
        GruppechatEventTypes.role,
        role.id,
        GroupRole(
          id: role.id,
          name: name.trim(),
          color: role.color,
          mentionable: role.mentionable,
        ).toContent(),
      );

  Future<void> deleteRole(String roleId) => _client.setRoomStateWithKey(
    space.id,
    GruppechatEventTypes.role,
    roleId,
    <String, Object?>{},
  );

  Future<void> setMemberRoles(String userId, Set<String> roleIds) =>
      _client.setRoomStateWithKey(
        space.id,
        GruppechatEventTypes.memberRoles,
        userStateKey(userId),
        {'roles': roleIds.toList()..sort()},
      );

  /// Sets [channel]'s own background, which overrides the group's there.
  /// Null shows the group's background in the channel again. It is kept in
  /// the space, keyed by the channel's room ID, so everyone who may set the
  /// group's background may set it: channels only let moderators send it.
  Future<void> setChannelBackground(
    Room channel,
    GroupBackground? background,
  ) => _client.setRoomStateWithKey(
    space.id,
    GruppechatEventTypes.background,
    channel.id,
    background?.toContent() ?? <String, Object?>{},
  );

  /// Sets [chat]'s own colour for its bars and bubbles, or removes it when
  /// [color] is null. Like a channel's background, it is kept here, keyed by
  /// the chat's room ID; for a direct chat, the chat is its own group.
  Future<void> setChatColor(Room chat, int? color) =>
      _client.setRoomStateWithKey(
        space.id,
        GruppechatEventTypes.chatColor,
        chat.id,
        color == null ? <String, Object?>{} : {'color': formatHexColor(color)},
      );

  /// Sets the group background, or removes it when [background] is null.
  Future<void> setBackground(GroupBackground? background) =>
      _client.setRoomStateWithKey(
        space.id,
        GruppechatEventTypes.background,
        '',
        background?.toContent() ?? <String, Object?>{},
      );

  /// Invites everyone with [roleId] who isn't in [channel] yet, and returns
  /// their user IDs. Banned members are left out.
  Future<List<String>> inviteRole(Room channel, String roleId) async {
    final present = {
      for (final user in await channel.requestParticipants([
        Membership.join,
        Membership.invite,
        Membership.ban,
      ]))
        user.id,
    };
    final invitees = [
      for (final userId in state.membersWithRole(roleId))
        if (!present.contains(userId)) userId,
    ];
    for (final userId in invitees) {
      await channel.invite(userId);
    }
    return invitees;
  }
}

extension GruppechatRoomExtension on Room {
  /// Where the background shown in this room is set: its group, or for a
  /// direct chat, which has no group, the chat itself.
  GruppechatGroup? get gruppechatBackgroundGroup =>
      GruppechatGroup.of(this) ?? (isDirectChat ? GruppechatGroup(this) : null);

  /// The background this channel sets for itself, overriding the group's;
  /// see [GruppechatGroup.setChannelBackground]. Older versions kept it in
  /// the channel itself, which counts until the group says otherwise.
  GroupBackground? get gruppechatChannelBackground {
    final group = GruppechatGroup.of(this);
    if (group == null || group.space.id == id) return null;
    final inGroup = group.space.getState(GruppechatEventTypes.background, id);
    return GroupBackground.fromContent(
      (inGroup ?? getState(GruppechatEventTypes.background))?.content,
    );
  }

  /// The colour this chat's bars and bubbles take, or null for the app's
  /// own; see [GruppechatGroup.setChatColor].
  int? get gruppechatChatColor => parseChatColor(
    gruppechatBackgroundGroup?.space
        .getState(GruppechatEventTypes.chatColor, id)
        ?.content,
  );

  /// Where this room's text replacements are kept: its group, or for a
  /// direct chat the chat itself, which both people may change. A direct
  /// chat never takes a list from a space, as anyone can list it in theirs.
  GruppechatGroup? get gruppechatTextReplacementsGroup =>
      isDirectChat ? GruppechatGroup(this) : GruppechatGroup.of(this);

  /// The text replacements for typing in this room: its group's or direct
  /// chat's own list, or the defaults while it has none or for a room
  /// outside any joined group.
  List<TextReplacement> get gruppechatTextReplacements =>
      gruppechatTextReplacementsGroup?.textReplacements ??
      defaultTextReplacements;

  /// The shared background to draw in this room, or null for none.
  GroupBackground? gruppechatBackground({required bool enabled}) {
    final group = gruppechatBackgroundGroup;
    if (group == null) return null;
    return resolveGroupBackground(
      channel: gruppechatChannelBackground,
      group: group.state.background,
      enabled: enabled,
    );
  }
}

extension GruppechatUserExtension on User {
  /// Like [calcDisplayname], but prefers the group-wide nickname.
  String groupDisplayname({
    MatrixLocalizations i18n = const MatrixDefaultLocalizations(),
  }) =>
      GruppechatGroup.of(room)?.state.nicknameOf(id)?.displayName ??
      calcDisplayname(i18n: i18n);

  /// Like [avatarUrl], but prefers the picture the user has in this chat,
  /// then the one they have in the group (see
  /// [GruppechatGroup.memberAvatarIn]).
  Uri? get groupAvatarUrl =>
      GruppechatGroup.of(room)?.memberAvatarIn(room, id) ?? avatarUrl;
}

extension GruppechatEventExtension on Event {
  /// Whether this message mentions a role the current user has.
  bool get mentionsOwnGroupRole {
    final state = GruppechatGroup.of(room)?.state;
    if (state == null) return false;
    final text = _newMentionText;
    if (text == null) return false;
    return mentionsAnyRole(
      text,
      state.roles,
      state.roleIdsOf(room.client.userID!),
    );
  }

  /// Whether this message should notify the user for calling everyone in a
  /// group chat with `@alle`. Bot notices don't count, and neither do fully
  /// silenced chats (unlike @role): this is a notify decision, not only
  /// what the text says.
  bool get mentionsAllInChat {
    if (messageType != MessageTypes.Text && messageType != MessageTypes.Emote) {
      return false;
    }
    if (room.isDirectChat || room.pushRuleState == PushRuleState.dontNotify) {
      return false;
    }
    final text = _newMentionText;
    return text != null && mentionsEveryone(text);
  }

  /// Whether this message tags the current user: by name, through one of
  /// their roles, or with `@alle`. Answering their message alone doesn't,
  /// though a reply mentions the one it answers.
  bool get tagsMe {
    final me = room.client.userID;
    if (me == null || _newMentionText == null) return false;
    if (mentionsOwnGroupRole || mentionsAllInChat) return true;
    final mentioned =
        content
            .tryGetMap<String, Object?>('m.mentions')
            ?.tryGetList<String>('user_ids')
            ?.contains(me) ??
        false;
    if (!mentioned) return false;
    if (inReplyToEventId() == null) return true;
    // In a reply, only a tag in the text itself: a link to them, as the
    // app sends a tag
    final html = content
        .tryGet<String>('formatted_body')
        ?.replaceAll(gruppechatReplyQuoteHtml, '');
    return html != null &&
        (html.contains('matrix.to/#/$me') ||
            html.contains('matrix.to/#/${Uri.encodeComponent(me)}'));
  }

  /// The text a message from someone else can mention people in, or null
  /// for the user's own messages, other events and edits. The quote in a
  /// reply is left out, so editing or quoting an old mention doesn't
  /// mention them again.
  String? get _newMentionText {
    final userId = room.client.userID;
    if (userId == null || senderId == userId) return null;
    if (type != EventTypes.Message) return null;
    if (relationshipType == RelationshipTypes.edit) return null;
    return calcUnlocalizedBody(hideReply: true);
  }
}

extension GruppechatClientExtension on Client {
  static const String _preferencesType = 'im.gruppechat.preferences';

  /// Whether group backgrounds are shown on this account's devices.
  bool get showGroupBackgrounds =>
      accountData[_preferencesType]?.content['show_group_backgrounds'] != false;

  Future<void> setShowGroupBackgrounds(bool show) => setAccountData(
    userID!,
    _preferencesType,
    {'show_group_backgrounds': show},
  );
}

/// Input bar suggestions for `@user` mentions matching [search]
/// in the display name, the group-wide nickname or the username, so people
/// find who they tag by the name they see. Lazy, so callers can stop early.
Iterable<Map<String, String?>> gruppechatUserSuggestions(
  Room room,
  String search,
) sync* {
  search = search.toLowerCase();
  final group = GruppechatGroup.of(room);
  final state = group?.state;
  bool matches(String? name) =>
      name != null &&
      (name.toLowerCase().contains(search) ||
          slugify(name.toLowerCase()).contains(search));
  for (final user in room.getParticipants()) {
    final nickname = state?.nicknameOf(user.id);
    if (!matches(user.displayName) &&
        !matches(nickname?.name) &&
        !matches(user.id.localpart)) {
      continue;
    }
    final name = user.calcDisplayname();
    yield {
      'type': 'user',
      'mxid': user.id,
      // The mention links by the Matrix name, so show it next to the
      // nickname: that is the text picking the row puts in the message.
      'mention': user.mention,
      'displayname': nickname == null
          ? name
          : '${nickname.displayName} ($name)',
      'avatar_url': (group?.memberAvatarIn(room, user.id) ?? user.avatarUrl)
          ?.toString(),
    };
  }
}

/// Input bar suggestions for `@role` mentions matching [search], and for
/// `@alle` in any chat that isn't a direct chat.
List<Map<String, String?>> gruppechatRoleSuggestions(Room room, String search) {
  final state = GruppechatGroup.of(room)?.state;
  return [
    if (!room.isDirectChat && 'alle'.startsWith(search))
      {'type': 'role', 'mention': '@alle', 'displayname': '@alle'},
    for (final role in state?.roles ?? const <GroupRole>[])
      // A role called «Alle» is already covered by @alle
      if (role.mentionable &&
          role.id != 'alle' &&
          role.name.toLowerCase() != 'alle' &&
          (role.id.contains(search) ||
              role.name.toLowerCase().contains(search)))
        {
          'type': 'role',
          'mention': '@${role.id}',
          'displayname': '@${role.id} · ${role.name}',
        },
  ];
}

/// The text of a notification of [event]: with "🎉 " first when it tags
/// the user, so a tag stands out among the other notifications.
String gruppechatNotificationText(Event event, String body) =>
    event.tagsMe ? '🎉 $body' : body;
