// MacMic - Native macOS RGB control for HyperX QuadCast S
// Copyright (C) 2026 Andrii Lavreniuk
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, version 2 of the License ONLY.
// See LICENSE for the full license text.

import Foundation
import QuadcastKit

/// One parsed `macmic-cli port …` invocation.
enum PortCommand: Equatable {
    case status
    /// `on` / `off`.
    case setPowered(Bool)
}

let portUsage = """
    Usage:
      macmic-cli port status
      macmic-cli port off
      macmic-cli port on
    """

/// `nil` on anything but exactly one of `status`, `off`, `on`.
func parsePortCommand(_ arguments: [String]) -> PortCommand? {
    guard arguments.count == 1 else { return nil }
    switch arguments[0] {
    case "status": return .status
    case "off": return .setPowered(false)
    case "on": return .setPowered(true)
    default: return nil
    }
}

/// Three lines: the hub and port, whether the port may be switched (and
/// why not), and its power, e.g.
///
///     hub: 2109:2817 at 0x02120000, port 4
///     switchable: yes
///     power: on
///
/// `power` is `unknown` when there is no switchable port (it is not read
/// then) or the hub did not answer.
func formatPortStatus(_ search: MicPortSearch, isPowered: Bool?) -> String {
    let hub: String
    let switchable: String
    switch search {
    case let .found(port):
        hub = formatPort(port)
        switchable = "yes"
    case let .remembered(port):
        hub = formatPort(port) + " (remembered: the microphone is not on the bus)"
        switchable = "yes"
    case let .unavailable(obstacle):
        hub = obstaclePort(obstacle).map(formatPort) ?? "none found"
        switchable = "no (\(formatPortObstacle(obstacle)))"
    }
    let power = isPowered.map { $0 ? "on" : "off" } ?? "unknown"
    return "hub: \(hub)\nswitchable: \(switchable)\npower: \(power)"
}

func formatPortObstacle(_ obstacle: MicPortObstacle) -> String {
    switch obstacle {
    case .microphoneNotFound:
        return "no HyperX microphone on the USB bus"
    case .noSwitchableHub:
        return "no hub between the Mac and the microphone can switch a single port off"
    case .microphonesOnDifferentPorts:
        return "HyperX microphones sit behind different ports"
    case let .portIsShared(_, others):
        return "the port also feeds " + others.joined(separator: ", ")
    case let .usb3HubBelowPort(_, hub):
        return "\(hub) below the port may carry USB 3 devices that can't be seen from here"
    case let .extraHubBelowPort(_, hub):
        return "\(hub) between the port and the microphone may feed devices that don't show up on USB, such as chargers"
    case .deviceTreeUnreadable:
        return "a USB device could not be read, so the port's devices are unknown"
    }
}

/// `port off` / `port on` failing, for stderr.
func formatPortPowerError(_ error: MicPortPowerError) -> String {
    switch error {
    case .notSwitchable:
        return "port: no switchable port; nothing was changed"
    case let .requestFailed(code):
        return String(format: "port: the hub refused the request (IOReturn 0x%08x)", UInt32(bitPattern: code))
    case .notConfirmed:
        return "port: the hub accepted the request but does not report the port on"
    }
}

private func formatPort(_ port: MicPort) -> String {
    String(format: "%04x:%04x at 0x%08x, port %d", port.hubVendorID, port.hubProductID, port.hubLocationID, port.port)
}

private func obstaclePort(_ obstacle: MicPortObstacle) -> MicPort? {
    switch obstacle {
    case let .portIsShared(port, _), let .usb3HubBelowPort(port, _), let .extraHubBelowPort(port, _): return port
    case .microphoneNotFound, .noSwitchableHub, .microphonesOnDifferentPorts, .deviceTreeUnreadable: return nil
    }
}

/// Where `port off` leaves the port it switched, until a `port on` powers
/// it again. `port off` takes the mic off the bus, so the `port on` that
/// follows, a new process, has nothing else to find the port by.
let rememberedPortKey = "dev.alavreniuk.macmic.cli.micPort"

func saveRememberedPort(_ port: MicPort, to defaults: UserDefaults) {
    defaults.set([
        "hubLocationID": Int(port.hubLocationID),
        "hubVendorID": port.hubVendorID,
        "hubProductID": port.hubProductID,
        "port": port.port
    ], forKey: rememberedPortKey)
}

/// The hub's registry entry is not stored: it changes whenever the hub
/// re-enumerates, and the locator finds the hub again by location and ids.
func loadRememberedPort(from defaults: UserDefaults) -> MicPort? {
    guard let stored = defaults.dictionary(forKey: rememberedPortKey) as? [String: Int],
          let location = stored["hubLocationID"].flatMap(UInt32.init(exactly:)),
          let vendorID = stored["hubVendorID"], let productID = stored["hubProductID"],
          let port = stored["port"], (1...15).contains(port)
    else { return nil }
    return MicPort(hubEntryID: 0, hubLocationID: location, hubVendorID: vendorID, hubProductID: productID, port: port)
}

func forgetRememberedPort(in defaults: UserDefaults) {
    defaults.removeObject(forKey: rememberedPortKey)
}
