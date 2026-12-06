// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

/// The help pages the app links to, or null where it has none. FluffyChat's
/// own (the tutorial links in `AppConfig`) are English posts
/// about FluffyChat on ko-fi.com, so the app leaves those buttons and links
/// out until we have pages of our own.
abstract final class GruppechatHelpLinks {
  /// «Hjelp» on the Kryptering page.
  static const String? encryption = null;

  /// «Oppdag» in the sticker picker when there are no stickers.
  static const String? stickers = null;

  /// The link in the warning about missing Google services on Android.
  static const String? pushWithoutGoogle = null;

  static const List<String?> all = [encryption, stickers, pushWithoutGoogle];
}
