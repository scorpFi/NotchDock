import SwiftUI
import UniformTypeIdentifiers

struct ShelfModuleView: View {
    @ObservedObject var store: ShelfStore
    @State private var isDropTargeted: Bool = false

    private let gridColumns = [
        GridItem(.adaptive(minimum: 112, maximum: 140), spacing: 10)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            headerRow

            ZStack {
                if store.items.isEmpty {
                    emptyDropZone
                } else {
                    filesGrid
                }

                if isDropTargeted {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.75), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color.white.opacity(0.08))
                        )
                        .overlay {
                            VStack(spacing: 6) {
                                Image(systemName: "tray.and.arrow.down.fill")
                                    .font(.system(size: 24, weight: .semibold))
                                    .foregroundStyle(.white)
                                Text("Drop to park on shelf")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(.white)
                            }
                        }
                        .allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onDrop(of: [UTType.fileURL], isTargeted: $isDropTargeted) { providers in
                store.handleDrop(providers: providers)
            }
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 16)
        .padding(.top, 6)
    }

    private var headerRow: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Drop Shelf")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                Text(store.items.isEmpty
                    ? "Drag files here to hold while switching apps"
                    : "\(store.items.count) \(store.items.count == 1 ? "item" : "items") parked (drag out anytime)")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.48))
            }

            Spacer()

            Button {
                store.pickFilesFromPanel()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "plus")
                        .font(.system(size: 10.5, weight: .bold))
                    Text("Add File")
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(.black)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.white, in: Capsule())
            }
            .buttonStyle(.plain)

            if !store.items.isEmpty {
                Button {
                    store.clearAll()
                } label: {
                    Text("Clear")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.75))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.08), in: Capsule())
                }
                .buttonStyle(.plain)
                .help("Clear all parked files (original files are never deleted)")
            }
        }
    }

    private var emptyDropZone: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(Color.white.opacity(0.08))
                    .frame(width: 48, height: 48)
                Image(systemName: "tray.and.arrow.down")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.white.opacity(0.8))
            }

            Text("Drop files onto the notch")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.88))

            Text("Park CVs, PDFs, or screenshots here, switch to an email or browser tab, then drag them straight out.")
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.46))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.14), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.white.opacity(0.03))
                )
        )
    }

    private var filesGrid: some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVGrid(columns: gridColumns, spacing: 10) {
                ForEach(store.items) { item in
                    shelfCard(item)
                }
            }
            .padding(.top, 2)
            .padding(.bottom, 4)
        }
    }

    private func shelfCard(_ item: ShelfItem) -> some View {
        let preview = store.previewImage(for: item)
        return VStack(spacing: 7) {
            ZStack(alignment: .topTrailing) {
                Group {
                    if item.isImage {
                        Image(nsImage: preview)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 56, height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    } else {
                        Image(nsImage: preview)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 48, height: 48)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 60)

                Button {
                    store.removeItem(id: item.id)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.75))
                        .frame(width: 18, height: 18)
                        .background(Color.black.opacity(0.65), in: Circle())
                }
                .buttonStyle(.plain)
                .help("Remove from Shelf")
            }

            VStack(spacing: 2) {
                Text(item.fileName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.middle)

                if !item.fileSizeLabel.isEmpty {
                    Text(item.fileSizeLabel)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.white.opacity(0.45))
                }
            }
        }
        .padding(9)
        .frame(maxWidth: .infinity)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.white.opacity(0.08), lineWidth: 0.75)
        )
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onDrag {
            NSItemProvider(object: item.url as NSURL)
        }
        .onTapGesture(count: 2) {
            store.openFile(item)
        }
        .contextMenu {
            Button("Open") {
                store.openFile(item)
            }
            Button("Reveal in Finder") {
                store.revealInFinder(item)
            }
            Divider()
            Button("Remove from Shelf") {
                store.removeItem(id: item.id)
            }
        }
        .help("\(item.fileName) - Drag to another app, or double-click to open")
    }
}
