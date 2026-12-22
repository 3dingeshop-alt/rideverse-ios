import SwiftUI

/// Fahrzeugfoto: zuerst das gerade gewählte Bild vom Gerät, sonst das gespeicherte aus dem Bild-Cache.
struct GaragePhoto<Content: View>: View {
    let local: UIImage?
    let url: String?
    @ViewBuilder let content: (Image?) -> Content

    var body: some View {
        if let local {
            content(Image(uiImage: local))
        } else if let url, let address = URL(string: url) {
            CachedAsyncImage(url: address) { phase in content(phase.image) }.id(url)
        } else {
            content(nil)
        }
    }
}

/// Hintergrund der Garage. Ein selbst gewählter Garagenhintergrund bleibt scharf; ohne Auswahl füllt das weichgezeichnete Foto des
/// aktiven Fahrzeugs den Bildschirm. Das Fahrzeug selbst steht immer scharf und vollständig davor (`GarageHero`) – die Unschärfe
/// kann es dadurch nie mehr verdecken.
struct GarageBackdrop: View {
    /// Selbst gewählter Hintergrund aus der Community.
    let customUrl: String?
    let vehicleLocal: UIImage?
    let vehicleUrl: String?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                AppColor.background
                if let customUrl {
                    GaragePhoto(local: nil, url: customUrl) { image in layer(image, size: geo.size, blur: 0) }
                } else {
                    GaragePhoto(local: vehicleLocal, url: vehicleUrl) { image in layer(image, size: geo.size, blur: 36) }
                }
                LinearGradient(stops: [
                    .init(color: AppColor.background.opacity(0.45), location: 0),
                    .init(color: AppColor.background.opacity(0.30), location: 0.35),
                    .init(color: AppColor.background.opacity(0.75), location: 0.75),
                    .init(color: AppColor.background.opacity(0.90), location: 1),
                ], startPoint: .top, endPoint: .bottom)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func layer(_ image: Image?, size: CGSize, blur: CGFloat) -> some View {
        if let image {
            image.resizable().scaledToFill()
                .frame(width: size.width, height: size.height)
                .blur(radius: blur, opaque: true)
                .clipped()
        } else {
            Color.clear
        }
    }
}

/// Bühne für das aktive Fahrzeug: das ganze Foto im Originalformat in einem Rahmen (nichts abgeschnitten, auch nicht an den Ecken), darunter Name und Modell.
struct GarageHero: View {
    let scooter: ScooterProfile
    let localPhoto: UIImage?
    let isUploading: Bool
    let height: CGFloat
    let onPhoto: () -> Void

    private var hasPhoto: Bool { localPhoto != nil || scooter.photoUrl != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: RVSpacing.l) {
            if hasPhoto { photo } else { placeholder }
            VStack(alignment: .leading, spacing: RVSpacing.xs) {
                Text(featureText("Aktives Fahrzeug", "Active vehicle")).font(RVType.section).foregroundColor(AppColor.accent)
                Text(scooter.displayName)
                    .font(RVType.display).foregroundColor(AppColor.textPrimary).lineLimit(2).minimumScaleFactor(0.7)
                Label("\(scooter.vehicleCategory.localizedLabel) · \(scooter.brand) \(scooter.model)", systemImage: scooter.vehicleCategory.symbolName)
                    .font(.subheadline).foregroundColor(AppColor.textSecondary).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var photo: some View {
        GaragePhoto(local: localPhoto, url: scooter.photoUrl) { image in
            ZStack {
                if let image {
                    image.resizable().scaledToFit()
                        .accessibilityLabel(featureText("Foto von ", "Photo of ") + scooter.displayName)
                        // Das Foto selbst wird nicht abgerundet: Der Rahmen hält so viel Abstand, dass weder seine Rundung noch die
                        // der Listenzeile (ab iOS 26 größer) eine Ecke des Fahrzeugs abschneidet.
                        .padding(RVSpacing.s)
                        .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
                        .overlay(alignment: .bottomTrailing) { photoButton }
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                } else {
                    ProgressView().tint(AppColor.accent)
                }
            }
            .frame(maxWidth: .infinity)
            // Unten ausgerichtet: Querformat-Fotos rücken nach unten an den Namen, statt oben unter der Leiste zu kleben.
            .frame(height: height, alignment: .bottom)
        }
    }

    private var photoButton: some View {
        Button(action: onPhoto) {
            Group {
                if isUploading {
                    ProgressView().tint(AppColor.textPrimary)
                } else {
                    Image(systemName: "camera.fill").font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                }
            }
            .frame(width: 38, height: 38)
            .background(.ultraThinMaterial, in: Circle())
            .padding(RVSpacing.l)
        }
        .buttonStyle(RVPressStyle(scale: 0.9))
        .disabled(isUploading)
        .accessibilityLabel(isUploading ? featureText("Foto wird hochgeladen", "Uploading photo") : featureText("Foto ändern", "Change photo"))
    }

    private var placeholder: some View {
        Button(action: onPhoto) {
            VStack(spacing: RVSpacing.m) {
                Image(systemName: scooter.vehicleCategory.symbolName)
                    .font(.system(size: 44, weight: .semibold)).foregroundColor(AppColor.onBrand)
                    .frame(width: 92, height: 92).background(AppColor.brandGradient, in: Circle())
                Label(featureText("Foto hinzufügen", "Add photo"), systemImage: "photo.badge.plus")
                    .font(.subheadline.weight(.semibold)).foregroundColor(AppColor.accent)
            }
            .frame(maxWidth: .infinity).frame(height: 200)
            .rvGlass(cornerRadius: RVRadius.xl)
        }
        .buttonStyle(RVPressStyle())
    }
}
