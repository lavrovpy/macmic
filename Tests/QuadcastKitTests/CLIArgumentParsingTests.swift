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
@testable import macmic_cli
@testable import QuadcastKit

@Suite struct CLIArgumentParsingTests {
    @Test func parseBrightnessReadsFlagValue() {
        #expect(parseBrightness(["FF0000", "--brightness", "0.5"]) == 0.5)
    }

    @Test func parseBrightnessDefaultsToOneWhenFlagMissing() {
        #expect(parseBrightness(["FF0000"]) == 1.0)
    }

    @Test func parseBrightnessDefaultsToOneWhenValueIsNotANumber() {
        #expect(parseBrightness(["FF0000", "--brightness", "bright"]) == 1.0)
    }

    @Test func parseSpeedReadsFlagValue() {
        #expect(parseSpeed(["--speed", "80"]) == 80)
    }

    @Test func parseSpeedDefaultsToFiftyWhenFlagMissing() {
        #expect(parseSpeed([]) == 50)
    }

    @Test func parseSpeedDefaultsToFiftyWhenValueIsNotANumber() {
        #expect(parseSpeed(["--speed", "fast"]) == 50)
    }

    @Test func colorArgumentsStripsFlagsAndTheirValues() {
        #expect(colorArguments(["FF0000", "--speed", "40", "00FF00"]) == ["FF0000", "00FF00"])
    }

    /// Regression test for the bug fixed in 3f6dc65: a flag's numeric value
    /// (e.g. `123456` in `--speed 123456`) is itself valid 6-digit hex and
    /// must not be misparsed as an extra color.
    @Test func colorArgumentsDoesNotTreatAFlagsHexLikeValueAsAColor() {
        #expect(colorArguments(["FF0000", "--speed", "123456", "--brightness", "1"]) == ["FF0000"])
    }

    @Test func colorArgumentsReturnsEmptyForNoPositionalArguments() {
        #expect(colorArguments(["--speed", "50", "--brightness", "1"]).isEmpty)
    }

    @Test func parseAudioCommandStatus() {
        #expect(parseAudioCommand(["status"]) == .status)
    }

    @Test func parseAudioCommandGainConvertsPercentToScalar() {
        #expect(parseAudioCommand(["gain", "40"]) == .setVolume(0.4, .input))
        #expect(parseAudioCommand(["gain", "0"]) == .setVolume(0, .input))
        #expect(parseAudioCommand(["gain", "100"]) == .setVolume(1, .input))
    }

    @Test func parseAudioCommandMonitorAndMonitorMute() {
        #expect(parseAudioCommand(["monitor", "25"]) == .setVolume(0.25, .output))
        #expect(parseAudioCommand(["monitor-mute", "on"]) == .setMuted(true, .output))
        #expect(parseAudioCommand(["monitor-mute", "off"]) == .setMuted(false, .output))
    }

    @Test func parseAudioCommandMuteOnOff() {
        #expect(parseAudioCommand(["mute", "on"]) == .setMuted(true, .input))
        #expect(parseAudioCommand(["mute", "off"]) == .setMuted(false, .input))
        #expect(parseAudioCommand(["mute", "ON"]) == .setMuted(true, .input))
    }

    @Test func parseAudioCommandRejectsUnknownVerbMissingValueAndExtraArguments() {
        #expect(parseAudioCommand([]) == nil)
        #expect(parseAudioCommand(["volume", "40"]) == nil)
        #expect(parseAudioCommand(["gain"]) == nil)
        #expect(parseAudioCommand(["mute"]) == nil)
        #expect(parseAudioCommand(["status", "now"]) == nil)
        #expect(parseAudioCommand(["gain", "40", "extra"]) == nil)
        #expect(parseAudioCommand(["gain", "101"]) == nil)
        #expect(parseAudioCommand(["mute", "yes"]) == nil)
    }

    @Test func parsePercentBounds() {
        #expect(parsePercent("0") == 0)
        #expect(parsePercent("100") == 1)
        #expect(parsePercent("50") == 0.5)
        #expect(parsePercent("101") == nil)
        #expect(parsePercent("-1") == nil)
        #expect(parsePercent("abc") == nil)
        #expect(parsePercent("50.5") == nil)
        #expect(parsePercent("") == nil)
    }

    @Test func parseOnOffIsStrict() {
        #expect(parseOnOff("on") == true)
        #expect(parseOnOff("off") == false)
        #expect(parseOnOff("Off") == false)
        #expect(parseOnOff("1") == nil)
        #expect(parseOnOff("yes") == nil)
        #expect(parseOnOff("") == nil)
    }

    @Test func parseAudioCommandTestDefaultsToTenSeconds() {
        #expect(parseAudioCommand(["test"]) == .test(seconds: 10))
        #expect(defaultTestSeconds == 10)
    }

    @Test func parseAudioCommandTestReadsSecondsOption() {
        #expect(parseAudioCommand(["test", "--seconds", "4"]) == .test(seconds: 4))
    }

    @Test func parseAudioCommandTestRejectsMalformedSeconds() {
        #expect(parseAudioCommand(["test", "--seconds"]) == nil)
        #expect(parseAudioCommand(["test", "--seconds", "0"]) == nil)
        #expect(parseAudioCommand(["test", "--seconds", "-3"]) == nil)
        #expect(parseAudioCommand(["test", "--seconds", "2.5"]) == nil)
        #expect(parseAudioCommand(["test", "--seconds", "ten"]) == nil)
        #expect(parseAudioCommand(["test", "5"]) == nil)
        #expect(parseAudioCommand(["test", "--seconds", "5", "extra"]) == nil)
        #expect(parseAudioCommand(["test", "--minutes", "5"]) == nil)
    }

    @Test func parseTestOptionsBounds() {
        #expect(parseTestOptions([]) == .test(seconds: 10))
        #expect(parseTestOptions(["--seconds", "1"]) == .test(seconds: 1))
        #expect(parseTestOptions(["--seconds", "600"]) == .test(seconds: 600))
        #expect(parseTestOptions(["--seconds", "0"]) == nil)
        #expect(parseTestOptions(["--seconds", ""]) == nil)
    }

    @Test func parseAudioCommandTestReadsRecordOption() {
        #expect(parseAudioCommand(["test", "--record", "3"]) == .testRecording(seconds: 3))
        #expect(parseAudioCommand(["test", "--record"]) == nil)
        #expect(parseAudioCommand(["test", "--record", "0"]) == nil)
        #expect(parseAudioCommand(["test", "--record", "x"]) == nil)
        #expect(parseAudioCommand(["test", "--record", "3", "--seconds", "5"]) == nil)
    }

    @Test func formatRecorderStateDescribesEveryPhase() {
        #expect(formatRecorderState(.idle(clipDuration: nil)) == "")
        #expect(formatRecorderState(.idle(clipDuration: 2)) == "")
        #expect(formatRecorderState(.recording(elapsed: 1.25)) == "recording 1.2 s")
        #expect(formatRecorderState(.playing(elapsed: 0.5, clipDuration: 3)) == "playing 0.5 / 3.0 s")
    }

    @Test func formatTestPhaseDescribesEveryPhase() {
        #expect(formatTestPhase(.stopped) == "stopped")
        #expect(formatTestPhase(.starting) == "starting…")
        #expect(formatTestPhase(.running(outputDeviceName: "AirPods Pro")) == "running: playing through AirPods Pro")
        #expect(formatTestPhase(.running(outputDeviceName: nil)) == "running: playing through default output")
        #expect(formatTestPhase(.failed(.microphoneAccessDenied)).hasPrefix("failed: microphone access denied"))
        #expect(formatTestPhase(.failed(.inputDeviceUnavailable)) == "failed: input device unavailable")
        #expect(formatTestPhase(.failed(.engineFailed("boom"))) == "failed: audio engine error: boom")
    }

    @Test func formatLevelMeterIsFixedWidthAndClamped() {
        #expect(formatLevelMeter(0) == "[....................]   0%")
        #expect(formatLevelMeter(0.4) == "[########............]  40%")
        #expect(formatLevelMeter(1) == "[####################] 100%")
        #expect(formatLevelMeter(1.7) == "[####################] 100%")
        #expect(formatLevelMeter(-0.2) == "[....................]   0%")
        #expect(formatLevelMeter(0.5, cells: 4) == "[##..]  50%")
        #expect(formatLevelMeter(0.3).count == formatLevelMeter(0.9).count)
    }

    @Test func formatAudioStatusListsBothDirections() {
        let text = formatAudioStatus(.sample)
        #expect(text == """
            input  (microphone): gain 68% (+2.1 dB), mute off
            output (monitoring): volume 81% (-12.1 dB), mute off
            """)
    }

    @Test func formatAudioStatusShowsNotFoundForAbsentDirection() {
        let snapshot = AudioDeviceSnapshot(
            input: AudioLevel(volume: 0.5, isMuted: true, decibels: nil),
            output: nil
        )
        #expect(formatAudioStatus(snapshot) == """
            input  (microphone): gain 50%, mute on
            output (monitoring): not found
            """)
        #expect(formatAudioStatus(.unavailable) == """
            input  (microphone): not found
            output (monitoring): not found
            """)
    }

    @Test func formatAudioStatusNamesTheDevice() {
        var snapshot = AudioDeviceSnapshot.sample
        snapshot.deviceName = "HyperX QuadCast S"
        #expect(formatAudioStatus(snapshot) == """
            device: HyperX QuadCast S
            input  (microphone): gain 68% (+2.1 dB), mute off
            output (monitoring): volume 81% (-12.1 dB), mute off
            """)
    }

    @Test func formatProbeResultShowsIDsRoleAndProductString() {
        let result = USBProbeResult(
            vendorID: 0x0951, productID: 0x171f, productName: "HyperX QuadCast S", ioReturn: kIOReturnSuccess
        )
        #expect(formatProbeResult(result) == "  0951:171f  lighting  HyperX QuadCast S  SET_REPORT(header) -> 0 (OK)")
    }

    @Test func formatProbeResultMarksMissingStringAndFailure() {
        let result = USBProbeResult(vendorID: 0x03f0, productID: 0x0294, productName: nil, ioReturn: kIOReturnError)
        let line = formatProbeResult(result)
        #expect(line.contains("03f0:0294"))
        #expect(line.contains("audio"))
        #expect(line.contains("(no product string)"))
        #expect(line.contains("(FAILED)"))
    }

    @Test func formatProbeResultMarksUncataloguedFunctionsAndBlankStrings() {
        let result = USBProbeResult(vendorID: 0x03f0, productID: 0x02b5, productName: "  ", ioReturn: kIOReturnError)
        #expect(formatProbeResult(result).hasPrefix("  03f0:02b5  unknown  (no product string)  "))
    }

    // MARK: port

    private static let dockPort = MicPort(
        hubEntryID: 0x1002ef43f, hubLocationID: 0x0212_0000, hubVendorID: 0x2109, hubProductID: 0x2817, port: 4
    )

    @Test func parsePortCommandAcceptsExactlyStatusOffAndOn() {
        #expect(parsePortCommand(["status"]) == .status)
        #expect(parsePortCommand(["off"]) == .setPowered(false))
        #expect(parsePortCommand(["on"]) == .setPowered(true))
    }

    @Test func parsePortCommandRejectsEverythingElse() {
        #expect(parsePortCommand([]) == nil)
        #expect(parsePortCommand(["toggle"]) == nil)
        #expect(parsePortCommand(["power", "off"]) == nil)
        #expect(parsePortCommand(["off", "4"]) == nil)
        #expect(parsePortCommand(["status", "now"]) == nil)
    }

    @Test func formatPortStatusShowsTheHubThePortAndItsPower() {
        #expect(formatPortStatus(.found(Self.dockPort), isPowered: true) == """
            hub: 2109:2817 at 0x02120000, port 4
            switchable: yes
            power: on
            """)
    }

    @Test func formatPortStatusMarksARememberedPort() {
        #expect(formatPortStatus(.remembered(Self.dockPort), isPowered: false) == """
            hub: 2109:2817 at 0x02120000, port 4 (remembered: the microphone is not on the bus)
            switchable: yes
            power: off
            """)
        #expect(formatPortStatus(.remembered(Self.dockPort), isPowered: nil).hasSuffix("power: unknown"))
    }

    @Test func formatPortStatusSaysWhyAPortIsNotSwitchable() {
        #expect(formatPortStatus(.unavailable(.microphoneNotFound), isPowered: nil) == """
            hub: none found
            switchable: no (no HyperX microphone on the USB bus)
            power: unknown
            """)
        #expect(formatPortStatus(.unavailable(.noSwitchableHub), isPowered: nil) == """
            hub: none found
            switchable: no (no hub between the Mac and the microphone can switch a single port off)
            power: unknown
            """)
        #expect(formatPortStatus(.unavailable(.microphonesOnDifferentPorts), isPowered: nil)
            .contains("switchable: no (HyperX microphones sit behind different ports)"))
    }

    @Test func formatPortStatusNamesThePortAndWhatElseItFeeds() {
        let shared = MicPortObstacle.portIsShared(Self.dockPort, with: ["Keychron V1 (3434:0311)", "USB Storage (0bda:0316)"])
        #expect(formatPortStatus(.unavailable(shared), isPowered: nil) == """
            hub: 2109:2817 at 0x02120000, port 4
            switchable: no (the port also feeds Keychron V1 (3434:0311), USB Storage (0bda:0316))
            power: unknown
            """)

        let usb3 = MicPortObstacle.usb3HubBelowPort(Self.dockPort, hub: "USB2.1 Hub (2109:2813)")
        #expect(formatPortStatus(.unavailable(usb3), isPowered: nil) == """
            hub: 2109:2817 at 0x02120000, port 4
            switchable: no (USB2.1 Hub (2109:2813) below the port may carry USB 3 devices that can't be seen from here)
            power: unknown
            """)
    }

    @Test func formatPortPowerErrorDescribesEveryFailure() {
        #expect(formatPortPowerError(.notSwitchable) == "port: no switchable port; nothing was changed")
        #expect(formatPortPowerError(.requestFailed(kIOReturnNotResponding))
            == "port: the hub refused the request (IOReturn 0xe00002ed)")
        #expect(formatPortPowerError(.notConfirmed)
            == "port: the hub accepted the request but does not report the port on")
    }

    @Test func rememberedPortRoundTripsWithoutTheRegistryEntry() {
        let testDefaults = TestDefaults()
        #expect(loadRememberedPort(from: testDefaults.defaults) == nil)

        saveRememberedPort(Self.dockPort, to: testDefaults.defaults)

        var expected = Self.dockPort
        expected.hubEntryID = 0
        #expect(loadRememberedPort(from: testDefaults.defaults) == expected)
    }

    @Test func rememberedPortIgnoresAMalformedEntry() {
        let testDefaults = TestDefaults()
        testDefaults.defaults.set(["hubLocationID": 0x0212_0000, "port": 4], forKey: rememberedPortKey)
        #expect(loadRememberedPort(from: testDefaults.defaults) == nil)
        testDefaults.defaults.set("0x02120000:4", forKey: rememberedPortKey)
        #expect(loadRememberedPort(from: testDefaults.defaults) == nil)
    }

    @Test func rememberedPortRejectsAPortNumberNoHubHas() {
        let testDefaults = TestDefaults()
        for port in [-1, 0, 16] {
            testDefaults.defaults.set(
                ["hubLocationID": 0x0212_0000, "hubVendorID": 0x2109, "hubProductID": 0x2817, "port": port],
                forKey: rememberedPortKey
            )
            #expect(loadRememberedPort(from: testDefaults.defaults) == nil)
        }
    }

    @Test func forgettingTheRememberedPortRemovesIt() {
        let testDefaults = TestDefaults()
        saveRememberedPort(Self.dockPort, to: testDefaults.defaults)
        forgetRememberedPort(in: testDefaults.defaults)
        #expect(loadRememberedPort(from: testDefaults.defaults) == nil)
    }

    @Test func formatPortStatusExplainsAnExtraHubAndAnUnreadableTree() {
        let extra = MicPortObstacle.extraHubBelowPort(Self.dockPort, hub: "USB Hub (1a40:0101)")
        #expect(formatPortStatus(.unavailable(extra), isPowered: nil) == """
            hub: 2109:2817 at 0x02120000, port 4
            switchable: no (USB Hub (1a40:0101) between the port and the microphone may feed devices that don't show up on USB, such as chargers)
            power: unknown
            """)
        #expect(formatPortStatus(.unavailable(.deviceTreeUnreadable), isPowered: nil)
            .contains("switchable: no (a USB device could not be read, so the port's devices are unknown)"))
    }
}
