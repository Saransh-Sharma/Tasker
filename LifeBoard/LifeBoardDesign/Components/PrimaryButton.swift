import SwiftUI

struct PrimaryButton: View {
    let title: String
    var systemImage: String?
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: ClayLayoutMetrics.xs) {
                if let systemImage {
                    Image(systemName: systemImage)
                }
                Text(title)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        // Keep the ink paired with its own fill in both appearances.
        .buttonStyle(.lifeBoardPrimaryCompact)
    }
}
