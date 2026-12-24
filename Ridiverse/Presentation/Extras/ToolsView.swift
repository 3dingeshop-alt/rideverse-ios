import SwiftUI

/// „Werkzeuge“ in der Garage: kleine Helfer, die ohne Server auf dem Gerät arbeiten.
struct ToolsView: View {
    @State private var latestRide = RideLog.load().first

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                if let year = YearReview.reviewYear() {
                    RVSectionHeader(title: featureText("Zum Jahreswechsel", "Year in review"))
                    RVGroup {
                        NavigationLink { YearReviewView(year: year) } label: {
                            RVListRow(icon: "calendar", title: YearReviewView.title(year),
                                      subtitle: featureText("Dein Fahrjahr als Bild", "Your riding year as an image"), tint: AppColor.accent)
                        }
                    }
                }
                RVSectionHeader(title: featureText("Unterwegs", "On the road"))
                RVGroup {
                    NavigationLink { ParkingView() } label: {
                        RVListRow(icon: "parkingsign", title: featureText("Wo steht mein Fahrzeug", "Where is my vehicle"),
                                  subtitle: featureText("Parkplatz merken und zurückfinden", "Save your spot and find your way back"))
                    }
                    RVDivider()
                    NavigationLink { MixCalculatorView() } label: {
                        RVListRow(icon: "drop.fill", title: featureText("Gemischrechner", "Mix calculator"),
                                  subtitle: featureText("Wie viel Zweitaktöl auf wie viel Benzin", "How much two-stroke oil for your petrol"))
                    }
                    RVDivider()
                    NavigationLink {
                        if let latestRide { RideShareCardView(ride: latestRide) } else { RideLogView() }
                    } label: {
                        RVListRow(icon: "square.and.arrow.up", title: featureText("Fahrt-Rückblick", "Ride recap"),
                                  subtitle: latestRide == nil ? featureText("Noch keine Fahrt aufgezeichnet", "No ride recorded yet")
                                    : featureText("Letzte Fahrt als Bild teilen", "Share your latest ride as an image"))
                    }
                    RVDivider()
                    NavigationLink { RideLogView() } label: {
                        RVListRow(icon: "list.bullet", title: featureText("Meine Fahrten", "My rides"),
                                  subtitle: featureText("Auch ältere Fahrten teilen", "Share older rides too"))
                    }
                }
            }
            .buttonStyle(.plain)
            .padding(.bottom, RVSpacing.xl)
        }
        .background(AppColor.background.ignoresSafeArea())
        .navigationTitle(featureText("Werkzeuge", "Tools"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { latestRide = RideLog.load().first }
    }
}
