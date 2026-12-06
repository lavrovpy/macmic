// MacMic - Native macOS RGB control for HyperX QuadCast S
// Copyright (C) 2026 Andrii Lavreniuk
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, version 2 of the License ONLY.
// See LICENSE for the full license text.

import Foundation
import IOKit
@testable import QuadcastKit

/// In-memory `MicPortPower`: a port that is powered until told otherwise,
/// recording every read and write so a test can assert the port was left
/// alone.
final class MockMicPortPower: MicPortPower {
    /// `false` models a mic on a port that can't be switched: reads return
    /// `nil` and writes throw `notSwitchable`.
    var isSwitchable = true
    /// The port's power as the hub reports it. Set directly to model macOS
    /// powering the port again at a wake.
    var powered = true
    /// Every successful `setPowered` argument, in order.
    private(set) var writes: [Bool] = []
    /// `isPowered` reads.
    private(set) var reads = 0
    /// Thrown by every `setPowered` until set back to `nil`.
    var persistentWriteError: MicPortPowerError?
    /// `forgetSwitchedOffPort` calls.
    private(set) var forgets = 0

    func forgetSwitchedOffPort() {
        forgets += 1
    }

    var isPowered: Bool? {
        reads += 1
        return isSwitchable ? powered : nil
    }

    func setPowered(_ powered: Bool) throws {
        guard isSwitchable else { throw MicPortPowerError.notSwitchable }
        if let persistentWriteError {
            throw persistentWriteError
        }
        writes.append(powered)
        self.powered = powered
    }
}
