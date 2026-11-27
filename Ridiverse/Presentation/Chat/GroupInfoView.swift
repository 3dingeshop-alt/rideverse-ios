import SwiftUI

/// Gruppeninfo im Stil von WhatsApp: Kopf mit Name und Mitgliederzahl, kompakte Mitgliederliste mit feinen Trennlinien,
/// offene Einladungen und „Gruppe verlassen“. Wird als Sheet geöffnet, damit eine laufende Voice-Sitzung bestehen bleibt.
struct GroupInfoView: View {
    let group: ChatGroup
    let myUid: String
    let gates: PlusGates?
    let onLeave: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var showLeaveConfirm = false
    @State private var showUpsell = false

    private var avatarSize: CGFloat { 40 }
    private var rowInset: CGFloat { RVSpacing.l + avatarSize + RVSpacing.m }
    private var isCreator: Bool { !myUid.isEmpty && group.createdBy == myUid }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    header
                    if isCreator { capacityRow }
                    RVSectionHeader(title: featureText("Mitglieder (\(group.members.count))", "Members (\(group.members.count))"))
                    ForEach(sortedMembers, id: \.self) { uid in memberRow(uid) }
                    if !group.invited.isEmpty {
                        RVSectionHeader(title: featureText("Eingeladen (\(group.invited.count))", "Invited (\(group.invited.count))"))
                        ForEach(group.invited, id: \.self) { uid in invitedRow(uid) }
                    }
                    leaveRow
                }
            }
            .background(RVBackdrop())
            .navigationTitle(featureText("Gruppeninfo", "Group info"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(featureText("Fertig", "Done")) { dismiss() }.foregroundColor(AppColor.accent)
                }
            }
            .confirmationDialog(featureText("Gruppe wirklich verlassen?", "Leave this group?"), isPresented: $showLeaveConfirm, titleVisibility: .visible) {
                Button(featureText("Gruppe verlassen", "Leave group"), role: .destructive) { dismiss(); onLeave() }
            }
            .sheet(isPresented: $showUpsell) { PlusUpsellSheet(reason: .groupLimit(limit: gates?.ownGroupLimit), gates: gates) }
        }
    }

    // MARK: Kopf

    private var header: some View {
        VStack(spacing: RVSpacing.s) {
            Image(systemName: "person.3.fill")
                .font(.title)
                .foregroundColor(AppColor.onBrand)
                .frame(width: 72, height: 72)
                .background(AppColor.brandGradient, in: Circle())
                .accessibilityHidden(true)
            Text(group.name).font(.title3.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                .multilineTextAlignment(.center)
            Text(featureText("\(group.members.count) Mitglieder", "\(group.members.count) members"))
                .font(.footnote).foregroundColor(AppColor.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.xl)
    }

    /// Nur für den Ersteller: wie viele Personen seine Gruppe fasst (Anzeige des Servers, ohne eigene Zahlen).
    @ViewBuilder
    private var capacityRow: some View {
        if let limit = gates?.ownGroupLimit {
            let row = HStack(spacing: RVSpacing.m) {
                Image(systemName: "person.crop.circle.badge.checkmark").foregroundColor(AppColor.accent)
                Text(featureText("Platz für bis zu \(limit) Personen", "Room for up to \(limit) people"))
                    .font(.subheadline).foregroundColor(AppColor.textPrimary)
                Spacer(minLength: RVSpacing.s)
                if gates?.isPlus == false { PlusBadge() }
            }
            .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.m)
            .contentShape(Rectangle())
            Rectangle().fill(AppColor.separator).frame(height: 0.5)
            if gates?.isPlus == false {
                Button { showUpsell = true } label: { row }.buttonStyle(.plain)
            } else {
                row
            }
        }
    }

    // MARK: Listen

    /// Ersteller zuerst, dann ich, dann alphabetisch.
    private var sortedMembers: [String] {
        func rank(_ uid: String) -> Int { uid == group.createdBy ? 0 : (uid == myUid ? 1 : 2) }
        func name(_ uid: String) -> String { group.memberInfo[uid]?.username ?? "" }
        return group.members.sorted {
            rank($0) != rank($1) ? rank($0) < rank($1) : name($0).localizedCaseInsensitiveCompare(name($1)) == .orderedAscending
        }
    }

    private func memberRow(_ uid: String) -> some View {
        let info = group.memberInfo[uid]
        return VStack(spacing: 0) {
            HStack(spacing: RVSpacing.m) {
                AuthorAvatar(avatarUrl: info?.avatarUrl, username: info?.username ?? "", size: avatarSize)
                UsernameLabel(username: info?.username ?? "", isVerified: info?.isVerified ?? false, prefix: "", uid: uid)
                Spacer(minLength: RVSpacing.s)
                if uid == group.createdBy { RVBadge(text: featureText("Ersteller", "Creator")) }
                if uid == myUid { Text(featureText("Du", "You")).font(.caption).foregroundColor(AppColor.textSecondary) }
            }
            .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.s)
            RVDivider(inset: rowInset)
        }
    }

    private func invitedRow(_ uid: String) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: RVSpacing.m) {
                Image(systemName: "person.fill")
                    .foregroundColor(AppColor.textSecondary)
                    .frame(width: avatarSize, height: avatarSize)
                    .background(AppColor.surfaceElevated, in: Circle())
                UsernameLabel(username: "", isVerified: false, prefix: "", uid: uid)
                Spacer(minLength: RVSpacing.s)
                Text(featureText("Eingeladen", "Invited")).font(.caption).foregroundColor(AppColor.textSecondary)
            }
            .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.s)
            RVDivider(inset: rowInset)
        }
    }

    private var leaveRow: some View {
        Button { showLeaveConfirm = true } label: {
            HStack(spacing: RVSpacing.m) {
                Image(systemName: "rectangle.portrait.and.arrow.right")
                Text(featureText("Gruppe verlassen", "Leave group")).font(.body)
                Spacer(minLength: 0)
            }
            .foregroundColor(AppColor.error)
            .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.m)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, RVSpacing.xl)
    }
}
