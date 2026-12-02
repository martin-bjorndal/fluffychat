// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

/// Whether the plus menu by the input offers to record a voice message.
///
/// The mic button records only on a long press, which few find, so the
/// menu offers it too (Synnøve's wish). Only where the app can record, and
/// not while a message is being edited, as the mic button.
bool gruppechatVoiceInAddMenu({
  required bool canRecord,
  required bool editing,
}) => canRecord && !editing;
