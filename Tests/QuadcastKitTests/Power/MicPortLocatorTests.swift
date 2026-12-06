// MacMic - Native macOS RGB control for HyperX QuadCast S
// Copyright (C) 2026 Andrii Lavreniuk
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, version 2 of the License ONLY.
// See LICENSE for the full license text.

import Foundation
import Testing
@testable import QuadcastKit

/// `MicPortLocator` against USB trees written as `locationID`s. `dock` has
/// the shape, the hubs and the mic of the tree measured on 2026-11-10
/// (CLAUDE.md Hardware notes); the other devices' ids are placeholders.
@Suite struct MicPortLocatorTests {
    private static let dockHubID: UInt64 = 20
    private static let dockPort = MicPort(
        hubEntryID: dockHubID, hubLocationID: 0x0212_0000, hubVendorID: 0x2109, hubProductID: 0x2817, port: 4
    )

    private static let dock: [USBDeviceNode] = [
        hub(0x0210_0000, id: 10, 0x2109, 0x2822, ports: 5, perPort: true, usb: 0x0210),
        device(0x0214_0000, id: 11, 0x3434, 0x0311, "Keychron V1"),
        hub(0x0212_0000, id: dockHubID, 0x2109, 0x2817, ports: 5, perPort: true, usb: 0x0210),
        hub(0x0212_2000, id: 21, ports: 4, perPort: false),
        device(0x0212_2400, id: 22, 0x31b2, 0x0011, "KT USB Audio"),
        device(0x0212_1000, id: 23, 0x045e, 0x0840, "Microsoft Modern Webcam"),
        hub(0x0212_4000, id: 30, 0x214b, 0x7250, ports: 4, perPort: false),
        device(0x0212_4400, id: 31, 0x0951, 0x171d, "HyperX QuadCast S"),
        device(0x0212_4100, id: 32, 0x0951, 0x171f, "HyperX QuadCast S"),
        hub(0x0220_0000, id: 40, 0x2109, 0x0822, ports: 4, perPort: true, usb: 0x0320),
        device(0x0222_2000, id: 41, 0x0bda, 0x0316, "USB Storage")
    ]

    private static func hub(
        _ location: UInt32, id: UInt64, _ vendorID: Int = 0x05e3, _ productID: Int = 0x0608,
        ports: Int, perPort: Bool, usb: Int = 0x0200
    ) -> USBDeviceNode {
        USBDeviceNode(
            entryID: id, locationID: location, vendorID: vendorID, productID: productID,
            deviceClass: 9, usbVersion: usb, name: "USB Hub",
            hub: USBHubCharacteristics(portCount: ports, hasPerPortPowerSwitching: perPort)
        )
    }

    private static func device(
        _ location: UInt32, id: UInt64, _ vendorID: Int, _ productID: Int, _ name: String?
    ) -> USBDeviceNode {
        USBDeviceNode(
            entryID: id, locationID: location, vendorID: vendorID, productID: productID,
            deviceClass: 0, usbVersion: 0x0200, name: name
        )
    }

    private static func microphone(_ location: UInt32, id: UInt64, _ productID: Int = 0x171f) -> USBDeviceNode {
        device(location, id: id, 0x0951, productID, "HyperX QuadCast S")
    }

    // MARK: Location arithmetic

    @Test func depthCountsThePortsTakenBelowTheBus() {
        #expect(USBLocation(0x0200_0000).depth == 0)
        #expect(USBLocation(0x0210_0000).depth == 1)
        #expect(USBLocation(0x0212_0000).depth == 2)
        #expect(USBLocation(0x0212_4100).depth == 4)
        #expect(USBLocation(0x0212_4123).depth == 6)
    }

    @Test func portTowardADescendantIsTheNibbleBelowTheHub() {
        let hub = USBLocation(0x0212_0000)
        #expect(hub.port(toward: USBLocation(0x0212_4000)) == 4)
        #expect(hub.port(toward: USBLocation(0x0212_4100)) == 4)
        #expect(hub.port(toward: USBLocation(0x0212_2400)) == 2)
        #expect(USBLocation(0x0210_0000).port(toward: USBLocation(0x021f_0000)) == 15)
    }

    @Test func portTowardIsNilForAnythingNotBelowTheHub() {
        let hub = USBLocation(0x0212_0000)
        #expect(hub.port(toward: hub) == nil)
        #expect(hub.port(toward: USBLocation(0x0210_0000)) == nil)
        #expect(hub.port(toward: USBLocation(0x0214_0000)) == nil)
        #expect(hub.port(toward: USBLocation(0x0222_4000)) == nil)
        #expect(hub.port(toward: USBLocation(0x0112_4000)) == nil)
        #expect(USBLocation(0x0200_0000).port(toward: USBLocation(0x0210_0000)) == nil)
        #expect(USBLocation(0x0212_4123).port(toward: USBLocation(0x0212_4123)) == nil)
    }

    // MARK: Finding the port

    @Test func findsTheNearestPerPortHubAndItsPortTowardTheMic() {
        #expect(MicPortLocator.locate(in: Self.dock) == .found(Self.dockPort))
    }

    @Test func aGangedHubIsPassedOverForAPerPortHubFurtherUp() {
        let nodes = [
            Self.hub(0x0110_0000, id: 1, ports: 4, perPort: true),
            Self.hub(0x0113_0000, id: 2, ports: 4, perPort: false),
            Self.microphone(0x0113_2000, id: 3)
        ]
        #expect(MicPortLocator.locate(in: nodes) == .found(
            MicPort(hubEntryID: 1, hubLocationID: 0x0110_0000, hubVendorID: 0x05e3, hubProductID: 0x0608, port: 3)
        ))
    }

    @Test func hpFunctionsAreRecognisedThroughTheCatalog() {
        let nodes = [
            Self.hub(0x0110_0000, id: 1, ports: 4, perPort: true),
            Self.hub(0x0112_0000, id: 2, ports: 2, perPort: false),
            Self.device(0x0112_1000, id: 3, 0x03f0, 0x028c, nil),
            Self.device(0x0112_2000, id: 4, 0x03f0, 0x0294, nil)
        ]
        #expect(MicPortLocator.locate(in: nodes).port?.port == 2)
    }

    @Test func hubsAboveMicrophoneAreTheOnesWhoseDescriptorsAreNeeded() {
        #expect(MicPortLocator.hubsAboveMicrophone(in: Self.dock) == [10, Self.dockHubID, 30])
        #expect(MicPortLocator.hubsAboveMicrophone(in: [Self.hub(0x0110_0000, id: 1, ports: 4, perPort: true)]).isEmpty)
    }

    // MARK: Nothing switchable

    @Test func noMicrophoneIsNotFound() {
        let nodes = Self.dock.filter { $0.vendorID != 0x0951 }
        #expect(MicPortLocator.locate(in: nodes) == .unavailable(.microphoneNotFound))
        #expect(MicPortLocator.locate(in: []) == .unavailable(.microphoneNotFound))
    }

    @Test func aMicOnThePortOfTheMacItselfHasNoSwitchableHub() {
        let nodes = [Self.microphone(0x0110_0000, id: 1)]
        #expect(MicPortLocator.locate(in: nodes) == .unavailable(.noSwitchableHub))
    }

    @Test func onlyGangedHubsAboveTheMicIsNoSwitchableHub() {
        let nodes = [
            Self.hub(0x0110_0000, id: 1, ports: 4, perPort: false),
            Self.hub(0x0112_0000, id: 2, ports: 4, perPort: false),
            Self.microphone(0x0112_1000, id: 3)
        ]
        #expect(MicPortLocator.locate(in: nodes) == .unavailable(.noSwitchableHub))
    }

    @Test func aHubWhoseDescriptorWasNotReadIsNotSwitchable() {
        var hub = Self.hub(0x0110_0000, id: 1, ports: 4, perPort: true)
        hub.hub = nil
        #expect(MicPortLocator.locate(in: [hub, Self.microphone(0x0112_0000, id: 2)]) == .unavailable(.noSwitchableHub))
    }

    @Test func aPortNumberTheHubDoesNotHaveIsNotUsed() {
        let nodes = [
            Self.hub(0x0110_0000, id: 1, ports: 4, perPort: true),
            Self.microphone(0x0115_0000, id: 2)
        ]
        #expect(MicPortLocator.locate(in: nodes) == .unavailable(.noSwitchableHub))
    }

    @Test func aHubOnAnotherBusOrBranchIsNotAnAncestor() {
        let nodes = [
            Self.hub(0x0210_0000, id: 1, ports: 4, perPort: true),
            Self.hub(0x0120_0000, id: 2, ports: 4, perPort: true),
            Self.microphone(0x0112_0000, id: 3)
        ]
        #expect(MicPortLocator.locate(in: nodes) == .unavailable(.noSwitchableHub))
    }

    @Test func twoMicsBehindDifferentPortsAreNotSwitched() {
        let nodes = [
            Self.hub(0x0110_0000, id: 1, ports: 4, perPort: true),
            Self.microphone(0x0111_0000, id: 2),
            Self.microphone(0x0112_0000, id: 3)
        ]
        #expect(MicPortLocator.locate(in: nodes) == .unavailable(.microphonesOnDifferentPorts))
    }

    // MARK: Safety rule

    @Test func anotherDeviceBelowThePortMakesItUnavailable() {
        let nodes = Self.dock + [Self.device(0x0212_4200, id: 50, 0x3434, 0x0311, "Keychron V1")]
        #expect(MicPortLocator.locate(in: nodes) == .unavailable(
            .portIsShared(Self.dockPort, with: ["Keychron V1 (3434:0311)"])
        ))
    }

    @Test func aGangedHubSharedWithOtherDevicesMakesThePortAboveItUnavailable() {
        let nodes = [
            Self.hub(0x0110_0000, id: 1, ports: 4, perPort: true),
            Self.hub(0x0113_0000, id: 2, ports: 4, perPort: false),
            Self.microphone(0x0113_2000, id: 3),
            Self.device(0x0113_4000, id: 4, 0x046d, 0xc52b, "  "),
            Self.device(0x0113_1000, id: 5, 0x0781, 0x5581, nil)
        ]
        let port = MicPort(hubEntryID: 1, hubLocationID: 0x0110_0000, hubVendorID: 0x05e3, hubProductID: 0x0608, port: 3)
        #expect(MicPortLocator.locate(in: nodes) == .unavailable(
            .portIsShared(port, with: ["unnamed device (046d:c52b)", "unnamed device (0781:5581)"])
        ))
    }

    @Test func aHubBelowThePortThatDoesNotLeadToTheMicCountsAsAnotherDevice() {
        let nodes = [
            Self.hub(0x0110_0000, id: 1, ports: 4, perPort: true),
            Self.hub(0x0113_0000, id: 2, ports: 4, perPort: false),
            Self.microphone(0x0113_2000, id: 3),
            Self.hub(0x0113_3000, id: 4, 0x1a40, 0x0101, ports: 4, perPort: false)
        ]
        guard case let .unavailable(.portIsShared(_, others)) = MicPortLocator.locate(in: nodes) else {
            Issue.record("expected the port to be reported as shared")
            return
        }
        #expect(others == ["USB Hub (1a40:0101)"])
    }

    @Test func aUSB3HubBetweenThePortAndTheMicMakesItUnavailable() {
        let nodes = [
            Self.hub(0x0110_0000, id: 1, ports: 4, perPort: true),
            Self.hub(0x0113_0000, id: 2, 0x2109, 0x2813, ports: 4, perPort: false, usb: 0x0210),
            Self.microphone(0x0113_2000, id: 3)
        ]
        let port = MicPort(hubEntryID: 1, hubLocationID: 0x0110_0000, hubVendorID: 0x05e3, hubProductID: 0x0608, port: 3)
        #expect(MicPortLocator.locate(in: nodes) == .unavailable(.usb3HubBelowPort(port, hub: "USB Hub (2109:2813)")))
    }

    @Test func aSecondHubBetweenThePortAndTheMicMakesItUnavailable() {
        // An external USB 2 hub with the mic behind it: a charger on one of
        // its other ports would not show up, so the port above it is out.
        let nodes = [
            Self.hub(0x0110_0000, id: 1, ports: 4, perPort: true),
            Self.hub(0x0113_0000, id: 2, 0x1a40, 0x0101, ports: 4, perPort: false),
            Self.hub(0x0113_2000, id: 3, 0x214b, 0x7250, ports: 4, perPort: false),
            Self.microphone(0x0113_2100, id: 4),
            Self.microphone(0x0113_2400, id: 5, 0x171d)
        ]
        let port = MicPort(hubEntryID: 1, hubLocationID: 0x0110_0000, hubVendorID: 0x05e3, hubProductID: 0x0608, port: 3)
        #expect(MicPortLocator.locate(in: nodes) == .unavailable(.extraHubBelowPort(port, hub: "USB Hub (1a40:0101)")))
    }

    @Test func theMicsOwnHubAloneBelowThePortIsAllowed() {
        #expect(MicPortLocator.locate(in: Self.dock) == .found(Self.dockPort))
    }

    @Test func theSwitchedHubItselfMayBeAUSB3Hub() {
        let nodes = [
            Self.hub(0x0110_0000, id: 1, ports: 4, perPort: true, usb: 0x0210),
            Self.microphone(0x0113_0000, id: 2)
        ]
        #expect(MicPortLocator.locate(in: nodes).port?.port == 3)
    }

    // MARK: Remembered port

    @Test func aRememberedPortStandsInOnceTheMicIsOffTheBus() {
        let withoutMic = Self.dock.filter { ![30, 31, 32].contains($0.entryID) }
        #expect(MicPortLocator.locate(in: withoutMic, remembered: Self.dockPort) == .remembered(Self.dockPort))
    }

    @Test func aRememberedPortFollowsItsHubToANewRegistryEntry() {
        var nodes = Self.dock.filter { ![30, 31, 32].contains($0.entryID) }
        let index = nodes.firstIndex { $0.entryID == Self.dockHubID }!
        nodes[index].entryID = 99
        var expected = Self.dockPort
        expected.hubEntryID = 99
        #expect(MicPortLocator.locate(in: nodes, remembered: Self.dockPort) == .remembered(expected))
    }

    @Test func aRememberedPortIsDroppedWhenSomethingElseAppearsBehindIt() {
        let nodes = Self.dock.filter { ![30, 31, 32].contains($0.entryID) }
            + [Self.device(0x0212_4000, id: 60, 0x0781, 0x5581, "Flash Drive")]
        #expect(MicPortLocator.locate(in: nodes, remembered: Self.dockPort) == .unavailable(.microphoneNotFound))
    }

    @Test func aRememberedPortIsDroppedWhileOnlyTheMicsOwnHubIsBack() {
        let nodes = Self.dock.filter { ![31, 32].contains($0.entryID) }
        #expect(MicPortLocator.locate(in: nodes, remembered: Self.dockPort) == .unavailable(.microphoneNotFound))
    }

    @Test func aRememberedPortIsDroppedWhenItsHubIsGone() {
        let nodes = Self.dock.filter { ![Self.dockHubID, 30, 31, 32].contains($0.entryID) }
        #expect(MicPortLocator.locate(in: nodes, remembered: Self.dockPort) == .unavailable(.microphoneNotFound))

        var replaced = Self.dock.filter { ![30, 31, 32].contains($0.entryID) }
        let index = replaced.firstIndex { $0.entryID == Self.dockHubID }!
        replaced[index].productID = 0x0608
        #expect(MicPortLocator.locate(in: replaced, remembered: Self.dockPort) == .unavailable(.microphoneNotFound))
    }

    @Test func aMicOnTheBusOverridesTheRememberedPort() {
        let moved = Self.dock.filter { ![30, 31, 32].contains($0.entryID) } + [Self.microphone(0x0130_0000, id: 70)]
        #expect(MicPortLocator.locate(in: moved, remembered: Self.dockPort) == .unavailable(.noSwitchableHub))
        #expect(MicPortLocator.locate(in: Self.dock, remembered: Self.dockPort) == .found(Self.dockPort))
    }

    @Test func refreshedFindsTheHubAgainWhateverIsBelowThePort() {
        var nodes = Self.dock
        let index = nodes.firstIndex { $0.entryID == Self.dockHubID }!
        nodes[index].entryID = 99
        var expected = Self.dockPort
        expected.hubEntryID = 99
        #expect(MicPortLocator.refreshed(Self.dockPort, in: nodes) == expected)
        #expect(MicPortLocator.refreshed(Self.dockPort, in: nodes.filter { $0.entryID != 99 }) == nil)
    }

    @Test func aSearchNeverForgetsASwitchedOffPort() {
        var moved = Self.dockPort
        moved.hubEntryID = 99
        #expect(MicPortSearch.remembered(moved).remembering(Self.dockPort) == moved)
        #expect(MicPortSearch.unavailable(.microphoneNotFound).remembering(Self.dockPort) == Self.dockPort)
        #expect(MicPortSearch.unavailable(.deviceTreeUnreadable).remembering(Self.dockPort) == Self.dockPort)
        // Right after a cut the registry still lists the mic for a moment.
        #expect(MicPortSearch.found(Self.dockPort).remembering(Self.dockPort) == Self.dockPort)
        #expect(MicPortSearch.unavailable(.noSwitchableHub).remembering(Self.dockPort) == Self.dockPort)
        #expect(MicPortSearch.found(Self.dockPort).remembering(nil) == nil)
    }

    // MARK: Hub descriptor

    @Test func hubDescriptorGivesPortCountAndPowerSwitchingMode() {
        let perPort = USBHubCharacteristics(descriptor: [0x09, 0x29, 0x05, 0x09, 0x00, 0x32, 0x64, 0x00, 0xff])
        #expect(perPort == USBHubCharacteristics(portCount: 5, hasPerPortPowerSwitching: true))

        let ganged = USBHubCharacteristics(descriptor: [0x09, 0x29, 0x04, 0xe0, 0x00, 0x32, 0x64, 0x00, 0xff])
        #expect(ganged == USBHubCharacteristics(portCount: 4, hasPerPortPowerSwitching: false))

        let noSwitching = USBHubCharacteristics(descriptor: [0x09, 0x29, 0x04, 0x02, 0x00, 0x32, 0x64, 0x00, 0xff])
        #expect(noSwitching?.hasPerPortPowerSwitching == false)
    }

    @Test func hubDescriptorRejectsShortOrForeignDescriptors() {
        #expect(USBHubCharacteristics(descriptor: []) == nil)
        #expect(USBHubCharacteristics(descriptor: [0x09, 0x29, 0x05, 0x09, 0x00, 0x32, 0x64, 0x00]) == nil)
        #expect(USBHubCharacteristics(descriptor: [0x0c, 0x2a, 0x04, 0x09, 0x00, 0x32, 0x64, 0x00, 0xff, 0, 0, 0]) == nil)
    }
}
