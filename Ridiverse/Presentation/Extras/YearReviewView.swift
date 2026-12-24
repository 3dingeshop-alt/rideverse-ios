import SwiftUI

/// „Dein 2026“: Jahresrückblick aus den Fahrten auf diesem Gerät, als Bild teilbar.
struct YearReviewView: View {
    let year: Int
    @State private var review: YearReview?
    @State private var image: UIImage?

    static func title(_ year: Int) -> String { featureText("Dein \(String(year))", "Your \(String(year))") }

    var body: some View {
        Group {
            if let review, !review.isShareable {
                empty(review)
            } else {
                ShareCardPreview(image: image) {
                    Text(featureText("Gezählt wird, was auf diesem Gerät aufgezeichnet ist. Keine Orte, kein Tempo.",
                                     "Counts what is recorded on this device. No places, no speed."))
                        .font(.caption).foregroundColor(AppColor.textSecondary)
                }
            }
        }
        .navigationTitle(Self.title(year))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            let value = YearReview.make(year: year, progress: RideProgressStore.sync())
            review = value
            if value.isShareable { image = ShareCard.render(YearCard(review: value)) }
        }
    }

    private func empty(_ review: YearReview) -> some View {
        VStack(spacing: RVSpacing.m) {
            Text("\(review.rideDays) / \(YearReview.minimumRideDays)").font(RVType.display).foregroundColor(AppColor.accent)
            Text(featureText("Noch zu wenig für deinen Rückblick", "Not enough for your recap yet"))
                .font(.headline).foregroundColor(AppColor.textPrimary)
            Text(featureText("Ab \(YearReview.minimumRideDays) Fahrtagen in \(String(year)) entsteht deine Karte. Starte eine Fahrt oder nutze „nur aufzeichnen“ unter Karte → SOS.",
                             "Your card appears after \(YearReview.minimumRideDays) riding days in \(String(year)). Start a ride or use “record only” under Map → SOS."))
                .font(.subheadline).foregroundColor(AppColor.textSecondary).multilineTextAlignment(.center)
        }
        .padding(RVSpacing.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppColor.background.ignoresSafeArea())
    }
}

private struct YearCard: View {
    let review: YearReview

    private var monthNames: [String] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: featureText("de_DE", "en_GB"))
        return formatter.standaloneMonthSymbols ?? []
    }

    var body: some View {
        ShareCardFrame(detail: YearReviewView.title(review.year)) {
            Spacer()
            Text(ShareCard.decimal(review.meters / 1000, digits: review.meters < 100_000 ? 1 : 0))
                .font(ShareCardType.hero).foregroundColor(AppColor.onMedia).lineLimit(1).minimumScaleFactor(0.5)
            Text(featureText("KILOMETER", "KILOMETRES")).font(ShareCardType.unit).foregroundColor(AppColor.onMediaMuted)
            Spacer()
            months
            if let rides = review.rides {
                ShareCardRow(label: featureText("Fahrten", "Rides"), value: "\(rides)")
            }
            ShareCardRow(label: featureText("Fahrtage", "Riding days"), value: "\(review.rideDays)")
            if let best = review.bestMonth, monthNames.indices.contains(best) {
                ShareCardRow(label: featureText("Stärkster Monat", "Best month"), value: monthNames[best])
            }
            ShareCardRow(label: featureText("Längster Tag", "Longest day"), value: ShareCard.decimal(review.longestDayMeters / 1000) + " km")
            ShareCardRow(label: featureText("Wochen am Stück", "Weeks in a row"), value: "\(review.longestStreakWeeks)")
        }
    }

    /// Zwölf Balken, Januar bis Dezember; der stärkste Monat in der Akzentfarbe.
    private var months: some View {
        let top: Double = max(review.monthMeters.max() ?? 0, 1)
        let names = monthNames
        return HStack(alignment: .bottom, spacing: 5) {
            ForEach(0..<12, id: \.self) { index in
                VStack(spacing: RVSpacing.xs) {
                    Rectangle().fill(barColor(index)).frame(height: barHeight(index, top: top))
                    Text(initial(index, in: names))
                        .font(ShareCardType.caption).foregroundColor(AppColor.onMediaMuted)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 112, alignment: .bottom)
        .padding(.bottom, RVSpacing.m)
    }

    private func barColor(_ index: Int) -> Color {
        if index == review.bestMonth { return AppColor.pulse }
        return AppColor.onMedia.opacity(review.monthMeters[index] > 0 ? 0.55 : 0.14)
    }

    private func barHeight(_ index: Int, top: Double) -> CGFloat {
        let share: Double = review.monthMeters[index] / top
        return max(3, CGFloat(share) * 90)
    }

    private func initial(_ index: Int, in names: [String]) -> String {
        names.indices.contains(index) ? String(names[index].prefix(1)) : ""
    }
}
