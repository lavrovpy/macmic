// MacMic - Native macOS RGB control for HyperX QuadCast S
// Copyright (C) 2026 Andrii Lavreniuk
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, version 2 of the License ONLY.
// See LICENSE for the full license text.

import Foundation
@testable import QuadcastKit

/// In-memory `SystemPowerSource`: a test delivers the sleep and wake
/// messages itself, synchronously. Nothing is delivered while closed, as
/// with the real registration.
final class MockSystemPowerSource: SystemPowerSource {
    var onWillSleep: (() -> Void)?
    var onHasPoweredOn: (() -> Void)?
    var isFullWake = true
    private(set) var isOpen = false
    /// When set, `open()` throws it and stays closed.
    var openError: SystemPowerSourceError?

    func open() throws {
        if let openError {
            throw openError
        }
        isOpen = true
    }

    func close() {
        isOpen = false
    }

    /// The first sleep from a full wake: the only one with a will-sleep.
    func simulateWillSleep() {
        guard isOpen else { return }
        onWillSleep?()
        isFullWake = false
    }

    /// A wake with the screen off. The sleep that ends it is silent, so a
    /// test models that sleep by simply simulating the next wake.
    func simulateDarkWake() {
        guard isOpen else { return }
        isFullWake = false
        onHasPoweredOn?()
    }

    func simulateFullWake() {
        guard isOpen else { return }
        isFullWake = true
        onHasPoweredOn?()
    }
}
