import SwiftUI

struct CommentStickerCard: View {
    let sticker: CommentSticker
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("RIDEVERSE").font(.caption2)
            Text(sticker.title).font(.headline.weight(.black))
        }
        .foregroundColor(AppColor.onBrand)
        .padding(RVSpacing.m)
        .background(AppColor.brandGradient, in: RoundedRectangle(cornerRadius: RVRadius.m))
        .accessibilityLabel(sticker.title)
    }
}

struct CommentStickerPicker: View {
    let onPick: (String) -> Void
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: RVSpacing.s) {
                ForEach(CommentSticker.all) { sticker in
                    Button { onPick(sticker.command) } label: {
                        VStack(alignment: .leading) {
                            CommentStickerCard(sticker: sticker)
                            if sticker.plus { Text("Plus").font(.caption).foregroundColor(AppColor.textSecondary) }
                        }
                    }.buttonStyle(.plain)
                }
            }.padding(RVSpacing.m)
        }
    }
}
