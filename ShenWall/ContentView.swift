import SwiftUI
import UniformTypeIdentifiers
import UIKit

private enum ShenTheme {
    static let graphite = Color(red: 0.027, green: 0.031, blue: 0.047)
    static let panel = Color(red: 0.078, green: 0.090, blue: 0.125)
}

enum StudioTab: String, CaseIterable, Hashable, Identifiable {
    case home, engine, settings, logs, passcode

    var id: String { rawValue }
    var title: LocalizedStringKey {
        switch self {
        case .home: return "tab_home"
        case .engine: return "tab_engine"
        case .settings: return "tab_settings"
        case .logs: return "tab_logs"
        case .passcode: return "tab_passcode"
        }
    }
    var symbol: String {
        switch self {
        case .home: return "photo.on.rectangle"
        case .engine: return "bolt.fill"
        case .settings: return "gearshape.fill"
        case .logs: return "doc.text.fill"
        case .passcode: return "circle.grid.3x3.fill"
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var library: WallpaperLibrary
    @EnvironmentObject private var passcodeLibrary: PasscodeThemeLibrary
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var themeManager = ThemeManager()
    @State private var tab: StudioTab = .home
    @State private var showImporter = false
    @State private var showDeleteConfirmation = false
    @State private var showApplyConfirmation = false
    @State private var showRefreshHelp = false
    @State private var selectedID: String?
    @AppStorage("hapticsEnabled") private var hapticsEnabled = true
    @AppStorage("saveLogs") private var saveLogs = false
    @AppStorage("showRefreshHelp") private var refreshHelpEnabled = true

    private var palette: ShenWallPalette { themeManager.selected }
    private var accent: Color { palette.accent }
    private var selectedFile: WallpaperFile? {
        library.files.first { $0.id == selectedID } ?? library.files.first
    }
    private var selectedEngineTitle: LocalizedStringKey {
        switch library.engineManager.selectedEngine {
        case .some(.class7AppGroup): return "engine_choice_class7"
        case .some(.legacyHotd0g): return "engine_choice_legacy"
        case .none: return "engine_none_selected"
        }
    }
    private func engineTitle(_ choice: EngineManager.EngineChoice) -> LocalizedStringKey {
        choice == .class7AppGroup ? "engine_choice_class7" : "engine_choice_legacy"
    }
    private var logText: String { library.logs.joined(separator: "\n") }

    var body: some View {
        ZStack {
            ThemeBackground(accent: accent, highlight: palette.highlight, reduceTransparency: reduceTransparency)
                .ignoresSafeArea()
                .accessibilityIdentifier("theme-background-layer")

            VStack(spacing: 0) {
                header
                    .padding(.horizontal, 20)
                    .padding(.top, 8)

                TabView(selection: $tab) {
                    home
                        .modifier(TransparentTabPage())
                        .tabItem {
                            Label(StudioTab.home.title, systemImage: StudioTab.home.symbol)
                                .accessibilityIdentifier("tab-home")
                        }
                        .tag(StudioTab.home)
                    engine
                        .modifier(TransparentTabPage())
                        .tabItem {
                            Label(StudioTab.engine.title, systemImage: StudioTab.engine.symbol)
                                .accessibilityIdentifier("tab-engine")
                        }
                        .tag(StudioTab.engine)
                    settings
                        .modifier(TransparentTabPage())
                        .tabItem {
                            Label(StudioTab.settings.title, systemImage: StudioTab.settings.symbol)
                                .accessibilityIdentifier("tab-settings")
                        }
                        .tag(StudioTab.settings)
                    logs
                        .modifier(TransparentTabPage())
                        .tabItem {
                            Label(StudioTab.logs.title, systemImage: StudioTab.logs.symbol)
                                .accessibilityIdentifier("tab-logs")
                        }
                        .tag(StudioTab.logs)
                    PasscodeThemesView(accent: accent)
                        .modifier(TransparentTabPage())
                        .tabItem {
                            Label(StudioTab.passcode.title, systemImage: StudioTab.passcode.symbol)
                                .accessibilityIdentifier("tab-passcode")
                        }
                        .tag(StudioTab.passcode)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.clear)
                .modifier(CompatibleTabBarBackground())
                .tint(accent)
            }
        }
        .preferredColorScheme(.dark)
        .tint(accent)
        .animation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.86), value: library.isBusy)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: library.files.count)
        .sheet(isPresented: $showImporter) {
            SystemDocumentPicker(onPresented: {
                library.appendLog("Import: system document picker appeared")
            }) { urls in
                if let urls, let url = urls.first {
                    if ["passthm", "pastthm", "passtheme"].contains(url.pathExtension.lowercased()) {
                        passcodeLibrary.add(url: url)
                    } else {
                        library.add(urls: [url])
                    }
                } else {
                    library.appendLog("Import: user cancelled the document picker")
                }
                showImporter = false
            }
            .ignoresSafeArea()
        }
        .confirmationDialog("apply_confirmation", isPresented: $showApplyConfirmation, titleVisibility: .visible) {
            Button("apply_button") {
                if let selectedFile { library.apply(selectedFile) }
            }
            Button("cancel", role: .cancel) { }
        } message: {
            Text("apply_confirmation_detail")
        }
        .confirmationDialog("delete_confirmation", isPresented: $showDeleteConfirmation, titleVisibility: .visible) {
            Button("delete_file", role: .destructive) {
                if let selectedFile {
                    library.remove(selectedFile)
                    selectedID = nil
                }
            }
            Button("cancel", role: .cancel) { }
        } message: {
            Text("delete_library_only")
        }
        .alert("refresh_title", isPresented: $showRefreshHelp) {
            Button("open_posterboard") { library.openPosterBoard() }
            Button("ok", role: .cancel) { }
        } message: {
            Text("refresh_help")
        }
        .onChange(of: saveLogs) { library.setLogPersistence($0) }
        .onChange(of: library.isApplying) { applying in
            if !applying && refreshHelpEnabled && library.lastApplyCopied {
                showRefreshHelp = true
            }
        }
    }

    // MARK: - Header and navigation

    private var header: some View {
        HStack(spacing: 11) {
            Image("BrandIcon")
                .resizable()
                .scaledToFill()
                .frame(width: 42, height: 42)
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .strokeBorder(.white.opacity(0.44), lineWidth: 0.8)
                }
                .shadow(color: accent.opacity(0.24), radius: 10)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text("ShenWall")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text("Wallpaper Studio")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Button {
                selectTab(.engine)
            } label: {
                HStack(spacing: 6) {
                    if library.isBusy {
                        ProgressView().controlSize(.mini).tint(accent)
                    } else {
                        Circle()
                            .fill(library.isConnected ? Color.green : accent)
                            .frame(width: 7, height: 7)
                    }
                    Text(library.isBusy ? LocalizedStringKey("header_busy") : LocalizedStringKey("header_ready"))
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundStyle(library.isBusy ? Color.orange : accent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .background {
                StudioGlassSurface(accent: accent, opacity: 0.10, reduceTransparency: reduceTransparency)
            }
            .overlay(Capsule().strokeBorder(.white.opacity(0.16), lineWidth: 0.7))
            .accessibilityHint(Text("diagnostics"))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background {
            StudioGlassSurface(accent: accent, opacity: 0.08, reduceTransparency: reduceTransparency)
        }
        .overlay(Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 0.8))
        .clipShape(Capsule())
    }

    private func selectTab(_ destination: StudioTab) {
        guard tab != destination else { return }
        if reduceMotion {
            tab = destination
        } else {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                tab = destination
            }
        }
        haptic()
    }

    // MARK: - Collection

    private var home: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("collection_label")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .modifier(CompatibleTracking(amount: 1.8))
                        .foregroundStyle(accent)
                    Text("home_title_new")
                        .font(.system(size: 35, weight: .heavy, design: .rounded))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("home_subtitle_new")
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .lineSpacing(3)
                        .foregroundStyle(.secondary)
                        .padding(.top, 3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 10)

                StudioActionButton(prominent: true, accent: accent, reduceTransparency: reduceTransparency) {
                    haptic()
                    library.appendLog("Import: button pressed; presenting system document picker")
                    showImporter = true
                } label: {
                    HStack(spacing: 15) {
                        Group {
                            if library.isImporting {
                                ProgressView().tint(palette.actionText)
                            } else {
                                Image(systemName: "plus")
                                    .font(.system(size: 20, weight: .semibold))
                            }
                        }
                        .frame(width: 42, height: 42)
                        .background(.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                        VStack(alignment: .leading, spacing: 4) {
                            Text("import_button")
                                .font(.system(size: 15, weight: .semibold, design: .rounded))
                            Text("import_detail")
                                .font(.system(size: 11, weight: .medium, design: .rounded))
                                .lineLimit(1)
                                .opacity(0.82)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .foregroundStyle(palette.actionText)
                    .frame(maxWidth: .infinity, minHeight: 66)
                    .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                .disabled(library.isBusy)
                .opacity(library.isBusy ? 0.62 : 1)
                .accessibilityIdentifier("importWallpapers")

                HStack(alignment: .firstTextBaseline) {
                    Text("my_wallpapers")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.primary)
                    Spacer()
                    Text(String(format: String(localized: "files_count_format"), library.files.count))
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 1)

                if library.files.isEmpty {
                    StudioGlassCard(accent: accent, surface: .featured, reduceTransparency: reduceTransparency) {
                        VStack(spacing: 12) {
                            Image(systemName: "photo.on.rectangle")
                                .font(.system(size: 32, weight: .light))
                                .foregroundStyle(accent)
                            Text("empty_title")
                                .font(.system(size: 16, weight: .semibold, design: .rounded))
                                .foregroundStyle(.primary)
                            Text("empty_description")
                                .font(.system(size: 12, weight: .regular, design: .rounded))
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 150)
                    }
                } else {
                    VStack(spacing: 9) {
                        ForEach(library.files) { file in
                            wallpaperRow(file)
                        }
                    }

                    if selectedFile != nil {
                        StudioActionButton(prominent: true, accent: accent, reduceTransparency: reduceTransparency) {
                            haptic()
                            showApplyConfirmation = true
                        } label: {
                            HStack(spacing: 10) {
                                if library.isApplying {
                                    ProgressView().tint(palette.actionText)
                                } else {
                                    Image(systemName: "sparkles.rectangle.stack.fill")
                                }
                                Text(library.isApplying ? LocalizedStringKey("installing") : LocalizedStringKey("apply_button"))
                                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                                Spacer()
                                Image(systemName: "arrow.right")
                                    .font(.system(size: 13, weight: .semibold))
                            }
                            .foregroundStyle(palette.actionText)
                            .frame(maxWidth: .infinity, minHeight: 54)
                            .contentShape(Capsule())
                        }
                        .disabled(library.isBusy)
                    }
                }

                if !library.statusMessage.isEmpty {
                    statusCard
                }

                StudioAdaptiveGlassContainer(spacing: 10) {
                    HStack(spacing: 10) {
                        StudioActionButton(accent: accent, reduceTransparency: reduceTransparency) {
                            haptic()
                            showDeleteConfirmation = true
                        } label: {
                            Label("delete_file", systemImage: "trash")
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .foregroundStyle(Color(red: 1, green: 0.45, blue: 0.48))
                                .frame(maxWidth: .infinity, minHeight: 46)
                        }
                        .disabled(library.isBusy || selectedFile == nil)

                        StudioActionButton(accent: accent, reduceTransparency: reduceTransparency) {
                            haptic()
                            library.openPosterBoard()
                        } label: {
                            Label("PosterBoard", systemImage: "rectangle.stack.fill")
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .foregroundStyle(accent)
                                .frame(maxWidth: .infinity, minHeight: 46)
                        }
                        .disabled(library.isBusy)
                    }
                }

                if !library.isBusy {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(library.isConnected ? Color.green : accent)
                            .frame(width: 7, height: 7)
                        Text(library.isConnected ? LocalizedStringKey("engine_connected") : LocalizedStringKey("engine_disconnected"))
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button {
                            haptic()
                            selectTab(.engine)
                        } label: {
                            Text("diagnostics")
                                .font(.system(size: 10, weight: .semibold, design: .rounded))
                                .foregroundStyle(accent)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 3)
                }
            }
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, 20)
            .padding(.bottom, 22)
        }
        .nimeTransparentScrollSurface()
    }

    private func wallpaperRow(_ file: WallpaperFile) -> some View {
        let isSelected = selectedFile?.id == file.id
        return Button {
            selectedID = file.id
            haptic()
        } label: {
            HStack(spacing: 13) {
                Group {
                    if let preview = UIImage(contentsOfFile: WallpaperImport.previewURL(for: file.url).path) {
                        Image(uiImage: preview)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Image(systemName: "doc.zipper")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(accent)
                    }
                }
                .frame(width: 48, height: 48)
                .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text(file.name)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text("\(file.url.pathExtension.uppercased()) · \(file.formattedSize)")
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(isSelected ? accent : Color.secondary.opacity(0.72))
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
        .background {
            StudioGlassSurface(accent: accent, opacity: isSelected ? 0.14 : 0.06, reduceTransparency: reduceTransparency)
        }
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
            .strokeBorder(isSelected ? accent.opacity(0.52) : .white.opacity(0.12), lineWidth: isSelected ? 1 : 0.7))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - System access

    private var engine: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 17) {
                pageTitle("system_access", subtitle: "engine_subtitle", eyebrow: "diagnostics")

                StudioGlassCard(accent: accent, surface: .featured, reduceTransparency: reduceTransparency) {
                    VStack(alignment: .leading, spacing: 14) {
                        settingHeading("state_heading", symbol: "bolt.horizontal.circle.fill")
                        HStack(spacing: 12) {
                            Image(systemName: library.isConnecting ? "arrow.triangle.2.circlepath" :
                                    (library.isConnected ? "checkmark.shield.fill" : "exclamationmark.shield.fill"))
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(accent)
                                .frame(width: 44, height: 44)
                                .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(library.isConnected ? "engine_connected" : "engine_disconnected")
                                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.primary)
                                Text(hd_kamui_has_app_group() ? LocalizedStringKey("app_group_available") : LocalizedStringKey("app_group_unavailable"))
                                    .font(.system(size: 10, weight: .medium, design: .rounded))
                                    .foregroundStyle(hd_kamui_has_app_group() ? accent : .secondary)
                            }
                            Spacer(minLength: 0)
                            if library.isConnecting { ProgressView().tint(accent) }
                        }
                        Text("engine_warning")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        engineAvailability
                    }
                }

                StudioActionButton(prominent: true, accent: accent, reduceTransparency: reduceTransparency) {
                    haptic()
                    library.connect()
                } label: {
                    Label(library.isConnecting ? LocalizedStringKey("installing") : LocalizedStringKey("check_connection"),
                          systemImage: "bolt.fill")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(palette.actionText)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .contentShape(Capsule())
                }
                .disabled(library.isBusy || library.engineManager.selectedEngine == nil)

                StudioGlassCard(accent: accent, surface: .quiet, reduceTransparency: reduceTransparency) {
                    VStack(alignment: .leading, spacing: 11) {
                        settingHeading("POSTERBOARD", symbol: "rectangle.stack.fill")
                        Text("refresh_help")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        StudioActionButton(accent: accent, reduceTransparency: reduceTransparency) {
                            haptic()
                            library.openPosterBoard()
                        } label: {
                            Label("open_posterboard", systemImage: "arrow.up.right.square")
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .foregroundStyle(accent)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                        }
                        .disabled(library.isBusy)
                    }
                }

                if !library.statusMessage.isEmpty { statusCard }
                if let latest = library.logs.last {
                    Text(latest)
                        .font(.system(size: 10, weight: .regular, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .textSelection(.enabled)
                }
            }
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, 20)
            .padding(.bottom, 22)
        }
        .nimeTransparentScrollSurface()
    }

    @ViewBuilder
    private var engineAvailability: some View {
        if library.engineManager.selectedEngine == nil {
            Text("engine_none_selected")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
        } else {
            switch library.engineManager.status {
            case .notChecked:
                Text("engine_probe_needed")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            case .initializationFailed(let reason):
                Text(String(format: String(localized: "engine_probe_failed"), reason))
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            case .needsSystemCapability:
                Text("engine_probe_store")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            case .readyForAttempt:
                Text("engine_probe_ready")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Settings

    private var settings: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 17) {
                pageTitle("tab_settings", subtitle: "settings_subtitle", eyebrow: "studio_label")

                StudioGlassCard(accent: accent, surface: .quiet, reduceTransparency: reduceTransparency) {
                    VStack(alignment: .leading, spacing: 11) {
                        settingHeading("engine_selection", symbol: "cpu.fill")
                        ForEach(EngineManager.EngineChoice.allCases) { choice in
                            Button {
                                library.selectEngine(choice)
                            } label: {
                                HStack(spacing: 11) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(engineTitle(choice))
                                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                                            .foregroundStyle(.primary)
                                        Text(choice == .class7AppGroup
                                             ? LocalizedStringKey("engine_choice_class7_detail")
                                             : LocalizedStringKey("engine_choice_legacy_detail"))
                                            .font(.system(size: 10, weight: .medium, design: .rounded))
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 4)
                                    Image(systemName: library.engineManager.selectedEngine == choice ? "largecircle.fill.circle" : "circle")
                                        .font(.system(size: 17, weight: .medium))
                                        .foregroundStyle(library.engineManager.selectedEngine == choice ? accent : Color.secondary)
                                }
                                .padding(.vertical, 8)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(library.isBusy)
                            .accessibilityIdentifier("engine-choice-\(choice.rawValue)")
                        }
                        Text(selectedEngineTitle)
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                }

                StudioGlassCard(accent: accent, surface: .featured, reduceTransparency: reduceTransparency) {
                    VStack(alignment: .leading, spacing: 13) {
                        settingHeading("appearance_heading", symbol: "paintpalette.fill")
                        Text("color_theme")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(.primary)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(ShenWallPalette.allCases) { option in accentOption(option) }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                StudioGlassCard(accent: accent, surface: .standard, reduceTransparency: reduceTransparency) {
                    VStack(spacing: 0) {
                        settingToggle("haptics_title", subtitle: "haptics_detail", icon: "waveform", isOn: $hapticsEnabled)
                        settingsDivider
                        settingToggle("refresh_setting", subtitle: "refresh_setting_detail", icon: "rectangle.stack.fill", isOn: $refreshHelpEnabled)
                        settingsDivider
                        settingToggle("save_logs", subtitle: "save_logs_detail", icon: "doc.text.fill", isOn: $saveLogs)
                    }
                }

                StudioGlassCard(accent: accent, surface: .quiet, reduceTransparency: reduceTransparency) {
                    VStack(alignment: .leading, spacing: 13) {
                        settingHeading("utilities_title", symbol: "wrench.and.screwdriver.fill")
                        utilityRow(title: "connect_engine", detail: "engine_subtitle", icon: "bolt.horizontal.circle.fill") {
                            haptic()
                            library.connect()
                        }
                        settingsDivider
                        utilityRow(title: "clear_logs", detail: "logs_subtitle", icon: "trash.slash.fill", tint: Color(red: 1, green: 0.48, blue: 0.50)) {
                            haptic()
                            library.clearLogs()
                        }
                    }
                }

                StudioGlassCard(accent: accent, surface: .quiet, reduceTransparency: reduceTransparency) {
                    VStack(alignment: .leading, spacing: 9) {
                        Label("settings_language", systemImage: "globe")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                        Text("language_auto")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                        Text("languages_list")
                            .font(.system(size: 10, weight: .regular, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                }

                StudioGlassCard(accent: accent, surface: .quiet, reduceTransparency: reduceTransparency) {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("settings_about", systemImage: "info.circle")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                        Text("ShenWall · \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—")")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                        Text("system_risk")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Text("SHENWALL WALLPAPER STUDIO  ·  \(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—")")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, 20)
            .padding(.bottom, 22)
        }
        .nimeTransparentScrollSurface()
    }

    private var logs: some View {
        VStack(alignment: .leading, spacing: 14) {
            pageTitle("tab_logs", subtitle: "logs_subtitle", eyebrow: "diagnostics")

            StudioGlassCard(accent: accent, surface: .standard, reduceTransparency: reduceTransparency) {
                ScrollView {
                    Text(logText.isEmpty ? String(localized: "logs_empty") : logText)
                        .font(.system(size: 11, weight: .regular, design: .monospaced))
                        .foregroundStyle(.primary.opacity(0.86))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .nimeTransparentScrollSurface()
                .frame(maxHeight: .infinity)
            }

            Text("logs_privacy")
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                StudioActionButton(accent: accent, reduceTransparency: reduceTransparency) {
                    haptic()
                    UIPasteboard.general.string = logText
                    library.appendLog("Logs: copied to clipboard")
                } label: {
                    Label("copy_logs", systemImage: "doc.on.doc.fill")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(accent)
                        .frame(maxWidth: .infinity, minHeight: 46)
                }
                .disabled(library.logs.isEmpty)

                StudioActionButton(accent: accent, reduceTransparency: reduceTransparency) {
                    haptic()
                    library.clearLogs()
                } label: {
                    Label("clear_logs", systemImage: "trash")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color(red: 1, green: 0.45, blue: 0.48))
                        .frame(maxWidth: .infinity, minHeight: 46)
                }
                .disabled(library.logs.isEmpty)
            }
        }
        .frame(maxWidth: 720, alignment: .leading)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding(.horizontal, 20)
        .padding(.bottom, 16)
    }

    // MARK: - Shared screen elements

    private var statusCard: some View {
        StudioGlassCard(accent: accent, surface: .quiet, reduceTransparency: reduceTransparency) {
            Label(library.statusMessage, systemImage: "info.circle")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(.primary.opacity(0.86))
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func pageTitle(_ title: LocalizedStringKey, subtitle: LocalizedStringKey, eyebrow: LocalizedStringKey? = nil) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            if let eyebrow {
                Text(eyebrow)
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .modifier(CompatibleTracking(amount: 1.7))
                    .foregroundStyle(accent)
            }
            Text(title)
                .font(.system(size: 31, weight: .bold, design: .rounded))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            Text(subtitle)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 14)
        .padding(.bottom, 5)
    }

    private func settingHeading(_ title: LocalizedStringKey, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.system(size: 10, weight: .bold, design: .rounded))
            .modifier(CompatibleTracking(amount: 0.3))
            .foregroundStyle(accent)
    }

    private func settingToggle(_ title: LocalizedStringKey, subtitle: LocalizedStringKey, icon: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(accent)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(subtitle)
                    .font(.system(size: 11, weight: .regular, design: .rounded))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Toggle(title, isOn: isOn)
                .labelsHidden()
                .tint(accent)
                .fixedSize()
        }
        .padding(.vertical, 11)
        .frame(minHeight: 67, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var settingsDivider: some View {
        Rectangle()
            .fill(.white.opacity(0.10))
            .frame(height: 1)
            .padding(.leading, 36)
    }

    private func utilityRow(title: LocalizedStringKey, detail: LocalizedStringKey, icon: String, tint: Color? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(tint ?? accent)
                    .frame(width: 23)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(.primary)
                    Text(detail)
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(StudioPlainButtonStyle())
    }

    private func accentOption(_ option: ShenWallPalette) -> some View {
        let selected = themeManager.selected == option
        return Button {
            let update = { themeManager.selected = option }
            if reduceMotion { update() }
            else { withAnimation(.spring(response: 0.38, dampingFraction: 0.86), update) }
            haptic()
        } label: {
            HStack(spacing: 7) {
                Circle()
                    .fill(option.accent)
                    .frame(width: 10, height: 10)
                    .shadow(color: option.accent.opacity(selected ? 0.7 : 0), radius: 6)
                Text(option.title)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(option.accent)
                }
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 11)
            .fixedSize(horizontal: true, vertical: false)
            .background {
                StudioGlassSurface(accent: option.accent, opacity: selected ? 0.13 : 0.035, reduceTransparency: reduceTransparency)
            }
            .overlay(Capsule().strokeBorder(selected ? option.accent.opacity(0.60) : .white.opacity(0.12), lineWidth: selected ? 1.1 : 0.7))
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("theme-" + option.rawValue)
        .accessibilityValue(Text(selected ? "theme_selected" : "theme_not_selected"))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func haptic() {
        if hapticsEnabled { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    }
}

// MARK: - Nime-inspired native glass presentation, with ShenWall's palette

private enum StudioCardSurface { case quiet, standard, featured }

private struct StudioGlassCard<Content: View>: View {
    let accent: Color
    let surface: StudioCardSurface
    let reduceTransparency: Bool
    let content: Content

    init(accent: Color, surface: StudioCardSurface = .standard, reduceTransparency: Bool, @ViewBuilder content: () -> Content) {
        self.accent = accent
        self.surface = surface
        self.reduceTransparency = reduceTransparency
        self.content = content()
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 24, style: .continuous) }
    private var tintOpacity: Double {
        switch surface {
        case .quiet: return 0.035
        case .standard: return 0.06
        case .featured: return 0.10
        }
    }

    @ViewBuilder var body: some View {
        Group {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *), !reduceTransparency {
                content
                    .padding(16)
                    .background {
                        Color.clear.glassEffect(.clear.tint(accent.opacity(tintOpacity)), in: shape)
                    }
            } else {
                fallback
            }
            #else
            fallback
            #endif
        }
        .overlay {
            shape.strokeBorder(
                LinearGradient(colors: [accent.opacity(0.24), .white.opacity(0.07)], startPoint: .topLeading, endPoint: .bottomTrailing),
                lineWidth: 0.75
            )
            .allowsHitTesting(false)
        }
        .shadow(color: accent.opacity(reduceTransparency ? 0 : 0.055), radius: 15, y: 6)
    }

    private var fallback: some View {
        content
            .padding(16)
            .background {
                if reduceTransparency {
                    shape.fill(ShenTheme.panel)
                } else {
                    shape.fill(.ultraThinMaterial)
                        .overlay(shape.fill(accent.opacity(tintOpacity)))
                }
            }
    }
}

private struct StudioGlassSurface: View {
    let accent: Color
    let opacity: Double
    let reduceTransparency: Bool

    var body: some View {
        let capsule = Capsule()
        Group {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *), !reduceTransparency {
                Color.clear.glassEffect(.regular.tint(accent.opacity(opacity)), in: capsule)
            } else {
                fallback
            }
            #else
            fallback
            #endif
        }
    }

    private var fallback: some View {
        Group {
            if reduceTransparency {
                Capsule().fill(ShenTheme.panel)
            } else {
                Capsule().fill(.ultraThinMaterial)
                    .overlay(Capsule().fill(accent.opacity(opacity)))
            }
        }
    }
}

private struct StudioAdaptiveGlassContainer<Content: View>: View {
    let spacing: CGFloat
    let content: Content
    init(spacing: CGFloat = 10, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }
    @ViewBuilder var body: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
        #else
        content
        #endif
    }
}

private struct StudioActionButton<Label: View>: View {
    let prominent: Bool
    let accent: Color
    let reduceTransparency: Bool
    let action: () -> Void
    let label: Label

    init(prominent: Bool = false, accent: Color, reduceTransparency: Bool, action: @escaping () -> Void, @ViewBuilder label: () -> Label) {
        self.prominent = prominent
        self.accent = accent
        self.reduceTransparency = reduceTransparency
        self.action = action
        self.label = label()
    }

    @ViewBuilder var body: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *), !reduceTransparency {
            if prominent {
                Button(action: action) { label }
                    .buttonStyle(.glassProminent)
                    .tint(accent)
            } else {
                Button(action: action) { label }
                    .buttonStyle(.glass)
                    .tint(accent)
            }
        } else {
            fallback
        }
        #else
        fallback
        #endif
    }

    private var fallback: some View {
        Button(action: action) { label }
            .buttonStyle(StudioButtonStyle(accent: accent, prominent: prominent, reduceTransparency: reduceTransparency))
    }
}

private struct StudioButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let accent: Color
    let prominent: Bool
    let reduceTransparency: Bool

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: prominent ? 18 : 20, style: .continuous)
        return configuration.label
            .padding(.horizontal, prominent ? 16 : 13)
            .background {
                if prominent {
                    LinearGradient(colors: [accent, accent.opacity(0.76)], startPoint: .topLeading, endPoint: .bottomTrailing)
                        .clipShape(shape)
                } else if reduceTransparency {
                    shape.fill(ShenTheme.panel)
                } else {
                    shape.fill(.ultraThinMaterial)
                        .overlay(shape.fill(accent.opacity(configuration.isPressed ? 0.12 : 0.055)))
                }
            }
            .overlay(shape.strokeBorder(.white.opacity(prominent ? 0.20 : 0.13), lineWidth: 0.8))
            .shadow(color: accent.opacity(prominent && !reduceTransparency && isEnabled ? 0.20 : 0), radius: 14, y: 5)
            .opacity(isEnabled ? (configuration.isPressed ? 0.84 : 1) : 0.48)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.17), value: configuration.isPressed)
    }
}

private struct StudioPlainButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.72 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.99 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: configuration.isPressed)
    }
}

private struct ThemeBackground: View {
    let accent: Color
    let highlight: Color
    let reduceTransparency: Bool

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let glow = max(size.width * 1.25, 420)
            ZStack {
                LinearGradient(
                    colors: [ShenTheme.graphite, accent.opacity(0.22), ShenTheme.graphite],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                if !reduceTransparency {
                    Circle()
                        .fill(RadialGradient(colors: [accent.opacity(0.30), .clear], center: .center, startRadius: 0, endRadius: glow * 0.52))
                        .frame(width: glow, height: glow)
                        .position(x: size.width * 0.88, y: size.height * 0.20)
                    Circle()
                        .fill(RadialGradient(colors: [highlight.opacity(0.22), .clear], center: .center, startRadius: 0, endRadius: glow * 0.48))
                        .frame(width: glow * 0.9, height: glow * 0.9)
                        .position(x: size.width * 0.10, y: size.height * 0.78)
                }
            }
            .frame(width: size.width, height: size.height)
            .clipped()
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

private struct CompatibleTabBarBackground: ViewModifier {
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 16.0, *) {
            content.toolbarBackground(.hidden, for: .tabBar)
        } else {
            content
        }
    }
}

private struct CompatibleTracking: ViewModifier {
    let amount: CGFloat

    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 16.0, *) {
            content.tracking(amount)
        } else {
            content
        }
    }
}

/// Removes the default opaque scroll fill so the shared wallpaper-inspired canvas remains visible.
private struct TransparentScrollSurface: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 16.0, *) {
            content.scrollContentBackground(.hidden).background(Color.clear, ignoresSafeAreaEdges: .all)
        } else {
            content.background(Color.clear)
        }
    }
}

private extension View {
    func nimeTransparentScrollSurface() -> some View { modifier(TransparentScrollSurface()) }
}

/// Native TabView hosts opaque UIKit surfaces on some OS versions; clear only its page ancestors
/// so the shared ShenWall canvas remains visible beneath the system tab bar.
private struct TransparentTabPage: ViewModifier {
    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.clear, ignoresSafeAreaEdges: .all)
            .background {
                TabHostingSurfaceProbeView()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }
}

private struct TabHostingSurfaceProbeView: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = TabHostingSurfaceProbe()
        view.backgroundColor = .clear
        view.isOpaque = false
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        (uiView as? TabHostingSurfaceProbe)?.clearAncestorSurfaces()
    }
}

private final class TabHostingSurfaceProbe: UIView {
    override func didMoveToWindow() {
        super.didMoveToWindow()
        clearAncestorSurfaces()
    }

    func clearAncestorSurfaces() {
        var ancestor = superview
        while let view = ancestor, !(view is UIWindow) {
            view.backgroundColor = .clear
            view.isOpaque = false
            ancestor = view.superview
        }
    }
}

/// UIKit's document picker uses Files and third-party providers; this is not a custom browser.
private struct SystemDocumentPicker: UIViewControllerRepresentable {
    let onPresented: () -> Void
    let completion: ([URL]?) -> Void

    private static var importContentTypes: [UTType] {
        var types: [UTType] = [.zip]
        for extensionName in ["tendies", "passthm", "pastthm", "passtheme"] {
            if let type = UTType(filenameExtension: extensionName), !types.contains(type) {
                types.insert(type, at: 0)
            }
        }
        return types
    }

    func makeCoordinator() -> Coordinator { Coordinator(completion: completion) }
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let controller = TrackedDocumentPicker(forOpeningContentTypes: Self.importContentTypes, asCopy: true)
        controller.onPresented = onPresented
        controller.allowsMultipleSelection = false
        controller.delegate = context.coordinator
        return controller
    }
    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) { }
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let completion: ([URL]?) -> Void
        init(completion: @escaping ([URL]?) -> Void) { self.completion = completion }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { completion(urls) }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { completion(nil) }
    }
}

/// Logs the UIKit lifecycle separately from the tap: a tap alone does not prove presentation.
private final class TrackedDocumentPicker: UIDocumentPickerViewController {
    var onPresented: (() -> Void)?
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        onPresented?()
    }
}
