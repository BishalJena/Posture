import AppKit
import Combine
import SwiftUI

@MainActor
final class StatusItemController: NSObject {
    private let viewModel: MenuBarViewModel
    private let statusItem: NSStatusItem
    private let popover = NSPopover()
    private var cancellables: Set<AnyCancellable> = []
    private var openedForPostureNudge = false
    private var closeTask: Task<Void, Never>?

    init(viewModel: MenuBarViewModel) {
        self.viewModel = viewModel
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        popover.behavior = .transient
        popover.animates = true
        popover.contentSize = NSSize(width: 340, height: 420)
        popover.contentViewController = NSHostingController(
            rootView: MenuBarPopover(viewModel: viewModel)
                .frame(width: 340)
        )

        configureButton()
        bindState()
    }

    private func configureButton() {
        guard let button = statusItem.button else { return }
        button.image = image(for: viewModel.state)
        button.image?.isTemplate = true
        button.action = #selector(togglePopover)
        button.target = self
        button.toolTip = "PosturePal"
    }

    private func bindState() {
        viewModel.$state
            .receive(on: RunLoop.main)
            .sink { [weak self] state in
                self?.handleStateChange(state)
            }
            .store(in: &cancellables)
    }

    private func handleStateChange(_ state: PostureStatus) {
        statusItem.button?.image = image(for: state)

        switch state {
        case .nudge:
            openedForPostureNudge = true
            closeTask?.cancel()
            showPopover()
        case .good:
            if openedForPostureNudge {
                showPopover()
                scheduleClose()
            }
        case .paused, .cameraDenied, .cameraUnavailable, .needsCalibration:
            openedForPostureNudge = false
        default:
            break
        }
    }

    @objc private func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
        } else {
            openedForPostureNudge = false
            showPopover()
        }
    }

    private func showPopover() {
        guard let button = statusItem.button, !popover.isShown else { return }
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    private func scheduleClose() {
        closeTask?.cancel()
        closeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            await MainActor.run {
                self?.popover.performClose(nil)
                self?.openedForPostureNudge = false
            }
        }
    }

    private func image(for state: PostureStatus) -> NSImage? {
        let name: String
        switch state {
        case .checking:
            name = "camera.viewfinder"
        case .good:
            name = "figure.stand"
        case .drifting, .nudge:
            name = "figure.mind.and.body"
        case .paused:
            name = "pause.circle"
        case .cameraDenied, .cameraUnavailable:
            name = "camera.fill.badge.ellipsis"
        default:
            name = "figure"
        }

        let image = NSImage(systemSymbolName: name, accessibilityDescription: "PosturePal \(state.rawValue)")
        image?.isTemplate = true
        return image
    }
}
