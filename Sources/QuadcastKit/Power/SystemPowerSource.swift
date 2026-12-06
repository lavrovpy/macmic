// MacMic - Native macOS RGB control for HyperX QuadCast S
// Copyright (C) 2026 Andrii Lavreniuk
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, version 2 of the License ONLY.
// See LICENSE for the full license text.

import Foundation

/// System sleep and wake, including dark wakes (the Mac is awake with the
/// screen off, e.g. woken by a USB device, and will go back to sleep by
/// itself). Callbacks arrive on main.
///
/// Warning: there is no will-sleep for the sleep that ends a dark wake.
/// `onWillSleep` fires only for a sleep that starts from a full wake;
/// `onHasPoweredOn` fires for every wake.
public protocol SystemPowerSource: AnyObject {
    /// The system sleeps once this returns, so the handler must finish
    /// its work synchronously.
    var onWillSleep: (() -> Void)? { get set }
    var onHasPoweredOn: (() -> Void)? { get set }

    /// The screen is on; `false` during a dark wake.
    var isFullWake: Bool { get }

    func open() throws
    func close()
}

public enum SystemPowerSourceError: Error, Equatable {
    case registrationFailed
}
