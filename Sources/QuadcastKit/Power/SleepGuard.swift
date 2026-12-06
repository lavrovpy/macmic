// MacMic - Native macOS RGB control for HyperX QuadCast S
// Copyright (C) 2026 Andrii Lavreniuk
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, version 2 of the License ONLY.
// See LICENSE for the full license text.

import Dispatch
import Foundation

/// Keeps the mic's hub port switched off for as long as the Mac is asleep
/// or in a dark wake, so the mic can't wake it. Main thread only.
///
/// A sleeping Mac drops the QuadCast S off the bus; it reconnects 2-3 s
/// later, and the hub's "device connected" wakes the Mac. Cutting the port
/// once before sleep is not enough: macOS powers the port again at every
/// wake, dark ones included, and sends no will-sleep for the sleep that
/// ends a dark wake. So from each wake until a full wake is seen, the
/// guard checks every `checkInterval` and cuts the port again while the
/// wake is dark.
///
/// Warning: a cut belongs to one sleep cycle. Will-sleep drops the record
/// of any earlier cut before cutting, and a full wake drops it once the
/// port is back or the checks run out. A port recorded across cycles may
/// meanwhile hold a charger or a USB 3-only device that no tree shows,
/// and would be cut with it. A cut left off this way is powered again by
/// macOS at the next wake.
public final class SleepGuard {
    public static let checkInterval: TimeInterval = 1
    /// How many checks of a full wake may try to bring the port back
    /// before the guard ends the cycle, so a hub that never answers can't
    /// keep the check running while the Mac is in use.
    public static let maxFullWakeChecks = 10

    /// Disabling restores the port if the guard had cut it, and from then
    /// on the port is neither read nor written. Enabling takes effect at
    /// the next sleep or wake.
    public var isEnabled: Bool {
        didSet {
            dispatchPrecondition(condition: .onQueue(.main))
            guard isEnabled != oldValue, !isEnabled else { return }
            stopChecking()
            restorePower()
        }
    }

    /// Whether the guard can do its job now: a switchable port is known and
    /// sleep and wake messages arrive.
    public var isAvailable: Bool {
        isListening && port.isSwitchable
    }

    private let port: MicPortPower
    private let powerSource: SystemPowerSource
    private let scheduler: Scheduler
    private var isListening = false
    /// Owed a restore in this cycle: cleared by a write that powered the
    /// port again, or when the cycle ends.
    private var didCutPower = false
    private var check: ScheduledWork?
    private var fullWakeChecks = 0

    /// Takes over `powerSource`'s callbacks and opens it.
    public init(
        port: MicPortPower,
        powerSource: SystemPowerSource,
        scheduler: Scheduler = DispatchScheduler(),
        isEnabled: Bool = true
    ) {
        self.port = port
        self.powerSource = powerSource
        self.scheduler = scheduler
        self.isEnabled = isEnabled
        powerSource.onWillSleep = { [weak self] in self?.systemWillSleep() }
        powerSource.onHasPoweredOn = { [weak self] in self?.systemHasPoweredOn() }
        isListening = (try? powerSource.open()) != nil
    }

    deinit {
        shutDown()
    }

    /// Stops the guard for good: no more checks or messages, and a port it
    /// cut is powered again. Call it before the process exits, since an
    /// app's objects are not deinitialized at termination.
    public func shutDown() {
        stopChecking()
        restorePower()
        powerSource.close()
        isListening = false
    }

    private func systemWillSleep() {
        dispatchPrecondition(condition: .onQueue(.main))
        guard isEnabled, isListening else { return }
        endCycle()
        cutPower()
    }

    private func systemHasPoweredOn() {
        dispatchPrecondition(condition: .onQueue(.main))
        guard isEnabled, isListening else { return }
        stopChecking()
        fullWakeChecks = 0
        check = scheduler.scheduleRepeating(every: Self.checkInterval) { [weak self] in
            self?.checkPower()
        }
    }

    private func checkPower() {
        guard powerSource.isFullWake else {
            fullWakeChecks = 0
            if port.isPowered == true {
                cutPower()
            }
            return
        }
        fullWakeChecks += 1
        if restoreForFullWake() || fullWakeChecks >= Self.maxFullWakeChecks {
            endCycle()
        }
    }

    /// `false` while the port the guard cut is still off: the hub refused
    /// the request or could not be read (a dock re-enumerating after wake,
    /// or a Mac woken away from its dock).
    private func restoreForFullWake() -> Bool {
        switch port.isPowered {
        case true?: return true
        case false?: return (try? port.setPowered(true)) != nil
        case nil: return !didCutPower
        }
    }

    private func endCycle() {
        stopChecking()
        port.forgetSwitchedOffPort()
        didCutPower = false
    }

    private func cutPower() {
        if (try? port.setPowered(false)) != nil {
            didCutPower = true
        }
    }

    private func restorePower() {
        guard didCutPower, (try? port.setPowered(true)) != nil else { return }
        didCutPower = false
    }

    private func stopChecking() {
        check?.cancel()
        check = nil
    }
}
