// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// Pure Dart core of the Gruppechat features: roles, @role mentions,
// group-wide nicknames and shared backgrounds. Everything here works on plain
// state event content, so it can be unit tested without a Matrix client.
// `matrix_group.dart` connects it to real rooms.

/// Custom state event types, all stored in the group's space room, or in the
/// chat itself for a group chat that isn't in a space.
abstract final class GruppechatEventTypes {
  static const String role = 'im.gruppechat.role';
  static const String memberRoles = 'im.gruppechat.member_roles';
  static const String nickname = 'im.gruppechat.nickname';
  static const String nicknameLock = 'im.gruppechat.nickname_lock';

  /// A member's picture in the group, which others may set; see
  /// [GroupState.avatarOf].
  static const String avatar = 'im.gruppechat.avatar';
  static const String background = 'im.gruppechat.background';

  /// A chat's own colour for its bars and bubbles, kept where its background
  /// is, under the chat's room ID; see [parseChatColor].
  static const String chatColor = 'im.gruppechat.chat_color';

  static const Set<String> all = {
    role,
    memberRoles,
    nickname,
    nicknameLock,
    avatar,
    background,
    chatColor,
  };
}

const String _userStateKeyPrefix = 'user:';

/// State key for data other people set about [userId].
///
/// Matrix only lets a user set a state key that starts with `@` when it is
/// their own user ID, so data about someone else needs a prefix.
String userStateKey(String userId) => '$_userStateKeyPrefix$userId';

/// The user ID in a [userStateKey], or null for any other key.
String? userIdFromStateKey(String stateKey) =>
    stateKey.startsWith(_userStateKeyPrefix)
    ? stateKey.substring(_userStateKeyPrefix.length)
    : null;

/// State key for [userId]'s picture in one chat of a group, the room
/// [chatId]: kept in the group's space next to their group picture, like a
/// channel's own background. Versions that only know group pictures ask for
/// exactly [userStateKey], so they never read it.
String chatAvatarStateKey(String chatId, String userId) =>
    '$chatId|${userStateKey(userId)}';

/// Read access to the state of one room.
abstract interface class GroupStateReader {
  Map<String, Object?>? content(String type, [String stateKey = '']);

  String? sender(String type, [String stateKey = '']);

  Iterable<String> stateKeys(String type);
}

/// Parses `#RRGGBB` or `#AARRGGBB` into an ARGB integer.
int? parseHexColor(Object? value) {
  if (value is! String) return null;
  var hex = value.trim();
  if (hex.startsWith('#')) hex = hex.substring(1);
  if (hex.length == 6) hex = 'FF$hex';
  if (hex.length != 8) return null;
  return int.tryParse(hex, radix: 16);
}

/// Formats an ARGB integer as `#RRGGBB`, or `#AARRGGBB` when not opaque.
String formatHexColor(int argb) {
  final alpha = (argb >> 24) & 0xFF;
  final hex = alpha == 0xFF
      ? (argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0')
      : (argb & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0');
  return '#${hex.toUpperCase()}';
}

/// The colour in `im.gruppechat.chat_color` content (`{"color": "#RRGGBB"}`),
/// always opaque, or null for none. It seeds the chat's colour scheme.
int? parseChatColor(Map<String, Object?>? content) {
  final color = parseHexColor(content?['color']);
  return color == null ? null : color | 0xFF000000;
}

double? _toDouble(Object? value) => value is num ? value.toDouble() : null;

class GroupRole {
  final String id;
  final String name;
  final int? color;
  final bool mentionable;

  const GroupRole({
    required this.id,
    required this.name,
    this.color,
    this.mentionable = true,
  });

  /// Returns null for a missing role or a deleted one (empty content).
  static GroupRole? fromContent(String id, Map<String, Object?>? content) {
    final name = content?['name'];
    if (name is! String || name.trim().isEmpty) return null;
    return GroupRole(
      id: id,
      name: name.trim(),
      color: parseHexColor(content?['color']),
      mentionable: content?['mentionable'] != false,
    );
  }

  Map<String, Object?> toContent() {
    final color = this.color;
    return {
      'name': name,
      if (color != null) 'color': formatHexColor(color),
      'mentionable': mentionable,
    };
  }
}

class GroupNickname {
  final String userId;
  final String name;
  final String? emoji;
  final String? setBy;

  const GroupNickname({
    required this.userId,
    required this.name,
    this.emoji,
    this.setBy,
  });

  String get displayName {
    final emoji = this.emoji;
    return emoji == null ? name : '$name $emoji';
  }

  static Map<String, Object?> contentFor(String name, {String? emoji}) => {
    'name': name.trim(),
    if (emoji != null && emoji.trim().isNotEmpty) 'emoji': emoji.trim(),
  };
}

enum GroupBackgroundKind { solid, gradient, pattern, image, none }

/// Figures a [GroupBackgroundKind.pattern] background repeats.
enum GroupBackgroundPattern {
  dots,
  stripes,
  checks,
  hearts,
  flowers,
  stars,
  // Added in 1.1.45, for Christmas
  snowflakes,
  trees,
}

class GroupBackground {
  final GroupBackgroundKind kind;

  /// ARGB colors: one for [GroupBackgroundKind.solid], two or more for
  /// [GroupBackgroundKind.gradient], and for [GroupBackgroundKind.pattern]
  /// the ground and then the figures.
  final List<int> colors;

  /// The figures of a [GroupBackgroundKind.pattern] background.
  final GroupBackgroundPattern? pattern;

  /// Gradient rotation in degrees.
  final double rotation;

  /// From 0 to 1.
  final double opacity;

  /// Blur radius, from 0 to 50.
  final double blur;

  /// `mxc://` URI of an image background.
  final Uri? url;

  const GroupBackground({
    required this.kind,
    this.colors = const [],
    this.pattern,
    this.rotation = 0,
    this.opacity = 1,
    this.blur = 0,
    this.url,
  });

  /// Returns null for missing, cleared (`{}`) or invalid content.
  ///
  /// Matrix event content can't contain floats, so opacity is stored as a
  /// percentage and rotation and blur as whole numbers.
  static GroupBackground? fromContent(Map<String, Object?>? content) {
    if (content == null) return null;
    final kind = GroupBackgroundKind.values.asNameMap()[content['kind']];
    if (kind == null) return null;
    final rawColors = content['colors'];
    final url = content['url'];
    final background = GroupBackground(
      kind: kind,
      pattern: kind == GroupBackgroundKind.pattern
          ? GroupBackgroundPattern.values.asNameMap()[content['pattern']]
          : null,
      colors: rawColors is List
          ? rawColors.map(parseHexColor).whereType<int>().toList()
          : const [],
      rotation: _toDouble(content['rotation']) ?? 0,
      opacity: (_toDouble(content['opacity']) ?? 100).clamp(0, 100) / 100,
      blur: (_toDouble(content['blur']) ?? 0).clamp(0, 50).toDouble(),
      url: url is String ? Uri.tryParse(url) : null,
    );
    return background.isValid ? background : null;
  }

  bool get isValid => switch (kind) {
    GroupBackgroundKind.solid => colors.isNotEmpty,
    GroupBackgroundKind.gradient => colors.length >= 2,
    GroupBackgroundKind.pattern => pattern != null && colors.length >= 2,
    GroupBackgroundKind.image => url != null,
    GroupBackgroundKind.none => true,
  };

  Map<String, Object?> toContent() {
    final url = this.url;
    final pattern = this.pattern;
    return {
      'kind': kind.name,
      if (kind == GroupBackgroundKind.pattern && pattern != null)
        'pattern': pattern.name,
      if (colors.isNotEmpty) 'colors': colors.map(formatHexColor).toList(),
      if (kind == GroupBackgroundKind.gradient) 'rotation': rotation.round(),
      'opacity': (opacity * 100).round(),
      if (blur > 0) 'blur': blur.round(),
      if (url != null) 'url': url.toString(),
    };
  }

  GroupBackground copyWith({
    GroupBackgroundKind? kind,
    List<int>? colors,
    GroupBackgroundPattern? pattern,
  }) => GroupBackground(
    kind: kind ?? this.kind,
    colors: colors ?? this.colors,
    pattern: pattern ?? this.pattern,
    rotation: rotation,
    opacity: opacity,
    blur: blur,
    url: url,
  );

  /// This colour background made into [kind] (solid, gradient or pattern),
  /// as the picker does when people switch between them: the colours they
  /// chose stay, one is added when the new kind needs two, a gradient gets
  /// a slant and a pattern dots, unless they had one already.
  GroupBackground withKind(GroupBackgroundKind kind) {
    final first = colors.firstOrNull ?? groupBackgroundPalette[2];
    final rest = colors.skip(1).toList();
    return GroupBackground(
      kind: kind,
      colors: kind == GroupBackgroundKind.solid
          ? [first]
          : [
              first,
              ...(rest.isEmpty ? [groupBackgroundPalette[3]] : rest),
            ],
      pattern: kind == GroupBackgroundKind.pattern
          ? pattern ?? GroupBackgroundPattern.dots
          : null,
      rotation: kind == GroupBackgroundKind.gradient
          ? (rotation == 0 ? 135 : rotation)
          : 0,
      opacity: opacity,
      blur: blur,
    );
  }

  /// This background with colour number [index] set to [argb].
  GroupBackground withColor(int index, int argb) =>
      copyWith(colors: [...colors]..[index] = argb);
}

/// Built-in backgrounds offered in the picker.
const List<(String, GroupBackground)> groupBackgroundPresets = [
  (
    'Midnight',
    GroupBackground(
      kind: GroupBackgroundKind.solid,
      colors: [0xFF1B1F3B],
      opacity: 0.6,
    ),
  ),
  (
    'Forest',
    GroupBackground(
      kind: GroupBackgroundKind.solid,
      colors: [0xFF1E3D2F],
      opacity: 0.6,
    ),
  ),
  (
    'Sand',
    GroupBackground(
      kind: GroupBackgroundKind.solid,
      colors: [0xFFE9DCC4],
      opacity: 0.6,
    ),
  ),
  (
    'Sunset',
    GroupBackground(
      kind: GroupBackgroundKind.gradient,
      colors: [0xFFFF6B6B, 0xFF556270],
      rotation: 135,
      opacity: 0.6,
    ),
  ),
  (
    'Aurora',
    GroupBackground(
      kind: GroupBackgroundKind.gradient,
      colors: [0xFF00C9A7, 0xFF845EC2],
      rotation: 160,
      opacity: 0.6,
    ),
  ),
  (
    'Fjord',
    GroupBackground(
      kind: GroupBackgroundKind.gradient,
      colors: [0xFF0F2027, 0xFF2C5364],
      rotation: 180,
      opacity: 0.6,
    ),
  ),
  // Added in 1.1.23, after the six above (tests pick those by index)
  (
    'Pink',
    GroupBackground(
      kind: GroupBackgroundKind.solid,
      colors: [0xFFF8BBD0],
      opacity: 0.6,
    ),
  ),
  (
    'Lavender',
    GroupBackground(
      kind: GroupBackgroundKind.gradient,
      colors: [0xFFF8BBD0, 0xFFD1C4E9],
      rotation: 135,
      opacity: 0.6,
    ),
  ),
  (
    'Hearts',
    GroupBackground(
      kind: GroupBackgroundKind.pattern,
      pattern: GroupBackgroundPattern.hearts,
      colors: [0xFFFFEBF0, 0xFFF48FB1],
      opacity: 0.6,
    ),
  ),
  (
    'Flowers',
    GroupBackground(
      kind: GroupBackgroundKind.pattern,
      pattern: GroupBackgroundPattern.flowers,
      colors: [0xFFFFF8E1, 0xFFF06292],
      opacity: 0.6,
    ),
  ),
  (
    'Dots',
    GroupBackground(
      kind: GroupBackgroundKind.pattern,
      pattern: GroupBackgroundPattern.dots,
      colors: [0xFFE0F7FA, 0xFF4DD0E1],
      opacity: 0.6,
    ),
  ),
  (
    'StarryNight',
    GroupBackground(
      kind: GroupBackgroundKind.pattern,
      pattern: GroupBackgroundPattern.stars,
      colors: [0xFF1B1F3B, 0xFFFFD54F],
      opacity: 0.6,
    ),
  ),
  // Added in 1.1.45, for Christmas
  (
    'Christmas',
    GroupBackground(
      kind: GroupBackgroundKind.pattern,
      pattern: GroupBackgroundPattern.snowflakes,
      colors: [0xFFB71C1C, 0xFFFFFFFF],
      opacity: 0.6,
    ),
  ),
  (
    'ChristmasTrees',
    GroupBackground(
      kind: GroupBackgroundKind.pattern,
      pattern: GroupBackgroundPattern.trees,
      colors: [0xFF1B5E20, 0xFFFFD54F],
      opacity: 0.6,
    ),
  ),
];

/// Colours offered when people pick their own background colours.
const List<int> groupBackgroundPalette = [
  0xFFFFFFFF,
  0xFFFFEBF0,
  0xFFF8BBD0,
  0xFFF48FB1,
  0xFFF06292,
  0xFFE91E63,
  0xFFD1C4E9,
  0xFF9575CD,
  0xFF673AB7,
  0xFFBBDEFB,
  0xFF64B5F6,
  0xFF1E88E5,
  0xFFE0F7FA,
  0xFF4DD0E1,
  0xFF00897B,
  0xFFC8E6C9,
  0xFF81C784,
  0xFF2E7D32,
  0xFFFFF8E1,
  0xFFFFD54F,
  0xFFFF9800,
  0xFFFF6B6B,
  0xFF795548,
  0xFFE9DCC4,
  0xFF9E9E9E,
  0xFF556270,
  0xFF1B1F3B,
  0xFF000000,
];

/// Picks the background to draw: a channel's own background overrides the
/// group's, and `none` anywhere means no shared background.
GroupBackground? resolveGroupBackground({
  GroupBackground? channel,
  GroupBackground? group,
  bool enabled = true,
}) {
  if (!enabled) return null;
  final chosen = channel ?? group;
  if (chosen == null || chosen.kind == GroupBackgroundKind.none) return null;
  return chosen;
}

/// Everything the group shares, read from the space room's state.
class GroupState {
  final GroupStateReader _reader;

  const GroupState(this._reader);

  /// Existing roles sorted by name. Deleted roles are left out.
  List<GroupRole> get roles =>
      _reader
          .stateKeys(GruppechatEventTypes.role)
          .map(roleById)
          .whereType<GroupRole>()
          .toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  GroupRole? roleById(String id) =>
      GroupRole.fromContent(id, _reader.content(GruppechatEventTypes.role, id));

  /// The roles [userId] has, ignoring roles that were deleted.
  Set<String> roleIdsOf(String userId) {
    final raw = _reader.content(
      GruppechatEventTypes.memberRoles,
      userStateKey(userId),
    )?['roles'];
    if (raw is! List) return {};
    return raw.whereType<String>().where((id) => roleById(id) != null).toSet();
  }

  List<String> membersWithRole(String roleId) => _reader
      .stateKeys(GruppechatEventTypes.memberRoles)
      .map(userIdFromStateKey)
      .whereType<String>()
      .where((userId) => roleIdsOf(userId).contains(roleId))
      .toList();

  bool isNicknameLocked(String userId) =>
      _reader.content(GruppechatEventTypes.nicknameLock, userId)?['locked'] ==
      true;

  /// The group-wide nickname for [userId]. If the user has locked their
  /// nickname, only a nickname they set themselves counts.
  GroupNickname? nicknameOf(String userId) {
    final key = userStateKey(userId);
    final content = _reader.content(GruppechatEventTypes.nickname, key);
    final name = content?['name'];
    if (name is! String || name.trim().isEmpty) return null;
    final setBy = _reader.sender(GruppechatEventTypes.nickname, key);
    if (setBy != userId && isNicknameLocked(userId)) return null;
    final emoji = content?['emoji'];
    return GroupNickname(
      userId: userId,
      name: name.trim(),
      emoji: emoji is String && emoji.trim().isNotEmpty ? emoji.trim() : null,
      setBy: setBy,
    );
  }

  /// The picture [userId] has in the group (an `mxc://` URI), which others
  /// may set, or null when they show their own. As with the nickname, a
  /// locked user keeps only a picture they set themselves.
  Uri? avatarOf(String userId) => _avatarAt(userStateKey(userId), userId);

  /// The picture [userId] has in the chat [chatId] only, which shows there
  /// instead of their group picture, or null when that chat has none. The
  /// same nickname lock covers it.
  Uri? chatAvatarOf(String chatId, String userId) =>
      _avatarAt(chatAvatarStateKey(chatId, userId), userId);

  Uri? _avatarAt(String key, String userId) {
    final url = _reader.content(GruppechatEventTypes.avatar, key)?['url'];
    if (url is! String) return null;
    final uri = Uri.tryParse(url.trim());
    if (uri == null || uri.scheme != 'mxc') return null;
    final setBy = _reader.sender(GruppechatEventTypes.avatar, key);
    if (setBy != userId && isNicknameLocked(userId)) return null;
    return uri;
  }

  GroupBackground? get background => GroupBackground.fromContent(
    _reader.content(GruppechatEventTypes.background),
  );
}

// Messages on screen match the same few role names over and over; the
// cache starts over if it grows past what any set of groups needs.
final Map<String, RegExp> _mentionPatterns = {};

RegExp _mentionPattern(String token) {
  if (_mentionPatterns.length > 500) _mentionPatterns.clear();
  return _mentionPatterns.putIfAbsent(
    token,
    () => RegExp(
      '(?<![A-Za-z0-9_@.:])@${RegExp.escape(token)}(?![A-Za-z0-9_:@-])',
      caseSensitive: false,
    ),
  );
}

/// IDs of the mentionable roles that [text] mentions, as `@id` or `@Name`.
Set<String> mentionedRoleIds(String text, Iterable<GroupRole> roles) => {
  for (final role in roles)
    if (role.mentionable &&
        (_mentionPattern(role.id).hasMatch(text) ||
            _mentionPattern(role.name).hasMatch(text)))
      role.id,
};

/// Where [text] tags a mentionable role (as `@id` or `@Name`) or, when
/// [everyone], `@alle`: start and end of each tag, in order. The tags are
/// found as the notifications find them; whether a message notifies also
/// depends on who sent it and where (see `mentionsAllInChat`). Of two tags
/// starting at the same place the longer wins, and a tag inside another is
/// left out.
List<(int, int)> groupMentionRanges(
  String text,
  Iterable<GroupRole> roles, {
  required bool everyone,
}) {
  if (!text.contains('@')) return const [];
  final found = <(int, int)>[
    if (everyone)
      for (final match in _allePattern.allMatches(text))
        (match.start, match.end),
    for (final role in roles)
      if (role.mentionable)
        for (final pattern in [
          _mentionPattern(role.id),
          _mentionPattern(role.name),
        ])
          for (final match in pattern.allMatches(text))
            (match.start, match.end),
  ]..sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : b.$2 - a.$2);
  final ranges = <(int, int)>[];
  for (final range in found) {
    if (ranges.isEmpty || range.$1 >= ranges.last.$2) ranges.add(range);
  }
  return ranges;
}

/// Whether [text] calls everyone in the chat with `@alle`.
bool mentionsEveryone(String text) => _allePattern.hasMatch(text);

final RegExp _allePattern = _mentionPattern('alle');

/// Whether [text] mentions any of the roles in [ownRoleIds].
bool mentionsAnyRole(
  String text,
  Iterable<GroupRole> roles,
  Set<String> ownRoleIds,
) =>
    ownRoleIds.isNotEmpty &&
    mentionedRoleIds(
      text,
      roles.where((role) => ownRoleIds.contains(role.id)),
    ).isNotEmpty;

const Map<String, String> _transliterations = {
  'æ': 'ae',
  'ø': 'o',
  'å': 'a',
  'ä': 'a',
  'ö': 'o',
  'ü': 'u',
  'é': 'e',
};

/// A lowercase slug for a new role's ID, unique among [existingIds].
String roleIdFromName(String name, Iterable<String> existingIds) {
  var slug = name.trim().toLowerCase();
  for (final entry in _transliterations.entries) {
    slug = slug.replaceAll(entry.key, entry.value);
  }
  slug = slug
      .replaceAll(RegExp('[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  final root = slug.isEmpty ? 'role' : slug;
  final taken = existingIds.toSet();
  var candidate = root;
  var suffix = 2;
  while (taken.contains(candidate)) {
    candidate = '$root-$suffix';
    suffix++;
  }
  return candidate;
}

/// Who may send each custom event type: moderators manage roles, everyone
/// can set nicknames, pictures, the background and chat colours.
const Map<String, int> groupEventPowerLevels = {
  GruppechatEventTypes.role: 50,
  GruppechatEventTypes.memberRoles: 50,
  GruppechatEventTypes.nickname: 0,
  GruppechatEventTypes.nicknameLock: 0,
  GruppechatEventTypes.avatar: 0,
  GruppechatEventTypes.background: 0,
  GruppechatEventTypes.chatColor: 0,
};

bool hasGroupPowerLevels(Map<String, Object?>? powerLevels) {
  final events = powerLevels?['events'];
  if (events is! Map) return false;
  return groupEventPowerLevels.keys.every(events.containsKey);
}

/// Adds the custom event types to power levels content. Values already set
/// in the room win, so admins can tighten or loosen them.
Map<String, Object?> withGroupPowerLevels(Map<String, Object?> powerLevels) {
  final events = powerLevels['events'];
  return {
    ...powerLevels,
    'events': <String, Object?>{
      ...groupEventPowerLevels,
      if (events is Map) ...events.cast<String, Object?>(),
    },
  };
}
