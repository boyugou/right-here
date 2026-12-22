import RightHereKit
import SwiftUI

/// What the last change in the window did, with the button that takes it back, or why a change was refused. It stands at the foot of the window, over the page, so that it is
/// seen wherever the page is scrolled to; it stays until the next change or until the section is left. ⌘Z takes back the same change, and the ones before it.
struct EditBar: View {
    let model: SetupModel
    @Environment(\.localizer) private var l10n
    @Environment(\.colorScheme) private var scheme

    static func isShown(_ model: SetupModel) -> Bool {
        model.configEdit?.tab == model.selectedTab || model.editRefusal?.tab == model.selectedTab
    }

    private var edit: ConfigEdit? { model.configEdit.flatMap { $0.tab == model.selectedTab ? $0 : nil } }
    private var refusal: EditRefusal? { model.editRefusal.flatMap { $0.tab == model.selectedTab ? $0 : nil } }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: WindowRadius.card, style: .continuous)
        VStack(alignment: .leading, spacing: WindowSpacing.related) {
            if let edit {
                HStack(spacing: WindowSpacing.row) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(WindowPalette.success)
                        .accessibilityHidden(true)
                    Text(l10n.render(edit.message, isolatingValues: true))
                        .font(.callout)
                        .lineLimit(2)
                    Spacer(minLength: WindowSpacing.related)
                    Button(l10n.string(.appMenuUndo)) { Task { await model.undoEdit() } }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(model.isWorking)
                }
                .accessibilityElement(children: .combine)
                // What the change left wrong, which the person did not ask for: an item of the menu that names what was taken out.
                ForEach(Array(edit.warnings.prefix(3).enumerated()), id: \.offset) { _, warning in
                    HStack(alignment: .firstTextBaseline, spacing: WindowSpacing.compact) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption2)
                            .foregroundStyle(WindowPalette.warning)
                            .accessibilityHidden(true)
                        Text(verbatim: warning)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if let refusal { NoticeLine(notice: refusal.notice, font: .callout) }
        }
        .padding(.horizontal, WindowSpacing.card)
        .padding(.vertical, WindowSpacing.row)
        .frame(maxWidth: 460, alignment: .leading)
        .background(scheme == .dark ? WindowPalette.darkMenu : WindowPalette.lightMenu, in: shape)
        .overlay(shape.strokeBorder(Color.primary.opacity(scheme == .dark ? 0.16 : 0.1), lineWidth: WindowSpacing.segmentEdge))
        .shadow(color: WindowPalette.shadow.opacity(scheme == .dark ? 0.45 : 0.14), radius: WindowSpacing.group, y: WindowSpacing.compact)
        .padding(.horizontal, WindowSpacing.page)
        .padding(.bottom, WindowSpacing.content)
        .frame(maxWidth: .infinity)
    }
}
