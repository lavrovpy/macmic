// MacMic - Native macOS RGB control for HyperX QuadCast S
// Copyright (C) 2026 Andrii Lavreniuk
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, version 2 of the License ONLY.
// See LICENSE for the full license text.

import Foundation

/// What a hub's class descriptor says about its ports.
public struct USBHubCharacteristics: Equatable, Sendable {
    public var portCount: Int
    /// Each port's power can be switched on its own. A ganged hub switches
    /// all ports together, so it can't cut the mic alone.
    public var hasPerPortPowerSwitching: Bool

    public init(portCount: Int, hasPerPortPowerSwitching: Bool) {
        self.portCount = portCount
        self.hasPerPortPowerSwitching = hasPerPortPowerSwitching
    }

    /// Parses a USB 2.0 hub class descriptor (type `0x29`): byte 2 is the
    /// port count, bits 0-1 of byte 3 the power switching mode (1 = per
    /// port). `nil` for anything shorter than 9 bytes or of another type,
    /// which includes a USB 3 hub's `0x2A` descriptor.
    public init?(descriptor: [UInt8]) {
        guard descriptor.count >= 9, descriptor[1] == 0x29 else { return nil }
        self.init(portCount: Int(descriptor[2]), hasPerPortPowerSwitching: descriptor[3] & 0x03 == 0x01)
    }
}

/// One USB device as the IORegistry lists it. The tree is implied by the
/// `locationID`s; see `USBLocation`.
public struct USBDeviceNode: Equatable, Sendable {
    public var entryID: UInt64
    public var locationID: UInt32
    public var vendorID: Int
    public var productID: Int
    /// `bDeviceClass`; 9 is a hub.
    public var deviceClass: Int
    /// `bcdUSB`, e.g. `0x0200`.
    public var usbVersion: Int
    public var name: String?
    /// `nil` for a device that is not a hub, or a hub whose descriptor was
    /// not read.
    public var hub: USBHubCharacteristics?

    public init(
        entryID: UInt64, locationID: UInt32, vendorID: Int, productID: Int,
        deviceClass: Int, usbVersion: Int, name: String? = nil, hub: USBHubCharacteristics? = nil
    ) {
        self.entryID = entryID
        self.locationID = locationID
        self.vendorID = vendorID
        self.productID = productID
        self.deviceClass = deviceClass
        self.usbVersion = usbVersion
        self.name = name
        self.hub = hub
    }
}

/// A hub port, named so that it can be found again after the hub's registry
/// entry has been replaced.
public struct MicPort: Equatable, Sendable {
    /// The hub's IORegistry entry at the time of the search.
    public var hubEntryID: UInt64
    public var hubLocationID: UInt32
    public var hubVendorID: Int
    public var hubProductID: Int
    /// 1-based, as in the hub class requests' `wIndex`.
    public var port: Int

    public init(hubEntryID: UInt64, hubLocationID: UInt32, hubVendorID: Int, hubProductID: Int, port: Int) {
        self.hubEntryID = hubEntryID
        self.hubLocationID = hubLocationID
        self.hubVendorID = hubVendorID
        self.hubProductID = hubProductID
        self.port = port
    }
}

public enum MicPortObstacle: Equatable, Sendable {
    /// No catalogued USB function is on the bus and no remembered port is
    /// still valid.
    case microphoneNotFound
    /// No hub between the Mac and the mic switches single ports; a port on
    /// the Mac itself is this case too.
    case noSwitchableHub
    /// Catalogued functions sit behind different ports (two mics).
    case microphonesOnDifferentPorts
    /// The port also feeds the devices described in `with`.
    case portIsShared(MicPort, with: [String])
    /// A hub between the port and the mic may carry USB 3 devices, which
    /// enumerate under a separate hub and so can't be seen below the port.
    case usb3HubBelowPort(MicPort, hub: String)
    /// More than one hub sits between the port and the mic's functions.
    /// The QuadCast S brings its own; another one may feed chargers or
    /// lamps that draw power without enumerating, which no tree can show.
    /// `hub` is the one nearest the port.
    case extraHubBelowPort(MicPort, hub: String)
    /// A USB device's registry entry could not be read, so the tree may
    /// be missing a device below the port.
    case deviceTreeUnreadable
}

public enum MicPortSearch: Equatable, Sendable {
    /// The mic is on the bus behind this port, alone.
    case found(MicPort)
    /// The mic is not on the bus; this is the port the caller switched off
    /// while the mic was behind it, and nothing else has appeared there.
    case remembered(MicPort)
    case unavailable(MicPortObstacle)

    /// The port that may be switched, if any.
    public var port: MicPort? {
        switch self {
        case let .found(port), let .remembered(port): return port
        case .unavailable: return nil
        }
    }

    /// The port a caller that switched `previous` off goes on remembering
    /// after this search: `previous` itself, under the hub's current
    /// registry entry when the search stood in for it.
    ///
    /// Warning: a search never forgets the port; only a power-on the hub
    /// confirms or `forgetSwitchedOffPort()` does. Right after a cut the registry still lists the mic for
    /// a moment, so a `.found` then would drop the only way back to a port
    /// that is off.
    public func remembering(_ previous: MicPort?) -> MicPort? {
        if case let .remembered(port) = self {
            return port
        }
        return previous
    }
}

/// A `locationID`: the bus number in the top byte, then one nibble per
/// tier holding the port taken at that tier, zero-filled.
/// `0x02124100` = bus 2, port 1, port 2, port 4, port 1.
struct USBLocation: Equatable {
    let id: UInt32

    init(_ id: UInt32) {
        self.id = id
    }

    /// Tiers below the bus: the count of non-zero nibbles after the bus byte.
    var depth: Int {
        var depth = 0
        while depth < 6, nibble(depth) != 0 {
            depth += 1
        }
        return depth
    }

    /// The port of the hub at this location that leads to `descendant`;
    /// `nil` when `descendant` is not below this location.
    func port(toward descendant: USBLocation) -> Int? {
        let depth = self.depth
        guard (1...5).contains(depth) else { return nil }
        let pathShift = UInt32(4 * (6 - depth))
        guard id >> pathShift == descendant.id >> pathShift else { return nil }
        let port = descendant.nibble(depth)
        return port == 0 ? nil : Int(port)
    }

    private func nibble(_ tier: Int) -> UInt32 {
        (id >> UInt32(4 * (5 - tier))) & 0xF
    }
}

/// Decides which hub port may be switched to take the mic off the bus.
///
/// Safety rule: the answer is only ever a port whose whole subtree is the
/// mic — catalogued USB functions and at most one USB 2 hub above them,
/// which on the Kingston QuadCast S is the mic's own. Anything else below
/// the port makes it unavailable, because cutting the port's power would
/// cut that device too. A tree can't tell the mic's own hub from an
/// external one, so a mic without a hub of its own, behind one external
/// hub, would pass; no catalogued model is known to lack one.
public enum MicPortLocator {
    static let hubDeviceClass = 9
    /// The first `bcdUSB` a USB 3 hub's high-speed half reports.
    static let firstUSB3CapableVersion = 0x0210

    /// `remembered` is the port the caller switched off. Once the mic's port
    /// is off the mic is gone from `nodes`, so the remembered port stands in
    /// for it for as long as its hub is still there and the port is empty.
    public static func locate(in nodes: [USBDeviceNode], remembered: MicPort? = nil) -> MicPortSearch {
        let microphones = nodes.filter(isMicrophone)
        guard !microphones.isEmpty else {
            return revalidated(remembered, in: nodes).map(MicPortSearch.remembered)
                ?? .unavailable(.microphoneNotFound)
        }

        var located: MicPort?
        for microphone in microphones {
            guard let port = nearestSwitchablePort(above: microphone, in: nodes) else {
                return .unavailable(.noSwitchableHub)
            }
            if let located, located != port {
                return .unavailable(.microphonesOnDifferentPorts)
            }
            located = port
        }
        guard let port = located else { return .unavailable(.microphoneNotFound) }

        var others: [String] = []
        var hubsToMicrophone: [USBDeviceNode] = []
        for node in devices(below: port, in: nodes) where !isMicrophone(node) {
            guard leadsToMicrophone(node, among: microphones) else {
                others.append(describe(node))
                continue
            }
            if node.usbVersion >= firstUSB3CapableVersion {
                return .unavailable(.usb3HubBelowPort(port, hub: describe(node)))
            }
            hubsToMicrophone.append(node)
        }
        guard others.isEmpty else { return .unavailable(.portIsShared(port, with: others)) }
        if hubsToMicrophone.count > 1,
           let nearest = hubsToMicrophone.min(by: { USBLocation($0.locationID).depth < USBLocation($1.locationID).depth }) {
            return .unavailable(.extraHubBelowPort(port, hub: describe(nearest)))
        }
        return .found(port)
    }

    /// The hubs whose `USBDeviceNode.hub` `locate` reads: every hub above a
    /// catalogued function. Lets the caller fetch only those descriptors.
    public static func hubsAboveMicrophone(in nodes: [USBDeviceNode]) -> Set<UInt64> {
        let microphones = nodes.filter(isMicrophone)
        return Set(nodes.filter { leadsToMicrophone($0, among: microphones) }.map(\.entryID))
    }

    private static func isMicrophone(_ node: USBDeviceNode) -> Bool {
        QuadcastCatalog.function(vendorID: node.vendorID, productID: node.productID) != nil
    }

    private static func leadsToMicrophone(_ node: USBDeviceNode, among microphones: [USBDeviceNode]) -> Bool {
        guard node.deviceClass == hubDeviceClass else { return false }
        let location = USBLocation(node.locationID)
        return microphones.contains { location.port(toward: USBLocation($0.locationID)) != nil }
    }

    private static func nearestSwitchablePort(above microphone: USBDeviceNode, in nodes: [USBDeviceNode]) -> MicPort? {
        let location = USBLocation(microphone.locationID)
        let hubsNearestFirst = nodes
            .filter { leadsToMicrophone($0, among: [microphone]) }
            .sorted { USBLocation($0.locationID).depth > USBLocation($1.locationID).depth }
        for hub in hubsNearestFirst {
            guard let characteristics = hub.hub, characteristics.hasPerPortPowerSwitching,
                  let port = USBLocation(hub.locationID).port(toward: location),
                  port <= characteristics.portCount
            else { continue }
            return MicPort(
                hubEntryID: hub.entryID, hubLocationID: hub.locationID,
                hubVendorID: hub.vendorID, hubProductID: hub.productID, port: port
            )
        }
        return nil
    }

    private static func devices(below port: MicPort, in nodes: [USBDeviceNode]) -> [USBDeviceNode] {
        let hub = USBLocation(port.hubLocationID)
        return nodes.filter { hub.port(toward: USBLocation($0.locationID)) == port.port }
    }

    /// `port` under its hub's current registry entry, found by location and
    /// ids; `nil` while that hub is not in `nodes`. Says nothing about what
    /// is below the port, so it may only aim a read or a power-on.
    public static func refreshed(_ port: MicPort, in nodes: [USBDeviceNode]) -> MicPort? {
        guard let hub = nodes.first(where: {
            $0.locationID == port.hubLocationID
                && $0.vendorID == port.hubVendorID && $0.productID == port.hubProductID
        }) else { return nil }
        var port = port
        port.hubEntryID = hub.entryID
        return port
    }

    private static func revalidated(_ remembered: MicPort?, in nodes: [USBDeviceNode]) -> MicPort? {
        guard let remembered, let port = refreshed(remembered, in: nodes),
              devices(below: port, in: nodes).isEmpty
        else { return nil }
        return port
    }

    private static func describe(_ node: USBDeviceNode) -> String {
        let trimmed = node.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let name = trimmed.isEmpty ? "unnamed device" : trimmed
        return String(format: "%@ (%04x:%04x)", name, node.vendorID, node.productID)
    }
}
