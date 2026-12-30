import SwiftUI
import PhotosUI
import AVFoundation

@MainActor
final class AiChatViewModel: ObservableObject {
    @Published var status: AiStatus?
    @Published var chatId: String?
    @Published var messages: [AiMessage] = []
    @Published var tokens = 0
    @Published var tokenLimit = 4000
    @Published var closed = false
    @Published var sending = false
    @Published var images: [Data] = []
    @Published var error: String?
    @Published var history: [AiChatSummary] = []
    @Published var showHistory = false
    @Published var historyLoading = false
    @Published var openingChat = false
    private var details: [String: AiChatDetail] = [:]

    private let repository = AiRepository.shared
    private let adGate = AiChatAdGate()

    /// Kommt vor der nächsten Nachricht ein Werbevideo?
    var adIsNext: Bool {
        guard let status, adGate.nonce == nil else { return false }
        return images.isEmpty ? status.adForText : status.adForImage
    }

    /// Schickt die Nachricht; fehlt dem Server die Anzeige, kommt sie genau einmal dazwischen.
    /// Googles Bestätigung kann nach dem Schließen einige Sekunden brauchen (wie beim Hochladen).
    private func deliver(_ text: String, _ encoded: [String], user: User) async throws -> AiReply? {
        await adGate.showAdminPreview(user: user, hasImages: !encoded.isEmpty)
        var watched = false
        if adIsNext {
            guard await watchAd(user) else { return nil }
            watched = true
        }
        var waits = 0
        while true {
            do {
                let reply = try await repository.send(chatId: chatId, text: text, images: encoded, adNonce: adGate.nonce)
                adGate.clear()
                return reply
            } catch let failure as AiApiError where failure.reason == "AD_REWARD_PENDING" && adGate.nonce != nil && waits < 9 {
                waits += 1
                try await Task.sleep(nanoseconds: 1_500_000_000)
            } catch let failure as AiApiError where failure.reason == "AD_REQUIRED" && !watched {
                adGate.clear()
                guard await watchAd(user) else { return nil }
                watched = true
            }
        }
    }

    private func watchAd(_ user: User) async -> Bool {
        switch await adGate.watch(user: user) {
        case .ready: return true
        case .cancelled: error = featureText("Schau das Video bis zum Ende, dann geht deine Nachricht raus.", "Watch the video to the end, then your message is sent.")
        case .unavailable: error = featureText("Gerade ist kein Werbevideo da. Versuch es später noch einmal.", "No video ad is available right now. Please try again later.")
        }
        return false
    }

    func refreshStatus() async {
        do {
            let s = try await repository.status()
            status = s
            tokenLimit = s.chatTokenLimit
        } catch { self.error = error.aiMessage }
    }

    func addImages(_ items: [Data]) {
        let limit = status?.maxImagesPerMessage ?? 3
        images = Array((images + items).prefix(limit))
    }

    func send(_ text: String, user: User) async -> Bool {
        guard !sending, !closed, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        sending = true
        error = nil
        let encoded = images.compactMap { AiImageEncoder.encode($0) }
        if encoded.count != images.count {
            sending = false
            error = featureText("Ein Bild konnte nicht gelesen werden.", "One image could not be read.")
            return false
        }
        // Eigene Nachricht sofort zeigen; bei Fehler zurücknehmen, damit nichts doppelt erscheint.
        let shown = AiMessage(role: "user", text: images.isEmpty ? text : "\(text)\n[\(images.count) \(featureText("Bild", "image"))]")
        messages.append(shown)
        do {
            guard let reply = try await deliver(text.trimmingCharacters(in: .whitespacesAndNewlines), encoded, user: user) else {
                messages.removeAll { $0.id == shown.id }
                sending = false
                return false
            }
            chatId = reply.chatId
            messages.append(AiMessage(role: "assistant", text: reply.reply))
            tokens = reply.tokens
            tokenLimit = reply.tokenLimit
            closed = reply.closed
            images = []
            sending = false
            await refreshStatus()
            return true
        } catch {
            messages.removeAll { $0.id == shown.id }
            sending = false
            self.error = error.aiMessage
            return false
        }
    }

    func newChat() {
        guard !sending else { return }
        chatId = nil; messages = []; tokens = 0; closed = false; images = []; showHistory = false; error = nil
    }

    func continueInNewChat() async {
        guard !sending else { return }
        guard let id = chatId else { return }
        sending = true
        do {
            let newId = try await repository.continueChat(id: id)
            let detail = try await repository.chat(id: newId)
            chatId = newId; messages = []; tokens = detail.tokens; tokenLimit = detail.tokenLimit; closed = false
        } catch { self.error = error.aiMessage }
        sending = false
    }

    func toggleHistory() async {
        guard !sending else { return }
        showHistory.toggle()
        guard showHistory else { return }
        await loadHistory()
    }

    /// Auch beim Öffnen des Assistenten, damit der Server wach ist und die Liste schon bereitliegt.
    func loadHistory() async {
        if history.isEmpty { history = AiHistoryCache.load() }
        guard !historyLoading else { return }
        historyLoading = true
        defer { historyLoading = false }
        do {
            history = try await repository.chats()
            AiHistoryCache.save(history)
        } catch { if showHistory { self.error = error.aiMessage } }
    }

    private func show(_ detail: AiChatDetail) {
        chatId = detail.id; messages = detail.messages; tokens = detail.tokens; tokenLimit = detail.tokenLimit; closed = detail.closed
        showHistory = false; images = []
    }

    func open(_ id: String) async {
        guard !sending, !openingChat else { return }
        // Schon einmal geöffnet: sofort zeigen und im Hintergrund auffrischen.
        let known = details[id]
        if let known { show(known) }
        openingChat = known == nil
        defer { openingChat = false }
        do {
            let detail = try await repository.chat(id: id)
            details[id] = detail
            if known == nil || (chatId == id && !sending) { show(detail) }
        } catch { if known == nil { self.error = error.aiMessage } }
    }

    func delete(_ id: String) async {
        guard !sending else { return }
        do {
            try await repository.delete(id: id)
            history.removeAll { $0.id == id }
            details[id] = nil
            AiHistoryCache.save(history)
            if chatId == id { newChat() }
        } catch { self.error = error.aiMessage }
    }
}

/// KI-Assistent (Claude über den Server): Fragen zu Fahrzeug und Technik, Bilddiagnose, Verlauf. Für alle offen.
/// Gleiche Aufteilung wie Android `AiChatScreen`. Kontingente, Werbung und Chat-Grenze prüft der Server.
struct AiChatView: View {
    /// Im Chat- und KI-Bereich stört die Tab-Leiste (Eingabefeld unten): ausgeblendet, solange der Bildschirm offen ist.
    @StateObject private var hidesTabBar = TabBarHider()
    @EnvironmentObject var auth: AuthViewModel
    @StateObject private var vm = AiChatViewModel()
    @State private var draft = ""
    @State private var picked: [PhotosPickerItem] = []
    @State private var notice: String?
    private let speech = AVSpeechSynthesizer()

    var body: some View {
        VStack(spacing: 0) {
            if vm.sending { ProgressView().progressViewStyle(.linear).tint(AppColor.accent) }
            if let message = vm.error ?? notice {
                Text(message).font(.footnote).foregroundColor(AppColor.error).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.s)
                    .onTapGesture { vm.error = nil; notice = nil }
            }
            if let status = vm.status, !status.available {
                Text(featureText("Die KI ist noch nicht freigeschaltet. Sie startet mit einem der nächsten Updates.", "The AI is not switched on yet. It starts with one of the next updates."))
                    .font(.footnote).foregroundColor(AppColor.textSecondary).padding(RVSpacing.l)
            }
            if let status = vm.status, status.available, !status.chatAvailable {
                Text(featureText("Der KI-Chat wird gerade für alle vorbereitet. Bitte versuche es bald wieder.", "The AI chat is being prepared for everyone. Please try again soon."))
                    .font(.footnote).foregroundColor(AppColor.textSecondary).padding(RVSpacing.l)
            }
            if vm.showHistory { historyList } else { conversation }
        }
        .background(RVBackdrop())
        .navigationTitle(featureText("KI-Assistent", "AI assistant"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button { Task { await vm.toggleHistory() } } label: { Image(systemName: "clock.arrow.circlepath") }
                Button { vm.newChat() } label: { Image(systemName: "square.and.pencil") }
            }
        }
        .task { await vm.refreshStatus() }
        .task { await vm.loadHistory() }
        .onChange(of: picked) { items in
            guard !items.isEmpty else { return }
            Task {
                var loaded: [Data] = []
                for item in items { if let data = try? await item.loadTransferable(type: Data.self) { loaded.append(data) } }
                vm.addImages(loaded)
                picked = []
            }
        }
    }

    private var conversation: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 10) {
                        if vm.messages.isEmpty { intro }
                        ForEach(vm.messages) { message in
                            bubble(message).id(message.id)
                        }
                        if vm.sending {
                            HStack(spacing: RVSpacing.s) {
                                ProgressView().tint(AppColor.accent)
                                Text(featureText("Antwort wird erstellt …", "Preparing your answer …"))
                                    .font(.footnote).foregroundColor(AppColor.textSecondary)
                                Spacer()
                            }.id("ai-working")
                        }
                    }
                    .padding(RVSpacing.l)
                }
                .onChange(of: vm.messages.count) { _ in
                    if let last = vm.messages.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
                }
                .onChange(of: vm.sending) { working in
                    if working { withAnimation { proxy.scrollTo("ai-working", anchor: .bottom) } }
                }
            }
            if vm.closed {
                VStack(spacing: RVSpacing.s) {
                    Text(featureText("Dieser Chat ist voll.", "This chat is full.")).font(.footnote).foregroundColor(AppColor.textSecondary)
                    RidiversePrimaryButton(title: LocalizedStringKey(featureText("Im neuen Chat fortsetzen", "Continue in a new chat")), isLoading: vm.sending) { Task { await vm.continueInNewChat() } }
                }.padding(RVSpacing.l)
            } else {
                if vm.tokens > 0 {
                    ProgressView(value: min(1, Double(vm.tokens) / Double(max(1, vm.tokenLimit)))).tint(AppColor.accent).frame(height: 2)
                }
                if !vm.images.isEmpty {
                    HStack(spacing: RVSpacing.s) {
                        ForEach(Array(vm.images.enumerated()), id: \.offset) { index, data in
                            if let image = UIImage(data: data) {
                                ZStack(alignment: .topTrailing) {
                                    Image(uiImage: image).resizable().scaledToFill().frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous)).allowsHitTesting(false)
                                    Button { vm.images.remove(at: index) } label: {
                                        Image(systemName: "xmark.circle.fill").foregroundColor(AppColor.accent).background(Circle().fill(AppColor.onBrand))
                                            .frame(width: 32, height: 32, alignment: .topTrailing).contentShape(Rectangle())
                                    }
                                }
                            }
                        }
                        Spacer()
                    }.padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.s)
                }
                if vm.adIsNext && vm.status?.chatAvailable == true {
                    Label(featureText("Vor dieser Nachricht kommt ein kurzes Werbevideo.", "A short video ad comes before this message."), systemImage: "play.rectangle")
                        .font(.caption).foregroundColor(AppColor.textSecondary).frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, RVSpacing.l).padding(.top, RVSpacing.s)
                }
                inputBar
            }
        }
    }

    private var inputBar: some View {
        let maxImages = vm.status?.maxImagesPerMessage ?? 3
        let canSend = !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !vm.sending && vm.status?.available == true && vm.status?.chatAvailable == true
        return HStack(alignment: .bottom, spacing: RVSpacing.s) {
            if vm.status == nil || (vm.status?.imagesLeft ?? 0) > 0 {
                PhotosPicker(selection: $picked, maxSelectionCount: maxImages, matching: .images) {
                    Image(systemName: "photo.badge.plus").font(.system(size: 22)).foregroundColor(AppColor.accent).frame(width: 32, height: 32).contentShape(Rectangle())
                }
            } else {
                Button {
                    notice = featureText("Deine drei Bilder sind für die nächsten Stunden verbraucht.", "Your three images are used up for the next few hours.")
                } label: {
                    Image(systemName: "photo.badge.plus").font(.system(size: 22)).foregroundColor(AppColor.textSecondary).frame(width: 32, height: 32)
                }
            }
            TextField(featureText("Frage stellen …", "Ask something …"), text: $draft, axis: .vertical)
                .lineLimit(1...5)
                .foregroundColor(AppColor.textPrimary)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(AppColor.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .onChange(of: draft) { value in
                    let limit = vm.status?.messageMaxChars ?? 1500
                    if value.count > limit { draft = String(value.prefix(limit)) }
                }
            Button {
                let text = draft
                guard let user = auth.currentUser else { return }
                Task { if await vm.send(text, user: user) { draft = "" } }
            } label: {
                Image(systemName: "paperplane.fill").font(.system(size: 20)).foregroundColor(canSend ? AppColor.accent : AppColor.textSecondary).frame(width: 32, height: 32).contentShape(Rectangle())
            }.disabled(!canSend)
        }
        .padding(.horizontal, RVSpacing.m).padding(.vertical, RVSpacing.s)
    }

    private var historyList: some View {
        List {
            if vm.history.isEmpty && vm.historyLoading { ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear) }
            else if vm.history.isEmpty { Text(featureText("Noch keine Chats.", "No chats yet.")).foregroundColor(AppColor.textSecondary).listRowBackground(Color.clear) }
            ForEach(vm.history) { chat in
                Button { Task { await vm.open(chat.id) } } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(chat.title.isEmpty ? featureText("Chat", "Chat") : chat.title).foregroundColor(AppColor.textPrimary).lineLimit(1)
                        if chat.closed { Text(featureText("Voll", "Full")).font(.caption).foregroundColor(AppColor.textSecondary) }
                    }
                }
                .listRowBackground(AppColor.background)
                .swipeActions { Button(role: .destructive) { Task { await vm.delete(chat.id) } } label: { Label(featureText("Löschen", "Delete"), systemImage: "trash") } }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .overlay { if vm.openingChat { ProgressView().controlSize(.large) } }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(featureText("Frag mich zu deinem Fahrzeug", "Ask me about your vehicle")).font(.headline).foregroundColor(AppColor.textPrimary)
            Text(featureText("Fehlersuche, Wartung, Technik und die App. Bei Sicherheitsthemen empfehle ich im Zweifel die Werkstatt.", "Troubleshooting, maintenance, tech and the app. For safety issues I recommend a workshop when in doubt."))
                .font(.footnote).foregroundColor(AppColor.textSecondary)
            if vm.status?.chatAvailable == true {
                let left = vm.status?.imagesLeft ?? 0
                Text(featureText("Bilddiagnose: noch \(left) von 3 Bildern in diesem 3-Stunden-Fenster.", "Image diagnosis: \(left) of 3 images left in this 3-hour window.")).font(.footnote).foregroundColor(AppColor.textSecondary)
            }
            if vm.status?.chatAvailable == true, let left = vm.status?.messagesLeftToday {
                Text(featureText("Heute noch \(left) Nachrichten.", "\(left) messages left today.")).font(.footnote).foregroundColor(AppColor.textSecondary)
            }
        }
        .padding(RVSpacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColor.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func bubble(_ message: AiMessage) -> some View {
        let mine = message.role == "user"
        return HStack {
            if mine { Spacer(minLength: 40) }
            VStack(alignment: .leading, spacing: 6) {
                Text(message.text).foregroundColor(mine ? AppColor.onBrand : AppColor.textPrimary)
                if !mine {
                    Button {
                        speech.stopSpeaking(at: .immediate)
                        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
                        speech.speak(AiSpeech.utterance(message.text))
                    } label: { Image(systemName: "speaker.wave.2").font(.system(size: 14)).foregroundColor(AppColor.textSecondary) }
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(mine ? AppColor.accent : AppColor.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            if !mine { Spacer(minLength: 40) }
        }
    }
}
