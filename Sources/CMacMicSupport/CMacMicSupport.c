// MacMic - Native macOS RGB control for HyperX QuadCast S
// Copyright (C) 2026 Andrii Lavreniuk
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, version 2 of the License ONLY.
// See LICENSE for the full license text.

#include "CMacMicSupport.h"

#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOCFPlugIn.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/usb/IOUSBLib.h>

IOReturn MacMicUSBControlRequest(uint64_t registryEntryID,
                                 uint8_t bmRequestType,
                                 uint8_t bRequest,
                                 uint16_t wValue,
                                 uint16_t wIndex,
                                 void *data,
                                 uint16_t length,
                                 uint32_t timeoutMS,
                                 uint32_t *bytesTransferred) {
    if (bytesTransferred != NULL) {
        *bytesTransferred = 0;
    }

    io_service_t service = IOServiceGetMatchingService(kIOMainPortDefault,
                                                       IORegistryEntryIDMatching(registryEntryID));
    if (service == IO_OBJECT_NULL) {
        return kIOReturnNoDevice;
    }

    IOCFPlugInInterface **plugIn = NULL;
    SInt32 score = 0;
    kern_return_t created = IOCreatePlugInInterfaceForService(service,
                                                              kIOUSBDeviceUserClientTypeID,
                                                              kIOCFPlugInInterfaceID,
                                                              &plugIn,
                                                              &score);
    IOObjectRelease(service);
    if (created != kIOReturnSuccess) {
        return created;
    }
    if (plugIn == NULL) {
        return kIOReturnNoResources;
    }

    IOUSBDeviceInterface182 **device = NULL;
    HRESULT queried = (*plugIn)->QueryInterface(plugIn,
                                                CFUUIDGetUUIDBytes(kIOUSBDeviceInterfaceID182),
                                                (LPVOID *)&device);
    (*plugIn)->Release(plugIn);
    if (queried != S_OK || device == NULL) {
        return kIOReturnUnsupported;
    }

    IOUSBDevRequestTO request = {
        .bmRequestType = bmRequestType,
        .bRequest = bRequest,
        .wValue = wValue,
        .wIndex = wIndex,
        .wLength = length,
        .pData = data,
        .wLenDone = 0,
        .noDataTimeout = timeoutMS,
        .completionTimeout = timeoutMS,
    };
    IOReturn result = (*device)->DeviceRequestTO(device, &request);
    if (bytesTransferred != NULL) {
        *bytesTransferred = request.wLenDone;
    }
    (*device)->Release(device);
    return result;
}
