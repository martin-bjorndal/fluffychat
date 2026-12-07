// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:ui' as ui;

import 'package:desktop_drop/desktop_drop.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/gruppechat/bubbles.dart';
import 'package:fluffychat/gruppechat/chat_colors.dart';
import 'package:fluffychat/gruppechat/effects.dart';
import 'package:fluffychat/gruppechat/group_widgets.dart';
import 'package:fluffychat/gruppechat/matrix_group.dart';
import 'package:fluffychat/gruppechat/pinned_messages.dart';
import 'package:fluffychat/gruppechat/poll_banner.dart';
import 'package:fluffychat/gruppechat/read_positions_widgets.dart';
import 'package:fluffychat/gruppechat/swipe_back.dart';
import 'package:fluffychat/gruppechat/thread_list.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/chat.dart';
import 'package:fluffychat/pages/chat/chat_app_bar_list_tile.dart';
import 'package:fluffychat/pages/chat/chat_app_bar_title.dart';
import 'package:fluffychat/pages/chat/chat_event_list.dart';
import 'package:fluffychat/pages/chat/pinned_events.dart';
import 'package:fluffychat/pages/chat/reply_display.dart';
import 'package:fluffychat/utils/account_config.dart';
import 'package:fluffychat/utils/localized_exception_extension.dart';
import 'package:fluffychat/utils/matrix_live_kit_calls/matrix_live_kit_call.dart';
import 'package:fluffychat/widgets/chat_settings_popup_menu.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:fluffychat/widgets/mxc_image.dart';
import 'package:fluffychat/widgets/pulsating_widget.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../utils/stream_extension.dart';
import 'chat_emoji_picker.dart';
import 'chat_input_row.dart';

enum _EventContextAction { info, report }

class ChatView extends StatelessWidget {
  final ChatController controller;

  const ChatView(this.controller, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasActiveGroupCall = controller.room.hasActiveMatrixRtcCall;
    if (controller.room.membership == Membership.invite) {
      showFutureLoadingDialog(
        context: context,
        future: () => controller.room.join(),
        exceptionContext: ExceptionContext.joinRoom,
      );
    }
    final bottomSheetPadding = FluffyThemes.isColumnMode(context) ? 16.0 : 8.0;
    final scrollUpBannerEventId = controller.scrollUpBannerEventId;

    final accountConfig = Matrix.of(context).client.applicationAccountConfig;
    final groupBackground = controller.room.gruppechatBackground(
      enabled: Matrix.of(context).client.showGroupBackgrounds,
    );
    // The room holding the background: the group's space, which also holds
    // the nicknames, or a direct chat itself
    final groupSpaceId = controller.room.gruppechatBackgroundGroup?.space.id;
    // The chat's own colour for its bars (lib/gruppechat/chat_colors.dart)
    final chatColors = theme.extension<GruppechatChatColors>();

    final chat = PopScope(
      // In a bubble, back at the chat collapses the bubble
      canPop:
          !GruppechatBubbles.active &&
          controller.selectedEvents.isEmpty &&
          !controller.showEmojiPicker &&
          controller.activeThreadId == null,
      onPopInvokedWithResult: (pop, _) async {
        if (pop) return;
        if (controller.selectedEvents.isNotEmpty) {
          controller.clearSelectedEvents();
        } else if (controller.showEmojiPicker) {
          controller.emojiPickerAction();
        } else if (controller.activeThreadId != null) {
          controller.closeThread();
        } else if (GruppechatBubbles.active) {
          GruppechatBubbles.collapse();
        }
      },
      child: StreamBuilder(
        stream: controller.room.client.onRoomState.stream
            .where(
              (update) =>
                  update.roomId == controller.room.id ||
                  update.roomId == groupSpaceId,
            )
            .rateLimit(const Duration(seconds: 1)),
        builder: (context, snapshot) => FutureBuilder(
          future: controller.loadTimelineFuture,
          builder: (BuildContext context, snapshot) {
            var appbarBottomHeight = 0.0;
            final activeThreadId = controller.activeThreadId;
            if (activeThreadId != null) {
              appbarBottomHeight += ChatAppBarListTile.fixedHeight;
            }
            if (controller.room.pinnedEventIds.isNotEmpty &&
                activeThreadId == null) {
              appbarBottomHeight += ChatAppBarListTile.fixedHeight;
            }
            if (scrollUpBannerEventId != null && activeThreadId == null) {
              appbarBottomHeight += ChatAppBarListTile.fixedHeight;
            }
            // A poll not yet answered (lib/gruppechat/poll_banner.dart)
            final unansweredPoll = pollBannerFor(controller);
            if (unansweredPoll != null) {
              appbarBottomHeight += ChatAppBarListTile.fixedHeight;
            }
            // Selecting messages and threads keep their own bar colours
            final appBarColors =
                controller.selectedEvents.isEmpty && activeThreadId == null
                ? chatColors
                : null;
            return Scaffold(
              key: Key('chat_page'),
              extendBodyBehindAppBar: true,
              appBar: AppBar(
                shape: FluffyThemes.isColumnMode(context)
                    ? Border(
                        bottom: BorderSide(color: theme.dividerColor, width: 1),
                      )
                    : null,
                actionsIconTheme: IconThemeData(
                  color: controller.selectedEvents.isEmpty
                      ? appBarColors?.onBar
                      : theme.colorScheme.onTertiaryContainer,
                ),
                foregroundColor: appBarColors?.onBar,
                backgroundColor: controller.selectedEvents.isEmpty
                    ? controller.activeThreadId != null
                          ? theme.colorScheme.secondaryContainer
                          // Gruppechat: opaque, so messages don't show through
                          : appBarColors?.bar ?? theme.colorScheme.surface
                    : theme.colorScheme.tertiaryContainer,
                automaticallyImplyLeading: false,
                leading: controller.selectMode
                    ? IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: controller.clearSelectedEvents,
                        tooltip: L10n.of(context).close,
                        color: theme.colorScheme.onTertiaryContainer,
                      )
                    : activeThreadId != null
                    ? IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: controller.closeThread,
                        tooltip: L10n.of(context).backToMainChat,
                        color: theme.colorScheme.onSecondaryContainer,
                      )
                    : FluffyThemes.isColumnMode(context) ||
                          GruppechatBubbles.active
                    ? null
                    : const Center(child: BackButton()),
                titleSpacing: FluffyThemes.isColumnMode(context)
                    ? 24
                    : GruppechatBubbles.active
                    ? 16
                    : 0,
                title: ChatAppBarTitle(controller),
                actions: [
                  if (controller.selectMode) ...[
                    if (controller.canEditSelectedEvents)
                      IconButton(
                        icon: const Icon(Icons.edit_outlined),
                        tooltip: L10n.of(context).edit,
                        onPressed: controller.editSelectedEventAction,
                      ),
                    if (controller.selectedEvents.length == 1 &&
                        controller.activeThreadId == null &&
                        controller.room.canSendDefaultMessages)
                      IconButton(
                        icon: const Icon(Icons.message_outlined),
                        tooltip: L10n.of(context).replyInThread,
                        onPressed: () => controller.enterThread(
                          controller.selectedEvents.single.eventId,
                        ),
                      ),
                    IconButton(
                      icon: const Icon(Icons.copy_outlined),
                      tooltip: L10n.of(context).copyToClipboard,
                      onPressed: controller.copyEventsAction,
                    ),
                    if (controller.canRedactSelectedEvents)
                      IconButton(
                        icon: const Icon(Icons.delete_outlined),
                        tooltip: L10n.of(context).redactMessage,
                        onPressed: controller.redactEventsAction,
                      ),
                    if (controller.selectedEvents.length == 1)
                      PopupMenuButton<_EventContextAction>(
                        useRootNavigator: true,
                        onSelected: (action) {
                          switch (action) {
                            case _EventContextAction.info:
                              controller.showEventInfo();
                              controller.clearSelectedEvents();
                              break;
                            case _EventContextAction.report:
                              controller.reportEventAction();
                              break;
                          }
                        },
                        itemBuilder: (context) => [
                          if (controller.canPinSelectedEvents)
                            PopupMenuItem(
                              onTap: controller.pinEvent,
                              value: null,
                              // Gruppechat: "Unpin from room" when pinned
                              child: PinMenuLabel(
                                room: controller.room,
                                eventId:
                                    controller.selectedEvents.single.eventId,
                              ),
                            ),
                          if (controller.canSaveSelectedEvent)
                            PopupMenuItem(
                              onTap: () =>
                                  controller.saveSelectedEvent(context),
                              value: null,
                              child: Row(
                                mainAxisSize: .min,
                                children: [
                                  const Icon(Icons.download_outlined),
                                  const SizedBox(width: 12),
                                  Text(L10n.of(context).downloadFile),
                                ],
                              ),
                            ),
                          // Gruppechat: who has read it, by name
                          if (controller.selectedEvents.single.status.isSent)
                            PopupMenuItem(
                              onTap: () {
                                showGruppechatReaders(
                                  context: context,
                                  controller: controller,
                                  event: controller.selectedEvents.single,
                                );
                                controller.clearSelectedEvents();
                              },
                              value: null,
                              child: Row(
                                mainAxisSize: .min,
                                children: [
                                  const Icon(Icons.done_all_outlined),
                                  const SizedBox(width: 12),
                                  Text(L10n.of(context).gruppechatReadBy),
                                ],
                              ),
                            ),
                          PopupMenuItem(
                            value: _EventContextAction.info,
                            child: Row(
                              mainAxisSize: .min,
                              children: [
                                const Icon(Icons.info_outlined),
                                const SizedBox(width: 12),
                                Text(L10n.of(context).messageInfo),
                              ],
                            ),
                          ),
                          if (controller.selectedEvents.single.status.isSent)
                            PopupMenuItem(
                              value: _EventContextAction.report,
                              child: Row(
                                mainAxisSize: .min,
                                children: [
                                  const Icon(
                                    Icons.shield_outlined,
                                    color: Colors.red,
                                  ),
                                  const SizedBox(width: 12),
                                  Text(L10n.of(context).reportMessage),
                                ],
                              ),
                            ),
                        ],
                      ),
                  ] else if (!controller.room.isArchived) ...[
                    if (hasActiveGroupCall)
                      PulsatingWidget(
                        color: theme.colorScheme.error,
                        child: Padding(
                          padding: const EdgeInsets.all(4.0),
                          child: TextButton.icon(
                            icon: Icon(switch (controller
                                .room
                                .activeMatrixRtcCallIntent) {
                              .voice => Icons.video_call_outlined,
                              _ => Icons.mic_outlined,
                            }),
                            label: Text(
                              controller.room
                                  .getActiveMatrixRtcMembers()
                                  .length
                                  .toString(),
                            ),
                            onPressed:
                                controller.room.hasPermissionForMatrixRtcCall
                                ? controller.startOrJoinVideoCall
                                : null,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: theme.colorScheme.error,
                              foregroundColor: theme.colorScheme.onError,
                            ),
                          ),
                        ),
                      )
                    else if (controller.room.hasPermissionForMatrixRtcCall &&
                        controller.supportLiveKitCalls)
                      IconButton(
                        icon: Icon(Icons.call_outlined),
                        tooltip: L10n.of(context).startCall,
                        onPressed: controller.startOrJoinVideoCall,
                      ),
                    // Gruppechat: list of all threads in the chat
                    if (activeThreadId == null)
                      IconButton(
                        icon: const Icon(Icons.forum_outlined),
                        tooltip: L10n.of(context).gruppechatThreads,
                        onPressed: () => showGruppechatThreadList(
                          context: context,
                          controller: controller,
                        ),
                      ),
                    ChatSettingsPopupMenu(controller.room, true),
                  ],
                ],
                bottom: PreferredSize(
                  preferredSize: Size.fromHeight(appbarBottomHeight),
                  child: Column(
                    mainAxisSize: .min,
                    children: [
                      PinnedEvents(controller),
                      if (unansweredPoll != null)
                        UnansweredPollBanner(controller, unansweredPoll),
                      if (activeThreadId != null)
                        SizedBox(
                          height: ChatAppBarListTile.fixedHeight,
                          child: Center(
                            child: TextButton.icon(
                              onPressed: () =>
                                  controller.scrollToEventId(activeThreadId),
                              icon: const Icon(Icons.message),
                              label: Text(L10n.of(context).replyInThread),
                              style: TextButton.styleFrom(
                                foregroundColor:
                                    theme.colorScheme.onSecondaryContainer,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (scrollUpBannerEventId != null &&
                          activeThreadId == null)
                        // Gruppechat: screen readers hear the count change
                        Semantics(
                          liveRegion: true,
                          container: true,
                          child: ChatAppBarListTile(
                            leading: IconButton(
                              color: theme.colorScheme.onSurfaceVariant,
                              icon: const Icon(Icons.close),
                              tooltip: L10n.of(context).close,
                              onPressed: () {
                                controller.discardScrollUpBannerEventId();
                                controller.setReadMarker();
                              },
                            ),
                            title: controller.newMessageCount > 0
                                ? L10n.of(context).gruppechatNewMessageCount(
                                    controller.newMessageCount,
                                  )
                                : L10n.of(context).jumpToLastReadMessage,
                            trailing: TextButton(
                              onPressed: () {
                                controller.scrollToEventId(
                                  scrollUpBannerEventId,
                                );
                                controller.discardScrollUpBannerEventId();
                              },
                              child: Text(L10n.of(context).jump),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              floatingActionButton:
                  controller.showScrollDownButton &&
                      controller.selectedEvents.isEmpty
                  ? Padding(
                      padding: EdgeInsets.only(
                        bottom: theme.appBarTheme.toolbarHeight ?? 56,
                      ),
                      child: FloatingActionButton(
                        tooltip: L10n.of(context).gruppechatScrollDown,
                        onPressed: controller.scrollDown,
                        heroTag: null,
                        mini: true,
                        backgroundColor: theme.colorScheme.surface,
                        foregroundColor: theme.colorScheme.onSurface,
                        // Gruppechat: counts the messages waiting below
                        child: Badge.count(
                          count: controller.heldBackMessageCount,
                          isLabelVisible: controller.heldBackMessageCount > 0,
                          child: const Icon(Icons.arrow_downward_outlined),
                        ),
                      ),
                    )
                  : null,
              body: NotificationListener<SizeChangedLayoutNotification>(
                onNotification: (SizeChangedLayoutNotification notification) {
                  WidgetsBinding.instance.addPostFrameCallback(
                    (_) => controller.updateInputBarHeight(),
                  );
                  return true;
                },
                child: DropTarget(
                  onDragDone: controller.onDragDone,
                  onDragEntered: controller.onDragEntered,
                  onDragExited: controller.onDragExited,
                  child: SafeArea(
                    top: false,
                    child: Stack(
                      children: <Widget>[
                        if (groupBackground != null)
                          GroupBackgroundLayer(background: groupBackground)
                        else if (accountConfig.wallpaperUrl != null)
                          Opacity(
                            opacity: accountConfig.wallpaperOpacity ?? 0.5,
                            child: ImageFiltered(
                              imageFilter: ui.ImageFilter.blur(
                                sigmaX: accountConfig.wallpaperBlur ?? 0.0,
                                sigmaY: accountConfig.wallpaperBlur ?? 0.0,
                              ),
                              child: MxcImage(
                                cacheKey: accountConfig.wallpaperUrl.toString(),
                                uri: accountConfig.wallpaperUrl,
                                fit: BoxFit.cover,
                                height: MediaQuery.sizeOf(context).height,
                                width: MediaQuery.sizeOf(context).width,
                                isThumbnail: false,
                                placeholder: (_) => Container(),
                              ),
                            ),
                          ),
                        GestureDetector(
                          onTap: controller.clearSingleSelectedEvent,
                          // Gruppechat: how far down everyone has read
                          child: GruppechatReadPositions(
                            controller: controller,
                            child: ChatEventList(controller: controller),
                          ),
                        ),
                        // Gruppechat: a message's effect plays over the chat
                        if (controller.playingEffect case final effect?)
                          Positioned.fill(
                            child: GruppechatEffectOverlay(
                              key: ValueKey(effect),
                              play: effect.$2,
                              onDone: controller.effectDone,
                            ),
                          ),
                        Positioned(
                          bottom: 0,
                          left: 0,
                          right: 0,
                          child: SizeChangedLayoutNotifier(
                            child: Container(
                              key: controller.inputBarKey,
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    theme.colorScheme.surface.withAlpha(0),
                                    theme.colorScheme.surface,
                                    theme.colorScheme.surface,
                                  ],
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                ),
                              ),
                              alignment: Alignment.center,
                              child: Container(
                                margin: EdgeInsets.all(bottomSheetPadding),
                                constraints: const BoxConstraints(
                                  maxWidth: FluffyThemes.maxTimelineWidth,
                                ),
                                child: controller.room.isExtinct
                                    ? ElevatedButton.icon(
                                        icon: const Icon(Icons.chevron_right),
                                        label: Text(
                                          L10n.of(context).enterNewChat,
                                        ),
                                        onPressed: controller.goToNewRoomAction,
                                      )
                                    : controller.room.canSendDefaultMessages &&
                                          controller.room.membership ==
                                              Membership.join
                                    ? Material(
                                        clipBehavior: Clip.hardEdge,
                                        color:
                                            controller.selectedEvents.isNotEmpty
                                            ? theme
                                                  .colorScheme
                                                  .tertiaryContainer
                                            : chatColors?.bar ??
                                                  theme
                                                      .colorScheme
                                                      .surfaceContainer,
                                        borderRadius: BorderRadius.circular(32),
                                        child:
                                            controller.room.isAbandonedDMRoom ==
                                                true
                                            ? Row(
                                                mainAxisAlignment: .spaceEvenly,
                                                children: [
                                                  TextButton.icon(
                                                    style: TextButton.styleFrom(
                                                      padding:
                                                          const EdgeInsets.all(
                                                            16,
                                                          ),
                                                      foregroundColor: theme
                                                          .colorScheme
                                                          .error,
                                                    ),
                                                    icon: const Icon(
                                                      Icons.archive_outlined,
                                                    ),
                                                    onPressed:
                                                        controller.leaveChat,
                                                    label: Text(
                                                      L10n.of(context).leave,
                                                    ),
                                                  ),
                                                  TextButton.icon(
                                                    style: TextButton.styleFrom(
                                                      padding:
                                                          const EdgeInsets.all(
                                                            16,
                                                          ),
                                                    ),
                                                    icon: const Icon(
                                                      Icons.forum_outlined,
                                                    ),
                                                    onPressed:
                                                        controller.recreateChat,
                                                    label: Text(
                                                      L10n.of(
                                                        context,
                                                      ).reopenChat,
                                                    ),
                                                  ),
                                                ],
                                              )
                                            : Column(
                                                mainAxisSize: .min,
                                                children: [
                                                  ReplyDisplay(controller),
                                                  // Typing is not a swipe back
                                                  GruppechatSwipeBack.exempt(
                                                    child: ChatInputRow(
                                                      controller,
                                                    ),
                                                  ),
                                                  ChatEmojiPicker(controller),
                                                ],
                                              ),
                                      )
                                    : SizedBox.shrink(),
                              ),
                            ),
                          ),
                        ),
                        if (controller.dragging)
                          Container(
                            color: theme.scaffoldBackgroundColor.withAlpha(230),
                            alignment: Alignment.center,
                            child: const Icon(Icons.upload_outlined, size: 100),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
    // Swiping right goes back to the chat list (lib/gruppechat/swipe_back.dart)
    return GruppechatSwipeBack(
      enabled: !FluffyThemes.isColumnMode(context) && !GruppechatBubbles.active,
      onBack: () => Navigator.of(context).maybePop(),
      child: chat,
    );
  }
}
