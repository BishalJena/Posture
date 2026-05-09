import SwiftUI

struct MenuBarGlyph: View {
    let state: PostureStatus

    var body: some View {
        Image(systemName: icon)
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(color)
            .accessibilityLabel("PosturePal \(state.rawValue)")
    }

    private var icon: String {
        switch state {
        case .checking:
            "camera.viewfinder"
        case .good:
            "figure.stand"
        case .drifting, .nudge:
            "figure.mind.and.body"
        case .paused:
            "pause.circle"
        case .cameraDenied, .cameraUnavailable:
            "camera.fill.badge.ellipsis"
        default:
            "figure"
        }
    }

    private var color: Color {
        switch state {
        case .good:
            .green
        case .checking:
            .blue
        case .drifting, .nudge:
            .orange
        case .paused:
            .secondary
        case .cameraDenied, .cameraUnavailable:
            .red
        default:
            .primary
        }
    }
}
