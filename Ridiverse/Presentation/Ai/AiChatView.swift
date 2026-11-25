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

    private let repository = AiRepository.shared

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

    func send(_ text: String) async -> Bool {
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
            let reply = try await repository.send(chatId: chatId, text: text.trimmingCharacters(in: .whitespacesAndNewlines), images: encoded)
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
        do { history = try await repository.chats() } catch { self.error = error.aiMessage }
    }

    func open(_ id: String) async {
        guard !sending else { return }
        do {
            let detail = try await repository.chat(id: id)
            chatId = detail.id; messages = detail.messages; tokens = detail.tokens; tokenLimit = detail.tokenLimit; closed = detail.closed
            showHistory = false; images = []
        } catch { self.error = error.aiMessage }
    }

    func delete(_ id: String) async {
        guard !sending else { return }
        do {
            try await repository.delete(id: id)
            history.removeAll { $0.id == id }
            if chatId == id { newChat() }
        } catch { self.error = error.aiMessage }
    }
}

/// KI-Assistent (Claude Haiku über den Server): Fragen zu Fahrzeug und Technik, Bilddiagnose (Plus), Verlauf.
/// Gleiche Aufteilung wie Android `AiChatScreen`. Kontingente, Plus-Recht und Chat-Grenze prüft der Server.
struct AiChatView: View {
    /// Im Chat- und KI-Bereich stört die Tab-Leiste (Eingabefeld unten): ausgeblendet, solange der Bildschirm offen ist.
    @StateObject private var hidesTabBar = TabBarHider()
    @EnvironmentObject var auth: AuthViewModel
    @StateObject private var vm = AiChatViewModel()
    @State private var draft = ""
    @State private var picked: [PhotosPickerItem] = []
    @State private var notice: String?
    @State private var showPlus = false
    private let speech = AVSpeechSynthesizer()

    var body: some View {
        let isPlus = vm.status?.isPlus == true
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
            if vm.showHistory { historyList } else { conversation(isPlus: isPlus) }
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
        .onChange(of: picked) { items in
            guard !items.isEmpty else { return }
            Task {
                var loaded: [Data] = []
                for item in items { if let data = try? await item.loadTransferable(type: Data.self) { loaded.append(data) } }
                vm.addImages(loaded)
                picked = []
            }
        }
        .sheet(isPresented: $showPlus) { if let user = auth.currentUser { NavigationStack { PlusStatusView(user: user) } } }
    }

    private func conversation(isPlus: Bool) -> some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 10) {
                        if vm.messages.isEmpty { intro(isPlus: isPlus) }
                        ForEach(vm.messages) { message in
                            bubble(message, canSpeak: isPlus).id(message.id)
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
                                    Image(uiImage: image).resizable().scaledToFill().frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    Button { vm.images.remove(at: index) } label: {
                                        Image(systemName: "xmark.circle.fill").foregroundColor(AppColor.accent).background(Circle().fill(AppColor.onBrand))
                                    }
                                }
                            }
                        }
                        Spacer()
                    }.padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.s)
                }
                inputBar(isPlus: isPlus)
            }
        }
    }

    private func inputBar(isPlus: Bool) -> some View {
        let maxImages = vm.status?.maxImagesPerMessage ?? 3
        let canSend = !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !vm.sending && vm.status?.available == true
        return HStack(alignment: .bottom, spacing: RVSpacing.s) {
            // Foto anhängen ist für alle möglich, Senden nur mit Plus (der Server prüft es zusätzlich).
            if !isPlus || (vm.status?.imagesLeft ?? 0) > 0 {
                PhotosPicker(selection: $picked, maxSelectionCount: maxImages, matching: .images) {
                    Image(systemName: "photo.badge.plus").font(.system(size: 22)).foregroundColor(AppColor.accent).frame(width: 32, height: 32)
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
                if !isPlus { notice = featureText("Der KI-Chat ist Teil von Plus.", "The AI chat is part of Plus."); showPlus = true; return }
                let text = draft
                Task { if await vm.send(text) { draft = "" } }
            } label: {
                Image(systemName: "paperplane.fill").font(.system(size: 20)).foregroundColor(canSend ? AppColor.accent : AppColor.textSecondary).frame(width: 32, height: 32)
            }.disabled(!canSend)
        }
        .padding(.horizontal, RVSpacing.m).padding(.vertical, RVSpacing.s)
    }

    private var historyList: some View {
        List {
            if vm.history.isEmpty { Text(featureText("Noch keine Chats.", "No chats yet.")).foregroundColor(AppColor.textSecondary).listRowBackground(Color.clear) }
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
    }

    private func intro(isPlus: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(featureText("Frag mich zu deinem Fahrzeug", "Ask me about your vehicle")).font(.headline).foregroundColor(AppColor.textPrimary)
            Text(featureText("Fehlersuche, Wartung, Technik und die App. Bei Sicherheitsthemen empfehle ich im Zweifel die Werkstatt.", "Troubleshooting, maintenance, tech and the app. For safety issues I recommend a workshop when in doubt."))
                .font(.footnote).foregroundColor(AppColor.textSecondary)
            if isPlus {
                let left = vm.status?.imagesLeft ?? 0
                Text(featureText("Bilddiagnose: noch \(left) von 3 Bildern in diesem 3-Stunden-Fenster.", "Image diagnosis: \(left) of 3 images left in this 3-hour window.")).font(.footnote).foregroundColor(AppColor.textSecondary)
            } else {
                Text(featureText("KI-Chat und Bilddiagnose sind Teil von Plus. Du kannst deine Frage schon schreiben und Fotos anhängen – zum Senden brauchst du Plus. Für einen Fehlercode oder ein kurzes Problem hilft dir der Reparatur-Tab kostenlos.", "AI chat and image diagnosis are part of Plus. You can already write your question and attach photos – sending needs Plus. For an error code or a short problem the Repair tab helps you for free.")).font(.footnote).foregroundColor(AppColor.textSecondary)
            }
            if isPlus, let left = vm.status?.messagesLeftToday {
                Text(featureText("Heute noch \(left) Nachrichten.", "\(left) messages left today.")).font(.footnote).foregroundColor(AppColor.textSecondary)
            }
        }
        .padding(RVSpacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColor.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func bubble(_ message: AiMessage, canSpeak: Bool) -> some View {
        let mine = message.role == "user"
        return HStack {
            if mine { Spacer(minLength: 40) }
            VStack(alignment: .leading, spacing: 6) {
                Text(message.text).foregroundColor(mine ? AppColor.onBrand : AppColor.textPrimary)
                if !mine && canSpeak {
                    Button {
                        let utterance = AVSpeechUtterance(string: message.text)
                        utterance.voice = AVSpeechSynthesisVoice(language: Locale.current.identifier.replacingOccurrences(of: "_", with: "-"))
                        speech.stopSpeaking(at: .immediate)
                        speech.speak(utterance)
                    } label: { Image(systemName: "speaker.wave.2").font(.system(size: 14)).foregroundColor(AppColor.textSecondary) }
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(mine ? AppColor.accent : AppColor.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            if !mine { Spacer(minLength: 40) }
        }
    }
}
