import SwiftUI
import UIKit
import ImageIO

/// No disk cache: GIPHY can withdraw media at any time.
struct StickerImage: UIViewRepresentable {
    let image: UIImage?
    func makeUIView(context: Context) -> UIImageView {
        let view=UIImageView();view.contentMode = .scaleAspectFit;view.isUserInteractionEnabled=false
        view.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        view.setContentCompressionResistancePriority(.defaultLow,for:.vertical)
        return view
    }
    func updateUIView(_ view: UIImageView, context: Context) { view.image=image }
    static func dismantleUIView(_ view: UIImageView, coordinator: ()) { view.stopAnimating();view.image=nil }
    nonisolated static func decode(_ bytes: Data) -> UIImage? {
        guard let source=CGImageSourceCreateWithData(bytes as CFData,nil) else {return nil}
        let count=CGImageSourceGetCount(source)
        guard count>0 else{return nil}
        let step=max(1,Int(ceil(Double(count)/30)))
        var frames:[UIImage]=[];var duration=0.0
        for index in 0..<count {
            let properties=CGImageSourceCopyPropertiesAtIndex(source,index,nil) as? [CFString:Any]
            let gif=properties?[kCGImagePropertyGIFDictionary] as? [CFString:Any]
            duration+=max(0.02,(gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double) ?? (gif?[kCGImagePropertyGIFDelayTime] as? Double) ?? 0.1)
            if index % step == 0,let cg=CGImageSourceCreateThumbnailAtIndex(source,index,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:160,kCGImageSourceCreateThumbnailWithTransform:true] as CFDictionary){frames.append(UIImage(cgImage:cg))}
        }
        return frames.count>1 ? UIImage.animatedImage(with:frames,duration:duration) : frames.first
    }
}

struct RemoteStickerImage: View {
    let url: String?
    @State private var image: UIImage?
    @State private var failed=false
    var body: some View {
        Group {
            if let image {StickerImage(image:image)}
            else if failed {Text("Sticker").font(.caption).foregroundColor(AppColor.textSecondary)}
            else {ProgressView().tint(AppColor.accent)}
        }.task(id:url) {
            image=nil;failed=false
            guard let url,let parsed=URL(string:url) else{return}
            do {let data=try await StickerLibraryRepository.download(parsed,maxBytes:5_000_000);try Task.checkCancellation();let decoded=await Task.detached(priority:.utility){StickerImage.decode(data)}.value;try Task.checkCancellation();image=decoded;failed=image==nil}
            catch is CancellationError {}
            catch {failed=true}
        }
    }
}
