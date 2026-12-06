// MacMic - Native macOS RGB control for HyperX QuadCast S
// Copyright (C) 2026 Andrii Lavreniuk
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, version 2 of the License ONLY.
// See LICENSE for the full license text.

import Combine
import Dispatch
import Foundation
import QuadcastKit

/// The "power off the microphone during sleep" setting: persists the
/// switch, applies it to the `SleepGuard`, and says whether there is a port
/// the guard could switch at all. Main thread only.
final class SleepGuardSetting: ObservableObject {
    static let key = "dev.alavreniuk.macmic.sleepGuardEnabled"

    static let unavailableText = "Can't power off the microphone during sleep"
    static let unavailableHint = "It needs a hub or dock that can switch its ports off, not a port on the Mac"

    /// On until the user turns it off; only a change is written.
    @Published var isEnabled: Bool {
        didSet {
            dispatchPrecondition(condition: .onQueue(.main))
            guard isEnabled != oldValue else { return }
            defaults.set(isEnabled, forKey: Self.key)
            sleepGuard.isEnabled = isEnabled
        }
    }

    /// A hub port that feeds only the mic is known and the guard hears
    /// sleep and wake. Views add `unavailableText` below the switch while
    /// it is not.
    @Published private(set) var isAvailable: Bool

    private let sleepGuard: SleepGuard
    private let defaults: UserDefaults

    init(sleepGuard: SleepGuard, defaults: UserDefaults) {
        self.sleepGuard = sleepGuard
        self.defaults = defaults
        isEnabled = defaults.object(forKey: Self.key) as? Bool ?? true
        isAvailable = sleepGuard.isAvailable
        sleepGuard.isEnabled = isEnabled
    }

    /// Looks for the port again; call when the mic appears or disappears.
    func microphonePresenceDidChange() {
        dispatchPrecondition(condition: .onQueue(.main))
        let available = sleepGuard.isAvailable
        if isAvailable != available {
            isAvailable = available
        }
    }

    /// Powers a port the guard cut again before the app exits.
    func applicationWillTerminate() {
        dispatchPrecondition(condition: .onQueue(.main))
        sleepGuard.shutDown()
    }
}
