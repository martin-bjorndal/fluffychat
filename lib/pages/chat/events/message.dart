// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:ui' as ui;

import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/gruppechat/accessibility.dart';
import 'package:fluffychat/gruppechat/chat_colors.dart';
import 'package:fluffychat/gruppechat/edit_history.dart';
import 'package:fluffychat/gruppechat/emoji.dart';
import 'package:fluffychat/gruppechat/hover_reply.dart';
import 'package:fluffychat/gruppechat/matrix_group.dart';
import 'package:fluffychat/gruppechat/message_actions.dart';
import 'package:fluffychat/gruppechat/message_lifetime.dart';
import 'package:fluffychat/gruppechat/swipe_back.dart';
import 'package:fluffychat/gruppechat/user_titles.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/adaptive_bottom_sheet.dart';
import 'package:fluffychat/utils/date_time_extension.dart';
import 'package:fluffychat/utils/file_description.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/utils/string_color.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:fluffychat/widgets/member_actions_popup_menu_button.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:swipe_to_action/swipe_to_action.dart';

import '../../../config/app_config.dart';
import '../sticker_picker_dialog.dart';
import 'message_content.dart';
import 'message_reactions.dart';
import 'reply_content.dart';
import 'state_message.dart';

class Message extends StatelessWidget {
  final Event event;
  final Event? nextEvent;
  final Event? previousEvent;
  final bool displayReadMarker;
  final void Function(Event) onSelect;
  final void Function(Event) onInfoTab;
  final void Function(String) scrollToEventId;
  final void Function() onSwipe;
  final void Function() onMention;
  final void Function() onEdit;
  final void Function(String eventId)? enterThread;
  final bool longPressSelect;
  final bool selected;
  final bool singleSelected;
  final Timeline timeline;
  final bool highlightMarker;
  final bool animateIn;
  final bool wallpaperMode;
  final ScrollController scrollController;
  final List<Color> colors;
  final void Function()? onExpand;
  final bool isCollapsed;
  final Set<String> bigEmojis;

  const Message(
    this.event, {
    this.nextEvent,
    this.previousEvent,
    this.displayReadMarker = false,
    this.longPressSelect = false,
    required this.bigEmojis,
    required this.onSelect,
    required this.onInfoTab,
    required this.scrollToEventId,
    required this.onSwipe,
    this.selected = false,
    required this.onEdit,
    required this.singleSelected,
    required this.timeline,
    this.highlightMarker = false,
    this.animateIn = false,
    this.wallpaperMode = false,
    required this.onMention,
    required this.scrollController,
    required this.colors,
    this.onExpand,
    required this.enterThread,
    this.isCollapsed = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    if (!{
      EventTypes.Message,
      EventTypes.Sticker,
      EventTypes.CallInvite,
      PollEventContent.startType,
    }.contains(event.type)) {
      if (event.type.startsWith('m.call.')) {
        return const SizedBox.shrink();
      }
      return StateMessage(event, onExpand: onExpand, isCollapsed: isCollapsed);
    }

    if (event.type == EventTypes.Message &&
        event.messageType == EventTypes.KeyVerificationRequest) {
      return StateMessage(event);
    }

    final client = Matrix.of(context).client;
    final ownMessage = event.senderId == client.userID;
    final alignment = ownMessage ? Alignment.topRight : Alignment.topLeft;

    // Gruppechat: other people's bubbles take a tint of the chat's colour
    var color = gruppechatOthersBubbleColor(theme);
    final displayTime =
        event.type == EventTypes.RoomCreate ||
        previousEvent == null ||
        !event.originServerTs.sameEnvironment(previousEvent!.originServerTs);

    final nextEventSameSender =
        nextEvent != null &&
        {EventTypes.Message, EventTypes.Sticker}.contains(nextEvent!.type) &&
        nextEvent!.senderId == event.senderId &&
        nextEvent!.originServerTs.sameEnvironment(event.originServerTs);

    final previousEventSameSender =
        previousEvent != null &&
        {
          EventTypes.Message,
          EventTypes.Sticker,
        }.contains(previousEvent!.type) &&
        previousEvent!.senderId == event.senderId &&
        previousEvent!.originServerTs.sameEnvironment(event.originServerTs);

    // Gruppechat: a message that couldn't be sent uses the theme's error
    // colours, which keep 4.5:1 (lib/gruppechat/accessibility.dart)
    final failed = ownMessage && event.getDisplayEvent(timeline).status.isError;
    final textColor = failed
        ? theme.colorScheme.onErrorContainer
        : ownMessage
        ? theme.onBubbleColor
        : theme.colorScheme.onSurface;

    final linkColor = failed
        ? theme.colorScheme.onErrorContainer
        : ownMessage
        ? theme.brightness == Brightness.light
              ? theme.colorScheme.primaryFixed
              : theme.colorScheme.onTertiaryContainer
        : theme.colorScheme.primary;

    final rowMainAxisAlignment = ownMessage
        ? MainAxisAlignment.end
        : MainAxisAlignment.start;

    final displayEvent = event.getDisplayEvent(timeline);
    const hardCorner = Radius.circular(3);
    const roundedCorner = Radius.circular(AppConfig.borderRadius);
    final borderRadius = BorderRadius.only(
      topLeft: !ownMessage ? hardCorner : roundedCorner,
      topRight: ownMessage && nextEventSameSender ? hardCorner : roundedCorner,
      bottomLeft: !ownMessage && previousEventSameSender
          ? hardCorner
          : roundedCorner,
      bottomRight: ownMessage ? hardCorner : roundedCorner,
    );
    const avatarSize = Avatar.defaultSize;
    final noBubble =
        ({
              MessageTypes.Video,
              MessageTypes.Image,
              MessageTypes.Sticker,
            }.contains(event.messageType) &&
            event.fileDescription == null &&
            !event.redacted) ||
        // Gruppechat: a few emojis show big without a bubble, as in Messenger
        (displayEvent.bigEmojiCount != null &&
            event.inReplyToEventId(includingFallback: false) == null);

    if (ownMessage) {
      color = failed ? theme.colorScheme.errorContainer : theme.bubbleColor;
    }

    final sentReactions = <String>{};
    if (singleSelected) {
      sentReactions.addAll(
        event
            .aggregatedEvents(timeline, RelationshipTypes.reaction)
            .where(
              (event) =>
                  event.senderId == event.room.client.userID &&
                  event.type == 'm.reaction',
            )
            .map(
              (event) => event.content
                  .tryGetMap<String, Object?>('m.relates_to')
                  ?.tryGet<String>('key'),
            )
            .whereType<String>(),
      );
    }

    final hasReactions = event.hasAggregatedEvents(
      timeline,
      RelationshipTypes.reaction,
    );

    final threadChildren = event.aggregatedEvents(
      timeline,
      RelationshipTypes.thread,
    );
    // Gruppechat: only the sender's own edits count
    // (lib/gruppechat/edit_history.dart)
    final isEdited = gruppechatWasEdited(event, timeline);

    final showReactionPicker =
        singleSelected && event.room.canSendDefaultMessages;

    final enterThread = this.enterThread;
    final sender = event.senderFromMemoryOrFallback;

    final wallpaperTextShadow = !wallpaperMode
        ? null
        : [
            Shadow(
              offset: Offset(0.0, 0.0),
              blurRadius: 2,
              color: theme.colorScheme.surface,
            ),
          ];
    final eventStateTextColor = theme.colorScheme.onSurface;

    // Gruppechat: one node per message for screen readers, with who sent it,
    // when and, for plain text, what it says (lib/gruppechat/accessibility.dart)
    final l10n = L10n.of(context);
    final textInLabel = gruppechatTextInLabel(displayEvent);
    final semanticsLabel = gruppechatMessageSemanticsLabel(
      sender: ownMessage
          ? l10n.gruppechatYouSender
          : sender.groupDisplayname(i18n: MatrixLocals(l10n)),
      time: event.originServerTs.localizedTimeOfDay(context),
      body: textInLabel
          ? displayEvent.calcLocalizedBodyFallback(
              MatrixLocals(l10n),
              hideReply: true,
              plaintextBody: true,
            )
          : null,
    );
    final expiresAt = event.status.isSent ? gruppechatExpiresAt(event) : null;
    final showTime =
        event.status.isSent &&
        (displayTime || !previousEventSameSender || selected);
    final hasStatusLine =
        showTime ||
        expiresAt != null ||
        isEdited ||
        event.status == EventStatus.error ||
        event.status == EventStatus.sending;

    final message = Center(
      child: Swipeable(
        key: ValueKey(event.transactionId ?? event.eventId),
        background: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 12.0),
          child: Center(child: Icon(Icons.check_outlined)),
        ),
        direction: event.replySwipeDirection(
          rightToLeftSetting: AppSettings.swipeRightToLeftToReply.value,
        ),
        onSwipe: (_) => onSwipe(),
        child: Container(
          constraints: const BoxConstraints(
            maxWidth: FluffyThemes.maxTimelineWidth,
          ),
          padding: EdgeInsets.only(
            left: 8.0,
            right: 8.0,
            top: nextEventSameSender ? 1.0 : 8.0,
            bottom: previousEventSameSender || previousEvent == null
                ? 1.0
                : 8.0,
          ),
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: ownMessage ? .end : .start,
            children: <Widget>[
              Semantics(
                container: true,
                label: semanticsLabel,
                onTap: longPressSelect ? null : () => onSelect(event),
                onTapHint: longPressSelect ? null : l10n.select,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      top: 0,
                      bottom: 0,
                      left: 0,
                      right: 0,
                      // Gruppechat: the message's semantics node around this
                      // carries the tap, with a name
                      child: ExcludeSemantics(
                        child: InkWell(
                          hoverColor: longPressSelect
                              ? Colors.transparent
                              : null,
                          enableFeedback: !selected,
                          onTap: longPressSelect ? null : () => onSelect(event),
                          borderRadius: BorderRadius.circular(
                            AppConfig.borderRadius / 2,
                          ),
                          child: Material(
                            borderRadius: BorderRadius.circular(
                              AppConfig.borderRadius / 2,
                            ),
                            color: selected || highlightMarker
                                ? theme.colorScheme.secondaryContainer
                                      .withAlpha(128)
                                : Colors.transparent,
                          ),
                        ),
                      ),
                    ),
                    Row(
                      // Gruppechat: the avatar sits at the bottom of the
                      // newest message in a run, as in Messenger
                      crossAxisAlignment: .end,
                      mainAxisAlignment: rowMainAxisAlignment,
                      children: [
                        if (longPressSelect && !event.redacted)
                          SizedBox(
                            height: avatarSize,
                            width: avatarSize,
                            child: IconButton(
                              padding: EdgeInsets.zero,
                              tooltip: L10n.of(context).select,
                              icon: Icon(
                                selected
                                    ? Icons.check_circle
                                    : Icons.circle_outlined,
                              ),
                              onPressed: () => onSelect(event),
                            ),
                          )
                        else if (previousEventSameSender || ownMessage)
                          SizedBox(width: avatarSize)
                        else
                          FutureBuilder<User?>(
                            future: event.fetchSenderUser(),
                            builder: (context, snapshot) {
                              final user = snapshot.data ?? sender;
                              return Avatar(
                                mxContent: user.groupAvatarUrl,
                                // Gruppechat: letter and colour from the nickname
                                name: user.groupDisplayname(),
                                onTap: () => showMemberActionsPopupMenu(
                                  context: context,
                                  user: user,
                                  onMention: onMention,
                                ),
                                size: avatarSize,
                                presenceUserId: user.stateKey,
                                presenceBackgroundColor: wallpaperMode
                                    ? Colors.transparent
                                    : null,
                              );
                            },
                          ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: .start,
                            mainAxisSize: .min,
                            children: [
                              Padding(
                                padding: EdgeInsets.only(left: 8.0),
                                child: Row(
                                  mainAxisAlignment: ownMessage ? .end : .start,
                                  children: [
                                    if (sender.powerLevel.role !=
                                            PowerLevelRole.user &&
                                        !nextEventSameSender &&
                                        !ownMessage &&
                                        !event.room.isDirectChat)
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          right: 2.0,
                                        ),
                                        child: Icon(
                                          sender.powerLevel.role ==
                                                  PowerLevelRole.moderator
                                              ? Icons.add_moderator_outlined
                                              : Icons.admin_panel_settings,
                                          size: 14,
                                          color: theme
                                              .colorScheme
                                              .onPrimaryContainer,
                                        ),
                                      ),
                                    if ((!nextEventSameSender) && !ownMessage)
                                      FutureBuilder<User?>(
                                        future: event.fetchSenderUser(),
                                        builder: (context, snapshot) {
                                          final displayname =
                                              snapshot.data
                                                  ?.groupDisplayname() ??
                                              sender.groupDisplayname();
                                          return ExcludeSemantics(
                                            child: GruppechatWallpaperScrim(
                                              enabled:
                                                  wallpaperMode &&
                                                  !event.room.isDirectChat,
                                              child: ConstrainedBox(
                                                constraints: BoxConstraints(
                                                  maxWidth: 200,
                                                ),
                                                // Gruppechat: their title after
                                                // the name (lib/gruppechat/
                                                // user_titles.dart)
                                                child: SenderNameWithTitle(
                                                  client: event.room.client,
                                                  userId: event.senderId,
                                                  showTitle:
                                                      !event.room.isDirectChat,
                                                  name: displayname,
                                                  style: TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    color:
                                                        event.room.isDirectChat
                                                        ? Colors.transparent
                                                        : (theme.brightness ==
                                                                  Brightness
                                                                      .light
                                                              ? displayname
                                                                    .colorScheme
                                                                    .primary
                                                              : displayname
                                                                    .colorScheme
                                                                    .primaryContainer),
                                                    fontSize: 11,
                                                    shadows:
                                                        event.room.isDirectChat
                                                        ? null
                                                        : wallpaperTextShadow,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                  ],
                                ),
                              ),

                              // Gruppechat: a reply button beside the message
                              // while the mouse is over it
                              HoverReplyContainer(
                                ownMessage: ownMessage,
                                enabled:
                                    !longPressSelect && event.repliesOnHover,
                                onReply: onSwipe,
                                alignment: alignment,
                                padding: const EdgeInsets.only(left: 8),
                                child: GestureDetector(
                                  onDoubleTap:
                                      AppSettings.doubleTapToReact.value &&
                                          event.room.canSendDefaultMessages
                                      ? () {
                                          // Gruppechat: double tapping your own
                                          // text message edits it
                                          if (event.editsOnDoubleTap) {
                                            onEdit();
                                            return;
                                          }
                                          HapticFeedback.lightImpact();
                                          gruppechatQuickReact(
                                            event,
                                            timeline,
                                            AppSettings.doubleTapReaction.value,
                                          );
                                        }
                                      : null,
                                  onLongPress: longPressSelect
                                      ? null
                                      : () {
                                          HapticFeedback.heavyImpact();
                                          onSelect(event);
                                        },
                                  child: _AnimateIn(
                                    key: ValueKey(
                                      event.transactionId ?? event.eventId,
                                    ),
                                    animateIn: animateIn,
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: noBubble
                                            ? Colors.transparent
                                            : color,
                                        borderRadius: borderRadius,
                                      ),
                                      clipBehavior: Clip.antiAlias,
                                      child: BubbleBackground(
                                        colors: colors,
                                        ignore:
                                            noBubble ||
                                            !ownMessage ||
                                            failed ||
                                            MediaQuery.highContrastOf(context),
                                        scrollController: scrollController,
                                        child: Container(
                                          decoration: BoxDecoration(
                                            borderRadius: BorderRadius.circular(
                                              AppConfig.borderRadius,
                                            ),
                                          ),
                                          constraints: const BoxConstraints(
                                            maxWidth:
                                                FluffyThemes.columnWidth * 1.5,
                                          ),
                                          child: Column(
                                            mainAxisSize: .min,
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: <Widget>[
                                              if (event.inReplyToEventId(
                                                    includingFallback: false,
                                                  ) !=
                                                  null)
                                                FutureBuilder<Event?>(
                                                  future: event.getReplyEvent(
                                                    timeline,
                                                  ),
                                                  builder:
                                                      (
                                                        BuildContext context,
                                                        snapshot,
                                                      ) {
                                                        final replyEvent =
                                                            snapshot.hasData
                                                            ? snapshot.data!
                                                            : Event(
                                                                eventId:
                                                                    event
                                                                        .inReplyToEventId() ??
                                                                    '\$fake_event_id',
                                                                content: {
                                                                  'msgtype':
                                                                      'm.text',
                                                                  'body': '...',
                                                                },
                                                                senderId: event
                                                                    .senderId,
                                                                type:
                                                                    'm.room.message',
                                                                room:
                                                                    event.room,
                                                                status:
                                                                    EventStatus
                                                                        .sent,
                                                                originServerTs:
                                                                    DateTime.now(),
                                                              );
                                                        return Padding(
                                                          padding:
                                                              const EdgeInsets.only(
                                                                left: 16,
                                                                right: 16,
                                                                top: 8,
                                                              ),
                                                          child: Material(
                                                            color: Colors
                                                                .transparent,
                                                            borderRadius:
                                                                ReplyContent
                                                                    .borderRadius,
                                                            child: InkWell(
                                                              borderRadius:
                                                                  ReplyContent
                                                                      .borderRadius,
                                                              onTap: () =>
                                                                  scrollToEventId(
                                                                    replyEvent
                                                                        .eventId,
                                                                  ),
                                                              child: AbsorbPointer(
                                                                child: ReplyContent(
                                                                  replyEvent,
                                                                  ownMessage:
                                                                      ownMessage,
                                                                  timeline:
                                                                      timeline,
                                                                ),
                                                              ),
                                                            ),
                                                          ),
                                                        );
                                                      },
                                                ),
                                              ExcludeSemantics(
                                                excluding: textInLabel,
                                                child: MessageContent(
                                                  displayEvent,
                                                  textColor: textColor,
                                                  linkColor: linkColor,
                                                  onInfoTab: onInfoTab,
                                                  borderRadius: borderRadius,
                                                  timeline: timeline,
                                                  selected: selected,
                                                  bigEmojis: bigEmojis,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),

                              AnimatedSize(
                                duration: FluffyThemes.animationDuration,
                                curve: FluffyThemes.animationCurve,
                                alignment: Alignment.bottomCenter,
                                child: !hasReactions
                                    ? const SizedBox.shrink()
                                    : Container(
                                        alignment: ownMessage
                                            ? Alignment.centerRight
                                            : Alignment.centerLeft,
                                        padding: EdgeInsets.only(
                                          top: 1.0,
                                          left: 8.0,
                                          right: ownMessage ? 0 : 12.0,
                                        ),
                                        child: MessageReactions(
                                          event,
                                          timeline,
                                        ),
                                      ),
                              ),
                              if (hasStatusLine)
                                Row(
                                  mainAxisAlignment: ownMessage ? .end : .start,
                                  children: [
                                    const SizedBox(width: 8),
                                    // Gruppechat: on a background picture the
                                    // line sits on a scrim to stay readable
                                    Flexible(
                                      child: GruppechatWallpaperScrim(
                                        enabled: wallpaperMode,
                                        child: Row(
                                          mainAxisSize: .min,
                                          children: [
                                            if (showTime)
                                              ExcludeSemantics(
                                                child: Text(
                                                  ' ${selected ? event.originServerTs.localizedDetailedTime(context) : event.originServerTs.localizedTimeOfDay(context)}',
                                                  style: TextStyle(
                                                    color: eventStateTextColor,
                                                    fontSize: 11,
                                                    shadows:
                                                        wallpaperTextShadow,
                                                  ),
                                                ),
                                              ),
                                            // Gruppechat: the time left of a message
                                            // that disappears
                                            // (lib/gruppechat/message_lifetime.dart)
                                            if (expiresAt != null)
                                              GruppechatTimeLeft(
                                                expiresAt: expiresAt,
                                                color: eventStateTextColor,
                                                shadows: wallpaperTextShadow,
                                              ),
                                            if (isEdited) ...[
                                              // Gruppechat: tap to see what it said
                                              // before (lib/gruppechat/edit_history.dart)
                                              GruppechatEditedLabel(
                                                event: event,
                                                timeline: timeline,
                                                enabled: !longPressSelect,
                                                child: Text(
                                                  L10n.of(context).edited,
                                                  style: TextStyle(
                                                    color: eventStateTextColor,
                                                    fontSize: 11,
                                                    shadows:
                                                        wallpaperTextShadow,
                                                  ),
                                                ),
                                              ),
                                            ],
                                            if (event.status ==
                                                EventStatus.error) ...[
                                              Text(
                                                ' ',
                                                style: TextStyle(fontSize: 11),
                                              ),
                                              // Gruppechat: read out when it happens
                                              Semantics(
                                                liveRegion: true,
                                                child: Text(
                                                  L10n.of(
                                                    context,
                                                  ).couldNotBeSent,
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    color:
                                                        theme.colorScheme.error,
                                                    shadows:
                                                        wallpaperTextShadow,
                                                  ),
                                                ),
                                              ),
                                              Text(
                                                ' ',
                                                style: TextStyle(fontSize: 11),
                                              ),
                                              Icon(
                                                Icons.error_outlined,
                                                size: 14,
                                                color: theme.colorScheme.error,
                                                shadows: wallpaperTextShadow,
                                              ),
                                            ],
                                            if (event.status ==
                                                EventStatus.sending) ...[
                                              Text(
                                                switch (event
                                                    .fileSendingStatus) {
                                                  null => L10n.of(
                                                    context,
                                                  ).sending,
                                                  FileSendingStatus
                                                      .generatingThumbnail =>
                                                    L10n.of(
                                                      context,
                                                    ).generatingThumbnail,
                                                  FileSendingStatus
                                                      .encrypting =>
                                                    L10n.of(context).encrypting,
                                                  FileSendingStatus.uploading =>
                                                    L10n.of(context).uploading,
                                                },
                                                style: TextStyle(
                                                  color: eventStateTextColor,
                                                  fontSize: 11,
                                                  shadows: wallpaperTextShadow,
                                                ),
                                              ),
                                              Text(
                                                ' ',
                                                style: TextStyle(fontSize: 11),
                                              ),
                                              SizedBox.square(
                                                dimension: 11,
                                                child:
                                                    CircularProgressIndicator(
                                                      strokeWidth: 1,
                                                    ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              Align(
                                alignment: ownMessage
                                    ? Alignment.bottomRight
                                    : Alignment.bottomLeft,
                                child: AnimatedSize(
                                  duration: FluffyThemes.animationDuration,
                                  curve: FluffyThemes.animationCurve,
                                  child: showReactionPicker
                                      ? Padding(
                                          padding: const EdgeInsets.all(4.0),
                                          child: Material(
                                            elevation: 4,
                                            borderRadius: BorderRadius.circular(
                                              AppConfig.borderRadius,
                                            ),
                                            shadowColor: theme
                                                .colorScheme
                                                .surface
                                                .withAlpha(128),
                                            child: SingleChildScrollView(
                                              scrollDirection: Axis.horizontal,
                                              child: Row(
                                                mainAxisSize: .min,
                                                children: [
                                                  ...AppConfig.defaultReactions.map(
                                                    (emoji) => IconButton(
                                                      padding: EdgeInsets.zero,
                                                      icon: Center(
                                                        child: Opacity(
                                                          opacity:
                                                              sentReactions
                                                                  .contains(
                                                                    emoji,
                                                                  )
                                                              ? 0.33
                                                              : 1,
                                                          child: Text(
                                                            emoji,
                                                            style:
                                                                const TextStyle(
                                                                  fontSize: 20,
                                                                ),
                                                            textAlign: TextAlign
                                                                .center,
                                                          ),
                                                        ),
                                                      ),
                                                      onPressed:
                                                          sentReactions
                                                              .contains(emoji)
                                                          ? null
                                                          : () {
                                                              onSelect(event);
                                                              event.room
                                                                  .sendReaction(
                                                                    event
                                                                        .eventId,
                                                                    emoji,
                                                                  );
                                                            },
                                                    ),
                                                  ),
                                                  IconButton(
                                                    icon: const Icon(
                                                      Icons
                                                          .add_reaction_outlined,
                                                    ),
                                                    tooltip: L10n.of(
                                                      context,
                                                    ).customReaction,
                                                    onPressed: () async {
                                                      final emoji = await showAdaptiveBottomSheet<String>(
                                                        context: context,
                                                        builder: (context) => Scaffold(
                                                          appBar: AppBar(
                                                            title: Text(
                                                              L10n.of(
                                                                context,
                                                              ).customReaction,
                                                            ),
                                                            leading: CloseButton(
                                                              onPressed: () =>
                                                                  Navigator.of(
                                                                    context,
                                                                  ).pop(null),
                                                            ),
                                                          ),
                                                          body: SizedBox(
                                                            height:
                                                                double.infinity,
                                                            child: DefaultTabController(
                                                              length: 2,
                                                              child: Column(
                                                                children: [
                                                                  TabBar(
                                                                    tabs: [
                                                                      Tab(
                                                                        text: L10n.of(
                                                                          context,
                                                                        ).emojis,
                                                                      ),
                                                                      Tab(
                                                                        text: L10n.of(
                                                                          context,
                                                                        ).stickers,
                                                                      ),
                                                                    ],
                                                                  ),
                                                                  Expanded(
                                                                    child: TabBarView(
                                                                      children: [
                                                                        EmojiPicker(
                                                                          onEmojiSelected:
                                                                              (
                                                                                _,
                                                                                emoji,
                                                                              ) =>
                                                                                  Navigator.of(
                                                                                    context,
                                                                                  ).pop(
                                                                                    emoji.emoji,
                                                                                  ),
                                                                          config: Config(
                                                                            locale: Localizations.localeOf(
                                                                              context,
                                                                            ),
                                                                            emojiSet:
                                                                                gruppechatEmojiSet,
                                                                            emojiViewConfig: const EmojiViewConfig(
                                                                              backgroundColor: Colors.transparent,
                                                                            ),
                                                                            bottomActionBarConfig: const BottomActionBarConfig(
                                                                              enabled: false,
                                                                            ),
                                                                            categoryViewConfig: CategoryViewConfig(
                                                                              initCategory: Category.SMILEYS,
                                                                              backspaceColor: theme.colorScheme.primary,
                                                                              iconColor: theme.colorScheme.primary.withAlpha(
                                                                                128,
                                                                              ),
                                                                              iconColorSelected: theme.colorScheme.primary,
                                                                              indicatorColor: theme.colorScheme.primary,
                                                                              backgroundColor: theme.colorScheme.surface,
                                                                            ),
                                                                            skinToneConfig: SkinToneConfig(
                                                                              dialogBackgroundColor: Color.lerp(
                                                                                theme.colorScheme.surface,
                                                                                theme.colorScheme.primaryContainer,
                                                                                0.75,
                                                                              )!,
                                                                              indicatorColor: theme.colorScheme.onSurface,
                                                                            ),
                                                                          ),
                                                                        ),
                                                                        StickerPickerDialog(
                                                                          room:
                                                                              event.room,
                                                                          usage:
                                                                              ImagePackUsage.emoticon,
                                                                          onSelected:
                                                                              (
                                                                                sticker,
                                                                              ) =>
                                                                                  Navigator.of(
                                                                                    context,
                                                                                  ).pop(
                                                                                    sticker.url.toString(),
                                                                                  ),
                                                                        ),
                                                                      ],
                                                                    ),
                                                                  ),
                                                                ],
                                                              ),
                                                            ),
                                                          ),
                                                        ),
                                                      );
                                                      if (emoji == null) {
                                                        return;
                                                      }
                                                      if (sentReactions
                                                          .contains(emoji)) {
                                                        return;
                                                      }
                                                      onSelect(event);

                                                      await event.room
                                                          .sendReaction(
                                                            event.eventId,
                                                            emoji,
                                                          );
                                                    },
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        )
                                      : const SizedBox.shrink(),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (enterThread != null)
                AnimatedSize(
                  duration: FluffyThemes.animationDuration,
                  curve: FluffyThemes.animationCurve,
                  alignment: Alignment.bottomCenter,
                  child: threadChildren.isEmpty
                      ? const SizedBox.shrink()
                      : Padding(
                          padding: const EdgeInsets.only(
                            top: 2.0,
                            bottom: 8.0,
                            left: avatarSize + 8,
                          ),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              maxWidth: FluffyThemes.columnWidth * 1.5,
                            ),
                            child: TextButton.icon(
                              style: TextButton.styleFrom(
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                foregroundColor:
                                    theme.colorScheme.onSecondaryContainer,
                                backgroundColor:
                                    theme.colorScheme.secondaryContainer,
                              ),
                              onPressed: () => enterThread(event.eventId),
                              icon: const Icon(Icons.message),
                              label: Text(
                                '${L10n.of(context).countReplies(threadChildren.length)} | ${threadChildren.first.calcLocalizedBodyFallback(MatrixLocals(L10n.of(context)), withSenderNamePrefix: true, plaintextBody: true)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ),
                ),
              // Gruppechat: a clear line where the new messages start
              if (displayReadMarker)
                Row(
                  children: [
                    Expanded(child: Divider(color: theme.colorScheme.primary)),
                    Container(
                      margin: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 16.0,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(
                          AppConfig.borderRadius / 3,
                        ),
                        color: theme.colorScheme.primaryContainer,
                      ),
                      child: Text(
                        L10n.of(context).gruppechatNewMessages,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: theme.colorScheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                    Expanded(child: Divider(color: theme.colorScheme.primary)),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
    // A swipe on a message replies; it never goes back to the chat list
    return GruppechatSwipeBack.exempt(child: message);
  }
}

class BubbleBackground extends StatelessWidget {
  const BubbleBackground({
    super.key,
    required this.scrollController,
    required this.colors,
    required this.ignore,
    required this.child,
  });

  final ScrollController scrollController;
  final List<Color> colors;
  final bool ignore;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (ignore) return child;
    return CustomPaint(
      painter: BubblePainter(
        repaint: scrollController,
        colors: colors,
        context: context,
      ),
      child: child,
    );
  }
}

class BubblePainter extends CustomPainter {
  BubblePainter({
    required this.context,
    required this.colors,
    required super.repaint,
  });

  final BuildContext context;
  final List<Color> colors;
  ScrollableState? _scrollable;

  @override
  void paint(Canvas canvas, Size size) {
    final scrollable = _scrollable ??= Scrollable.of(context);
    final scrollableBox = scrollable.context.findRenderObject() as RenderBox;
    final scrollableRect = Offset.zero & scrollableBox.size;
    final bubbleBox = context.findRenderObject() as RenderBox;

    final origin = bubbleBox.localToGlobal(
      Offset.zero,
      ancestor: scrollableBox,
    );
    final paint = Paint()
      ..shader = ui.Gradient.linear(
        scrollableRect.topCenter,
        scrollableRect.bottomCenter,
        colors,
        [0.0, 1.0],
        TileMode.clamp,
        Matrix4.translationValues(-origin.dx, -origin.dy, 0.0).storage,
      );
    canvas.drawRect(Offset.zero & size, paint);
  }

  @override
  bool shouldRepaint(BubblePainter oldDelegate) {
    final scrollable = Scrollable.of(context);
    final oldScrollable = _scrollable;
    _scrollable = scrollable;
    return scrollable.position != oldScrollable?.position;
  }
}

class _AnimateIn extends StatefulWidget {
  final bool animateIn;
  final Widget child;
  const _AnimateIn({required this.animateIn, required this.child, super.key});

  @override
  State<_AnimateIn> createState() => __AnimateInState();
}

class __AnimateInState extends State<_AnimateIn> {
  bool _animationFinished = false;

  @override
  Widget build(BuildContext context) {
    if (!widget.animateIn) return widget.child;
    if (!_animationFinished) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        setState(() {
          _animationFinished = true;
        });
      });
    }

    return AnimatedSize(
      duration: FluffyThemes.animationDuration,
      curve: FluffyThemes.animationCurve,
      child: _animationFinished ? widget.child : const SizedBox.shrink(),
    );
  }
}
