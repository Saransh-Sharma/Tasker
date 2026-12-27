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
            EvaMascotView(placement: .featureDiscovery, size: .chip)
                .accessibilityHidden(true)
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
                            .lifeboardFont(.caption1)
                            .accessibilityIdentifier("home.onboarding.lifeMap.start")
                        Button(String(localized: "Not now"), action: onDismiss)
                            .lifeboardFont(.caption1)
                            .foregroundStyle(OnboardingTheme.textSecondary)
                            .accessibilityIdentifier("home.onboarding.lifeMap.dismiss")
                    }
                    .padding(.top, 2)
                }
            }
            Spacer()
        }
        .padding(16)
        .lifeBoardWidgetGlass(cornerRadius: Radius.card)
        .accessibilityIdentifier("home.onboarding.guide")
    }
}
