import RightHereCore
import SwiftUI

/// The paths of the selection in the form that is chosen. The button and the choice stay in reach while a long list is read.
struct StorePathPreview<Header: View>: View {
    let text: String?
    let refusal: String?
    @Binding var format: StorePathFormat
    let copied: Bool
    let localizer: Localizer
    let copy: () -> Void
    @ViewBuilder var header: Header

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: WindowSpacing.none, pinnedViews: .sectionHeaders) {
                VStack(alignment: .leading, spacing: WindowSpacing.panel) { header }
                    .padding(.horizontal, WindowSpacing.section)
                    .padding(.top, WindowSpacing.panel)
                    .padding(.bottom, WindowSpacing.row)

                Section {
                    output
                        .padding(.horizontal, WindowSpacing.section)
                        .padding(.bottom, WindowSpacing.section)
                } header: {
                    controls
                        .padding(.horizontal, WindowSpacing.section)
                        .padding(.vertical, WindowSpacing.row)
                        .background(Color(nsColor: .windowBackgroundColor))
                }
            }
        }
    }

    private var controls: some View {
        HStack {
            Picker(localizer.string(.groupCopyPath), selection: $format) {
                ForEach(StorePathFormat.allCases, id: \.self) { style in
                    Text(style.title(in: localizer)).tag(style)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .fixedSize()
            Spacer()
            Button(action: copy) {
                Label(localizer.string(copied ? .intentCopied : .groupCopyPath), systemImage: copied ? "checkmark" : "document.on.document")
            }
            .disabled(text == nil)
            .keyboardShortcut("c", modifiers: [.option, .command])
        }
    }

    private var output: some View {
        Group {
            if let text {
                Text(verbatim: text)
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
            } else if let refusal {
                Text(verbatim: refusal)
                    .foregroundStyle(.secondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(WindowSpacing.card)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: WindowRadius.selection))
    }
}
