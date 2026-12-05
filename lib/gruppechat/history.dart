// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/utils/matrix_sdk_extensions/filtered_timeline_extension.dart';
import 'package:matrix/matrix.dart';

/// Whether [event] is a line of its own in the chat, not one folded into
/// «changes to the chat».
bool gruppechatShowsInChat(Event event) =>
    !event.isCollapsedState && event.isVisibleInGui;

/// Loads older messages in [timeline], as «Load more» does, until one of
/// them shows. Messages that disappeared leave the history full of
/// removed messages and removals that don't show
/// (lib/gruppechat/message_lifetime.dart), so a single batch can come
/// back with nothing to see. It stops at the start of the chat, or after
/// [maxBatches] batches.
Future<void> gruppechatRequestHistory(
  Timeline timeline, {
  int historyCount = 100,
  int maxBatches = 20,
}) async {
  if (timeline.isRequestingHistory) return;
  final shown = timeline.events.where(gruppechatShowsInChat).length;
  for (var batch = 0; batch < maxBatches; batch++) {
    if (!timeline.canRequestHistory) return;
    await timeline.requestHistory(historyCount: historyCount);
    if (timeline.events.where(gruppechatShowsInChat).length > shown) return;
  }
}

/// Whether the chat should load older messages by itself: the oldest one
/// that shows is among the last 50 loaded, or none shows at all.
bool gruppechatLoadsHistoryBySelf(Timeline timeline) {
  final events = timeline.events;
  final oldestShown = events.lastIndexWhere(gruppechatShowsInChat);
  return oldestShown == -1 || oldestShown > events.length - 50;
}
