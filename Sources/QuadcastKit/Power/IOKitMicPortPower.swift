// MacMic - Native macOS RGB control for HyperX QuadCast S
// Copyright (C) 2026 Andrii Lavreniuk
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, version 2 of the License ONLY.
// See LICENSE for the full license text.

import CMacMicSupport
import Foundation
import IOKit

/// The production `MicPortPower`: reads the USB device tree from the
/// IORegistry, lets `MicPortLocator` pick the port, and switches it with
/// USB hub class requests sent through `MacMicUSBControlRequest`.
///
/// Every cut searches again and goes only to a port `MicPortLocator` finds
/// the mic behind, so the safety rule is checked against the current tree
/// before each one. Hardware only; exercised through `macmic-cli port`.
public final class IOKitMicPortPower: MicPortPower {
    /// Requests run on the main thread (will-sleep must finish the cut
    /// before the system is let go); a hub answers in milliseconds, and
    /// every caller retries a request that times out.
    private static let requestTimeoutMS: UInt32 = 250
    private static let portPowerFeature: UInt16 = 8

    /// The port this object last switched off, until a power-on the hub
    /// confirms or `forgetSwitchedOffPort()`. The mic leaves the registry
    /// once its port is off, so this is the only way back to it.
    ///
    /// Warning: remember only a port that was switched off, and forget it
    /// at the confirmed power-on even though the mic needs about 0.6 s to
    /// return (a cut in that window finds no port; the next check catches
    /// it). A port kept longer may by then hold a charger or a USB 3-only
    /// device, neither of which the tree shows, so the locator would take
    /// it for empty and the guard would cut it.
    public private(set) var remembered: MicPort?

    /// By registry entry ID: a descriptor never changes for the life of
    /// its entry, and the will-sleep path should not wait on re-reading it.
    private var hubCharacteristics: [UInt64: USBHubCharacteristics] = [:]

    /// `remembered` seeds the search for a process that starts while the
    /// mic's port is already off (`macmic-cli port on`).
    public init(remembered: MicPort? = nil) {
        self.remembered = remembered
    }

    public var isSwitchable: Bool {
        search().port != nil
    }

    public var isPowered: Bool? {
        guard let port = recordedOrSearchedPort() else { return nil }
        return Self.readPower(port)
    }

    /// A cut goes only to a port the mic is on the bus behind now; a read or
    /// a power-on goes to the port that was cut, which is the one owed power
    /// even if the mic has since moved to another port.
    public func setPowered(_ powered: Bool) throws {
        let target = powered ? recordedOrSearchedPort() : microphonePort()
        guard let port = target else { throw MicPortPowerError.notSwitchable }
        // Hub class requests to a port: SetPortFeature (3) / ClearPortFeature (1).
        let result = MacMicUSBControlRequest(
            port.hubEntryID, 0x23, powered ? 3 : 1, Self.portPowerFeature, UInt16(port.port),
            nil, 0, Self.requestTimeoutMS, nil
        )
        guard result == kIOReturnSuccess else { throw MicPortPowerError.requestFailed(result) }
        guard powered else {
            remembered = port
            return
        }
        guard Self.readPower(port) == true else { throw MicPortPowerError.notConfirmed }
        remembered = nil
    }

    public func forgetSwitchedOffPort() {
        remembered = nil
    }

    private func microphonePort() -> MicPort? {
        if case let .found(port) = search() {
            return port
        }
        return nil
    }

    /// The recorded port under its hub's current registry entry (`nil`
    /// while that hub is gone), else the search's port. Finding a hub again
    /// needs no complete tree, so an unreadable device elsewhere doesn't
    /// block a restore.
    private func recordedOrSearchedPort() -> MicPort? {
        guard let recorded = remembered else { return search().port }
        guard let port = MicPortLocator.refreshed(recorded, in: Self.readNodes(failClosed: false) ?? []) else {
            return nil
        }
        remembered = port
        return port
    }

    /// Reads the tree and updates `remembered`.
    public func search() -> MicPortSearch {
        guard var nodes = Self.readNodes(failClosed: true) else { return .unavailable(.deviceTreeUnreadable) }
        let hubs = MicPortLocator.hubsAboveMicrophone(in: nodes)
        hubCharacteristics = hubCharacteristics.filter { hubs.contains($0.key) }
        for index in nodes.indices where hubs.contains(nodes[index].entryID) {
            let entryID = nodes[index].entryID
            if hubCharacteristics[entryID] == nil {
                hubCharacteristics[entryID] = Self.readHubCharacteristics(entryID: entryID)
            }
            nodes[index].hub = hubCharacteristics[entryID]
        }
        let search = MicPortLocator.locate(in: nodes, remembered: remembered)
        remembered = search.remembering(remembered)
        return search
    }

    /// GetPortStatus: bit 8 of the little-endian `wPortStatus` is port power.
    private static func readPower(_ port: MicPort) -> Bool? {
        var status = [UInt8](repeating: 0, count: 4)
        var transferred: UInt32 = 0
        let result = MacMicUSBControlRequest(
            port.hubEntryID, 0xA3, 0, 0, UInt16(port.port),
            &status, UInt16(status.count), requestTimeoutMS, &transferred
        )
        guard result == kIOReturnSuccess, transferred == status.count else { return nil }
        return status[1] & 0x01 != 0
    }

    private static func readHubCharacteristics(entryID: UInt64) -> USBHubCharacteristics? {
        var descriptor = [UInt8](repeating: 0, count: 16)
        var transferred: UInt32 = 0
        let result = MacMicUSBControlRequest(
            entryID, 0xA0, 6, 0x2900, 0,
            &descriptor, UInt16(descriptor.count), requestTimeoutMS, &transferred
        )
        guard result == kIOReturnSuccess else { return nil }
        return USBHubCharacteristics(descriptor: Array(descriptor.prefix(Int(transferred))))
    }

    /// Every USB device on every bus. With `failClosed`, `nil` when any of
    /// them can't be read: a device left out of the tree could be the one
    /// below the port. Otherwise the devices that could be read.
    /// One without ids gets 0, which no catalogue entry matches, so it
    /// counts as a foreign device.
    private static func readNodes(failClosed: Bool) -> [USBDeviceNode]? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(
            kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &iterator
        ) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }

        var nodes: [USBDeviceNode] = []
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            var entryID: UInt64 = 0
            var unmanaged: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryGetRegistryEntryID(service, &entryID) == KERN_SUCCESS,
                  IORegistryEntryCreateCFProperties(service, &unmanaged, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  let properties = unmanaged?.takeRetainedValue() as? [String: Any],
                  let locationID = (properties["locationID"] as? NSNumber)?.uint32Value
            else {
                if failClosed { return nil }
                continue
            }
            func number(_ key: String) -> Int {
                (properties[key] as? NSNumber)?.intValue ?? 0
            }
            nodes.append(USBDeviceNode(
                entryID: entryID, locationID: locationID,
                vendorID: number("idVendor"), productID: number("idProduct"),
                deviceClass: number("bDeviceClass"), usbVersion: number("bcdUSB"),
                name: properties["kUSBProductString"] as? String
            ))
        }
        // A registry change during the walk invalidates the iterator and
        // ends it early; the list would then be missing devices.
        return IOIteratorIsValid(iterator) != 0 || !failClosed ? nodes : nil
    }
}
