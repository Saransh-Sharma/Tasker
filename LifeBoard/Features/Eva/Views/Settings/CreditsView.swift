//
//  CreditsView.swift
//
//

import SwiftUI

struct CreditsView: View {
    var body: some View {
        Form {
            Section(header: Text("Open source")
                .font(.lifeboard(.caption1))
                .foregroundColor(Color.lifeboard(.textTertiary))
            ) {
                Link(destination: URL(string: "https://github.com/ml-explore/mlx-swift")!) {
                    HStack {
                        Text("MLX Swift")
                            .font(.lifeboard(.body))
                            .foregroundColor(Color.lifeboard(.textPrimary))
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.lifeboard(.caption1))
                            .foregroundColor(Color.lifeboard(.textTertiary))
                    }
                }

                Link(destination: URL(string: "https://mainfra.me")!) {
                    HStack {
                        Text("Mainframe")
                            .font(.lifeboard(.body))
                            .foregroundColor(Color.lifeboard(.textPrimary))
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.lifeboard(.caption1))
                            .foregroundColor(Color.lifeboard(.textTertiary))
                    }
                }

                Link(destination: URL(string: "https://github.com/Shubham0812/SwiftUI-Animations")!) {
                    HStack {
                        Text("SwiftUI Animations")
                            .font(.lifeboard(.body))
                            .foregroundColor(Color.lifeboard(.textPrimary))
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.lifeboard(.caption1))
                            .foregroundColor(Color.lifeboard(.textTertiary))
                    }
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background { FeatureScenicCanvas(.evaConversation) }
        .navigationTitle("Acknowledgements")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

#Preview {
    CreditsView()
}
