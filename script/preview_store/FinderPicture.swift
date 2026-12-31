import AppKit
import RightHereCore
@testable import RightHereKit
import SwiftUI

/// The part of Finder where the menu is open, for the App Store page. The lines are those that the Finder extension makes for the sample folder. Finder and its own
/// lines are drawn as macOS 26 shows them, because a picture of the real desktop would show the desktop of the Mac that draws it.
struct FinderPicture: View {
    static let size = CGSize(width: 645, height: 446)
    private static let rowHeight: CGFloat = 24
    private static let below: CGFloat = 33
    private static let separatorHeight: CGFloat = 11
    private static let names = ["Archive", "Field Guide", "Letters", "Recordings", "Website"]

    let lines: [StoreMenu.Line]
    private let icons = IconProvider(facts: LiveSystemFacts())
    private let opened = 2
    private var menuStart: CGFloat { simplifiedChinese ? 110 : 132 }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            finder
            menu {
                ownLine("pencil", simplifiedChinese ? "重新命名" : "Rename")
                ownLine("plus.square.on.square", simplifiedChinese ? "复制" : "Duplicate")
                ownLine("eye", simplifiedChinese ? "快速查看" : "Quick Look")
                separator
                ownLine("doc.on.doc", simplifiedChinese ? "拷贝" : "Copy")
                ownLine("square.and.arrow.up", simplifiedChinese ? "共享…" : "Share…")
                separator
                tags
                ownLine("tag", simplifiedChinese ? "标签…" : "Tags…")
                separator
                row(nil, simplifiedChinese ? "快速操作" : "Quick Actions", opens: true)
                ForEach(lines.indices, id: \.self) { index in line(lines[index], isLit: index == opened) }
                separator
                // The service of the app, which macOS puts below the lines of the extension.
                row(nil, StoreApp.displayName + "…", opens: false)
            }
            .padding(.leading, menuStart)
            .padding(.bottom, Self.below)
            if case .submenu(_, _, let children) = lines[opened] {
                menu { ForEach(children.indices, id: \.self) { index in line(children[index], isLit: false) } }
                    .padding(.leading, menuStart + 224)
                    // Its first line stands beside the line that opened it.
                    .padding(.bottom, Self.below + Self.rowHeight + Self.separatorHeight + CGFloat(lines.count - opened - children.count) * Self.rowHeight)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .bottomLeading)
        .clipped()
    }

    // MARK: Finder

    private var finder: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<20, id: \.self) { index in
                HStack(spacing: 7) {
                    if index < Self.names.count {
                        Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
                        Image(nsImage: NSWorkspace.shared.icon(for: .folder)).resizable().frame(width: 17, height: 17)
                        Text(verbatim: Self.names[index]).font(.system(size: 13))
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .frame(height: Self.rowHeight)
                .background(index == 1 ? Color.accentColor.opacity(0.22) : index.isMultiple(of: 2) ? Color.primary.opacity(0.045) : .clear, in: RoundedRectangle(cornerRadius: 6))
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 12)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background(Color(nsColor: .textBackgroundColor))
    }

    // MARK: The menu

    private func menu(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 0, content: content)
            .padding(5)
            .fixedSize()
            .background {
                RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .windowBackgroundColor)).shadow(color: .black.opacity(0.24), radius: 14, y: 6)
            }
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.5) }
    }

    private func line(_ line: StoreMenu.Line, isLit: Bool) -> some View {
        switch line {
        case .action(_, let title, let icon): row(icon, title, opens: false, isLit: isLit)
        case .submenu(let title, let icon, _): row(icon, title, opens: true, isLit: isLit)
        }
    }

    private func ownLine(_ symbol: String, _ title: String) -> some View { row(.symbol(symbol), title, opens: false) }

    private func row(_ icon: Icon?, _ title: String, opens: Bool, isLit: Bool = false) -> some View {
        HStack(spacing: 6) {
            if let image = icons.image(for: icon) {
                Image(nsImage: image).frame(width: 17)
            }
            Text(verbatim: title).font(.system(size: 13))
            Spacer(minLength: opens ? 24 : 8)
            if opens { Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)) }
        }
        .foregroundStyle(isLit ? Color.white : .primary)
        .padding(.horizontal, 11)
        .frame(minWidth: 214, maxWidth: .infinity, minHeight: Self.rowHeight, maxHeight: Self.rowHeight)
        .background(isLit ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 8))
    }

    private var separator: some View {
        Rectangle().fill(Color.primary.opacity(0.13)).frame(height: 1).padding(.horizontal, 11).frame(height: Self.separatorHeight)
    }

    private var tags: some View {
        HStack(spacing: 10) {
            ForEach([Color.red, .orange, .yellow, .green, .blue, .purple, .gray].indices, id: \.self) { index in
                Circle().fill([Color.red, .orange, .yellow, .green, .blue, .purple, .gray][index]).frame(width: 14, height: 14)
            }
        }
        .padding(.leading, 34)
        .frame(height: 28)
    }
}
