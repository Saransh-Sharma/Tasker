import AVFAudio
import Combine
import SwiftUI

/// This policy covers previews as well as the card. A route change or an
/// interruption empties the queue. Reconnecting never resumes playback.
struct BriefingAudioSafety: ViewModifier {
    let player: BriefingPlayer
    @Environment(\.scenePhase) private var phase
    @AppStorage(BriefingVoice.mute) private var muted = false
    @AppStorage(BriefingVoice.names) private var names = false
    @AppStorage(BriefingVoice.speed) private var speed = 1.0
    @AppStorage(BriefingVoice.voice) private var voice = ""

    func body(content: Content) -> some View {
        content
            .onDisappear { player.stop() }
            .onChange(of: muted) { _, _ in player.stop() }
            .onChange(of: names) { _, _ in player.stop() }
            .onChange(of: voice) { _, _ in player.stop() }
            .onChange(of: speed) { _, _ in player.stop() }
            .onChange(of: phase) { _, value in if value != .active { player.stop() } }
            .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { _ in
                player.stop()
            }
            .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { note in
                let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
                let category = AVAudioSession.sharedInstance().category
                if reason != AVAudioSession.RouteChangeReason.categoryChange.rawValue
                    || category == .record || category == .playAndRecord {
                    player.stop()
                }
            }
    }
}

struct BriefingVoiceSettings: View {
    @AppStorage(BriefingVoice.mute) private var muted = false
    @AppStorage(BriefingVoice.names) private var names = false
    @AppStorage(BriefingVoice.speed) private var speed = 1.0
    @AppStorage(BriefingVoice.voice) private var voice = ""
    @State private var installed: [AVSpeechSynthesisVoice] = []
    @State private var player = BriefingPlayer()
    @Environment(\.scenePhase) private var phase

    private var selection: Binding<String> {
        Binding(get: { installed.contains { $0.identifier == voice } ? voice : "" }, set: { voice = $0 })
    }

    var body: some View {
        Form {
            ScenicLandscapeHeader(.automatic, title: String(localized: "Voice"),
                                  subtitle: String(localized: "Briefings"))
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            Section {
                Toggle("Mute all", isOn: $muted)
                    .accessibilityIdentifier("briefing.voice.mute")
                Toggle("Say names aloud", isOn: $names)
                    .accessibilityIdentifier("briefing.voice.names")
            }
            Section {
                Picker("Voice", selection: selection) {
                    Text("System voice").tag("")
                    ForEach(installed, id: \.identifier) { item in
                        Text("\(item.name) · \(item.language)").tag(item.identifier)
                    }
                }
                Picker("Speed", selection: $speed) {
                    ForEach([0.75, 1.0, 1.15, 1.25, 1.5], id: \.self) { rate in
                        Text("\(rate.formatted())×").tag(rate)
                    }
                }
                Button {
                    if player.currentID != nil {
                        player.stop()
                    } else {
                        let sample = String(localized: "Two tasks today. Your next task starts at nine.")
                        player.play([.init(id: "preview", text: sample)], voice: voice, speed: speed, muted: muted)
                    }
                } label: {
                    Label(
                        player.currentID == nil ? String(localized: "Preview voice") : String(localized: "Stop preview"),
                        systemImage: player.currentID == nil ? "play.fill" : "stop.fill"
                    )
                    .frame(minHeight: 44)
                }
                .disabled(muted)
                .accessibilityIdentifier("briefing.voice.preview")
                if player.unavailable { Text("Couldn’t play preview. Try again.") }
            } footer: {
                Text("Uses voices installed on this device.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.lifeboard(.bgCanvas).ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .modifier(BriefingAudioSafety(player: player))
        .onAppear { installed = BriefingVoice.installed() }
        .onChange(of: phase) { _, value in
            if value == .active { installed = BriefingVoice.installed() }
        }
    }
}

struct BriefingTransport: View {
    let player: BriefingPlayer
    let canPlay: Bool
    let play: () -> Void
    @AppStorage(BriefingVoice.mute) private var muted = false

    private var title: String {
        if player.currentID == nil { return String(localized: "Play") }
        return player.isPaused ? String(localized: "Resume") : String(localized: "Pause")
    }

    var body: some View {
        HStack(spacing: 8) {
            if canPlay && !muted {
                Button {
                    if player.isPaused { player.resume(muted: muted) }
                    else if player.currentID == nil { play() }
                    else { player.pause() }
                } label: {
                    Image(systemName: player.currentID == nil || player.isPaused ? "play.fill" : "pause.fill")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel(Text(title))
                .accessibilityIdentifier("briefing.play")
            }
            Button {
                player.stop()
                muted.toggle()
            } label: {
                Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel(muted ? Text("Unmute") : Text("Mute all"))
            .accessibilityIdentifier("briefing.mute")
        }
    }
}
