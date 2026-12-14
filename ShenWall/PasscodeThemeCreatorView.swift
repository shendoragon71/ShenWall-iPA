import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct PasscodeThemeCreatorView: View {
    @EnvironmentObject private var library: PasscodeThemeLibrary
    @Environment(\.presentationMode) private var presentationMode
    @StateObject private var model = PasscodeThemeCreatorModel()

    let accent: Color
    let initialTheme: PasscodeThemeRecord?

    @State private var themeName = "My Passcode Theme"
    @State private var imagePickerPresented = false
    @State private var targetDigit: String?
    @State private var shareURL: URL?
    @State private var sharePresented = false
    @State private var didLoadInitialTheme = false
    @State private var statusMessage: String?

    private let rows: [[String?]] = [
        ["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], [nil, "0", nil]
    ]

    var body: some View {
        NavigationView {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    Picker("passcode_creator_mode", selection: $model.mode) {
                        Text("passcode_creator_poster").tag(PasscodeThemeCreatorMode.posterSlice)
                        Text("passcode_creator_individual").tag(PasscodeThemeCreatorMode.individualKeys)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: model.mode) { _ in refreshPreview() }

                    if model.mode == .posterSlice {
                        posterControls
                    } else {
                        individualControls
                    }

                    keypadPreview

                    VStack(alignment: .leading, spacing: 10) {
                        Text("passcode_creator_theme_name")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)
                        TextField("passcode_creator_theme_name", text: $themeName)
                            .textFieldStyle(.roundedBorder)
                            .textInputAutocapitalization(.words)
                            .autocorrectionDisabled()

                        Picker("passcode_creator_size", selection: $model.markerSize) {
                            Text("passcode_creator_big").tag(PasscodeThemeMarkerSize.big)
                            Text("passcode_creator_small").tag(PasscodeThemeMarkerSize.small)
                        }
                        .pickerStyle(.segmented)

                        Button(action: exportArchive) {
                            Label("passcode_creator_export", systemImage: "square.and.arrow.up.fill")
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                                .foregroundStyle(.black)
                                .frame(maxWidth: .infinity, minHeight: 50)
                                .background(accent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(!canExport)
                        .opacity(canExport ? 1 : 0.55)
                    }
                    .padding(14)
                    .background(cardBackground)

                    Text("passcode_creator_export_note")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Text("passcode_creator_flash_note")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    if let statusMessage {
                        Text(statusMessage)
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundStyle(statusMessage == String(localized: "passcode_creator_exported") ? accent : .red)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(16)
                .padding(.bottom, 18)
            }
            .background(Color.clear)
            .navigationBarTitle(Text("passcode_creator_title"), displayMode: .inline)
            .navigationBarItems(leading: Button("cancel") { presentationMode.wrappedValue.dismiss() })
        }
        .accentColor(accent)
        .fileImporter(isPresented: $imagePickerPresented, allowedContentTypes: [.image], allowsMultipleSelection: false) { result in
            importImage(result)
        }
        .sheet(isPresented: $sharePresented, onDismiss: { shareURL = nil }) {
            if let shareURL { PasscodeCreatorShareSheet(url: shareURL) }
        }
        .onAppear(perform: loadInitialTheme)
    }

    private var posterControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                targetDigit = nil
                imagePickerPresented = true
            } label: {
                Label(model.posterData == nil ? "passcode_creator_choose_poster" : "passcode_creator_replace_poster",
                      systemImage: "photo.badge.plus")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)

            Picker("passcode_creator_framing", selection: $model.fillFrame) {
                Text("passcode_creator_fit").tag(false)
                Text("passcode_creator_fill").tag(true)
            }
            .pickerStyle(.segmented)
            .onChange(of: model.fillFrame) { _ in refreshPreview() }

            labeledSlider("passcode_creator_zoom", value: $model.zoom, range: 0.5...2.5, valueLabel: String(format: "%.1fx", Double(model.zoom)))
                .onChange(of: model.zoom) { _ in refreshPreview() }
            labeledSlider("passcode_creator_pan_x", value: $model.offsetX, range: -120...120, valueLabel: String(format: "%.0f", Double(model.offsetX)))
                .onChange(of: model.offsetX) { _ in refreshPreview() }
            labeledSlider("passcode_creator_pan_y", value: $model.offsetY, range: -160...160, valueLabel: String(format: "%.0f", Double(model.offsetY)))
                .onChange(of: model.offsetY) { _ in refreshPreview() }
        }
        .padding(14)
        .background(cardBackground)
    }

    private var individualControls: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text("passcode_creator_individual_help")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            labeledSlider("passcode_creator_zoom", value: $model.zoom, range: 0.5...2.5, valueLabel: String(format: "%.1fx", Double(model.zoom)))
                .onChange(of: model.zoom) { _ in refreshPreview() }
            Button("passcode_creator_clear_all", role: .destructive) {
                model.clearAll()
                statusMessage = nil
            }
            .buttonStyle(.bordered)
        }
        .padding(14)
        .background(cardBackground)
    }

    private var keypadPreview: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("passcode_creator_preview", systemImage: "circle.grid.3x3.fill")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(accent)
            VStack(spacing: 8) {
                ForEach(rows.indices, id: \.self) { rowIndex in
                    HStack(spacing: 18) {
                        ForEach(0..<3, id: \.self) { column in
                            if let digit = rows[rowIndex][column] {
                                keyButton(digit)
                            } else {
                                Color.clear.frame(width: 75, height: 102)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
        .padding(14)
        .background(cardBackground)
    }

    private func keyButton(_ digit: String) -> some View {
        Button {
            guard model.mode == .individualKeys else { return }
            targetDigit = digit
            imagePickerPresented = true
        } label: {
            VStack(spacing: 4) {
                ZStack(alignment: .topTrailing) {
                    Group {
                        if let data = model.previewData[digit], let image = UIImage(data: data) {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                        } else {
                            Image(systemName: model.mode == .individualKeys ? "plus" : "circle")
                                .font(.system(size: 21, weight: .medium))
                                .foregroundStyle(.secondary)
                                .frame(width: 75, height: 75)
                        }
                    }
                    .frame(width: 75, height: 75)
                    .clipShape(Circle())
                    .background(Circle().fill(.white.opacity(0.07)))

                    if model.mode == .individualKeys, model.keyImageData[digit] != nil {
                        Image(systemName: "pencil.circle.fill")
                            .font(.system(size: 17))
                            .foregroundStyle(accent)
                            .offset(x: 3, y: -3)
                    }
                }
                Text(digit)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(.primary)
                Text(PasscodeThemeCreatorModel.keypadSubtexts[digit] ?? "")
                    .font(.system(size: 9, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .frame(height: 11)
            }
            .frame(width: 75, height: 102)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(model.mode == .posterSlice)
        .accessibilityLabel(Text(String(format: String(localized: "passcode_creator_key_accessibility"), digit)))
        .accessibilityIdentifier("passcode-creator-key-\(digit)")
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(.ultraThinMaterial)
            .overlay(accent.opacity(0.06))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.1), lineWidth: 0.7))
    }

    private var canExport: Bool {
        model.mode == .posterSlice ? model.posterData != nil : !model.keyImageData.isEmpty
    }

    private func labeledSlider(_ title: LocalizedStringKey, value: Binding<CGFloat>, range: ClosedRange<CGFloat>, valueLabel: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(.secondary)
                Spacer()
                Text(valueLabel).font(.system(size: 10, weight: .monospaced)).foregroundStyle(.secondary)
            }
            Slider(value: Binding<Double>(
                get: { Double(value.wrappedValue) },
                set: { value.wrappedValue = CGFloat($0) }
            ), in: Double(range.lowerBound)...Double(range.upperBound))
            .tint(accent)
        }
    }

    private func refreshPreview() {
        do {
            try model.refreshPreview()
            statusMessage = nil
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    private func loadInitialTheme() {
        guard !didLoadInitialTheme, let initialTheme else { return }
        didLoadInitialTheme = true
        themeName = initialTheme.name
        do {
            try model.load(theme: initialTheme, from: library.root)
            statusMessage = nil
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    private func importImage(_ result: Result<[URL], Error>) {
        do {
            guard case .success(let urls) = result, let url = urls.first else {
                if case .failure(let error) = result { statusMessage = error.localizedDescription }
                return
            }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url)
            if let targetDigit {
                try model.setKeyImage(data, for: targetDigit)
                statusMessage = String(format: String(localized: "passcode_creator_key_added"), targetDigit)
            } else {
                try model.setPoster(data)
                statusMessage = nil
            }
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    private func exportArchive() {
        do {
            let url = try model.exportArchive(name: themeName)
            shareURL = url
            sharePresented = true
            statusMessage = String(localized: "passcode_creator_exported")
        } catch {
            statusMessage = error.localizedDescription
        }
    }
}

private struct PasscodeCreatorShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let popover = controller.popoverPresentationController {
            popover.sourceView = controller.view
            popover.sourceRect = CGRect(x: controller.view.bounds.midX, y: controller.view.bounds.midY, width: 1, height: 1)
        }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) { }
}
