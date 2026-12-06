// MacMic - Native macOS RGB control for HyperX QuadCast S
// Copyright (C) 2026 Andrii Lavreniuk
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, version 2 of the License ONLY.
// See LICENSE for the full license text.

import AppKit
import Combine
import Dispatch
import Foundation
import QuadcastKit

/// Composition root: builds one object per concern, opens the shared audio
/// control, fans out sleep/wake and mic presence. Publishes nothing; views
/// observe the concern they render. Main thread only.
final class AppState: ObservableObject {
    let lighting: Lighting
    let audio: AudioControls
    let microphoneTest: MicrophoneTest
    let sleepGuard: SleepGuardSetting

    private let audioControl: AudioDeviceControl
    private let notificationCenter: NotificationCenter
    private let appNotificationCenter: NotificationCenter
    private var observerTokens: [NSObjectProtocol] = []
    private var terminationToken: NSObjectProtocol?
    private var presenceObservers: Set<AnyCancellable> = []

    /// Ports are required so a test can't build real hardware adapters by
    /// accident. The session factory receives this `AppState`'s own
    /// control, so the session can never observe a different one.
    /// `notificationCenter` is the source of the sleep/wake notifications
    /// lighting and the microphone test follow; the sleep guard needs
    /// `powerSource`, which also reports dark wakes. `appNotificationCenter`
    /// carries `NSApplication.willTerminateNotification`.
    init(
        transport: HIDTransport,
        audioControl: AudioDeviceControl,
        makeMicrophoneTestSession: (AudioDeviceControl) -> MicrophoneTestSession,
        micPort: MicPortPower,
        powerSource: SystemPowerSource,
        defaults: UserDefaults,
        notificationCenter: NotificationCenter = NSWorkspace.shared.notificationCenter,
        appNotificationCenter: NotificationCenter = .default,
        scheduler: QuadcastKit.Scheduler = DispatchScheduler()
    ) {
        lighting = Lighting(transport: transport, defaults: defaults, scheduler: scheduler)
        audio = AudioControls(control: audioControl)
        microphoneTest = MicrophoneTest(session: makeMicrophoneTestSession(audioControl))
        sleepGuard = SleepGuardSetting(
            sleepGuard: SleepGuard(port: micPort, powerSource: powerSource, scheduler: scheduler),
            defaults: defaults
        )
        self.audioControl = audioControl
        self.notificationCenter = notificationCenter
        self.appNotificationCenter = appNotificationCenter

        // `deinit` doesn't run when the app quits, and a port the guard cut
        // would otherwise stay off until the next wake.
        terminationToken = appNotificationCenter.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: nil
        ) { [sleepGuard] _ in sleepGuard.applicationWillTerminate() }

        observerTokens.append(notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: nil
        ) { [weak self] _ in self?.handleWillSleep() })
        observerTokens.append(notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: nil
        ) { [weak self] _ in self?.handleDidWake() })

        // Lighting and audio are separate USB functions, so either can be
        // the first sign that the mic moved to another port.
        let sleepGuard = sleepGuard
        lighting.$isDevicePresent.removeDuplicates().dropFirst()
            .sink { _ in sleepGuard.microphonePresenceDidChange() }
            .store(in: &presenceObservers)
        audio.$snapshot.map(\.isAvailable).removeDuplicates().dropFirst()
            .sink { _ in sleepGuard.microphonePresenceDidChange() }
            .store(in: &presenceObservers)

        // Warning: open last. There is no replay on registration and a mock
        // delivers inside open(), so an observer added here that doesn't seed
        // from snapshot (as audio and the session do) would miss the opening
        // state in tests.
        try? audioControl.open()
    }

    /// The only place the hardware adapters and the production session are
    /// built.
    static func live() -> AppState {
        AppState(
            transport: IOUSBHostTransport(),
            audioControl: CoreAudioDeviceControl(),
            makeMicrophoneTestSession: MicrophoneTestSession.init(audioControl:),
            micPort: IOKitMicPortPower(),
            powerSource: IOKitSystemPowerSource(),
            defaults: .standard
        )
    }

    deinit {
        for token in observerTokens {
            notificationCenter.removeObserver(token)
        }
        if let terminationToken {
            appNotificationCenter.removeObserver(terminationToken)
        }
        audioControl.close()
    }

    private func handleWillSleep() {
        dispatchPrecondition(condition: .onQueue(.main))
        lighting.systemWillSleep()
        microphoneTest.systemWillSleep()
    }

    private func handleDidWake() {
        dispatchPrecondition(condition: .onQueue(.main))
        lighting.systemDidWake()
    }
}
