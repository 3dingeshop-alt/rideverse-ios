import SwiftUI

/// Kurze Einblendung oben unter der Dynamic Island (ersetzt eine Standard-Snackbar). Sie liegt nur mittig über dem Titelbereich,
/// lässt die Knöpfe links und rechts frei und lässt sich wegtippen oder nach oben wischen.
struct ToastModifier: ViewModifier {
    @Binding var message: String?
    var isError: Bool = false

    func body(content: Content) -> some View {
        content
            .overlay {
                // Die Fläche selbst nimmt keine Berührungen an – nur die Einblendung darauf.
                GeometryReader { proxy in
                    VStack(spacing: 0) {
                        if let message {
                            pill(message)
                                .padding(.top, topPadding(proxy.frame(in: .global).minY))
                                .transition(.move(edge: .top).combined(with: .opacity))
                        }
                        Spacer(minLength: 0).allowsHitTesting(false)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .animation(RVMotion.settle, value: message)
    }

    /// Reicht der Inhalt bis unter die Statusleiste, rückt die Einblendung darunter.
    private func topPadding(_ minY: CGFloat) -> CGFloat {
        max(RVSpacing.xs, DeviceSafeArea.top - minY + RVSpacing.xs)
    }

    private func pill(_ text: String) -> some View {
        HStack(spacing: RVSpacing.s) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "info.circle.fill")
                .font(.body.weight(.semibold))
                .foregroundColor(isError ? AppColor.error : AppColor.accent)
            Text(text)
                .font(.footnote.weight(.semibold))
                .foregroundColor(AppColor.textPrimary)
                .lineLimit(4)
                .multilineTextAlignment(.leading)
        }
        .padding(.horizontal, RVSpacing.l)
        .padding(.vertical, RVSpacing.m - 2)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: RVRadius.xl, style: .continuous))
        .background(AppColor.surfaceRaised.opacity(0.75), in: RoundedRectangle(cornerRadius: RVRadius.xl, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: RVRadius.xl, style: .continuous).stroke(isError ? AppColor.error.opacity(0.6) : AppColor.glassBorder, lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
        .padding(.horizontal, RVSpacing.xxxl + RVSpacing.xl)
        .contentShape(Rectangle())
        .onTapGesture { message = nil }
        .gesture(DragGesture(minimumDistance: 8).onEnded { value in if value.translation.height < 0 { message = nil } })
        .accessibilityAddTraits(.isStaticText)
        .task(id: text) {
            // Längere Texte bleiben länger stehen. Beim Wechsel der Meldung bricht diese Aufgabe ab.
            let seconds = min(6, 2.4 + Double(text.count) * 0.03)
            do { try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) } catch { return }
            message = nil
        }
    }
}

extension View {
    func toast(_ message: Binding<String?>, isError: Bool = false) -> some View {
        modifier(ToastModifier(message: message, isError: isError))
    }
}
