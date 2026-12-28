import SwiftUI
import UIKit
import Combine
import CoreHaptics
import AVFoundation
import Network
import MLXLMCommon

struct HomeOnboardingGuidanceBanner: View {
    let state: HomeOnboardingGuidanceModel.State
    var onStart: () -> Void = {}
    var onDismiss: () -> Void = {}

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Text(state.title)
                    .lifeboardFont(.headline)
                    .foregroundStyle(OnboardingTheme.textPrimary)
                Text(state.message)
                    .lifeboardFont(.caption1)
                    .foregroundStyle(OnboardingTheme.textSecondary)
                if state.isInvitation {
                    HStack(spacing: 12) {
                        // The 44 pt frame belongs in the label: outside the
                        // button it adds space without adding a tap target.
                        Button(action: onStart) { actionLabel(String(localized: "Set up")) }
                            .accessibilityIdentifier("home.onboarding.lifeMap.start")
                        Button(action: onDismiss) { actionLabel(String(localized: "Not now")) }
                            .foregroundStyle(OnboardingTheme.textSecondary)
                            .accessibilityIdentifier("home.onboarding.lifeMap.dismiss")
                    }
                    .padding(.top, 2)
                }
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .lifeBoardWidgetGlass(cornerRadius: Radius.card, homeTile: true)
        .accessibilityIdentifier("home.onboarding.guide")
    }

    private func actionLabel(_ title: String) -> some View {
        Text(title)
            .lifeboardFont(.callout)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
    }
}
