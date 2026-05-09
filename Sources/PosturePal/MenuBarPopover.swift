import SwiftUI

struct MenuBarPopover: View {
    @ObservedObject var viewModel: MenuBarViewModel
    @State private var animateNudge = false
    @State private var animateGood = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header

            if let nudge = viewModel.activeNudge {
                nudgeView(nudge)
            } else {
                statusView
            }

            controls

            Divider()

            footer
        }
        .padding(18)
        .background(Color(nsColor: .windowBackgroundColor))
        .onChange(of: viewModel.state) { _, newState in
            animateNudge = newState == .nudge
            animateGood = newState == .good
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(accent.opacity(0.16))
                    .scaleEffect(animateNudge ? 1.08 : 1.0)
                    .animation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true), value: animateNudge)
                Image(systemName: iconName)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(accent)
                    .symbolEffect(.pulse.byLayer, isActive: viewModel.state == .checking || viewModel.state == .nudge)
            }
            .frame(width: 46, height: 46)

            VStack(alignment: .leading, spacing: 3) {
                Text("PosturePal")
                    .font(.system(size: 18, weight: .semibold))
                Text(viewModel.stateLabel)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
    }

    private var statusView: some View {
        VStack(alignment: .leading, spacing: 12) {
            if viewModel.state == .good {
                Text("Hey, good posture.")
                    .font(.headline)
                    .foregroundStyle(.green)
                    .opacity(animateGood ? 1 : 0.75)
                    .animation(.easeInOut(duration: 0.5).repeatCount(4, autoreverses: true), value: animateGood)
            }

            HStack(alignment: .firstTextBaseline) {
                Text("\(viewModel.latestReading.score)")
                    .font(.system(size: 42, weight: .bold, design: .rounded))
                    .foregroundStyle(accent)
                Text("score")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
            }

            Text(viewModel.lastMessage)
                .font(.body)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func nudgeView(_ nudge: Nudge) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Fix your posture.")
                .font(.title3.weight(.semibold))
            HStack(alignment: .firstTextBaseline) {
                Text("\(viewModel.latestReading.score)")
                    .font(.system(size: 38, weight: .bold, design: .rounded))
                    .foregroundStyle(accent)
                Text("score")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            Text("Take one breath, reset your head and shoulders.")
                .font(.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if viewModel.profile == nil {
                    Button {
                        viewModel.calibrate()
                    } label: {
                        Label("Calibrate", systemImage: "scope")
                    }
                    .buttonStyle(.borderedProminent)
                } else if viewModel.state == .paused {
                    Button {
                        viewModel.resume()
                    } label: {
                        Label("Resume", systemImage: "play.fill")
                    }
                } else {
                    Button {
                        viewModel.snooze()
                    } label: {
                        Label("Snooze 30 min", systemImage: "moon")
                    }

                    Button {
                        viewModel.pause()
                    } label: {
                        Image(systemName: "pause.fill")
                    }
                    .help("Pause posture checks")
                }
            }

            HStack(spacing: 8) {
                Text("Check interval:")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                intervalButton(label: "1m", seconds: 60)
                intervalButton(label: "3m", seconds: 180)
                intervalButton(label: "5m", seconds: 300)
                intervalButton(label: "10m", seconds: 600)
            }
        }
    }

    @ViewBuilder
    private func intervalButton(label: String, seconds: TimeInterval) -> some View {
        let isSelected = abs(viewModel.preferences.samplingIntervalSeconds - seconds) < 0.5
        Button(label) {
            viewModel.updateSamplingInterval(seconds)
        }
        .font(.caption)
        .buttonStyle(.bordered)
        .tint(isSelected ? .accentColor : .gray)
    }

    private var footer: some View {
        HStack {
            Label("Offline. Frames are processed in memory only.", systemImage: "lock")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
            .font(.caption)
        }
    }

    private var accent: Color {
        switch viewModel.state {
        case .good: .green
        case .checking: .blue
        case .drifting, .nudge: .orange
        case .cameraDenied, .cameraUnavailable: .red
        case .paused: .gray
        default: .teal
        }
    }

    private var iconName: String {
        switch viewModel.state {
        case .checking: "camera.viewfinder"
        case .good: "figure.stand"
        case .drifting, .nudge: "figure.mind.and.body"
        case .paused: "pause.circle"
        case .cameraDenied, .cameraUnavailable: "camera.fill.badge.ellipsis"
        default: "menubar.rectangle"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var viewModel: MenuBarViewModel

    var body: some View {
        Form {
            Picker("Sensitivity", selection: Binding(
                get: { viewModel.preferences.sensitivity },
                set: { viewModel.updateSensitivity($0) }
            )) {
                ForEach(Sensitivity.allCases) { sensitivity in
                    Text(sensitivity.displayName).tag(sensitivity)
                }
            }

            Stepper(
                "Check every \(Int(viewModel.preferences.samplingIntervalSeconds / 60)) min",
                value: Binding(
                    get: { viewModel.preferences.samplingIntervalSeconds },
                    set: { newValue in
                        viewModel.updateSamplingInterval(newValue)
                    }
                ),
                in: 60...900,
                step: 60
            )

            Button("Recalibrate") {
                viewModel.calibrate()
            }

            Button("Clear Calibration") {
                viewModel.resetCalibration()
            }
        }
        .padding()
    }
}

private extension MenuBarViewModel {
    var stateLabel: String {
        switch state {
        case .idle: "Quietly watching intervals"
        case .checking: "Checking posture"
        case .good: "Settled"
        case .drifting: "Drifting"
        case .nudge: "Tiny reset"
        case .paused: "Paused"
        case .unknown: "Low confidence"
        case .needsCalibration: "Needs calibration"
        case .cameraDenied: "Camera access needed"
        case .cameraUnavailable: "Camera unavailable"
        }
    }
}
