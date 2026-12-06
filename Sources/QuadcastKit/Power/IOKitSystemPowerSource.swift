// MacMic - Native macOS RGB control for HyperX QuadCast S
// Copyright (C) 2026 Andrii Lavreniuk
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, version 2 of the License ONLY.
// See LICENSE for the full license text.

import CMacMicSupport
import Dispatch
import Foundation
import IOKit
import IOKit.pwr_mgt

/// The production `SystemPowerSource`, over `IORegisterForSystemPower`.
/// `NSWorkspace`'s sleep/wake notifications can't replace it: they say
/// nothing about dark wakes. Open and close on main. Hardware only.
public final class IOKitSystemPowerSource: SystemPowerSource {
    public var onWillSleep: (() -> Void)?
    public var onHasPoweredOn: (() -> Void)?

    // IOMessage.h builds these with a macro Swift does not import:
    // iokit_common_msg(0x270), (0x280) and (0x300).
    private static let canSystemSleep: UInt32 = 0xE000_0270
    private static let systemWillSleep: UInt32 = 0xE000_0280
    private static let systemHasPoweredOn: UInt32 = 0xE000_0300

    /// `kIOPMCapabilityVideo`. Measured 2026-11-10: capabilities are `0x1f`
    /// in a full wake and `0x39` in a dark wake.
    private static let graphicsCapability: UInt32 = 0x2

    private var rootPort: io_connect_t = 0
    private var notificationPort: IONotificationPortRef?
    private var notifier: io_object_t = 0

    public init() {}

    deinit {
        close()
    }

    public var isFullWake: Bool {
        IOPMConnectionGetSystemCapabilities() & Self.graphicsCapability != 0
    }

    public func open() throws {
        guard rootPort == 0 else { return }
        var port: IONotificationPortRef?
        let root = IORegisterForSystemPower(
            Unmanaged.passUnretained(self).toOpaque(), &port,
            { context, _, messageType, argument in
                guard let context else { return }
                Unmanaged<IOKitSystemPowerSource>.fromOpaque(context).takeUnretainedValue()
                    .handle(messageType, argument)
            },
            &notifier
        )
        guard root != 0, let port else { throw SystemPowerSourceError.registrationFailed }
        rootPort = root
        notificationPort = port
        IONotificationPortSetDispatchQueue(port, .main)
    }

    public func close() {
        guard rootPort != 0 else { return }
        IODeregisterForSystemPower(&notifier)
        IOServiceClose(rootPort)
        if let notificationPort {
            IONotificationPortDestroy(notificationPort)
        }
        rootPort = 0
        notificationPort = nil
        notifier = 0
    }

    /// Both sleep messages must be answered with `IOAllowPowerChange`, or
    /// the system stalls for 30 s before sleeping anyway. Will-sleep is
    /// answered only after the handler has returned: the system may sleep
    /// the moment it is.
    private func handle(_ messageType: UInt32, _ argument: UnsafeMutableRawPointer?) {
        switch messageType {
        case Self.canSystemSleep:
            IOAllowPowerChange(rootPort, Int(bitPattern: argument))
        case Self.systemWillSleep:
            onWillSleep?()
            IOAllowPowerChange(rootPort, Int(bitPattern: argument))
        case Self.systemHasPoweredOn:
            onHasPoweredOn?()
        default:
            break
        }
    }
}
