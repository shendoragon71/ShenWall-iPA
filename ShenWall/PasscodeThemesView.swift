import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct PasscodeThemesView: View {
    @EnvironmentObject private var library: PasscodeThemeLibrary
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let accent: Color
    @State private var selectedID: String?
    @State private var pendingDelete: PasscodeThemeRecord?
    @State private var pendingApply: PasscodeThemeRecord?
    @State private var showRestoreConfirmation = false
    @State private var activeSheet: PasscodeThemesSheet?

    private var selectedTheme: PasscodeThemeRecord? {
        library.themes.first { $0.id == selectedID } ?? library.themes.first
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("studio_label")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .tracking(1.7)
                        .foregroundStyle(accent)
                    Text("passcode_title")
                        .font(.system(size: 31, weight: .heavy, design: .rounded))
                        .foregroundStyle(.primary)
                    Text("passcode_subtitle")
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 12)

                Button {
                    activeSheet = .importer
                } label: {
                    HStack(spacing: 12) {
                        if library.isImporting {
                            ProgressView().tint(.black)
                                .frame(width: 38, height: 38)
                        } else {
                            Image(systemName: "square.and.arrow.down.fill")
                                .font(.system(size: 18, weight: .semibold))
                                .frame(width: 38, height: 38)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(library.isImporting ? LocalizedStringKey("passcode_importing") : LocalizedStringKey("passcode_import"))
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                            Text("passcode_import_detail")
                                .font(.system(size: 10, weight: .medium, design: .rounded))
                                .opacity(0.8)
                        }
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(Color.black)
                    .padding(13)
                    .frame(maxWidth: .infinity, minHeight: 62)
                    .background(LinearGradient(colors: [accent, accent.opacity(0.72)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 19, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(library.isImporting)
                .accessibilityIdentifier("passcode-import")

                HStack(spacing: 9) {
                    Button {
                        activeSheet = .creator(nil)
                    } label: {
                        Label("passcode_creator_create", systemImage: "plus.circle.fill")
                            .frame(maxWidth: .infinity, minHeight: 42)
                    }
                    .accessibilityIdentifier("passcode-creator-create")

                    if let theme = selectedTheme {
                        Button {
                            activeSheet = .creator(theme)
                        } label: {
                            Label("passcode_creator_edit", systemImage: "pencil")
                                .frame(maxWidth: .infinity, minHeight: 42)
                        }
                        .accessibilityIdentifier("passcode-creator-edit")
                    }
                }
                .buttonStyle(.bordered)
                .tint(accent)
                .disabled(library.isImporting || library.isSystemOperationInProgress)

                if let message = library.statusMessage, !message.isEmpty {
                    infoCard(message, symbol: message == String(localized: "passcode_import_success") || message == String(localized: "passcode_delete_success") ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                }

                if library.themes.isEmpty {
                    infoCard(String(localized: "passcode_empty"), symbol: "rectangle.grid.3x3.fill")
                } else {
                    VStack(alignment: .leading, spacing: 9) {
                        sectionHeading("passcode_library", symbol: "square.stack.3d.up.fill")
                        ForEach(library.themes) { theme in
                            themeRow(theme)
                        }
                    }

                    if let theme = selectedTheme {
                        previewCard(theme)
                        compatibilityCard(theme)
                        if !library.hasSystemBackup { systemActionCard(theme) }
                    }
                }

                if library.hasSystemBackup { restoreActionCard() }
                infoCard(String(localized: "passcode_system_warning"), symbol: "exclamationmark.shield.fill")
            }
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .background(Color.clear)
        .confirmationDialog("passcode_apply_confirmation_title", isPresented: Binding(
            get: { pendingApply != nil },
            set: { if !$0 { pendingApply = nil } }
        ), titleVisibility: .visible) {
            Button("passcode_apply", role: .destructive) {
                if let theme = pendingApply { library.applySystemTheme(theme) }
                pendingApply = nil
            }
            Button("cancel", role: .cancel) { pendingApply = nil }
        } message: {
            Text("passcode_apply_confirmation_detail")
        }
        .confirmationDialog("passcode_restore_confirmation_title", isPresented: $showRestoreConfirmation, titleVisibility: .visible) {
            Button("passcode_restore", role: .destructive) { library.restoreSystemTheme() }
            Button("cancel", role: .cancel) { }
        } message: {
            Text("passcode_restore_confirmation_detail")
        }
        .confirmationDialog("passcode_delete_confirmation", isPresented: Binding(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }
        ), titleVisibility: .visible) {
            Button("passcode_delete", role: .destructive) {
                if let theme = pendingDelete {
                    library.remove(theme)
                    if selectedID == theme.id { selectedID = nil }
                }
                pendingDelete = nil
            }
            Button("cancel", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("passcode_delete_detail")
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: library.themes.count)
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .importer:
                PasscodeThemeDocumentPicker { url in
                    activeSheet = nil
                    guard let url else { return }
                    library.add(url: url)
                }
            case .creator(let theme):
                PasscodeThemeCreatorView(accent: accent, initialTheme: theme)
                    .environmentObject(library)
            }
        }
    }

    private func themeRow(_ theme: PasscodeThemeRecord) -> some View {
        let isSelected = selectedTheme?.id == theme.id
        return HStack(spacing: 11) {
            Button {
                selectedID = theme.id
            } label: {
                HStack(spacing: 11) {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(isSelected ? accent : Color.secondary)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(theme.name)
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(String(format: String(localized: "passcode_theme_assets"), theme.assets.count, theme.digitsPresent.count))
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("passcode-theme-\(theme.id)")
            .accessibilityAddTraits(isSelected ? .isSelected : [])

            Button {
                pendingDelete = theme
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.red.opacity(0.9))
                    .padding(9)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(library.isSystemOperationInProgress)
            .accessibilityLabel(Text("passcode_delete"))
            .accessibilityIdentifier("passcode-delete-\(theme.id)")
        }
        .padding(12)
        .background {
            surface(isSelected ? 0.12 : 0.04)
                .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
        }
        .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(isSelected ? accent.opacity(0.48) : .white.opacity(0.10), lineWidth: 0.8))
    }

    private func previewCard(_ theme: PasscodeThemeRecord) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeading("passcode_preview", symbol: "rectangle.grid.3x3.fill")
            VStack(spacing: 7) {
                keypadRow(theme, digits: ["1", "2", "3"])
                keypadRow(theme, digits: ["4", "5", "6"])
                keypadRow(theme, digits: ["7", "8", "9"])
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    keyPreview(theme, digit: "0")
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 8)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("passcode-keypad-preview")
        }
        .padding(16)
        .background {
            surface(0.07)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 0.8))
    }

    private func keypadRow(_ theme: PasscodeThemeRecord, digits: [String]) -> some View {
        HStack(spacing: 0) {
            ForEach(digits, id: \.self) { digit in
                keyPreview(theme, digit: digit)
            }
        }
    }

    private func keyPreview(_ theme: PasscodeThemeRecord, digit: String) -> some View {
        let previewAsset = library.previewAsset(for: theme, digit: digit)
        let imageURL = library.previewURL(for: theme, digit: digit)
        let letters = previewAsset?.subtext ?? (Self.keyLetters[digit] ?? "")
        return VStack(spacing: 2) {
            ZStack {
                Circle().fill(Color.white.opacity(0.075))
                if let imageURL, let image = UIImage(contentsOfFile: imageURL.path) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .padding(3)
                } else {
                    VStack(spacing: 2) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 15, weight: .semibold))
                        Text("passcode_missing_key")
                            .font(.system(size: 8, weight: .medium, design: .rounded))
                            .multilineTextAlignment(.center)
                    }
                    .foregroundStyle(Color.red)
                    .padding(5)
                }
            }
            .frame(width: 64, height: 64)
            Text(digit)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(.primary)
            if !letters.isEmpty {
                Text(letters)
                    .font(.system(size: 7, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            } else {
                Text(" ")
                    .font(.system(size: 7))
            }
        }
        .frame(maxWidth: .infinity, minHeight: 91)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(String(format: String(localized: "passcode_key_accessibility"), digit, letters)))
        .accessibilityIdentifier("passcode-key-\(digit)")
    }

    private func compatibilityCard(_ theme: PasscodeThemeRecord) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeading("passcode_compatibility", symbol: "info.circle.fill")
            Text(theme.cacheTargets.isEmpty
                 ? String(localized: "passcode_cache_unknown")
                 : String(format: String(localized: "passcode_cache_targets"), theme.cacheTargets.joined(separator: ", ")))
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if !theme.missingDigits.isEmpty {
                Text(String(format: String(localized: "passcode_missing_digits"), theme.missingDigits.joined(separator: ", ")))
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.red.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("passcode_compatibility_unverified")
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(15)
        .background {
            surface(0.05)
                .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
        }
        .overlay(RoundedRectangle(cornerRadius: 19, style: .continuous).strokeBorder(.white.opacity(0.10), lineWidth: 0.7))
    }

    private func systemActionCard(_ theme: PasscodeThemeRecord) -> some View {
        Button {
            pendingApply = theme
        } label: {
            HStack(spacing: 10) {
                if library.isSystemOperationInProgress {
                    ProgressView().tint(.black)
                } else {
                    Image(systemName: "square.and.arrow.down.fill")
                }
                Text(library.isSystemOperationInProgress ? LocalizedStringKey("passcode_system_working") : LocalizedStringKey("passcode_apply"))
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .bold))
            }
            .foregroundStyle(Color.black)
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(accent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(library.isSystemOperationInProgress || library.isImporting)
        .accessibilityIdentifier("passcode-apply")
    }

    private func restoreActionCard() -> some View {
        Button {
            showRestoreConfirmation = true
        } label: {
            HStack(spacing: 10) {
                if library.isSystemOperationInProgress {
                    ProgressView().tint(.white)
                } else {
                    Image(systemName: "arrow.uturn.backward.circle.fill")
                }
                Text(library.isSystemOperationInProgress ? LocalizedStringKey("passcode_system_working") : LocalizedStringKey("passcode_restore"))
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .bold))
            }
            .foregroundStyle(.white)
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(Color.orange.opacity(0.84), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(library.isSystemOperationInProgress || library.isImporting)
        .accessibilityIdentifier("passcode-restore")
    }

    private func sectionHeading(_ title: LocalizedStringKey, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.system(size: 10, weight: .bold, design: .rounded))
            .foregroundStyle(accent)
    }

    private func infoCard(_ text: String, symbol: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(accent)
                .padding(.top, 1)
            Text(text)
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(13)
        .background {
            surface(0.05)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.10), lineWidth: 0.7))
    }

    @ViewBuilder private func surface(_ opacity: Double) -> some View {
        if reduceTransparency {
            Color(red: 0.075, green: 0.082, blue: 0.105).opacity(0.97)
        } else {
            Rectangle().fill(.ultraThinMaterial).overlay(accent.opacity(opacity))
        }
    }

    private static let keyLetters: [String: String] = [
        "0": "+", "1": "", "2": "ABC", "3": "DEF", "4": "GHI",
        "5": "JKL", "6": "MNO", "7": "PQRS", "8": "TUV", "9": "WXYZ"
    ]
}

private enum PasscodeThemesSheet: Identifiable {
    case importer
    case creator(PasscodeThemeRecord?)

    var id: String {
        switch self {
        case .importer: return "importer"
        case .creator(let theme): return "creator-\(theme?.id ?? "new")"
        }
    }
}

/// Use the same UIKit Files picker path as wallpaper import. Allowing `.item`
/// avoids provider/UTType filtering hiding custom `.passthm` extensions; the
/// importer itself validates archive extension and contents before storing it.
private struct PasscodeThemeDocumentPicker: UIViewControllerRepresentable {
    let completion: (URL?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(completion: completion) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
        picker.allowsMultipleSelection = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) { }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let completion: (URL?) -> Void
        init(completion: @escaping (URL?) -> Void) { self.completion = completion }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            completion(urls.first)
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            completion(nil)
        }
    }
}
