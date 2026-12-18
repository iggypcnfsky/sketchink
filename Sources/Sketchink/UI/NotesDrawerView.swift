import SwiftUI

/// Slide-out translucent Liquid Glass Notes Gallery with live vector thumbnails, instant switching, and quick export.
struct NotesDrawerView: View {
    @ObservedObject var controller: SketchDocumentController
    @State private var searchQuery: String = ""
    @State private var renamingID: UUID? = nil
    @State private var renameDraft: String = ""

    private var filteredSummaries: [NoteSummary] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return controller.noteSummaries }
        return controller.noteSummaries.filter { $0.title.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Notes")
                        .font(.system(size: 16, weight: .semibold))
                    Text("\(controller.noteSummaries.count) saved")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    controller.createNewNote()
                } label: {
                    Label("New", systemImage: "plus")
                        .font(.system(size: 12.5, weight: .semibold))
                }
                .glassButton(prominent: true)
                .controlSize(.small)
                .help("New Blank Note (⌘N)")

                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) {
                        controller.isNotesDrawerOpen = false
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 12)

            // Search bar
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                TextField("Search notes…", text: $searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                if !searchQuery.isEmpty {
                    Button {
                        searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .padding(.horizontal, 16)
            .padding(.bottom, 12)

            Divider().opacity(0.25)

            // Notes List
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(filteredSummaries) { item in
                        NoteThumbnailCard(
                            summary: item,
                            isActive: item.id == controller.activeNote.id,
                            thumbnailRevision: controller.thumbnailRevision,
                            isRenaming: renamingID == item.id,
                            renameDraft: $renameDraft,
                            onSelect: {
                                controller.openNote(id: item.id)
                            },
                            onCommitRename: {
                                controller.renameNote(id: item.id, to: renameDraft)
                                renamingID = nil
                            },
                            onStartRename: {
                                renameDraft = item.title
                                renamingID = item.id
                            },
                            onDuplicate: {
                                controller.duplicateNote(id: item.id)
                            },
                            onDelete: {
                                controller.deleteNote(id: item.id)
                            }
                        )
                    }
                }
                .padding(14)
            }

            Divider().opacity(0.25)

            // Footer
            HStack {
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([controller.preferences.notesFolderURL])
                } label: {
                    Label("Show Folder", systemImage: "folder")
                        .font(.caption)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                Spacer()
                Text(".sketchink")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .frame(width: 288)
        .frame(maxHeight: .infinity)
        .liquidGlassRect(cornerRadius: 22)
        .shadow(color: Color.black.opacity(0.18), radius: 22, x: 0, y: 10)
    }
}

private struct NoteThumbnailCard: View {
    let summary: NoteSummary
    let isActive: Bool
    let thumbnailRevision: Int
    let isRenaming: Bool
    @Binding var renameDraft: String
    let onSelect: () -> Void
    let onCommitRename: () -> Void
    let onStartRename: () -> Void
    let onDuplicate: () -> Void
    let onDelete: () -> Void

    @State private var isHovering = false

    private static let relFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topTrailing) {
                Group {
                    if let nsImg = NSImage(contentsOf: summary.thumbnailURL) {
                        Image(nsImage: nsImg)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    } else {
                        Rectangle()
                            .fill(Color.primary.opacity(0.05))
                            .overlay(
                                Image(systemName: "scribble")
                                    .font(.title2)
                                    .foregroundStyle(.tertiary)
                            )
                    }
                }
                .id("\(summary.id.uuidString)-\(thumbnailRevision)")
                .frame(height: 122)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(isActive ? Color.accentColor : Color.primary.opacity(0.10), lineWidth: isActive ? 2.0 : 0.8)
                )

                if isHovering {
                    HStack(spacing: 4) {
                        Button(action: onDuplicate) {
                            Image(systemName: "plus.square.on.square")
                                .font(.system(size: 11, weight: .semibold))
                                .frame(width: 24, height: 24)
                        }
                        .buttonStyle(.plain)
                        .background(.ultraThinMaterial, in: Circle())
                        .help("Duplicate Note")

                        Button(action: onDelete) {
                            Image(systemName: "trash")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.red)
                                .frame(width: 24, height: 24)
                        }
                        .buttonStyle(.plain)
                        .background(.ultraThinMaterial, in: Circle())
                        .help("Delete Note")
                    }
                    .padding(7)
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if isRenaming {
                    TextField("Note title", text: $renameDraft, onCommit: onCommitRename)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12.5, weight: .medium))
                } else {
                    Text(summary.title)
                        .font(.system(size: 12.5, weight: isActive ? .semibold : .medium))
                        .lineLimit(1)
                        .onTapGesture(count: 2, perform: onStartRename)
                }
                Spacer()
                Text(Self.relFormatter.localizedString(for: summary.updatedAt, relativeTo: Date()))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(9)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(isActive ? Color.accentColor.opacity(0.10) : Color.primary.opacity(isHovering ? 0.05 : 0.025))
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
        .onHover { isHovering = $0 }
        .contextMenu {
            Button("Rename", action: onStartRename)
            Button("Duplicate", action: onDuplicate)
            Divider()
            Button("Delete", role: .destructive, action: onDelete)
        }
    }
}
