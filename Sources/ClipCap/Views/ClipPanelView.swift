import ClipCapCore
import SwiftUI

/// The floating clipboard-history panel (see docs/mockup.png).
struct ClipPanelView: View {
    @ObservedObject var viewModel: PanelViewModel
    @ObservedObject var store: ClipStore
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(PrefKey.monitoringPaused) private var monitoringPaused = false

    var body: some View {
        let items = viewModel.visibleItems

        VStack(spacing: 0) {
            header
            searchBar
                .padding(.horizontal, 14)
                .padding(.bottom, 10)
            content(items)
            footer(count: items.count)
        }
        .frame(width: PanelController.panelSize.width, height: PanelController.panelSize.height)
        .background(
            ZStack {
                VisualEffectBackground(material: colorScheme == .dark ? .hudWindow : .popover)
                // A light tint keeps text readable over bright or busy wallpapers.
                (colorScheme == .dark ? Color.black.opacity(0.38) : Color.white.opacity(0.45))
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.16 : 0.10), lineWidth: 1)
        )
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 8) {
            Text("ClipCap")
                .font(.system(size: 17, weight: .semibold))
            if monitoringPaused {
                Text("Paused")
                    .font(.system(size: 10, weight: .semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.orange.opacity(0.25)))
                    .foregroundStyle(Color.orange)
                    .help("Clipboard monitoring is paused. Resume it from the menu bar icon.")
            }
            Spacer()
            Button {
                viewModel.onOpenSettings?()
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Settings (⌘,)")
        }
        .padding(.leading, 16)
        .padding(.trailing, 10)
        .padding(.top, 12)
        .padding(.bottom, 10)
    }

    // MARK: Search

    private var searchBar: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
            SearchField(text: $viewModel.query, placeholder: "Search clipboard…", viewModel: viewModel)
                .frame(height: 20)
            if !viewModel.query.isEmpty {
                Button {
                    viewModel.clearQuery()
                    viewModel.focusSearchField()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Clear search (esc)")
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.07))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    // MARK: List

    @ViewBuilder
    private func content(_ items: [ClipItem]) -> some View {
        if items.isEmpty {
            EmptyStateView(
                isSearching: !viewModel.query.isEmpty || viewModel.filter != .all,
                isPaused: monitoringPaused
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 8) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            ClipCardView(
                                item: item,
                                index: index,
                                isSelected: index == viewModel.selectedIndex,
                                imageStore: store.imageStore,
                                onPaste: {
                                    viewModel.selectedIndex = index
                                    let shift = NSEvent.modifierFlags.contains(.shift)
                                    viewModel.paste(item, invertPlainText: shift)
                                },
                                onPin: { store.togglePin(item) },
                                onDelete: { viewModel.delete(item) }
                            )
                            .id(item.id)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 2)
                    .padding(.bottom, 8)
                }
                .onChange(of: viewModel.selectedIndex) { index in
                    guard items.indices.contains(index) else { return }
                    withAnimation(.easeOut(duration: 0.12)) {
                        proxy.scrollTo(items[index].id)
                    }
                }
                .onChange(of: viewModel.showToken) { _ in
                    if let first = items.first {
                        proxy.scrollTo(first.id, anchor: .top)
                    }
                }
            }
        }
    }

    // MARK: Footer

    private func footer(count: Int) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text(count == 1 ? "1 item" : "\(count) items")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                Spacer()
                FilterBar(selection: $viewModel.filter)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            Divider().opacity(0.6)

            HStack(spacing: 0) {
                Text(viewModel.notice ?? "Press ⏎ to paste  |  ⌘ + 1, 2… for quick paste  |  esc to close")
                    .font(.system(size: 11))
                    .foregroundStyle(viewModel.notice == nil ? Color.secondary : Color.orange)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .frame(height: 30)
        }
    }
}

/// "All | Text | Images" toggle.
struct FilterBar: View {
    @Binding var selection: ClipFilter

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(ClipFilter.allCases.enumerated()), id: \.element) { index, filter in
                if index > 0 {
                    Text("|")
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                }
                Button {
                    selection = filter
                } label: {
                    Text(filter.title)
                        .font(.system(size: 12, weight: selection == filter ? .semibold : .regular))
                        .foregroundStyle(selection == filter ? Color.primary : Color.secondary)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .help("Filter (⇥ to switch)")
    }
}

struct EmptyStateView: View {
    let isSearching: Bool
    let isPaused: Bool

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: isSearching ? "magnifyingglass" : "doc.on.clipboard")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(.tertiary)
            Text(isSearching ? "No matching clips" : "Your clipboard history is empty")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
            Text(subtitle)
                .font(.system(size: 12))
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 260)
        }
        .padding()
    }

    private var subtitle: String {
        if isSearching { return "Try a different word, or switch the filter back to All." }
        if isPaused { return "Monitoring is paused. Resume it from the ClipCap menu bar icon." }
        return "Copy text, links or images with ⌘C and they'll show up here."
    }
}

/// Native translucent "glass" background.
struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        // Stay vibrant even though ClipCap is never the active app.
        view.state = .active
        view.material = material
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
    }
}

/// An AppKit text field, so the panel can focus it instantly on open.
struct SearchField: NSViewRepresentable {
    @Binding var text: String
    var placeholder: String
    var viewModel: PanelViewModel

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 14)
        field.placeholderString = placeholder
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.lineBreakMode = .byTruncatingTail
        field.delegate = context.coordinator
        viewModel.searchField = field
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        if field.stringValue != text {
            field.stringValue = text
        }
        if viewModel.searchField !== field {
            viewModel.searchField = field
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var text: Binding<String>

        init(text: Binding<String>) {
            self.text = text
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            text.wrappedValue = field.stringValue
        }
    }
}
