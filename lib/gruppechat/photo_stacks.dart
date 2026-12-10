// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// Photos sent together (a series, lib/gruppechat/file_series.dart) make one
// item in the chat, a "stack" with the first photo on top, which carries the
// message. It is drawn as a grid of up to four photos, "+N" for the rest.

import 'dart:math';

import 'package:fluffychat/gruppechat/accessibility.dart';
import 'package:fluffychat/gruppechat/file_series.dart';
import 'package:fluffychat/gruppechat/gifs.dart';
import 'package:fluffychat/gruppechat/image_size.dart';
import 'package:fluffychat/gruppechat/matrix_group.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/events/image_bubble.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// The photos of each stack in the chat, by the photo shown on top.
typedef PhotoStacks = Map<String, List<Event>>;

/// What finds a stack again from the photo on top, also when its message
/// has been changed (the changed photo is another [Event]).
String? _stackKey(Event event) {
  final series = event.fileSeries;
  if (series == null) return null;
  return '${event.senderId}|${series.id}|${series.index}';
}

// A photo still sending, or failed, stays on its own, with its own retry.
bool _stackable(Event event) =>
    event.type == EventTypes.Message &&
    event.messageType == MessageTypes.Image &&
    !event.redacted &&
    event.status.isSent &&
    event.fileSeries != null;

/// [events] as the chat shows them (newest first), with each run of photos
/// from one series made into one item: its first photo, which carries the
/// message, in the place of the run. The photos of each stack, in the order
/// they were sent, go into [stacks].
///
/// A run is photos one after the other from the same sender in the same
/// series; any other message in between ends it, so nothing moves out of
/// time order, and the rest of the series makes a stack of its own.
///
/// The stack is found again from the first photo as shown, after any change
/// to its message ([timeline]); a change made in another app may have
/// dropped the series, and then the photos stay one by one.
List<Event> stackPhotoSeries(
  List<Event> events,
  PhotoStacks stacks, {
  Timeline? timeline,
}) {
  final shown = <Event>[];
  var i = 0;
  while (i < events.length) {
    final event = events[i];
    var end = i + 1;
    if (_stackable(event)) {
      final id = event.fileSeries!.id;
      while (end < events.length &&
          _stackable(events[end]) &&
          events[end].senderId == event.senderId &&
          events[end].fileSeries!.id == id) {
        end++;
      }
    }
    final photos = events.sublist(i, end)
      ..sort((a, b) => a.fileSeries!.index.compareTo(b.fileSeries!.index));
    final key = photos.length < 2
        ? null
        : _stackKey(
            timeline == null
                ? photos.first
                : photos.first.getDisplayEvent(timeline),
          );
    if (key == null) {
      shown.addAll(events.sublist(i, end));
    } else {
      shown.add(photos.first);
      // Found from the photo as shown and as it came
      stacks[key] = photos;
      stacks[_stackKey(photos.first)!] = photos;
    }
    i = end;
  }
  return shown;
}

/// Where the message [eventId] is in the chat's list made from [events]
/// with [stackPhotoSeries]: a photo under another is where its stack is.
/// -1 when it isn't there.
int stackedIndexOf(List<Event> events, String eventId, {Timeline? timeline}) {
  final stacks = <String, List<Event>>{};
  final shown = stackPhotoSeries(events, stacks, timeline: timeline);
  return shown.indexWhere((event) => isInItem(stacks, event, eventId));
}

/// Whether the message [eventId] is the chat's item [event], or one of the
/// photos of the stack it tops: what a read marker or a jump on it shows on.
bool isInItem(PhotoStacks stacks, Event event, String? eventId) =>
    event.eventId == eventId ||
    GruppechatPhotoStacks.photosOf(
      stacks,
      event,
    ).any((photo) => photo.eventId == eventId);

/// Gives the chat's stacks to the messages in it.
class GruppechatPhotoStacks extends InheritedWidget {
  final PhotoStacks stacks;

  const GruppechatPhotoStacks({
    required this.stacks,
    required super.child,
    super.key,
  });

  /// The photos of the stack [event] is on top of, in the order they were
  /// sent; empty when it isn't on top of one.
  static List<Event> of(BuildContext context, Event event) {
    final stacks = context
        .dependOnInheritedWidgetOfExactType<GruppechatPhotoStacks>()
        ?.stacks;
    return stacks == null ? const [] : photosOf(stacks, event);
  }

  /// The photos of the stack in [stacks] that [event] is on top of.
  static List<Event> photosOf(PhotoStacks stacks, Event event) {
    final key = _stackKey(event);
    return key == null ? const [] : stacks[key] ?? const [];
  }

  // Made anew with the list, which builds its messages anew anyway
  @override
  bool updateShouldNotify(GruppechatPhotoStacks oldWidget) => true;
}

/// The most tiles the grid of photos sent together has.
const photoGridMaxTiles = 4;

/// Tiles per row of the grid that shows [count] photos sent together:
/// two side by side, three as one wide over two, four or more as two by two.
List<int> photoGridRows(int count) => switch (count) {
  <= 2 => [count],
  3 => [1, 2],
  _ => [2, 2],
};

/// How many of [count] photos get no tile in the grid; the last tile shows
/// them as "+N".
int photoGridMore(int count) => max(0, count - photoGridMaxTiles);

/// The photos of a stack as one grid, as wide as a single photo, with "+N"
/// on the last tile when there are more than four. Tapping a tile opens
/// that photo ([onOpen]). The message goes under it, in the [ImageBubble]
/// of the first photo that this grid is the picture of.
class GruppechatPhotoGrid extends StatelessWidget {
  /// In the order they were sent, as the chat got them (not edits).
  final List<Event> photos;
  final BorderRadius borderRadius;
  final void Function(Event photo) onOpen;

  static const gap = 2.0;
  static const oneRowHeight = 160.0;

  const GruppechatPhotoGrid({
    required this.photos,
    required this.borderRadius,
    required this.onOpen,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = L10n.of(context);
    final rows = photoGridRows(photos.length);
    final more = photoGridMore(photos.length);
    final rowHeight = rows.length == 1
        ? oneRowHeight
        : (photoWidth - gap * (rows.length - 1)) / rows.length;

    // All photos of a stack are from one sender
    final sender = photos.first.senderFromMemoryOrFallback.groupDisplayname(
      i18n: MatrixLocals(l10n),
    );

    Widget tile(int i, double width) {
      final photo = photos[i];
      final label = gruppechatImageLabel(
        l10n: l10n,
        event: photo,
        sender: sender,
        isGif: photo.isGif,
        // The message is read under the grid, not with the first photo
        captionShown: i == 0,
      );
      final isLast = more > 0 && i == photoGridMaxTiles - 1;
      return Semantics(
        image: true,
        button: true,
        label: isLast ? '$label, ${l10n.gruppechatMorePictures(more)}' : label,
        onTap: () => onOpen(photo),
        excludeSemantics: true,
        child: Stack(
          children: [
            ImageBubble(
              photo,
              width: width,
              height: rowHeight,
              fit: BoxFit.cover,
              borderRadius: BorderRadius.zero,
              onTap: () => onOpen(photo),
            ),
            if (isLast)
              Positioned.fill(
                child: IgnorePointer(
                  child: ColoredBox(
                    color: Colors.black54,
                    child: Center(
                      // Large text settings still fit in the tile
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '+$more',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 28,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    var next = 0;
    return Semantics(
      container: true,
      label: l10n.gruppechatPictureCount(photos.length),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: borderRadius,
          border: Border.all(color: theme.dividerColor),
        ),
        child: ClipRRect(
          borderRadius: borderRadius,
          child: SizedBox(
            width: photoWidth,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: gap,
              children: [
                for (final count in rows)
                  Row(
                    spacing: gap,
                    children: [
                      for (var j = 0; j < count; j++)
                        tile(next++, (photoWidth - gap * (count - 1)) / count),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
