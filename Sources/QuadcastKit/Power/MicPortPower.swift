// MacMic - Native macOS RGB control for HyperX QuadCast S
// Copyright (C) 2026 Andrii Lavreniuk
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, version 2 of the License ONLY.
// See LICENSE for the full license text.

import Foundation
import IOKit

/// The hub port that feeds the mic, and nothing but the mic. Switching it
/// off takes the mic off the USB bus; switching it on brings it back
/// (about 0.6 s on the QuadCast S). Main thread only.
public protocol MicPortPower: AnyObject {
    /// A port that may be switched is known: the mic is plugged in behind
    /// one, or this object switched one off and it has stayed empty since.
    var isSwitchable: Bool { get }

    /// Whether the port is powered; `nil` when no switchable port is known
    /// or the hub did not answer.
    var isPowered: Bool? { get }

    /// Throws `MicPortPowerError.notSwitchable` without touching anything
    /// when there is no port to act on. Switching off acts only on a port
    /// the mic is on the bus behind right now, and records it; while one is
    /// recorded, `isPowered` and switching on are about that port, wherever
    /// the mic is now. Switching on returns only once the hub reports the
    /// port powered, and then drops the record.
    func setPowered(_ powered: Bool) throws

    /// Drops the record of a port switched off without powering it; the
    /// next read or write is about wherever the mic is found.
    func forgetSwitchedOffPort()
}

public enum MicPortPowerError: Error, Equatable {
    case notSwitchable
    case requestFailed(IOReturn)
    /// The hub accepted a power-on but doesn't report the port powered.
    case notConfirmed
}
