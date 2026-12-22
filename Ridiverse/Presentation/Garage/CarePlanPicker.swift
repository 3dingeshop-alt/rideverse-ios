import SwiftUI

/// Pflegestufe und Ziele eines Fahrzeugs: ein Tipp je Auswahl. In „Fahrzeug hinzufügen“ und auf der Pflegeseite.
struct CarePlanPicker: View {
    @Binding var plan: CarePlan

    var body: some View {
        VStack(alignment: .leading, spacing: RVSpacing.m) {
            HStack(alignment: .top, spacing: RVSpacing.s) {
                ForEach(CareLevel.allCases) { level in levelTile(level) }
            }
            Text(plan.level.detail).font(.footnote).foregroundColor(AppColor.textSecondary)
            Text(featureText("Was hast du vor?", "What are your goals?")).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: RVSpacing.s)], alignment: .leading, spacing: RVSpacing.s) {
                ForEach(CareGoal.allCases) { goal in goalChip(goal) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func levelTile(_ level: CareLevel) -> some View {
        let selected = plan.level == level
        return Button {
            plan.level = level
            RVHaptic.light()
        } label: {
            VStack(spacing: RVSpacing.xs) {
                Image(systemName: level.icon).font(.title3.weight(.semibold))
                Text(level.title).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundColor(selected ? AppColor.onBrand : AppColor.textPrimary)
            .frame(maxWidth: .infinity, minHeight: 64)
            .padding(.horizontal, RVSpacing.xs)
            .background(selected ? AppColor.pulse : AppColor.surfaceRaised, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(RVPressStyle())
        .accessibilityLabel(level.title + ", " + level.detail)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private func goalChip(_ goal: CareGoal) -> some View {
        let selected = plan.has(goal)
        return Button {
            plan.toggle(goal)
            RVHaptic.light()
        } label: {
            HStack(spacing: RVSpacing.xs) {
                Image(systemName: selected ? "checkmark" : "plus").font(.caption.weight(.bold))
                Text(goal.title).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundColor(selected ? AppColor.onBrand : AppColor.textPrimary)
            .frame(maxWidth: .infinity, minHeight: 40)
            .padding(.horizontal, RVSpacing.s)
            .background(selected ? AppColor.pulse : AppColor.surfaceRaised, in: Capsule())
            .contentShape(Rectangle())
        }
        .buttonStyle(RVPressStyle())
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}
