import SwiftUI
import Photos
import Vision

enum ImageReader {
    // Not every model can see pictures, so the phone reads their text and labels for it.
    static func describe(_ image: UIImage) async -> String {
        guard let cg = image.cgImage else { return "The photo could not be read." }
        return await Task.detached {
            let text = VNRecognizeTextRequest()
            let labels = VNClassifyImageRequest()
            try? VNImageRequestHandler(cgImage: cg, orientation: .up).perform([text, labels])
            let words = (text.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
            let things = (labels.results ?? []).filter { $0.confidence > 0.3 }.prefix(6).map { $0.identifier }.joined(separator: ", ")
            return "A photo was attached. You cannot see it. Labels: \(things). Text in it:\n\(words)"
        }.value
    }
}

struct AttachMenu: View {
    var attach: (String) -> Void
    var photos: () -> Void
    var files: () -> Void
    @Binding var extra: Bool
    @AppStorage("web") var web = false
    @State var images: [UIImage] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !images.isEmpty {
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(images.indices, id: \.self) { i in
                            Button { use(images[i]) } label: {
                                Image(uiImage: images[i]).resizable().scaledToFill().frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 12))
                            }
                        }
                    }
                }.frame(height: 64)
            }
            Button("Photos", systemImage: "photo", action: photos)
            Button("Files", systemImage: "doc", action: files)
            Divider()
            Toggle("Extra Thinking", isOn: $extra)
            Toggle("Web search", isOn: $web)
        }
        .padding()
        .frame(width: 280)
        .fixedSize(horizontal: false, vertical: true)
        .presentationCompactAdaptation(.popover)
        .onAppear(perform: load)
    }
    func use(_ image: UIImage) {
        Task { attach(await ImageReader.describe(image)) }
    }
    func load() {
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
            DispatchQueue.main.async {
                guard status == .authorized || status == .limited else { return }
                let options = PHFetchOptions()
                options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
                options.fetchLimit = 20
                let request = PHImageRequestOptions()
                request.deliveryMode = .highQualityFormat
                images = []
                PHAsset.fetchAssets(with: .image, options: options).enumerateObjects { asset, _, _ in
                    PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: 1200, height: 1200), contentMode: .aspectFit, options: request) { image, _ in
                        if let image { DispatchQueue.main.async { images.append(image) } }
                    }
                }
            }
        }
    }
}
