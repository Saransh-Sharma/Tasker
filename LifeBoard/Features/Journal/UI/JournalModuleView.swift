import AVFAudio
import CoreSpotlight
import Foundation
import LifeBoardDomain
import LocalAuthentication
import LifeBoardPersistence
import Observation
import PhotosUI
import Speech
import SwiftUI
import LifeBoardTranscription
import UIKit
import UniformTypeIdentifiers
import LifeBoardContracts

struct JournalModuleView: View {
    private enum BackupOperation: String, Identifiable {
        case create
        case importArchive
        var id: String { rawValue }
    }

    private struct PhotoEditRequest: Identifiable {
        let id = UUID()
        var dayID: UUID
        var mediaID: UUID
        var payload: Data
    }

    @State var store: JournalStore
    @State var privacy: JournalPrivacyController
    let router: AppRouter?
    let reflectionWeekDate: Date
    @State private var showsTextComposer = false
    /// Mood and title receipts. Saved and deleted entries use the durable one.
    @State private var receipt: JournalReceipt?
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @State private var calendarMonth = Date()
    @State private var selectedCalendarDayID: UUID?
    @State private var writeDay: JournalWriteDay?
    @State private var photoSelection: [PhotosPickerItem] = []
    @State private var showsPhotoPicker = false
    /// The day a photo or recording is for; `nil` means today.
    @State private var mediaDayID: UUID?
    @State private var mediaDate = Date()
    @State private var showsRecorder = false
    @State private var showsVoiceSearch = false
    @State var showsPrivacy = false
    @State var reflectionDevelopProgress = 1.0
    @State var developedReflectionID: UUID?
    @State var showsTakeawayEditor = false
    @State var takeawayDraft = ""
    @State var shareReceipt: JournalExportReceipt?
    @State var confirmsReflectionDeletion = false
    @State private var photoEditRequest: PhotoEditRequest?
    @State private var backupOperation: BackupOperation?
    @State private var backupPassphrase = ""
    @State private var backupPassphraseConfirmation = ""
    @State private var pendingImportURL: URL?
    @State private var showsBackupImporter = false
    @State private var showsWatchRecovery = false
    /// A held watch capture the person asked to remove; removal is permanent,
    /// so it waits for a confirmation that says what is lost.
    @State private var recoveryPendingRemoval: WatchCaptureRecoveryRecord?
    @State private var backupOperationTask: Task<Void, Never>?
    @Environment(PresentationPreferences.self) private var preferences
    // Light-only `palette(for:)` painted light-appearance ink (#6F6252)
    // on the dark canvas; the palette has to follow the appearance.
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.lifeBoardRootActivity) private var rootActivity
    @Environment(\.lifeBoardShellBottomClearance) private var shellBottomClearance

    private let initialText: String?

    init(
        repository: any PhaseIIRepository,
        initialSection: JournalStore.Section = .today,
        reflectionWeekDate: Date = Date(),
        router: AppRouter? = nil,
        initialText: String? = nil,
        startsWithTextComposer: Bool = false
    ) {
        _store = State(initialValue: JournalStore(repository: repository, initialSection: initialSection))
        _privacy = State(initialValue: JournalPrivacyController(initiallyUnlocked: router?.isJournalAccessUnlocked == true))
        _showsTextComposer = State(initialValue: startsWithTextComposer)
        self.reflectionWeekDate = reflectionWeekDate
        self.router = router
        self.initialText = initialText
    }

    var body: some View {
        let palette = DaypartTokens.appearancePalette(for: preferences.resolvedDaypart(), colorScheme: colorScheme)
        let surface = AnyView(journalSurface(palette: palette))
        let captureSheets = AnyView(surface.sheet(isPresented: $showsTextComposer) {
            JournalTextComposer(
                prompt: currentPrompt,
                initialText: initialText ?? store.draft?.text ?? "",
                onDraftChanged: { text, editPosition in
                    Task { await store.saveDraftText(text, promptID: currentPrompt.id, editPosition: editPosition) }
                },
                onSave: { text in await store.saveEntry(text, promptID: currentPrompt.id, receipts: .shared) }
            )
        }.sheet(isPresented: $showsRecorder) {
            JournalRecorderSheet(store: store, dayID: mediaDayID, date: mediaDate)
        }.sheet(isPresented: $showsVoiceSearch) {
            JournalAudioCapture(purpose: .search) { path, _, transcription in
                defer { try? JournalAudioFiles.delete(relativePath: path) }
                if let transcription = transcription?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !transcription.isEmpty {
                    store.searchText = transcription
                }
                return true
            }
        }.photosPicker(isPresented: $showsPhotoPicker, selection: $photoSelection, maxSelectionCount: 5, matching: .images)
        .modifier(JournalRecallSheets(store: store, isUnlocked: privacy.state == .unlocked, writeDay: $writeDay) { written in
            calendarMonth = written.day
            selectedCalendarDayID = written.id
        }))
        let auxiliarySheets = AnyView(captureSheets.sheet(isPresented: $showsPrivacy) {
            JournalPrivacySettingsView(
                controller: privacy,
                onCreateBackup: {
                    showsPrivacy = false
                    backupOperation = .create
                },
                onImportBackup: {
                    showsPrivacy = false
                    showsBackupImporter = true
                }
            )
        }.sheet(isPresented: $showsTakeawayEditor) {
            takeawayEditor
        }.sheet(item: $shareReceipt, onDismiss: { store.resetReflectionExport() }) { receipt in
            JournalExportShareSheet(url: receipt.fileURL)
        }.sheet(item: $photoEditRequest) { request in
            JournalPhotoEditor(payload: request.payload) { editedPayload in
                photoEditRequest = nil
                Task { await store.updatePhoto(dayID: request.dayID, mediaID: request.mediaID, payload: editedPayload) }
            }
        }.sheet(item: $backupOperation, onDismiss: resetBackupPresentation) { operation in
            backupPassphraseSheet(operation: operation)
        }.sheet(isPresented: $showsWatchRecovery) {
            watchRecoverySheet
        }.fileImporter(
            isPresented: $showsBackupImporter,
            allowedContentTypes: [UTType(filenameExtension: "lifeboardjournal") ?? .data],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                pendingImportURL = urls.first
                if pendingImportURL != nil { backupOperation = .importArchive }
            case .failure:
                store.reportProblem(String(localized: "Couldn’t open backup file. Choose it again.")) {
                    showsBackupImporter = true
                }
            }
        })
        return auxiliarySheets.confirmationDialog(
            "Delete this version?",
            isPresented: $confirmsReflectionDeletion,
            titleVisibility: .visible
        ) {
            Button("Delete version", role: .destructive) {
                Task { await store.deleteSelectedReflection(weekContaining: reflectionWeekDate) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your entries stay. Only this summary version is deleted.")
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    JournalRecentlyDeletedMenuItem()
                    Button("Journal privacy", systemImage: "lock.shield", action: openPrivacy)
                } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 44)
                }
                .accessibilityLabel("More")
                .accessibilityIdentifier("journal.more")
            }
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { store.errorMessage != nil },
            set: { if !$0 { store.errorMessage = nil } }
        )) {
            if let retry = store.errorRetry {
                Button("Try again") {
                    store.errorRetry = nil
                    Task { await retry() }
                }
            }
            Button("OK", role: .cancel) { store.errorRetry = nil }
        } message: { Text(store.errorMessage ?? "") }
    }

    /// One receipt at a time: a new one here ends the durable one.
    private func showReceipt(_ value: JournalReceipt?) {
        if value != nil { store.endDurableReceipt(in: .shared) }
        withAnimation(InteractionMotion.sheetRise(reduceMotion: reduceMotion)) {
            receipt = value
        }
    }

    private func journalSurface(palette: DaypartPalette) -> some View {
        VStack(spacing: 0) {
            JournalLensBar(selection: $store.section)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)

            if let receipt {
                ReceiptBar(
                    receipt.presentation,
                    undo: {
                        showReceipt(nil)
                        Task { _ = await receipt.undo() }
                    },
                    onDismiss: { showReceipt(nil) }
                )
                .id(receipt.presentation.id)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            if !store.watchRecoveryRecords.isEmpty {
                watchRecoveryBanner
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
            }

            ZStack {
                switch store.section {
                case .today: today(palette: palette)
                case .library: library(palette: palette)
                case .calendar: calendarLens(palette: palette)
                case .gallery: JournalMediaGalleryLens(days: store.allDays, palette: palette)
                case .insights: insights(palette: palette)
                }
            }
            // The shell's inset stops at the navigation stack; clear its chrome here.
            .safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: shellBottomClearance) }
            .durableReceipt(source: .journal, store: .shared, edge: .top, onUndo: { await store.undo($0, receipts: .shared) })
            // The gate covers this for the eye; VoiceOver must not reach under it.
            .accessibilityHidden(privacy.state != .unlocked)
        }
        .onChange(of: DurableReceiptStore.shared.latest(for: .journal)?.id) { _, id in if id != nil { receipt = nil } }
        // Declared as a container, or the workspace identifier is stamped
        // onto whichever lens scroll view comes first and hides its own
        // identifier (the Gallery lens vanished from XCUITest this way).
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("journal.workspace")
        .overlay {
            if privacy.state != .unlocked { journalPrivacyGate }
        }
        // Runs again each time the tab comes back: the lock may have been
        // turned on, or have closed, while the journal was out of sight.
        .task(id: rootActivity.isSelected) {
            guard rootActivity.isSelected else { return }
            privacy.refresh(isUnlocked: router?.isJournalAccessUnlocked ?? (privacy.state == .unlocked))
            await privacy.authenticateIfNeeded()
            guard privacy.state == .unlocked else { return }
            router?.journalDidUnlock()
            if router?.takeJournalLibraryRequest() == true { store.section = .library }
            await store.load()
            store.settleTrash()
            store.settleReceipts(in: .shared)
            if store.section == .insights { await store.loadReflections(weekContaining: reflectionWeekDate) }
        }
        .onChange(of: store.section) {
            // A receipt belongs to the lens it was made on.
            if receipt != nil { showReceipt(nil) }
        }
        .task(id: store.section) {
            guard store.section == .insights, privacy.state == .unlocked else { return }
            await store.loadReflections(weekContaining: reflectionWeekDate)
        }
        .task(id: store.searchText) {
            do {
                try await Task.sleep(for: .milliseconds(180))
                await store.search()
            } catch is CancellationError {
                return
            } catch {
                // `search()` reports its own failures in the search status.
                return
            }
        }
        .onChange(of: privacy.state, initial: true) { _, state in
            store.setSearchAccess(state == .unlocked)
            if state == .unlocked {
                router?.journalDidUnlock()
            } else if privacy.policy.requiresAuthentication {
                backupOperationTask?.cancel()
                backupOperation = nil
                backupPassphrase = ""
                backupPassphraseConfirmation = ""
                router?.journalDidLock()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .background else { return }
            privacy.lock()
            store.setSearchAccess(privacy.state == .unlocked)
            router?.journalDidLock()
        }
        .onChange(of: photoSelection) { _, items in
            guard items.isEmpty == false else { return }
            let dayID = mediaDayID
            let date = mediaDate
            Task {
                var payloads: [Data] = []
                do {
                    for item in items {
                        if let data = try await item.loadTransferable(type: Data.self) { payloads.append(data) }
                    }
                    await store.addPhotos(payloads, to: dayID, date: date, receipts: .shared)
                } catch {
                    store.reportProblem(String(localized: "Couldn’t add photo. It may still be downloading from iCloud.")) {
                        await store.addPhotos(payloads, to: dayID, date: date, receipts: .shared)
                    }
                }
                photoSelection = []
            }
        }
        // As a tab the journal has no navigation bar for its privacy button,
        // so the shared header asks for the sheet.
        .onChange(of: router?.journalPrivacyRequestID) { _, _ in
            if rootActivity.isSelected { openPrivacy() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .lifeboardJournalWatchCaptureNeedsAttention)) { _ in
            Task { await store.loadWatchRecovery() }
        }
    }

    private var watchRecoveryBanner: some View {
        Button { showsWatchRecovery = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "applewatch.radiowaves.left.and.right")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Color.lifeboard(.statusWarning))
                    .frame(width: 36, height: 36)
                    .background(Color.lifeboard(.statusWarning).opacity(0.14), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text("Couldn’t sync from Watch")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.lifeboard(.textPrimary))
                    Text(store.watchRecoveryRecords.count == 1 ? "1 entry waiting" : "\(store.watchRecoveryRecords.count) entries waiting")
                        .font(.caption)
                        .foregroundStyle(Color.lifeboard(.textSecondary))
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.lifeboard(.textTertiary))
            }
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .padding(12)
            .background(Color.lifeboard(.surfacePrimary), in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .stroke(Color.lifeboard(.statusWarning).opacity(0.34), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens Watch recovery")
    }

    private var watchRecoverySheet: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(store.watchRecoveryRecords) { record in
                        VStack(alignment: .leading, spacing: 8) {
                            Label(watchRecoveryTitle(record.reason), systemImage: watchRecoverySymbol(record.reason))
                                .font(.headline)
                            Text(watchRecoveryMessage(record.reason))
                                .font(.subheadline)
                                .foregroundStyle(Color.lifeboard(.textSecondary))
                            Text(record.receivedAtUTC, format: .dateTime.month().day().hour().minute())
                                .font(.caption)
                                .foregroundStyle(Color.lifeboard(.textTertiary))
                            HStack(spacing: 12) {
                                if record.isRetryable {
                                    Button("Try again") { Task { await store.retryWatchRecovery() } }
                                        .buttonStyle(.lifeBoardPrimaryCompact)
                                        .minimumHitTarget()
                                }
                                Button("Remove…", role: .destructive) {
                                    recoveryPendingRemoval = record
                                }
                                .buttonStyle(.lifeBoardChip)
                                .minimumHitTarget()
                            }
                        }
                        .padding(.vertical, 4)
                        .accessibilityElement(children: .contain)
                    }
                } header: {
                    Text("Waiting entries")
                }
            }
            .lifeBoardFormSurface()
            .confirmationDialog(
                "Remove this entry?",
                isPresented: Binding(
                    get: { recoveryPendingRemoval != nil },
                    set: { if $0 == false { recoveryPendingRemoval = nil } }
                ),
                titleVisibility: .visible,
                presenting: recoveryPendingRemoval
            ) { record in
                Button("Remove entry", role: .destructive) {
                    recoveryPendingRemoval = nil
                    Task { await store.discardWatchRecoveryRecord(id: record.id) }
                }
                Button("Keep it", role: .cancel) { recoveryPendingRemoval = nil }
            } message: { _ in
                Text("It won’t reach your journal. This can’t be undone.")
            }
            .navigationTitle("Watch recovery")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showsWatchRecovery = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var takeawayEditor: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $takeawayDraft)
                        .frame(minHeight: 140)
                        .accessibilityIdentifier("journal.reflection.takeaway")
                }
            }
            // The warm canvas behind the grouped list, not the system's pure white
            // (light) or pure black (dark) grouped background.
            .scrollContentBackground(.hidden)
            .background { GrainedCanvas() }
            .lifeBoardFormSurface()
            .navigationTitle("Takeaway")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showsTakeawayEditor = false }
                        .keyboardShortcut(.cancelAction)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        showsTakeawayEditor = false
                        Task { await store.saveReflectionTakeaway(takeawayDraft) }
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func backupPassphraseSheet(operation: BackupOperation) -> some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("Passphrase", text: $backupPassphrase)
                        .textContentType(.password)
                        .disabled(isBackupBusy)
                        .onChange(of: backupPassphrase) { _, _ in
                            if operation == .importArchive { store.dismissPreview() }
                        }
                    if operation == .create {
                        SecureField("Confirm passphrase", text: $backupPassphraseConfirmation)
                            .textContentType(.password)
                    }
                } header: {
                    Text(operation == .create ? "Protect this backup" : "Unlock this backup")
                } footer: {
                    Text("If you lose this passphrase, the backup can’t be recovered.")
                }

                if operation == .importArchive, let preview = store.importPreview {
                    Section("Import preview") {
                        Text("\(preview.newDays.count) new · \(preview.duplicateCount) duplicates · \(preview.conflicts.count) conflicts")
                        ForEach(preview.conflicts) { day in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(day.day.formatted(date: .abbreviated, time: .omitted)).font(.headline)
                                if let local = preview.localVersions[day.id] {
                                    DisclosureGroup("Compare versions") {
                                        backupVersion("On this device", day: local)
                                        backupVersion("In backup", day: day)
                                    }
                                }
                                Picker("Save this date", selection: Binding(
                                    get: { preview.resume.keepBoth.contains(day.id) },
                                    set: { store.setKeepBoth($0, for: day.id) }
                                )) {
                                    Text("Keep existing").tag(false)
                                    Text("Keep both").tag(true)
                                }
                                .pickerStyle(.segmented)
                                .disabled(isBackupBusy)
                                .accessibilityLabel("Save \(day.day.formatted(date: .long, time: .omitted))")
                            }
                        }
                        Text("Existing reflections stay in place.")
                            .font(.footnote)
                    }
                    .privacySensitive()
                }

                Section {
                    backupAction(operation: operation)
                    backupStatus(operation: operation)
                }
            }
            // The warm canvas behind the grouped list, not the system's pure white
            // (light) or pure black (dark) grouped background.
            .scrollContentBackground(.hidden)
            .background { GrainedCanvas() }
            .lifeBoardFormSurface()
            .navigationTitle(operation == .create ? "Encrypted backup" : "Import backup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if isBackupBusy {
                        Button("Cancel", role: .cancel) {
                            backupOperationTask?.cancel()
                            backupOperationTask = nil
                        }
                        .keyboardShortcut(.cancelAction)
                    } else {
                        Button("Close") { backupOperation = nil }
                            .keyboardShortcut(.cancelAction)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(isBackupBusy)
    }

    private func backupVersion(_ title: LocalizedStringKey, day: JournalDayValue) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline.bold())
            Text("\(day.blocks.count) entries · \(day.media.count) attachments")
            if let excerpt = day.summary ?? day.blocks.compactMap(\.text).first {
                Text(excerpt).lineLimit(3)
            }
        }
        .font(.footnote)
        .frame(maxWidth: .infinity, alignment: .leading)
        .privacySensitive()
    }

    @ViewBuilder
    private func backupAction(operation: BackupOperation) -> some View {
        let phase = operation == .create ? backupPhaseForControl : importPhaseForControl
        let importTitle = store.importPreview.map { String(localized: "Import \($0.count)") } ?? String(localized: "Preview backup")
        let progressTitle = store.importPreview == nil ? String(localized: "Checking") : String(localized: "Importing")
        AsyncActionControl(
            title: operation == .create ? String(localized: "Create backup") : importTitle,
            runningTitle: operation == .create ? String(localized: "Encrypting") : progressTitle,
            successTitle: operation == .create ? String(localized: "Backup ready") : String(localized: "Imported"),
            phase: phase
        ) {
            guard backupPassphrase.count >= 8 else { return }
            if operation == .create {
                guard backupPassphrase == backupPassphraseConfirmation else { return }
                backupOperationTask?.cancel()
                backupOperationTask = Task {
                    await store.createEncryptedBackup(passphrase: backupPassphrase)
                    backupOperationTask = nil
                }
            } else if let pendingImportURL {
                backupOperationTask?.cancel()
                backupOperationTask = Task {
                    let hasSecurityScope = pendingImportURL.startAccessingSecurityScopedResource()
                    defer {
                        if hasSecurityScope { pendingImportURL.stopAccessingSecurityScopedResource() }
                    }
                    guard privacy.state == .unlocked, !Task.isCancelled else { return }
                    if store.importPreview == nil {
                        await store.inspectImport(fileURL: pendingImportURL, passphrase: backupPassphrase)
                    } else {
                        await store.commitPreview()
                    }
                    backupOperationTask = nil
                }
            }
        }
        .disabled(
            backupPassphrase.count < 8
                || (operation == .create && backupPassphrase != backupPassphraseConfirmation)
                || (operation == .importArchive && pendingImportURL == nil)
                || isBackupBusy
        )
    }

    @ViewBuilder
    private func backupStatus(operation: BackupOperation) -> some View {
        if operation == .create, case .success(let receipt) = store.backupPhase {
            ShareLink(item: receipt.fileURL) {
                Label("Share backup", systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
        } else if operation == .importArchive, case .success(let receipt) = store.importPhase {
            Label(
                "Imported \(receipt.insertedDayIDs.count), replaced \(receipt.replacedDayIDs.count), skipped \(receipt.skippedDayIDs.count)",
                systemImage: "checkmark.shield.fill"
            )
            .font(.footnote)
        } else if let failure = backupFailure(operation: operation) {
            Label(failure.message, systemImage: "exclamationmark.triangle")
                .font(.footnote)
                .foregroundStyle(Color.lifeboard(.statusDanger))
        }
    }

    private func backupFailure(operation: BackupOperation) -> AsyncActionFailure? {
        if operation == .create, case .recoverableFailure(let failure) = store.backupPhase { return failure }
        if operation == .importArchive, case .recoverableFailure(let failure) = store.importPhase { return failure }
        return nil
    }

    private var backupPhaseForControl: AsyncActionPhase<Bool> {
        switch store.backupPhase {
        case .idle: .idle
        case .running(let progress): .running(progress: progress)
        case .success: .success(receipt: true)
        case .recoverableFailure(let failure): .recoverableFailure(failure)
        case .cancelled: .cancelled
        }
    }

    private var importPhaseForControl: AsyncActionPhase<Bool> {
        switch store.importPhase {
        case .idle: .idle
        case .running(let progress): .running(progress: progress)
        case .success: .success(receipt: true)
        case .recoverableFailure(let failure): .recoverableFailure(failure)
        case .cancelled: .cancelled
        }
    }

    private var isBackupBusy: Bool {
        if case .running = store.backupPhase { return true }
        if case .running = store.importPhase { return true }
        return false
    }

    private func resetBackupPresentation() {
        backupOperationTask?.cancel()
        backupOperationTask = nil
        backupPassphrase = ""
        backupPassphraseConfirmation = ""
        pendingImportURL = nil
        store.resetBackupPhases()
    }

    private var currentPrompt: JournalPrompt {
        .contextual(daypart: preferences.resolvedDaypart(), hasEntry: store.today?.blocks.isEmpty == false)
    }

    private func calendarLens(palette: DaypartPalette) -> some View {
        JournalCalendarLens(days: store.allDays, palette: palette, month: $calendarMonth, selectedDayID: $selectedCalendarDayID, onWrite: write(for:)) { day in
            JournalDayCard(day: day, palette: palette, actions: dayActions(day))
        }
    }

    private func today(palette: DaypartPalette) -> some View {
        JournalTodayLens(
            store: store,
            palette: palette,
            dailyPrompt: .contextual(daypart: preferences.resolvedDaypart(), hasEntry: false),
            actions: dayActions,
            onAddPhoto: { addPhoto(to: nil) },
            onAddRecording: { addRecording(to: nil) },
            onOpenDay: { day in
                // Travels to the day rather than cutting to another lens.
                Haptic.pick.play()
                withAnimation(MotionProfile.contentInsertion.animation(reduceMotion: reduceMotion)) {
                    calendarMonth = day.day
                    selectedCalendarDayID = day.id
                    store.section = .calendar
                }
            },
            showReceipt: showReceipt
        )
    }

    /// Today is written on its own page; an earlier day in the composer.
    private func write(for date: Date) {
        if Calendar.current.isDateInToday(date) { store.section = .today } else { writeDay = .init(date: date) }
    }

    private func addPhoto(to dayID: UUID?) {
        mediaDayID = dayID
        mediaDate = store.draft?.day ?? Date()
        showsPhotoPicker = true
    }

    private func addRecording(to dayID: UUID?) {
        mediaDayID = dayID
        mediaDate = store.draft?.day ?? Date()
        showsRecorder = true
    }

    private func library(palette: DaypartPalette) -> some View {
        JournalLibraryLens(
            store: store, palette: palette,
            onVoiceSearch: { showsVoiceSearch = true }, onNewEntry: { showsTextComposer = true }
        ) { day in
            JournalDayCard(day: day, palette: palette, actions: dayActions(day))
        }
    }

    private func dayActions(_ day: JournalDayValue) -> JournalDayActions {
        JournalDayActions(
            star: { Task { await store.toggleStar(day) } },
            delete: { Task { await store.deleteDay(day, receipts: .shared) } },
            addPhoto: { addPhoto(to: day.id) },
            addRecording: { addRecording(to: day.id) },
            editPhoto: { media in
                guard let payload = media.payload else { return }
                photoEditRequest = .init(dayID: day.id, mediaID: media.id, payload: payload)
            },
            moveBlock: { blockID, offset in
                Task { await store.moveBlock(dayID: day.id, blockID: blockID, offset: offset) }
            },
            deleteBlock: { blockID in
                Task { await store.deleteEntry(dayID: day.id, blockID: blockID, receipts: .shared) }
            },
            editText: { blockID, text in
                await store.updateBlockText(dayID: day.id, blockID: blockID, text: text)
            },
            editTitle: { title in await saveTitle(title, for: day) },
            setAIExclusion: V2FeatureFlags.journalParityV1Enabled
                ? { exclusion in Task { await store.changeEvaAccess(exclusion, for: day, showReceipt: showReceipt) } }
                : nil,
            askEva: nil,
            openPrivacy: openPrivacy
        )
    }

    private func saveTitle(_ title: String, for day: JournalDayValue) async -> Bool {
        let previous = day.summary ?? ""
        guard await store.setTitle(title, for: store.journalDay(id: day.id) ?? day) else { return false }
        Haptic.commit.play()
        showReceipt(JournalReceipt(message: ReceiptCopy.journalTitle(cleared: title.isEmpty)) {
            guard let current = store.journalDay(id: day.id) else { return false }
            return await store.setTitle(previous, for: current)
        })
        return true
    }

    private func insights(palette: DaypartPalette) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                if !store.allDays.isEmpty {
                    let snapshot = store.insights
                    HStack(spacing: 12) {
                        insightTile("Days", value: "\(snapshot.daysWritten)", symbol: "calendar", palette: palette)
                        insightTile("Words", value: "\(snapshot.totalWords)", symbol: "text.word.spacing", palette: palette)
                    }
                }
                if store.proactiveInsights.isEmpty == false {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader("Noticed", symbol: "sparkles")
                            .environment(\.sectionTitlesOnScenery, true)
                        ForEach(store.proactiveInsights.prefix(3)) { insight in
                            proactiveInsightCard(insight, palette: palette)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                if store.savedProactiveInsights.isEmpty == false {
                    DisclosureGroup {
                        VStack(spacing: 12) {
                            ForEach(store.savedProactiveInsights) { insight in
                                proactiveInsightCard(insight, palette: palette)
                            }
                        }
                        .padding(.top, 12)
                    } label: {
                        Label(
                            "Saved (\(store.savedProactiveInsights.count))",
                            systemImage: "bookmark.fill"
                        )
                        .font(.headline)
                    }
                    .padding(16)
                    .lifeBoardPaperCard()
                }
                // The preview is built by the store when the days or saved
                // versions change; this body only reads it.
                if let report = store.selectedReflection ?? store.reflectionPreview {
                    weeklyReflection(report: report, palette: palette) { showsTextComposer = true }
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity, minHeight: 120)
                        .onAppear { store.refreshReflectionPreview() }
                }
                if !store.allDays.isEmpty {
                    Text("Worked out on \(DeviceNoun.this) from your entries.")
                        .font(.caption)
                        .nightSkyAwareForeground(
                            palette.color(for: .foregroundSecondary),
                            inverse: Color(SemanticColorTokens.foundationOnScenicDarkSecondary)
                        )
                }
            }
            .padding(20)
        }
    }
}
