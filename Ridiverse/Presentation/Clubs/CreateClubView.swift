import SwiftUI

/// „Club gründen“: Name, Beschreibung, Stadt und Beitrittsart. Gründen, Limits und Zähler prüft der Server.
struct CreateClubView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var description = ""
    @State private var city = ""
    @State private var policy: Club.JoinPolicy = .open
    /// Derselbe Heimatort wie auf der Clubs-Seite; dient hier nur als Vorschlag.
    @AppStorage("clubs.homeCity") private var homeCity = ""
    @State private var busy = false
    @State private var error: String?
    private let repo = ClubRepository()
    private var canCreate: Bool { name.trimmingCharacters(in: .whitespaces).count >= 3 && !busy }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RVSpacing.l) {
                field(featureText("NAME", "NAME"), featureText("z. B. Simson-Freunde Leipzig", "e.g. Simson friends Leipzig"), $name, limit: 50)
                VStack(alignment: .leading, spacing: RVSpacing.s) {
                    label(featureText("BESCHREIBUNG", "DESCRIPTION"))
                    TextEditor(text: $description)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 110)
                        .padding(RVSpacing.s)
                        .foregroundColor(AppColor.textPrimary)
                        .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
                        .onChange(of: description) { if $0.count > 1000 { description = String($0.prefix(1000)) } }
                    Text("\(description.count)/1000").font(.footnote).foregroundColor(AppColor.textSecondary)
                }
                field(featureText("STADT", "CITY"), featureText("z. B. Leipzig", "e.g. Leipzig"), $city, limit: 60)
                VStack(alignment: .leading, spacing: RVSpacing.s) {
                    label(featureText("BEITRITT", "JOINING"))
                    HStack(spacing: RVSpacing.m) {
                        policyCard(.open, featureText("Offen", "Open"), featureText("Jeder kann direkt beitreten", "Anyone can join directly"))
                        policyCard(.request, featureText("Auf Anfrage", "By request"), featureText("Du nimmst Anfragen an", "You accept requests"))
                    }
                }
                Text(featureText("Bitte keine Kennzeichen oder persönlichen Daten anderer.", "Please do not post licence plates or other people's personal data."))
                    .font(.footnote).foregroundColor(AppColor.textSecondary)
                if let error { Text(error).font(.footnote).foregroundColor(AppColor.error) }
                Button { Task { await create() } } label: {
                    Group { if busy { ProgressView().tint(AppColor.onBrand) } else { Text(featureText("Club gründen", "Found club")) } }
                        .font(.headline).foregroundColor(AppColor.onBrand)
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(canCreate ? AppColor.pulse : AppColor.pulse.opacity(0.4), in: Capsule())
                }
                .disabled(!canCreate)
            }
            .padding(RVSpacing.l)
        }
        .background(RVBackdrop())
        .onAppear { if city.isEmpty { city = homeCity } }
        .navigationTitle(featureText("Club gründen", "Found a club"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button(featureText("Abbrechen", "Cancel")) { dismiss() } } }
    }

    private func label(_ text: String) -> some View { Text(text).font(.footnote.weight(.semibold)).tracking(1).foregroundColor(AppColor.textSecondary) }

    private func field(_ title: String, _ placeholder: String, _ text: Binding<String>, limit: Int) -> some View {
        VStack(alignment: .leading, spacing: RVSpacing.s) {
            label(title)
            TextField(placeholder, text: text)
                .foregroundColor(AppColor.textPrimary)
                .padding(RVSpacing.m)
                .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
                .onChange(of: text.wrappedValue) { if $0.count > limit { text.wrappedValue = String($0.prefix(limit)) } }
        }
    }

    private func policyCard(_ value: Club.JoinPolicy, _ title: String, _ detail: String) -> some View {
        Button { policy = value } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).foregroundColor(AppColor.textPrimary)
                Text(detail).font(.footnote).foregroundColor(AppColor.textSecondary).multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(RVSpacing.m)
            .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous).stroke(policy == value ? AppColor.accent : Color.clear, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
    }

    private func create() async {
        guard !busy else { return }
        busy = true; error = nil
        defer { busy = false }
        do {
            _ = try await repo.create(name: name, description: description, city: city, joinPolicy: policy)
            dismiss()
        } catch { self.error = error.clubMessage }
    }
}
