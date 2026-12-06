// MacMic - Native macOS RGB control for HyperX QuadCast S
// Copyright (C) 2026 Andrii Lavreniuk
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, version 2 of the License ONLY.
// See LICENSE for the full license text.

import AppKit
import QuadcastKit
import SwiftUI

/// The status item's pull-down menu: connection status, the enable toggle,
/// a mode submenu, the mic mute toggle, the sleep power-off toggle, and the
/// entry point to the main window. Deliberately a plain menu rather than a
/// popover so the app has exactly one window.
struct MenuBarMenu: View {
    @ObservedObject var lighting: Lighting
    @ObservedObject var audio: AudioControls
    @ObservedObject var sleepGuard: SleepGuardSetting
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text(lighting.statusText)
        // Lighting and audio are separate USB functions, so the mic's audio
        // can be present while lighting isn't (e.g. another process holds the
        // lighting function); name it rather than leave only "not found".
        if !lighting.isDevicePresent && audio.isAvailable {
            Text(audio.statusText)
        }

        Toggle("Lighting Enabled", isOn: $lighting.settings.isEnabled)
            .disabled(!lighting.controlsEnabled)

        Picker("Mode", selection: $lighting.settings.modeKind) {
            ForEach(LightModeKind.allCases) { kind in
                Text(kind.title).tag(kind)
            }
        }
        .disabled(!lighting.controlsEnabled)

        // No keyboard shortcut: MenuBarExtra shortcuts only work while the
        // menu is open, so one would only suggest a global hotkey that
        // doesn't exist.
        Toggle("Mute Microphone", isOn: $audio.isMicMuted)
            .disabled(!audio.micControlsEnabled)

        // Warning: keep the toggle visible while unavailable. Availability
        // is only refreshed on mic presence, and the guard acts on the live
        // USB tree, so a hidden toggle could leave a working guard with no
        // way to turn it off.
        Toggle("Power Off Microphone During Sleep", isOn: $sleepGuard.isEnabled)
        if !sleepGuard.isAvailable {
            Text(SleepGuardSetting.unavailableText)
            Text(SleepGuardSetting.unavailableHint)
        }

        Divider()

        Button("Open MacMic…") {
            showMainWindow(openWindow)
        }
        .keyboardShortcut(",", modifiers: .command)

        Divider()

        Button("Quit MacMic") {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q", modifiers: .command)
    }
}
