import SwiftUI
import PhotosUI

/// Banner gestalten: eigenes Foto mit Ausschnitt oder fertiges Motiv mit Schriftzug. Die Wahl erscheint sofort im Profil,
/// hochgeladen wird im Hintergrund (`ProfileView.applyBanner`).
struct BannerStudioView: View {
    let hasBanner: Bool
    let onApply: (UIImage) -> Void
    let onRemove: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var design = BannerDesign.palette
    @State private var slogan = ""
    @State private var item: PhotosPickerItem?
    @State private var cropImage: UIImage?
    @State private var message: String?
    private let limit = 24
    private let columns = Array(repeating: GridItem(.flexible(), spacing: RVSpacing.s), count: 2)
    private let ratio: CGFloat = BannerCropView.outputSize.width / BannerCropView.outputSize.height

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: RVSpacing.m) {
                    PhotosPicker(selection: $item, matching: .images) {
                        RVListRow(icon: "photo", title: featureText("Eigenes Foto", "Your own photo"),
                                  subtitle: featureText("Ausschnitt selbst bestimmen", "Choose the crop yourself"), tint: AppColor.accent)
                    }
                    .buttonStyle(.plain)
                    .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
                    .padding(.horizontal, RVSpacing.l)

                    RVSectionHeader(title: featureText("Fertige Motive", "Ready-made designs"))
                    BannerArtwork(design: design, slogan: slogan)
                        .aspectRatio(ratio, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
                        .padding(.horizontal, RVSpacing.l)
                    TextField(featureText("Schriftzug (freiwillig)", "Slogan (optional)"), text: $slogan)
                        .submitLabel(.done)
                        .padding(RVSpacing.m)
                        .background(AppColor.fieldGlass, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
                        .padding(.horizontal, RVSpacing.l)
                        .onChange(of: slogan) { value in if value.count > limit { slogan = String(value.prefix(limit)) } }
                    LazyVGrid(columns: columns, spacing: RVSpacing.s) {
                        ForEach(BannerDesign.allCases) { option in tile(option) }
                    }
                    .padding(.horizontal, RVSpacing.l)
                    RidiversePrimaryButton(title: LocalizedStringKey(featureText("Motiv verwenden", "Use design")), isEnabled: true) { useDesign() }
                        .padding(.horizontal, RVSpacing.l)
                    if hasBanner {
                        Button(role: .destructive) { onRemove(); dismiss() } label: {
                            Label(featureText("Banner entfernen", "Remove banner"), systemImage: "trash")
                                .font(.subheadline.weight(.semibold)).foregroundColor(AppColor.error)
                                .frame(maxWidth: .infinity).padding(.vertical, RVSpacing.m)
                        }
                    }
                }
                .padding(.vertical, RVSpacing.l)
            }
            .background(RVBackdrop())
            .foregroundColor(AppColor.textPrimary)
            .navigationTitle(featureText("Profilbanner", "Profile banner"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(featureText("Abbrechen", "Cancel")) { dismiss() } }
            }
        }
        .toast($message, isError: true)
        .rideverseAppearance()
        .onChange(of: item) { picked in Task { await load(picked) } }
        .fullScreenCover(isPresented: Binding(get: { cropImage != nil }, set: { if !$0 { cropImage = nil } })) {
            if let image = cropImage {
                BannerCropView(image: image, onCancel: { cropImage = nil }) { cropped in
                    cropImage = nil
                    onApply(cropped)
                    dismiss()
                }
            }
        }
    }

    private func tile(_ option: BannerDesign) -> some View {
        let selected = option == design
        return Button { withAnimation(RVMotion.settle) { design = option } } label: {
            VStack(spacing: RVSpacing.xs) {
                BannerArtwork(design: option)
                    .aspectRatio(ratio, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: RVRadius.s + 2, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: RVRadius.s + 2, style: .continuous).stroke(selected ? AppColor.accent : AppColor.glassBorder, lineWidth: selected ? 2.5 : 0.5))
                Text(option.title).font(.caption.weight(selected ? .bold : .medium))
                    .foregroundColor(selected ? AppColor.textPrimary : AppColor.textSecondary).lineLimit(1)
            }
        }
        .buttonStyle(RVPressStyle(scale: 0.95))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    @MainActor private func useDesign() {
        let size = BannerCropView.outputSize
        let renderer = ImageRenderer(content: BannerArtwork(design: design, slogan: slogan).frame(width: size.width / 2, height: size.height / 2))
        renderer.scale = 2
        guard let image = renderer.uiImage else {
            message = featureText("Das Motiv konnte nicht erstellt werden.", "Could not create the design.")
            return
        }
        onApply(image)
        dismiss()
    }

    @MainActor private func load(_ picked: PhotosPickerItem?) async {
        guard let picked else { return }
        item = nil
        guard let data = try? await picked.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
            message = featureText("Das Bild konnte nicht geladen werden.", "Could not load the image.")
            return
        }
        cropImage = image
    }
}
