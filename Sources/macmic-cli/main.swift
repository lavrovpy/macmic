// MacMic - Native macOS RGB control for HyperX QuadCast S
// Copyright (C) 2026 Andrii Lavreniuk
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, version 2 of the License ONLY.
// See LICENSE for the full license text.

import Dispatch
import Foundation
import QuadcastKit

let usage = """
    macmic-cli \(QuadcastKitInfo.version)

    Usage:
      macmic-cli solid <hex> [--brightness N]
      macmic-cli cycle [--speed N]
      macmic-cli blink <hex>...
      macmic-cli probe
      macmic-cli audio status
      macmic-cli audio gain <0-100>
      macmic-cli audio mute on|off
      macmic-cli audio monitor <0-100>
      macmic-cli audio monitor-mute on|off
      macmic-cli audio test [--seconds N]
      macmic-cli port status
      macmic-cli port off
      macmic-cli port on
    """

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

/// Opens the transport and gives the async device-matching notification a
/// moment to enumerate already-connected HyperX USB functions before we act
/// on them.
func openAndWaitForEnumeration() -> IOUSBHostTransport {
    let transport = IOUSBHostTransport()
    do {
        try transport.open()
    } catch {
        fail("failed to open USB host transport: \(error)")
    }
    Thread.sleep(forTimeInterval: 0.3)
    return transport
}

/// Opens the Core Audio control. Unlike `openAndWaitForEnumeration`, no
/// sleep is needed: `CoreAudioDeviceControl.open()` scans the HAL device
/// list synchronously, so `snapshot` is valid as soon as this returns.
func openAudioControl() -> CoreAudioDeviceControl {
    let control = CoreAudioDeviceControl()
    do {
        try control.open()
    } catch {
        fail("failed to open Core Audio control: \(error)")
    }
    return control
}

func parseBrightness(_ arguments: [String]) -> Double {
    guard let index = arguments.firstIndex(of: "--brightness"), index + 1 < arguments.count,
          let value = Double(arguments[index + 1]) else {
        return 1.0
    }
    return value
}

func parseSpeed(_ arguments: [String]) -> Int {
    guard let index = arguments.firstIndex(of: "--speed"), index + 1 < arguments.count,
          let value = Int(arguments[index + 1]) else {
        return 50
    }
    return value
}

/// Strips `--speed`/`--brightness` flags *and* the values that follow them,
/// leaving only the positional `<hex>` color arguments (used by `blink`).
/// Filtering just the `--`-prefixed tokens isn't enough: a flag's numeric
/// value (e.g. `123456` in `--speed 123456`) is itself valid 6-digit hex and
/// would otherwise be silently parsed as an extra color.
func colorArguments(_ arguments: [String]) -> [String] {
    var result: [String] = []
    var skipNext = false
    for argument in arguments {
        if skipNext {
            skipNext = false
            continue
        }
        if argument == "--speed" || argument == "--brightness" {
            skipNext = true
            continue
        }
        if !argument.hasPrefix("--") {
            result.append(argument)
        }
    }
    return result
}

/// Runs the display loop until the process receives SIGINT (Ctrl-C),
/// stopping the streamer (and so releasing the mic back to its default
/// rainbow) before exiting.
func streamUntilInterrupted(mode: LightMode, brightness: Double) -> Never {
    let transport = openAndWaitForEnumeration()
    let streamer = FrameStreamer(transport: transport)
    streamer.onError = { error in
        FileHandle.standardError.write(Data("stream error: \(error)\n".utf8))
        exit(1)
    }
    streamer.setMode(mode, brightness: brightness)
    streamer.start()
    print("streaming (Ctrl-C to stop)…")

    let signalSource = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
    signal(SIGINT, SIG_IGN)
    signalSource.setEventHandler {
        streamer.stop()
        transport.close()
        exit(0)
    }
    signalSource.resume()
    dispatchMain()
}

/// Runs `audio test` on the main queue until the run finishes or SIGINT
/// arrives, then closes `control` and exits with the run's code.
func runMicrophoneTest(control: CoreAudioDeviceControl, mode: MicrophoneTestRun.Mode) -> Never {
    let run = MicrophoneTestRun(
        session: MicrophoneTestSession(audioControl: control),
        mode: mode,
        scheduler: DispatchScheduler(),
        terminal: StandardTerminal()
    ) { code in
        control.close()
        exit(code)
    }

    let signalSource = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
    signal(SIGINT, SIG_IGN)
    signalSource.setEventHandler { run.interrupt() }
    signalSource.resume()

    DispatchQueue.main.async { run.begin() }
    withExtendedLifetime((run, signalSource)) {
        dispatchMain()
    }
}

/// The registry follows a power change a moment later: the mic's nodes
/// leave it after `off` and return about 0.6 s after `on`. Waits up to 3 s
/// for the search to show that.
func waitForRegistry(_ port: IOKitMicPortPower, powered: Bool) {
    for _ in 0..<30 {
        switch port.search() {
        case .found where powered, .remembered where !powered:
            return
        default:
            Thread.sleep(forTimeInterval: 0.1)
        }
    }
}

let arguments = Array(CommandLine.arguments.dropFirst())
guard let command = arguments.first else {
    print(usage)
    exit(0)
}
let rest = Array(arguments.dropFirst())

switch command {
case "solid":
    guard let hex = rest.first, let color = RGBColor(hex: hex) else {
        fail("solid requires a valid <hex> color, e.g. macmic-cli solid FF0000")
    }
    streamUntilInterrupted(mode: .solid(color), brightness: parseBrightness(rest))

case "cycle":
    streamUntilInterrupted(mode: .cycle(speed: parseSpeed(rest)), brightness: parseBrightness(rest))

case "blink":
    let colors = colorArguments(rest).compactMap { RGBColor(hex: $0) }
    guard !colors.isEmpty else {
        fail("blink requires at least one valid <hex> color")
    }
    streamUntilInterrupted(mode: .blink(colors: colors, speed: parseSpeed(rest)), brightness: parseBrightness(rest))

case "probe":
    let transport = openAndWaitForEnumeration()
    do {
        let results = try transport.probe()
        print("matched \(results.count) HyperX USB function(s) (IOUSBHostTransport, raw control transfer):")
        var anySucceeded = false
        for result in results {
            anySucceeded = anySucceeded || result.succeeded
            print(formatProbeResult(result))
        }
        transport.close()
        exit(anySucceeded ? 0 : 1)
    } catch {
        fail("probe failed: \(error)")
    }

case "audio":
    guard let audioCommand = parseAudioCommand(rest) else {
        fail(audioUsage)
    }
    let control = openAudioControl()
    do {
        switch audioCommand {
        case .status:
            break
        case let .setVolume(scalar, direction):
            try control.setVolume(scalar, for: direction)
        case let .setMuted(muted, direction):
            try control.setMuted(muted, for: direction)
        case let .test(seconds):
            runMicrophoneTest(control: control, mode: .listen(seconds: seconds))
        case let .testRecording(seconds):
            runMicrophoneTest(control: control, mode: .recordThenPlay(seconds: seconds))
        }
    } catch {
        fail("audio: \(error)")
    }
    let snapshot = control.snapshot
    print(formatAudioStatus(snapshot))
    control.close()
    exit(snapshot.isAvailable ? 0 : 1)

case "port":
    guard let portCommand = parsePortCommand(rest) else {
        fail(portUsage)
    }
    let port = IOKitMicPortPower(remembered: loadRememberedPort(from: .standard))
    var failure: String?
    // The saved port follows `port.remembered`: written once a cut
    // succeeded, removed once the hub confirmed a power-on. `status` writes
    // nothing.
    if case let .setPowered(powered) = portCommand {
        do {
            try port.setPowered(powered)
            if let cut = port.remembered {
                saveRememberedPort(cut, to: .standard)
            } else {
                forgetRememberedPort(in: .standard)
            }
            waitForRegistry(port, powered: powered)
            if !powered {
                if port.isPowered != false {
                    failure = "port: the hub does not report the port off"
                }
            } else if case .found = port.search() {
                // The mic is back on the bus.
            } else {
                failure = "port: the port is on, but the microphone did not return within 3 s"
            }
        } catch let error as MicPortPowerError {
            failure = formatPortPowerError(error)
        } catch {
            failure = "port: \(error)"
        }
    }
    let search = port.search()
    print(formatPortStatus(search, isPowered: port.isPowered))
    if let failure {
        fail(failure)
    }
    exit(search.port == nil ? 1 : 0)

default:
    print(usage)
    exit(command == "help" || command == "--help" ? 0 : 1)
}
