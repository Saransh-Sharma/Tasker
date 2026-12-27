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
                        Button(String(localized: "Set up"), action: onStart)
                            .lifeboardFont(.callout)
                            .frame(minHeight: 44)
                            .accessibilityIdentifier("home.onboarding.lifeMap.start")
                        Button(String(localized: "Not now"), action: onDismiss)
                            .lifeboardFont(.callout)
                            .frame(minHeight: 44)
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
}
