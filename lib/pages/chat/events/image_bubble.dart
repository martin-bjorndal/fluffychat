// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/gruppechat/accessibility.dart';
import 'package:fluffychat/gruppechat/gifs.dart';
import 'package:fluffychat/gruppechat/matrix_group.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/file_description.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/utils/url_launcher.dart';
import 'package:fluffychat/widgets/mxc_image.dart';
import 'package:flutter_linkify/flutter_linkify.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../../widgets/blur_hash.dart';

class ImageBubble extends StatelessWidget {
  final Event event;
  final bool tapToView;
  final BoxFit fit;
  final Color? backgroundColor;
  final Color? textColor;
  final Color? linkColor;
  final bool thumbnailOnly;
  final bool animated;
  final double width;
  final double height;
  final void Function()? onTap;
  final BorderRadius? borderRadius;
  final Timeline? timeline;

  /// Gruppechat: in place of the picture, e.g. the grid of photos sent
  /// together (lib/gruppechat/photo_stacks.dart), given the bubble's corners.
  /// It handles its own taps; [onTap] isn't used then.
  final Widget Function(BorderRadius borderRadius)? gruppechatPicture;

  const ImageBubble(
    this.event, {
    this.tapToView = true,
    this.backgroundColor,
    this.fit = BoxFit.contain,
    this.thumbnailOnly = true,
    this.width = 400,
    this.height = 300,
    this.animated = false,
    this.onTap,
    this.borderRadius,
    this.timeline,
    this.textColor,
    this.linkColor,
    this.gruppechatPicture,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    var borderRadius =
        this.borderRadius ?? BorderRadius.circular(AppConfig.borderRadius);

    final fileDescription = event.fileDescription;
    final textColor = this.textColor;

    if (fileDescription != null) {
      borderRadius = borderRadius.copyWith(
        bottomLeft: Radius.zero,
        bottomRight: Radius.zero,
      );
    }

    return Column(
      mainAxisSize: .min,
      spacing: 8,
      children: [
        if (gruppechatPicture != null)
          gruppechatPicture!(borderRadius)
        else
          Material(
            color: Colors.transparent,
            clipBehavior: Clip.hardEdge,
            shape: RoundedRectangleBorder(
              borderRadius: borderRadius,
              side: BorderSide(
                color: event.messageType == MessageTypes.Sticker
                    ? Colors.transparent
                    : theme.dividerColor,
              ),
            ),
            // Gruppechat: a text alternative for screen readers
            // (lib/gruppechat/accessibility.dart)
            child: Semantics(
              container: true,
              image: true,
              button: onTap != null,
              label: gruppechatImageLabel(
                l10n: L10n.of(context),
                event: event,
                sender: event.senderFromMemoryOrFallback.groupDisplayname(
                  i18n: MatrixLocals(L10n.of(context)),
                ),
                isGif: event.isGif,
                captionShown: fileDescription != null && textColor != null,
              ),
              child: InkWell(
                onTap: onTap,
                borderRadius: borderRadius,
                child: ExcludeSemantics(
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Hero(
                        tag: event.eventId,
                        child: AppSettings.showThumbnailsInTimeline.value
                            ? MxcImage(
                                cacheKey: event.transactionId ?? event.eventId,
                                cacheName: event.room.id,
                                event: event,
                                width: width,
                                height: height,
                                fit: fit,
                                animated: animated,
                                // Gruppechat: GIFs play, their thumbnail is still
                                isThumbnail: thumbnailOnly && !event.isGif,
                                placeholder:
                                    event.messageType == MessageTypes.Sticker
                                    ? null
                                    : (_) => _ImageBubblePlaceholder(
                                        event: event,
                                        width: width,
                                        height: height,
                                        fit: fit,
                                      ),
                              )
                            : _ImageBubblePlaceholder(
                                event: event,
                                width: width,
                                height: height,
                                fit: fit,
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        if (fileDescription != null && textColor != null)
          SizedBox(
            width: width,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Linkify(
                text: fileDescription,
                textScaleFactor: MediaQuery.textScalerOf(context).scale(1),
                style: TextStyle(
                  color: textColor,
                  fontSize: AppConfig.messageFontSize,
                ),
                options: const LinkifyOptions(humanize: false),
                linkStyle: TextStyle(
                  color: linkColor,
                  fontSize: AppConfig.messageFontSize,
                  decoration: TextDecoration.underline,
                  decorationColor: linkColor,
                ),
                onOpen: (url) => UrlLauncher(context, url.url).launchUrl(),
              ),
            ),
          ),
      ],
    );
  }
}

class _ImageBubblePlaceholder extends StatelessWidget {
  final Event event;
  final double width, height;
  final BoxFit fit;

  const _ImageBubblePlaceholder({
    required this.event,
    required this.width,
    required this.height,
    required this.fit,
  });

  @override
  Widget build(BuildContext context) {
    final blurHashString =
        event.infoMap.tryGet<String>('xyz.amorgan.blurhash') ??
        'LEHV6nWB2yk8pyo0adR*.7kCMdnj';
    return SizedBox(
      width: width,
      height: height,
      child: BlurHash(
        blurhash: blurHashString,
        width: width,
        height: height,
        fit: fit,
      ),
    );
  }
}
