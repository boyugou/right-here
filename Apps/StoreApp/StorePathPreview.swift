import AppKit
import RightHereCore
import SwiftUI

struct StorePathPreview<Header: View>: View {
    let urls: [URL]
    @Binding var format: StorePathFormat
    @Binding var copied: Bool
    let localizer: Localizer
    @ViewBuilder var header: Header

    var body: some View {
        let text = format.text(for: urls)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                VStack(alignment: .leading, spacing: 18) {
                    header
                }
                .padding(.horizontal, 26)
                .padding(.top, 24)
                .padding(.bottom, 8)

                Section {
                    output(text)
                        .padding(.horizontal, 26)
                        .padding(.bottom, 24)
                } header: {
                    controls(text)
                        .padding(.horizontal, 26)
                        .padding(.vertical, 10)
                        .background(Color(nsColor: .windowBackgroundColor))
                }
            }
        }
    }

    private func controls(_ text: String?) -> some View {
        HStack {
            Button {
                guard let text else { return }
                NSPasteboard.general.clearContents()
                copied = NSPasteboard.general.setString(text, forType: .string)
                if !copied { NSSound.beep() }
            } label: {
                Label(localizer.string(copied ? .intentCopied : .groupCopyPath), systemImage: copied ? "checkmark" : "doc.on.doc")
            }
            .disabled(text == nil)
            .keyboardShortcut("c", modifiers: [.option, .command])
            Spacer()
            Picker(localizer.string(.groupCopyPath), selection: $format) {
                ForEach(StorePathFormat.allCases, id: \.self) { style in
                    Text(style.title(in: localizer)).tag(style)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .fixedSize()
            .onChange(of: format) { copied = false }
        }
    }

    private func output(_ text: String?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let text {
                Text(verbatim: text)
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if let invalid = urls.first(where: { ShellQuoting.containsControlCharacter($0.path) }) {
                Text(localizer.render(.refusalCopyPathControlCharacter(invalid.lastPathComponent.withControlCharactersEscaped)))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 9))
    }
}
