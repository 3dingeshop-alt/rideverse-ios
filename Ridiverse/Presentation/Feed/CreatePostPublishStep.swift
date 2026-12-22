import SwiftUI

/// Schritt 3 des Erstellen-Ablaufs: Fortschritt, Fehler mit „Erneut versuchen“. Der Entwurf bleibt bis zum Erfolg gespeichert.
/// Bei Erfolg schließt der Ablauf selbst; der Feed zeigt danach die Bestätigung. Das Hochladen liegt im `FeedViewModel`.
struct CreatePostPublishStep: View {
    @ObservedObject var flow: UploadFlowModel
    @ObservedObject var vm: FeedViewModel
    let onClose: () -> Void
    @EnvironmentObject var auth: AuthViewModel

    var body: some View {
        VStack(spacing: RVSpacing.l) {
            Spacer(minLength: 0)
            switch vm.uploadState {
            case .failure(let message): failure(message)
            case .success: working(featureText("Fertig.", "Done."))
            case .working(let status): working(status)
            case .idle: working(featureText("Wird vorbereitet …", "Preparing …"))
            }
            Spacer(minLength: 0)
        }
        .padding(RVSpacing.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: vm.uploadState) { state in
            if case .success = state {
                RVHaptic.success()
                onClose()
            }
        }
    }

    // MARK: Läuft

    private func working(_ status: String) -> some View {
        VStack(spacing: RVSpacing.m) {
            if flow.kind == .video, let progress = vm.uploadProgress {
                ZStack {
                    Circle().stroke(AppColor.separator, lineWidth: 10)
                    Circle().trim(from: 0, to: CGFloat(max(0.01, min(1, progress))))
                        .stroke(AppColor.brandGradient, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.easeOut(duration: 0.3), value: progress)
                    Text("\(Int((progress * 100).rounded())) %")
                        .font(.title2.monospacedDigit().weight(.bold)).foregroundColor(AppColor.textPrimary)
                }
                .frame(width: 140, height: 140)
                .padding(.bottom, RVSpacing.s)
            } else {
                ProgressView().tint(AppColor.accent).scaleEffect(1.4).padding(RVSpacing.m)
            }
            Text(status).font(.subheadline).foregroundColor(AppColor.textSecondary).multilineTextAlignment(.center)
            if flow.isSponsorUpload {
                Text(featureText("Dein Sponsor-Video wird nach dem Upload geprüft und erscheint nach der Freigabe.",
                                 "Your sponsor video is reviewed after the upload and appears once approved."))
                    .font(.footnote).foregroundColor(AppColor.textSecondary).multilineTextAlignment(.center)
            }
            RidiverseSecondaryButton(title: LocalizedStringKey(featureText("Im Hintergrund fortsetzen", "Continue in background")), action: onClose)
                .padding(.top, RVSpacing.m)
        }
    }

    // MARK: Fehler

    private func failure(_ message: String) -> some View {
        VStack(spacing: RVSpacing.m) {
            Image(systemName: "exclamationmark.triangle").font(.largeTitle).foregroundColor(AppColor.error)
            Text(featureText("Veröffentlichen fehlgeschlagen", "Publishing failed")).font(.headline).foregroundColor(AppColor.textPrimary)
            Text(message).font(.subheadline).foregroundColor(AppColor.textSecondary).multilineTextAlignment(.center)
            Text(featureText("Dein Entwurf bleibt gespeichert.", "Your draft stays saved.")).font(.footnote).foregroundColor(AppColor.textSecondary)
            RidiversePrimaryButton(title: LocalizedStringKey(featureText("Erneut versuchen", "Try again"))) {
                if let user = auth.currentUser { flow.submit(feed: vm, user: user) }
            }
            RidiverseSecondaryButton(title: LocalizedStringKey(featureText("Entwurf bearbeiten", "Edit draft"))) {
                vm.resetUploadState()
                flow.step = .details
                Task { await flow.loadAllowance(); await flow.loadSponsor(forceRefresh: true) }
            }
            Button(featureText("Schließen", "Close"), action: onClose).foregroundColor(AppColor.textSecondary).padding(.top, RVSpacing.xs)
        }
    }
}
