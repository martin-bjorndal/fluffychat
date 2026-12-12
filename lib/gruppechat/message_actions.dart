// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:collection/collection.dart';
import 'package:flutter/services.dart';
import 'package:matrix/matrix.dart';
import 'package:swipe_to_action/swipe_to_action.dart';

/// A quick reaction, as on a double tap: reacts to [event] with [emoji], or
/// takes the reaction back when the user has already reacted with it. A
/// reaction still on its way is left alone, as it can't be taken back yet.
Future<void> gruppechatQuickReact(
  Event event,
  Timeline timeline,
  String emoji,
) async {
  final ownReaction = event
      .aggregatedEvents(timeline, RelationshipTypes.reaction)
      .firstWhereOrNull(
        (e) =>
            e.senderId == event.room.client.userID &&
            e.content
                    .tryGetMap<String, Object?>('m.relates_to')
                    ?.tryGet<String>('key') ==
                emoji,
      );
  try {
    if (ownReaction == null) {
      await event.room.sendReaction(event.eventId, emoji);
    } else if (ownReaction.status.isSent) {
      await ownReaction.redactEvent();
    }
  } catch (e, s) {
    Logs().w('Could not react with $emoji', e, s);
  }
}

/// The double tap of [event] in the chat: [onEdit] for the user's own sent
/// text, the quick reaction [emoji] for other people's messages, nothing
/// otherwise (see [GruppechatMessageActionsExtension.doubleTapAction]).
VoidCallback? gruppechatDoubleTapHandler(
  Event event,
  Timeline timeline,
  String emoji, {
  required VoidCallback onEdit,
}) => switch (event.doubleTapAction) {
  GruppechatDoubleTap.edit => onEdit,
  GruppechatDoubleTap.react => () {
    HapticFeedback.lightImpact();
    gruppechatQuickReact(event, timeline, emoji);
  },
  GruppechatDoubleTap.none => null,
};

/// What a double tap on a message does.
enum GruppechatDoubleTap {
  /// Opens the user's own text message for editing.
  edit,

  /// Sends the quick reaction, or takes it back.
  react,

  /// Nothing: the user's own other messages, so they never react to
  /// themselves by accident.
  none,
}

extension GruppechatMessageActionsExtension on Event {
  /// What double tapping this message does: the user's own text messages,
  /// once sent, are edited; other people's messages, unless deleted or
  /// unreadable, get the quick reaction; anything else is left alone.
  GruppechatDoubleTap get doubleTapAction {
    final userId = room.client.userID;
    if (userId == null || redacted) return GruppechatDoubleTap.none;
    if (senderId == userId) {
      return type == EventTypes.Message &&
              messageType == MessageTypes.Text &&
              status.isSent
          ? GruppechatDoubleTap.edit
          : GruppechatDoubleTap.none;
    }
    return type == EventTypes.Encrypted
        ? GruppechatDoubleTap.none
        : GruppechatDoubleTap.react;
  }

  /// Whether a reply button shows when the mouse is over this message: once
  /// it is sent, unless it is deleted, in a chat the user may write in.
  /// Unlike the reply button at the bottom, it isn't offered for deleted
  /// messages or where the user can't write.
  bool get repliesOnHover =>
      status.isSent && !redacted && room.canSendDefaultMessages;

  /// Which way to swipe this message to reply to it. The user's own
  /// messages sit on the right, so they are swiped to the left, away from
  /// the edge; other people's follow the "swipe right to left" setting.
  SwipeDirection replySwipeDirection({required bool rightToLeftSetting}) =>
      rightToLeftSetting || senderId == room.client.userID
      ? SwipeDirection.endToStart
      : SwipeDirection.startToEnd;
}
