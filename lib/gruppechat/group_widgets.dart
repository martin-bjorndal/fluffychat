// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/file_selector.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_modal_action_popup.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_text_input_dialog.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:fluffychat/widgets/mxc_image.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'background_picker.dart';
import 'change_notices.dart';
import 'chat_colors.dart';
import 'group_state.dart';
import 'matrix_group.dart';
import 'picture_crop.dart';
import 'text_replacements_menu.dart';

/// Draws a shared group background behind the chat.
class GroupBackgroundLayer extends StatelessWidget {
  final GroupBackground background;

  const GroupBackgroundLayer({required this.background, super.key});

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final colors = background.colors.map(Color.new).toList();
    final url = background.url;
    final layer = switch (background.kind) {
      GroupBackgroundKind.solid => ColoredBox(
        color: colors.first,
        child: SizedBox(width: size.width, height: size.height),
      ),
      GroupBackgroundKind.gradient => DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: colors,
            transform: GradientRotation(background.rotation * math.pi / 180),
          ),
        ),
        child: SizedBox(width: size.width, height: size.height),
      ),
      // Drawn once and kept, so scrolling the chat doesn't paint it again
      GroupBackgroundKind.pattern => RepaintBoundary(
        child: CustomPaint(
          size: size,
          painter: GroupPatternPainter(
            pattern: background.pattern!,
            ground: colors[0],
            figure: colors[1],
          ),
        ),
      ),
      GroupBackgroundKind.image => MxcImage(
        cacheKey: url.toString(),
        uri: url,
        fit: BoxFit.cover,
        width: size.width,
        height: size.height,
        isThumbnail: false,
        placeholder: (_) => const SizedBox.shrink(),
      ),
      GroupBackgroundKind.none => const SizedBox.shrink(),
    };
    return Opacity(
      opacity: background.opacity,
      child: background.blur > 0
          ? ImageFiltered(
              imageFilter: ui.ImageFilter.blur(
                sigmaX: background.blur,
                sigmaY: background.blur,
              ),
              child: layer,
            )
          : layer,
    );
  }
}

/// Group settings shown on the details page of a space or one of its
/// channels: one-time setup, roles, backgrounds, text replacements and
/// inviting a role.
class GruppechatSettingsTiles extends StatelessWidget {
  final Room room;

  const GruppechatSettingsTiles({required this.room, super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final group = GruppechatGroup.of(room);
    if (group == null) return const SizedBox.shrink();
    final roles = group.state.roles;
    final background = group.state.background;
    final isChannel = group.space.id != room.id;
    final channelBackground = room.gruppechatChannelBackground;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (group.needsSetup && group.canSetUp)
          ListTile(
            leading: const Icon(Icons.settings_outlined),
            title: Text(l10n.gruppechatSetUpGroupFeatures),
            subtitle: Text(l10n.gruppechatSetUpGroupFeaturesDescription),
            onTap: () =>
                showFutureLoadingDialog(context: context, future: group.setUp),
          ),
        ListTile(
          leading: const Icon(Icons.people_outlined),
          title: Text(l10n.gruppechatRoles),
          subtitle: Text(
            roles.isEmpty
                ? l10n.gruppechatNoRolesYet
                : roles.map((role) => '@${role.id}').join(', '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: const Icon(Icons.chevron_right_outlined),
          onTap: () => showGroupRolesMenu(context: context, group: group),
        ),
        ListTile(
          leading: const Icon(Icons.brush_outlined),
          title: Text(l10n.gruppechatGroupBackground),
          subtitle: Text(_backgroundLabel(l10n, background)),
          trailing: const Icon(Icons.chevron_right_outlined),
          onTap: () => showGroupBackgroundMenu(
            context: context,
            group: group,
            chat: room,
          ),
        ),
        if (isChannel)
          ListTile(
            leading: const Icon(Icons.format_paint_outlined),
            title: Text(l10n.gruppechatChannelBackground),
            subtitle: Text(
              channelBackground == null
                  ? l10n.gruppechatSameAsGroup
                  : _backgroundLabel(l10n, channelBackground),
            ),
            trailing: const Icon(Icons.chevron_right_outlined),
            onTap: () => showGroupBackgroundMenu(
              context: context,
              group: group,
              channel: room,
            ),
          ),
        GruppechatTextReplacementsTile(group: group),
        if (isChannel && room.canInvite && roles.isNotEmpty)
          ListTile(
            leading: const Icon(Icons.group_add_outlined),
            title: Text(l10n.gruppechatInviteRole),
            subtitle: Text(l10n.gruppechatInviteRoleDescription),
            onTap: () => showInviteRoleMenu(
              context: context,
              group: group,
              channel: room,
            ),
          ),
      ],
    );
  }
}

String _backgroundLabel(L10n l10n, GroupBackground? background) =>
    switch (background?.kind) {
      null || GroupBackgroundKind.none => l10n.gruppechatNoBackground,
      GroupBackgroundKind.solid => l10n.gruppechatBackgroundSolid,
      GroupBackgroundKind.gradient => l10n.gruppechatBackgroundGradient,
      GroupBackgroundKind.pattern => l10n.gruppechatBackgroundPattern,
      GroupBackgroundKind.image => l10n.gruppechatBackgroundImage,
    };

/// The name shown for the preset called [name] in [groupBackgroundPresets].
String groupBackgroundPresetLabel(L10n l10n, String name) => switch (name) {
  'Midnight' => l10n.gruppechatPresetMidnight,
  'Forest' => l10n.gruppechatPresetForest,
  'Sand' => l10n.gruppechatPresetSand,
  'Sunset' => l10n.gruppechatPresetSunset,
  'Aurora' => l10n.gruppechatPresetAurora,
  'Fjord' => l10n.gruppechatPresetFjord,
  'Pink' => l10n.gruppechatPresetPink,
  'Lavender' => l10n.gruppechatPresetLavender,
  'Hearts' => l10n.gruppechatPatternHearts,
  'Flowers' => l10n.gruppechatPatternFlowers,
  'Dots' => l10n.gruppechatPatternDots,
  'StarryNight' => l10n.gruppechatPresetStarryNight,
  'Christmas' => l10n.gruppechatPresetChristmas,
  'ChristmasTrees' => l10n.gruppechatPatternTrees,
  _ => name,
};

enum _RoleAction { rename, delete }

const String _createRoleValue = ':create';

Future<void> showGroupRolesMenu({
  required BuildContext context,
  required GruppechatGroup group,
}) async {
  final l10n = L10n.of(context);
  final state = group.state;
  final roles = state.roles;
  final picked = await showModalActionPopup<String>(
    context: context,
    title: l10n.gruppechatRoles,
    message: roles.isEmpty
        ? l10n.gruppechatRolesIntro
        : l10n.gruppechatRolesHowToMention,
    cancelLabel: l10n.cancel,
    actions: [
      for (final role in roles)
        AdaptiveModalAction(
          label:
              '@${role.id} · ${role.name} '
              '(${state.membersWithRole(role.id).length})',
          value: role.id,
          icon: const Icon(Icons.people_outlined),
        ),
      if (group.canManageRoles)
        AdaptiveModalAction(
          label: l10n.gruppechatCreateRole,
          value: _createRoleValue,
          icon: const Icon(Icons.add_outlined),
        ),
    ],
  );
  if (picked == null || !context.mounted) return;

  if (picked == _createRoleValue) {
    final name = await showTextInputDialog(
      context: context,
      title: l10n.gruppechatNewRole,
      textCapitalization: TextCapitalization.sentences,
      hintText: l10n.gruppechatRoleNameHint,
      okLabel: l10n.create,
      cancelLabel: l10n.cancel,
      maxLength: 32,
    );
    if (name == null || name.trim().isEmpty || !context.mounted) return;
    await showFutureLoadingDialog(
      context: context,
      future: () => group.createRole(name),
    );
    return;
  }

  final role = state.roleById(picked);
  if (role == null || !group.canManageRoles) return;
  final action = await showModalActionPopup<_RoleAction>(
    context: context,
    title: '@${role.id} · ${role.name}',
    cancelLabel: l10n.cancel,
    actions: [
      AdaptiveModalAction(
        label: l10n.gruppechatRename,
        value: _RoleAction.rename,
        icon: const Icon(Icons.edit_outlined),
      ),
      AdaptiveModalAction(
        label: l10n.delete,
        value: _RoleAction.delete,
        icon: const Icon(Icons.delete_outlined),
        isDestructive: true,
      ),
    ],
  );
  if (action == null || !context.mounted) return;
  switch (action) {
    case _RoleAction.rename:
      final name = await showTextInputDialog(
        context: context,
        title: l10n.gruppechatRenameRole,
        textCapitalization: TextCapitalization.sentences,
        initialText: role.name,
        okLabel: l10n.save,
        cancelLabel: l10n.cancel,
        maxLength: 32,
      );
      if (name == null || name.trim().isEmpty || !context.mounted) return;
      await showFutureLoadingDialog(
        context: context,
        future: () => group.renameRole(role, name),
      );
    case _RoleAction.delete:
      final consent = await showOkCancelAlertDialog(
        context: context,
        title: l10n.gruppechatDeleteRole(role.id),
        message: l10n.gruppechatDeleteRoleWarning,
        okLabel: l10n.delete,
        cancelLabel: l10n.cancel,
        isDestructive: true,
      );
      if (consent != OkCancelResult.ok || !context.mounted) return;
      await showFutureLoadingDialog(
        context: context,
        future: () => group.deleteRole(role.id),
      );
  }
}

/// Invites everyone with a chosen role to [channel].
Future<void> showInviteRoleMenu({
  required BuildContext context,
  required GruppechatGroup group,
  required Room channel,
}) async {
  final l10n = L10n.of(context);
  final state = group.state;
  final roleId = await showModalActionPopup<String>(
    context: context,
    title: l10n.gruppechatInviteRole,
    message: l10n.gruppechatInviteRoleDescription,
    cancelLabel: l10n.cancel,
    actions: [
      for (final role in state.roles)
        AdaptiveModalAction(
          label:
              '@${role.id} · ${role.name} '
              '(${state.membersWithRole(role.id).length})',
          value: role.id,
          icon: const Icon(Icons.people_outlined),
        ),
    ],
  );
  if (roleId == null || !context.mounted) return;
  final result = await showFutureLoadingDialog(
    context: context,
    future: () => group.inviteRole(channel, roleId),
  );
  final invited = result.result;
  if (invited == null || !context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        invited.isEmpty
            ? l10n.gruppechatEveryoneWithRoleIsHere(roleId)
            : l10n.countInvited(invited.length),
      ),
    ),
  );
}

enum _BackgroundAction { colors, image, clear, none, toggleVisibility }

/// "Pictures and files" in a chat's menu: the gallery and file list of the
/// chat's search, as Messenger's media overview.
List<PopupMenuEntry<T>> gruppechatMediaMenuItems<T>(
  BuildContext context,
  Room room,
) => [
  PopupMenuItem<T>(
    onTap: () => context.go(gruppechatMediaLocation(room)),
    child: Row(
      children: [
        const Icon(Icons.photo_library_outlined),
        const SizedBox(width: 12),
        Text(L10n.of(context).gruppechatPicturesAndFiles),
      ],
    ),
  ),
];

/// Where the chat's pictures and files show.
String gruppechatMediaLocation(Room room) =>
    '/rooms/${room.id}/search?tab=gallery';

/// "Channel background", "Group background" or, in a direct chat, "Chat
/// background" in a chat's menu.
List<PopupMenuEntry<T>> gruppechatBackgroundMenuItems<T>(
  BuildContext context,
  Room room,
) {
  final group = room.gruppechatBackgroundGroup;
  if (group == null) return const [];
  final isChannel = group.space.id != room.id;
  final l10n = L10n.of(context);
  return [
    PopupMenuItem<T>(
      onTap: () => showGroupBackgroundMenu(
        context: context,
        group: group,
        channel: isChannel ? room : null,
        chat: room,
      ),
      child: Row(
        children: [
          const Icon(Icons.format_paint_outlined),
          const SizedBox(width: 12),
          Text(
            isChannel
                ? l10n.gruppechatChannelBackground
                : room.isDirectChat
                ? l10n.gruppechatChatBackground
                : l10n.gruppechatGroupBackground,
          ),
        ],
      ),
    ),
    PopupMenuItem<T>(
      onTap: () => showChatColorDialog(context, room),
      child: Row(
        children: [
          const Icon(Icons.palette_outlined),
          const SizedBox(width: 12),
          Text(l10n.gruppechatChatColor),
        ],
      ),
    ),
  ];
}

/// Picks the group's background, or with [channel] that channel's own
/// background, which overrides the group's there. A line in [channel], or
/// else in [chat], the chat it was opened from, says who changed it.
Future<void> showGroupBackgroundMenu({
  required BuildContext context,
  required GruppechatGroup group,
  Room? channel,
  Room? chat,
}) async {
  final l10n = L10n.of(context);
  final client = group.space.client;
  final showing = client.showGroupBackgrounds;
  final canSet = group.canSetBackground;
  // A direct chat keeps its own background, as a group does
  final isDirect = group.space.isDirectChat;
  final current = groupBackgroundOf(group, channel);
  Future<void> set(GroupBackground? background) =>
      changeGroupBackground(group, background, channel: channel, from: chat);

  final picked = await showModalActionPopup<_BackgroundAction>(
    context: context,
    title: channel != null
        ? l10n.gruppechatChannelBackground
        : isDirect
        ? l10n.gruppechatChatBackground
        : l10n.gruppechatGroupBackground,
    message: !canSet
        ? l10n.gruppechatNoBackgroundPermission
        : channel != null
        ? l10n.gruppechatChannelBackgroundForEveryone
        : isDirect
        ? l10n.gruppechatBackgroundForBoth
        : l10n.gruppechatBackgroundForEveryone,
    cancelLabel: l10n.cancel,
    actions: [
      if (canSet) ...[
        AdaptiveModalAction(
          label: l10n.gruppechatColorsAndPatterns,
          value: _BackgroundAction.colors,
          icon: const Icon(Icons.palette_outlined),
        ),
        AdaptiveModalAction(
          label: l10n.gruppechatImageFromDevice,
          value: _BackgroundAction.image,
          icon: const Icon(Icons.photo_outlined),
        ),
        if (channel != null && current?.kind != GroupBackgroundKind.none)
          AdaptiveModalAction(
            label: l10n.gruppechatNoBackgroundHere,
            value: _BackgroundAction.none,
            icon: const Icon(Icons.format_color_reset_outlined),
          ),
        if (current != null)
          AdaptiveModalAction(
            label: channel != null
                ? l10n.gruppechatUseGroupBackground
                : isDirect
                ? l10n.gruppechatRemoveBackground
                : l10n.gruppechatRemoveGroupBackground,
            value: _BackgroundAction.clear,
            icon: const Icon(Icons.delete_outlined),
            isDestructive: channel == null,
          ),
      ],
      AdaptiveModalAction(
        label: showing
            ? l10n.gruppechatHideGroupBackgrounds
            : l10n.gruppechatShowGroupBackgrounds,
        value: _BackgroundAction.toggleVisibility,
        icon: Icon(
          showing ? Icons.visibility_off_outlined : Icons.visibility_outlined,
        ),
      ),
    ],
  );
  if (picked == null || !context.mounted) return;

  switch (picked) {
    case _BackgroundAction.colors:
      final chosen = await showBackgroundColorsDialog(
        context: context,
        current: current,
      );
      if (chosen == null || !context.mounted) return;
      await showFutureLoadingDialog(
        context: context,
        future: () => set(chosen),
      );
    case _BackgroundAction.image:
      final files = await selectFiles(context, type: FileType.image);
      if (files.isEmpty) return;
      final picked = await files.first.readAsBytes();
      if (!context.mounted) return;
      final bytes = await showPictureCrop(
        context,
        bytes: picked,
        crop: PictureCrop.background,
      );
      if (bytes == null || !context.mounted) return;
      await showFutureLoadingDialog(
        context: context,
        future: () async {
          final url = await client.uploadContent(
            bytes,
            filename: croppedPictureName('background', bytes),
          );
          await set(
            GroupBackground(
              kind: GroupBackgroundKind.image,
              url: url,
              opacity: 0.6,
            ),
          );
        },
      );
    case _BackgroundAction.none:
      await showFutureLoadingDialog(
        context: context,
        future: () =>
            set(const GroupBackground(kind: GroupBackgroundKind.none)),
      );
    case _BackgroundAction.clear:
      final removed = await showFutureLoadingDialog(
        context: context,
        future: () => set(null),
      );
      if (removed.isError || !context.mounted) return;
      // Easy to tap by mistake, and an uploaded picture is hard to find
      // again, so it can be undone for a while
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.gruppechatBackgroundRemoved),
          action: SnackBarAction(
            label: l10n.undo,
            onPressed: () => set(current),
          ),
        ),
      );
    case _BackgroundAction.toggleVisibility:
      await showFutureLoadingDialog(
        context: context,
        future: () => client.setShowGroupBackgrounds(!showing),
      );
  }
}

/// Says so and returns true when [user] has locked their nickname and
/// picture against the current user.
Future<bool> _showIfLockedForMe(
  BuildContext context,
  GruppechatGroup group,
  User user,
) async {
  if (group.space.client.userID == user.id ||
      !group.state.isNicknameLocked(user.id)) {
    return false;
  }
  final l10n = L10n.of(context);
  await showOkAlertDialog(
    context: context,
    title: l10n.gruppechatNicknameLocked,
    message: l10n.gruppechatNicknameLockedDescription(user.calcDisplayname()),
  );
  return true;
}

/// Lets anyone in the group set or clear [user]'s group-wide nickname.
Future<void> showGroupNicknameDialog({
  required BuildContext context,
  required GruppechatGroup group,
  required User user,
}) async {
  final l10n = L10n.of(context);
  final state = group.state;
  if (await _showIfLockedForMe(context, group, user)) return;
  if (!context.mounted) return;
  final current = state.nicknameOf(user.id);
  final setBy = current?.setBy;
  final name = await showTextInputDialog(
    context: context,
    title: l10n.gruppechatNicknameFor(user.calcDisplayname()),
    textCapitalization: TextCapitalization.sentences,
    message: setBy == null
        ? l10n.gruppechatNicknameDescription
        : l10n.gruppechatNicknameSetBy(
            group.space
                .unsafeGetUserFromMemoryOrFallback(setBy)
                .calcDisplayname(),
          ),
    initialText: current?.name,
    okLabel: l10n.save,
    cancelLabel: l10n.cancel,
    maxLength: gruppechatMaxNicknameLength,
  );
  if (name == null || !context.mounted) return;
  await showFutureLoadingDialog(
    context: context,
    // A line in the chat whose member list it was set from, or for the
    // group's own, its first channel
    future: () => changeGroupNickname(group, user.id, name, from: user.room),
  );
}

enum _GroupPictureAction { camera, gallery, remove }

/// Lets anyone who may give [user] a picture in the group: one taken or
/// picked and cropped, which everyone in the group sees instead of their
/// own, without touching their profile. Or removes the one they have.
/// With [chat], one of the group's channels, the picture holds only there.
Future<void> showGroupAvatarDialog({
  required BuildContext context,
  required GruppechatGroup group,
  required User user,
  Room? chat,
}) async {
  if (await _showIfLockedForMe(context, group, user)) return;
  if (!context.mounted) return;
  final l10n = L10n.of(context);
  final hasPicture =
      (chat == null
          ? group.state.avatarOf(user.id)
          : group.state.chatAvatarOf(chat.id, user.id)) !=
      null;
  Future<void> change(Uri? url) => chat == null
      ? changeGroupAvatar(group, user.id, url, from: user.room)
      : changeChatAvatar(group, chat, user.id, url);
  final picked = await showModalActionPopup<_GroupPictureAction>(
    context: context,
    title: l10n.gruppechatPictureFor(user.calcDisplayname()),
    message: chat == null
        ? l10n.gruppechatPictureDescription(user.calcDisplayname())
        : l10n.gruppechatChannelPictureDescription(user.calcDisplayname()),
    cancelLabel: l10n.cancel,
    actions: [
      if (PlatformInfos.isMobile)
        AdaptiveModalAction(
          value: _GroupPictureAction.camera,
          label: l10n.openCamera,
          icon: const Icon(Icons.camera_alt_outlined),
        ),
      AdaptiveModalAction(
        value: _GroupPictureAction.gallery,
        label: l10n.openGallery,
        icon: const Icon(Icons.photo_outlined),
      ),
      if (hasPicture)
        AdaptiveModalAction(
          value: _GroupPictureAction.remove,
          label: l10n.gruppechatRemovePicture,
          isDestructive: true,
          icon: const Icon(Icons.delete_outlined),
        ),
    ],
  );
  if (picked == null || !context.mounted) return;
  if (picked == _GroupPictureAction.remove) {
    await showFutureLoadingDialog(context: context, future: () => change(null));
    return;
  }
  final Uint8List bytes;
  if (picked == _GroupPictureAction.camera) {
    final result = await ImagePicker().pickImage(source: ImageSource.camera);
    if (result == null) return;
    bytes = await result.readAsBytes();
  } else {
    final files = await selectFiles(context, type: FileType.image);
    if (files.isEmpty) return;
    bytes = await files.first.readAsBytes();
  }
  if (!context.mounted) return;
  final cropped = await cropAvatar(context, bytes);
  if (cropped == null || !context.mounted) return;
  await showFutureLoadingDialog(
    context: context,
    future: () async {
      final url = await group.space.client.uploadContent(
        cropped.bytes,
        filename: cropped.name,
      );
      await change(url);
    },
  );
}

/// Toggles whether other people may rename the current user, or give them
/// a picture.
Future<void> toggleOwnNicknameLock({
  required BuildContext context,
  required GruppechatGroup group,
}) async {
  final userId = group.space.client.userID;
  if (userId == null) return;
  final locked = group.state.isNicknameLocked(userId);
  await showFutureLoadingDialog(
    context: context,
    future: () => group.setOwnNicknameLocked(!locked),
  );
}

/// Lets someone pick which of the group's roles [userId] has, several at
/// once, and saves them together.
Future<void> showMemberRolesMenu({
  required BuildContext context,
  required GruppechatGroup group,
  required String userId,
}) async {
  final l10n = L10n.of(context);
  final state = group.state;
  final roles = state.roles;
  if (roles.isEmpty) {
    await showOkAlertDialog(
      context: context,
      title: l10n.gruppechatNoRolesYet,
      message: l10n.gruppechatCreateRolesFirst,
    );
    return;
  }
  final assigned = state.roleIdsOf(userId);
  final updated = await showMemberRolesDialog(
    context: context,
    roles: [for (final role in roles) (id: role.id, name: role.name)],
    assigned: assigned,
  );
  if (updated == null || !context.mounted) return;
  if (updated.length == assigned.length && updated.containsAll(assigned)) {
    return;
  }
  await showFutureLoadingDialog(
    context: context,
    future: () => group.setMemberRoles(userId, updated),
  );
}

/// A dialog with a checkbox per role, starting from [assigned]. Returns the
/// chosen roles on "Save", or null when cancelled.
Future<Set<String>?> showMemberRolesDialog({
  required BuildContext context,
  required List<({String id, String name})> roles,
  required Iterable<String> assigned,
}) {
  final chosen = {...assigned};
  return showDialog<Set<String>>(
    context: context,
    builder: (context) {
      final l10n = L10n.of(context);
      return StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(l10n.gruppechatRoles),
          contentPadding: const EdgeInsets.symmetric(vertical: 16),
          content: SizedBox(
            width: 360,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final role in roles)
                    CheckboxListTile(
                      value: chosen.contains(role.id),
                      title: Text('@${role.id}'),
                      subtitle: Text(role.name),
                      onChanged: (value) => setState(() {
                        if (value ?? false) {
                          chosen.add(role.id);
                        } else {
                          chosen.remove(role.id);
                        }
                      }),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l10n.cancel),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop({...chosen}),
              child: Text(l10n.save),
            ),
          ],
        ),
      );
    },
  );
}
