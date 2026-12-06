// MacMic - Native macOS RGB control for HyperX QuadCast S
// Copyright (C) 2026 Andrii Lavreniuk
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, version 2 of the License ONLY.
// See LICENSE for the full license text.

import Foundation
import IOKit
import Testing
@testable import QuadcastKit

/// The `SleepGuard` policy over a mock port and power source on a manual
/// clock.
@Suite @MainActor struct SleepGuardTests {
    private final class Fixture {
        let port = MockMicPortPower()
        let power = MockSystemPowerSource()
        let scheduler = ManualScheduler()
        private(set) var sleepGuard: SleepGuard?

        init(isEnabled: Bool = true, powerSourceFails: Bool = false) {
            if powerSourceFails {
                power.openError = .registrationFailed
            }
            sleepGuard = SleepGuard(port: port, powerSource: power, scheduler: scheduler, isEnabled: isEnabled)
        }

        func tick(_ count: Int = 1) {
            for _ in 0..<count {
                scheduler.advance(by: SleepGuard.checkInterval)
            }
        }

        func release() {
            sleepGuard = nil
        }
    }

    // MARK: Sleep

    @Test func opensThePowerSourceAndSchedulesNothingWhileTheMacIsInUse() {
        let fixture = Fixture()

        #expect(fixture.power.isOpen)
        #expect(fixture.scheduler.pendingCount == 0)
        fixture.tick(5)
        #expect(fixture.port.reads == 0)
        #expect(fixture.port.writes.isEmpty)
    }

    @Test func willSleepCutsPower() {
        let fixture = Fixture()

        fixture.power.simulateWillSleep()

        #expect(fixture.port.writes == [false])
        #expect(fixture.scheduler.pendingCount == 0)
    }

    @Test func willSleepCutsOnlyWhereTheMicIsOnTheBusAndKeepsAnOwedRestore() {
        let fixture = Fixture()
        fixture.power.simulateWillSleep()

        // The mic is off the bus: a second will-sleep has nothing to cut.
        fixture.power.isFullWake = true
        fixture.power.simulateWillSleep()
        #expect(fixture.port.writes == [false])

        fixture.power.simulateFullWake()
        fixture.tick()
        #expect(fixture.port.writes == [false, true])
    }

    @Test func darkWakeCutsOnlyOnceTheMicIsBackOnTheBus() {
        let fixture = Fixture()
        fixture.power.simulateWillSleep()
        fixture.power.simulateDarkWake()
        fixture.tick(2)
        #expect(fixture.port.writes == [false])

        fixture.port.powered = true
        fixture.tick()

        #expect(fixture.port.writes == [false, false])
    }

    @Test func willSleepWithoutASwitchablePortChangesNothing() {
        let fixture = Fixture()
        fixture.port.isSwitchable = false

        fixture.power.simulateWillSleep()
        fixture.power.simulateDarkWake()
        fixture.tick(3)
        fixture.power.simulateFullWake()
        fixture.tick()

        #expect(fixture.port.writes.isEmpty)
        #expect(fixture.scheduler.pendingCount == 0)
    }

    // MARK: Dark wakes

    @Test func darkWakeCutsPowerAgainAfterTheSystemRepowersThePort() {
        let fixture = Fixture()
        fixture.power.simulateWillSleep()

        fixture.port.powered = true
        fixture.power.simulateDarkWake()
        #expect(fixture.port.writes == [false])
        fixture.tick()
        #expect(fixture.port.writes == [false, false])

        // macOS powers the port a second time within the same wake.
        fixture.port.powered = true
        fixture.tick()
        #expect(fixture.port.writes == [false, false, false])

        fixture.tick(3)
        #expect(fixture.port.writes == [false, false, false])
    }

    @Test func everyDarkWakeIsGuardedThoughOnlyTheFirstSleepIsAnnounced() {
        let fixture = Fixture()
        fixture.power.simulateWillSleep()

        for wake in 1...3 {
            fixture.port.powered = true
            fixture.power.simulateDarkWake()
            fixture.tick()
            #expect(fixture.port.powered == false)
            #expect(fixture.port.writes.count == 1 + wake)
        }
        #expect(fixture.scheduler.pendingCount == 1)
    }

    // MARK: Full wake

    @Test func fullWakeRestoresPowerAndStopsChecking() {
        let fixture = Fixture()
        fixture.power.simulateWillSleep()

        fixture.power.simulateFullWake()
        #expect(fixture.port.writes == [false])
        fixture.tick()

        #expect(fixture.port.writes == [false, true])
        #expect(fixture.scheduler.pendingCount == 0)
        let reads = fixture.port.reads
        fixture.tick(5)
        #expect(fixture.port.reads == reads)
    }

    @Test func fullWakeWithThePortAlreadyPoweredSettlesTheRestoreWithoutWriting() {
        let fixture = Fixture()
        fixture.power.simulateWillSleep()

        fixture.port.powered = true
        fixture.power.simulateFullWake()
        fixture.tick()

        #expect(fixture.port.writes == [false])
        #expect(fixture.port.forgets == 1)
        #expect(fixture.scheduler.pendingCount == 0)
        fixture.sleepGuard?.isEnabled = false
        #expect(fixture.port.writes == [false])
    }

    @Test func fullWakeWithoutACutLeavesAPoweredPortAlone() {
        let fixture = Fixture()
        fixture.port.isSwitchable = false
        fixture.power.simulateWillSleep()
        fixture.port.isSwitchable = true

        fixture.power.simulateFullWake()
        fixture.tick()

        #expect(fixture.port.writes.isEmpty)
        #expect(fixture.scheduler.pendingCount == 0)
    }

    @Test func darkWakeThatBecomesAFullWakeRestoresPower() {
        let fixture = Fixture()
        fixture.power.simulateWillSleep()
        fixture.port.powered = true
        fixture.power.simulateDarkWake()
        fixture.tick(2)
        #expect(fixture.port.powered == false)

        fixture.power.isFullWake = true
        fixture.tick()

        #expect(fixture.port.powered)
        #expect(fixture.port.writes.last == true)
        #expect(fixture.scheduler.pendingCount == 0)
    }

    @Test func failedRestoreIsRetriedUntilItSucceeds() {
        let fixture = Fixture()
        fixture.power.simulateWillSleep()
        fixture.power.simulateFullWake()
        fixture.port.persistentWriteError = .requestFailed(kIOReturnNotResponding)
        fixture.tick(2)
        #expect(fixture.port.powered == false)
        #expect(fixture.scheduler.pendingCount == 1)

        fixture.port.persistentWriteError = nil
        fixture.tick()

        #expect(fixture.port.powered)
        #expect(fixture.scheduler.pendingCount == 0)
    }

    @Test func restoreWaitsForAHubThatCannotBeReadYet() {
        let fixture = Fixture()
        fixture.power.simulateWillSleep()
        fixture.power.simulateFullWake()
        fixture.port.isSwitchable = false
        fixture.tick(2)
        #expect(fixture.scheduler.pendingCount == 1)

        fixture.port.isSwitchable = true
        fixture.tick()

        #expect(fixture.port.writes == [false, true])
        #expect(fixture.scheduler.pendingCount == 0)
    }

    @Test func restoreGivesUpCheckingAfterTheLimitButStaysOwed() {
        let fixture = Fixture()
        fixture.power.simulateWillSleep()
        fixture.power.simulateFullWake()
        fixture.port.persistentWriteError = .requestFailed(kIOReturnNotResponding)

        fixture.tick(SleepGuard.maxFullWakeChecks - 1)
        #expect(fixture.scheduler.pendingCount == 1)
        fixture.tick()
        #expect(fixture.scheduler.pendingCount == 0)
        #expect(fixture.port.forgets == 0)

        // Turning the guard off, or quitting, tries again once the hub answers.
        fixture.port.persistentWriteError = nil
        fixture.sleepGuard?.isEnabled = false
        #expect(fixture.port.writes == [false, true])
    }

    @Test func aRestoreRefusedOnDisableStaysOwedWithinTheCycle() {
        let fixture = Fixture()
        fixture.power.simulateWillSleep()
        fixture.power.simulateDarkWake()
        fixture.port.persistentWriteError = .requestFailed(kIOReturnNotResponding)

        fixture.sleepGuard?.isEnabled = false
        #expect(fixture.port.writes == [false])

        fixture.port.persistentWriteError = nil
        fixture.sleepGuard?.isEnabled = true
        fixture.sleepGuard?.isEnabled = false
        #expect(fixture.port.writes == [false, true])
    }

    @Test func sleepFromAFullWakeStartsTheNextCycle() {
        let fixture = Fixture()
        fixture.power.simulateWillSleep()
        fixture.power.simulateFullWake()
        fixture.tick()
        #expect(fixture.port.writes == [false, true])

        fixture.power.simulateWillSleep()

        #expect(fixture.port.writes == [false, true, false])
    }

    @Test func willSleepDuringAWakeStopsTheCheck() {
        let fixture = Fixture()
        fixture.power.simulateDarkWake()
        #expect(fixture.scheduler.pendingCount == 1)

        fixture.power.simulateWillSleep()

        #expect(fixture.scheduler.pendingCount == 0)
        #expect(fixture.port.writes == [false])
    }

    // MARK: Enabled switch

    @Test func disabledNeverTouchesThePort() {
        let fixture = Fixture(isEnabled: false)

        fixture.power.simulateWillSleep()
        fixture.port.powered = true
        fixture.power.simulateDarkWake()
        fixture.tick(3)
        fixture.power.simulateFullWake()
        fixture.tick(3)

        #expect(fixture.port.reads == 0)
        #expect(fixture.port.writes.isEmpty)
        #expect(fixture.scheduler.pendingCount == 0)
    }

    @Test func disablingAfterACutRestoresPowerAndStopsChecking() {
        let fixture = Fixture()
        fixture.power.simulateWillSleep()
        fixture.power.simulateDarkWake()
        #expect(fixture.scheduler.pendingCount == 1)

        fixture.sleepGuard?.isEnabled = false

        #expect(fixture.port.writes == [false, true])
        #expect(fixture.scheduler.pendingCount == 0)
        fixture.port.powered = true
        fixture.tick(3)
        #expect(fixture.port.writes == [false, true])
    }

    @Test func disablingWithoutACutLeavesThePortAlone() {
        let fixture = Fixture()

        fixture.sleepGuard?.isEnabled = false

        #expect(fixture.port.reads == 0)
        #expect(fixture.port.writes.isEmpty)
    }

    @Test func disablingAfterAFullWakeRestoreDoesNotWriteAgain() {
        let fixture = Fixture()
        fixture.power.simulateWillSleep()
        fixture.power.simulateFullWake()
        fixture.tick()
        #expect(fixture.port.writes == [false, true])

        fixture.sleepGuard?.isEnabled = false

        #expect(fixture.port.writes == [false, true])
    }

    @Test func reEnablingGuardsTheNextSleep() {
        let fixture = Fixture(isEnabled: false)
        fixture.power.simulateWillSleep()
        fixture.power.simulateFullWake()
        fixture.tick()
        #expect(fixture.port.writes.isEmpty)

        fixture.sleepGuard?.isEnabled = true
        #expect(fixture.port.reads == 0)
        #expect(fixture.port.writes.isEmpty)
        #expect(fixture.scheduler.pendingCount == 0)

        fixture.power.simulateWillSleep()
        fixture.port.powered = true
        fixture.power.simulateDarkWake()
        fixture.tick()

        #expect(fixture.port.writes == [false, false])
    }

    // MARK: Teardown

    @Test func releasingTheGuardRestoresPowerAndClosesThePowerSource() {
        let fixture = Fixture()
        fixture.power.simulateWillSleep()
        fixture.power.simulateDarkWake()

        fixture.release()

        #expect(fixture.port.writes == [false, true])
        #expect(fixture.power.isOpen == false)
        fixture.tick(3)
        #expect(fixture.port.writes == [false, true])
    }

    @Test func shutDownRestoresPowerAndStopsTheGuardForGood() {
        let fixture = Fixture()
        fixture.power.simulateWillSleep()
        fixture.power.simulateDarkWake()

        fixture.sleepGuard?.shutDown()

        #expect(fixture.port.writes == [false, true])
        #expect(fixture.power.isOpen == false)
        #expect(fixture.sleepGuard?.isAvailable == false)
        fixture.tick(3)
        fixture.power.simulateWillSleep()
        fixture.release()
        #expect(fixture.port.writes == [false, true])
    }

    @Test func releasingAfterARefusedShutDownRestoreTriesAgain() {
        let fixture = Fixture()
        fixture.power.simulateWillSleep()
        fixture.port.persistentWriteError = .requestFailed(kIOReturnNotResponding)
        fixture.sleepGuard?.shutDown()
        #expect(fixture.port.writes == [false])

        fixture.port.persistentWriteError = nil
        fixture.release()

        #expect(fixture.port.writes == [false, true])
    }

    // MARK: Availability

    @Test func availableNeedsASwitchablePortAndAnOpenPowerSource() {
        #expect(Fixture().sleepGuard?.isAvailable == true)

        let unswitchable = Fixture()
        unswitchable.port.isSwitchable = false
        #expect(unswitchable.sleepGuard?.isAvailable == false)

        let deaf = Fixture(powerSourceFails: true)
        #expect(deaf.sleepGuard?.isAvailable == false)
    }
}
