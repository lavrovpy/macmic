// MacMic - Native macOS RGB control for HyperX QuadCast S
// Copyright (C) 2026 Andrii Lavreniuk
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, version 2 of the License ONLY.
// See LICENSE for the full license text.

#ifndef CMACMICSUPPORT_H
#define CMACMICSUPPORT_H

#include <stdint.h>
#include <IOKit/IOReturn.h>

/// Sends one control request on the default pipe of the USB device whose
/// IORegistry entry ID is `registryEntryID`, through the IOUSBLib device
/// interface, without opening the device. `data` holds `length` bytes (sent
/// or received, by the direction bit of `bmRequestType`) and may be NULL when
/// `length` is 0. `bytesTransferred` may be NULL. Blocks for up to
/// `timeoutMS`.
///
/// Never replace this with an opened or seized device: a hub is owned by the
/// kernel hub driver (an exclusive open fails), and seizing one tears down
/// everything behind it.
IOReturn MacMicUSBControlRequest(uint64_t registryEntryID,
                                 uint8_t bmRequestType,
                                 uint8_t bRequest,
                                 uint16_t wValue,
                                 uint16_t wIndex,
                                 void *data,
                                 uint16_t length,
                                 uint32_t timeoutMS,
                                 uint32_t *bytesTransferred);

/// Exported by IOKit but absent from its public headers (IOPMLibPrivate.h;
/// what `pmset -g systemstate` prints). The current IOPMCapabilityBits.
uint32_t IOPMConnectionGetSystemCapabilities(void);

#endif
