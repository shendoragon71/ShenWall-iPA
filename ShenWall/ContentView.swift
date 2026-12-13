import SwiftUI
import UniformTypeIdentifiers
import UIKit

private enum ShenTheme {
    static let graphite = Color(red: 0.027, green: 0.031, blue: 0.047)
    static let panel = Color(red: 0.078, green: 0.090, blue: 0.125)
}

private enum StudioTab: String, CaseIterable, Hashable, Identifiable {
    case home, engine, settings, logs

    var id: String { rawValue }
    var title: LocalizedStringKey {
        switch self {
        case .home: return "tab_home"
        case .engine: return "tab_engine"
        case .settings: return "tab_settings"
        case .logs: return "tab_logs"
        }
    }
    var symbol: String {
        switch self {
        case .home: return "photo.on.rectangle.angled"
        case .engine: return "bolt.horizontal.circle"
        case .settings: return "slider.horizontal.3"
        case .logs: return "text.alignleft"
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var library: WallpaperLibrary
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var themeManager = ThemeManager()
    @State private var tab: StudioTab = .home
    @State private var showImporter = false
    @State private var showDeleteConfirmation = false
    @State private var showApplyConfirmation = false
    @State private var showRefreshHelp = false
    @State private var selectedID: String?
    private var palette: ShenWallPalette { themeManager.selected }
    private var accent: Color { palette.accent }
    @AppStorage("hapticsEnabled") private var hapticsEnabled = true
    @AppStorage("saveLogs") private var saveLogs = false
    @AppStorage("showRefreshHelp") private var refreshHelpEnabled = true

    private var selectedFile: WallpaperFile? {
        library.files.first { $0.id == selectedID } ?? library.files.first
    }

    var body: some View {
        ZStack {
            background
            VStack(spacing: 0) {
                header.padding(.horizontal, 22).padding(.top, 8)
                tabPages
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            bottomNavigation
        }
        .preferredColorScheme(.dark)
        .tint(accent)
        .sheet(isPresented: $showImporter) {
            SystemDocumentPicker(onPresented: {
                library.appendLog("Import: system document picker appeared")
            }) { urls in
                if let urls = urls {
                    library.add(urls: urls)
                } else {
                    library.appendLog("Import: user cancelled the document picker")
                }
                showImporter = false
            }
            .ignoresSafeArea()
        }
        .confirmationDialog("apply_confirmation", isPresented: $showApplyConfirmation, titleVisibility: .visible) {
            Button("apply_button") { if let file = selectedFile { library.apply(file) } }
            Button("cancel", role: .cancel) { }
        } message: {
            Text("apply_confirmation_detail")
        }
        .confirmationDialog("delete_confirmation", isPresented: $showDeleteConfirmation, titleVisibility: .visible) {
            Button("delete_file", role: .destructive) {
                if let file = selectedFile { library.remove(file); selectedID = nil }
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

    private var tabPages: some View {
        ZStack {
            tabPage(home, isActive: tab == .home)
            tabPage(engine, isActive: tab == .engine)
            tabPage(settings, isActive: tab == .settings)
            tabPage(logs, isActive: tab == .logs)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func tabPage<Content: View>(_ content: Content, isActive: Bool) -> some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .opacity(isActive ? 1 : 0)
            .allowsHitTesting(isActive)
            .accessibilityHidden(!isActive)
            .zIndex(isActive ? 1 : 0)
    }

    private var bottomNavigation: some View {
        HStack(spacing: 12) {
            navigationPill
                .frame(maxWidth: .infinity)
            importButton
        }
        .frame(maxWidth: 760)
        .padding(.horizontal, 18)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var navigationPill: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *), !reduceTransparency {
            GlassEffectContainer(spacing: 10) {
                navigationItems
                    .padding(5)
                    .modifier(FloatingTabBarGlass(accent: accent, reduceTransparency: false))
            }
        } else {
            navigationItems
                .padding(5)
                .modifier(FloatingTabBarGlass(accent: accent, reduceTransparency: reduceTransparency))
        }
        #else
        navigationItems
            .padding(5)
            .modifier(FloatingTabBarGlass(accent: accent, reduceTransparency: reduceTransparency))
        #endif
    }

    private var navigationItems: some View {
        HStack(spacing: 2) {
            ForEach(StudioTab.allCases) { item in
                Button { selectTab(item) } label: {
                    VStack(spacing: 4) {
                        Image(systemName: item.symbol)
                            .font(.system(size: 21, weight: tab == item ? .semibold : .regular))
                            .frame(height: 25)
                        Text(item.title)
                            .font(.caption2.weight(tab == item ? .semibold : .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(tab == item ? Color.white : Color.white.opacity(0.62))
                    .frame(maxWidth: .infinity)
                    .frame(height: 60)
                    .contentShape(Capsule())
                    .modifier(FloatingTabItemGlass(accent: accent, isSelected: tab == item,
                                                   reduceTransparency: reduceTransparency))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(item.title))
                .accessibilityIdentifier("tab-" + item.rawValue)
                .accessibilityValue(Text(tab == item ? "theme_selected" : "theme_not_selected"))
                .accessibilityAddTraits(tab == item ? .isSelected : [])
            }
        }
    }

    private var importButton: some View {
        Button {
            haptic()
            library.appendLog("Import: button pressed; presenting system document picker")
            showImporter = true
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 24, weight: .medium))
                .frame(width: 62, height: 62)
                .contentShape(Circle())
        }
        .modifier(FloatingImportGlass(accent: accent, reduceTransparency: reduceTransparency))
        .disabled(library.isBusy)
        .accessibilityLabel(Text("import_button"))
        .accessibilityIdentifier("floatingImport")
    }

    private func selectTab(_ destination: StudioTab) {
        guard tab != destination else { return }
        if reduceMotion {
            tab = destination
        } else {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
                tab = destination
            }
        }
        haptic()
    }

    private func autoConnectEngineIfNeeded() {
        guard tab == .engine,
              library.engineManager.mode == .automatic,
              library.engineManager.status == .notChecked,
              !library.isBusy else { return }
        library.appendLog("Engine: automatic discovery started")
        library.connect()
    }

    // The original graphite canvas, with softly layered theme-aware light.
    private var background: some View {
        GeometryReader { geometry in
            ZStack {
                LinearGradient(colors: [ShenTheme.graphite, palette.canvasTint, ShenTheme.graphite],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                // A subtle theme wash keeps the shared background identifiable
                // even at the unobstructed screen edge between glow regions.
                LinearGradient(colors: [accent.opacity(0.10), accent.opacity(0.06)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                if !reduceTransparency {
                    RadialGradient(colors: [accent.opacity(0.18), .clear], center: .center,
                                   startRadius: 4, endRadius: max(geometry.size.width * 0.65, 220))
                        .frame(width: geometry.size.width * 1.1, height: geometry.size.height * 0.55)
                        .blur(radius: 30).offset(x: geometry.size.width * 0.28, y: -geometry.size.height * 0.32)
                    RadialGradient(colors: [palette.highlight.opacity(0.18), .clear], center: .center,
                                   startRadius: 4, endRadius: max(geometry.size.width * 0.6, 200))
                        .frame(width: geometry.size.width, height: geometry.size.height * 0.5)
                        .blur(radius: 36).offset(x: -geometry.size.width * 0.35, y: geometry.size.height * 0.28)
                }
            }.frame(width: geometry.size.width, height: geometry.size.height).clipped()
        }.ignoresSafeArea().accessibilityHidden(true).allowsHitTesting(false)
    }

    @ViewBuilder
    private var header: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: 16) { headerContents }
        } else {
            headerContents
        }
        #else
        headerContents
        #endif
    }

    private var headerContents: some View {
        HStack(spacing: 11) {
            Image("BrandIcon").resizable().scaledToFill().frame(width: 42, height: 42)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.35), lineWidth: 0.7))
                .shadow(color: accent.opacity(0.25), radius: 10)
            VStack(alignment: .leading, spacing: 2) {
                Text("ShenWall").font(.system(size: 16, weight: .bold, design: .rounded))
                Text("Wallpaper Studio").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Button { selectTab(.engine) } label: {
                HStack(spacing: 6) {
                    headerIndicator
                    Text(library.isBusy ? "header_busy" : "header_ready")
                        .font(.system(size: 9, weight: .bold, design: .rounded)).tracking(0.6).lineLimit(1)
                }.foregroundStyle(.secondary).padding(.horizontal, 12).padding(.vertical, 9)
                    .modifier(ShenWallHeaderGlass(accent: accent, reduceTransparency: reduceTransparency))
            }.buttonStyle(.plain)
            .accessibilityHint(Text("diagnostics"))
        }
        .padding(.horizontal, 12).padding(.vertical, 9)

    }

    @ViewBuilder
    private var headerIndicator: some View {
        if library.isBusy {
            ProgressView().tint(accent)
        } else {
            let indicator = Circle().fill(library.isConnected ? Color.green : accent)
                .frame(width: 7, height: 7)
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                indicator.glassEffect()
            } else {
                indicator
            }
            #else
            indicator
            #endif
        }
    }

    private var home: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("collection_label").font(.caption.weight(.bold)).tracking(2.2)
                        .foregroundStyle(accent)
                    Text("home_title_new").font(.system(size: 35, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                    Text("home_subtitle_new").font(.subheadline).foregroundStyle(.white.opacity(0.65))
                }
                .padding(.top, 10).frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    haptic()
                    library.appendLog("Import: button pressed; presenting system document picker")
                    showImporter = true
                } label: {
                    HStack(spacing: 14) {
                        Group {
                            if library.isImporting { ProgressView().tint(.white) }
                            else { Image(systemName: "plus").font(.system(size: 23, weight: .semibold)) }
                        }.frame(width: 52, height: 52)
                            .background(.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 17, style: .continuous))
                        VStack(alignment: .leading, spacing: 4) {
                            Text("import_button").font(.headline)
                            Text("import_detail").font(.caption).opacity(0.75)
                        }
                        Spacer()
                        Image(systemName: "arrow.up.right").font(.subheadline.bold())
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(18)
                }
                .buttonStyle(PrimaryButtonStyle(accent: accent, deep: palette.deepAccent, highlight: palette.highlight, textColor: palette.actionText))
                .accessibilityIdentifier("importWallpapers")
                .disabled(library.isBusy)

                HStack {
                    Text("my_wallpapers").font(.title2.bold())
                    Spacer()
                    Text(String(format: String(localized: "files_count_format"), library.files.count))
                        .font(.system(size: 9, weight: .bold, design: .monospaced)).foregroundStyle(.secondary)
                }

                if library.files.isEmpty {
                    card {
                        VStack(spacing: 10) {
                            Image(systemName: "square.3.layers.3d").font(.system(size: 32, weight: .light))
                                .foregroundStyle(accent)
                            Text("empty_title").font(.headline)
                            Text("empty_description").font(.caption).foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }.frame(maxWidth: .infinity).frame(minHeight: 150)
                    }
                } else {
                    ForEach(library.files) { file in
                        Button { selectedID = file.id; haptic() } label: {
                            HStack(spacing: 13) {
                                Group {
                                    if let preview = UIImage(contentsOfFile: WallpaperImport.previewURL(for: file.url).path) {
                                        Image(uiImage: preview).resizable().scaledToFill()
                                    } else {
                                        Image(systemName: "doc.zipper").font(.title3).foregroundStyle(accent)
                                    }
                                }
                                .frame(width: 46, height: 46)
                                .background(accent.opacity(0.13), in: RoundedRectangle(cornerRadius: 14))
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(file.name).font(.subheadline.bold()).lineLimit(1)
                                    Text("\(file.url.pathExtension.uppercased()) · \(file.formattedSize)").font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: selectedFile?.id == file.id ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selectedFile?.id == file.id ? accent : .gray)
                            }
                        }
                        .buttonStyle(CardButtonStyle(accent: accent, highlight: palette.highlight))
                        .accessibilityAddTraits(selectedFile?.id == file.id ? .isSelected : [])
                    }
                    Button {
                        haptic()
                        showApplyConfirmation = true
                    } label: {
                        HStack {
                            if library.isApplying { ProgressView().tint(.white) }
                            else { Image(systemName: "sparkles.rectangle.stack.fill") }
                            Text(library.isApplying ? "installing" : "apply_button").fontWeight(.semibold)
                            Spacer()
                            Image(systemName: "arrow.right")
                        }.padding(17)
                    }
                    .buttonStyle(PrimaryButtonStyle(accent: accent, deep: palette.deepAccent, highlight: palette.highlight, textColor: palette.actionText))
                    .disabled(library.isBusy || selectedFile == nil)

                }
                if !library.statusMessage.isEmpty { statusCard }
                HStack(spacing: 10) {
                    Button(role: .destructive) { haptic(); showDeleteConfirmation = true } label: {
                        Label("delete_file", systemImage: "trash").frame(maxWidth: .infinity)
                    }.buttonStyle(CardButtonStyle(accent: accent, highlight: palette.highlight)).disabled(library.isBusy || selectedFile == nil)
                    Button { haptic(); library.openPosterBoard() } label: {
                        Label("PosterBoard", systemImage: "rectangle.stack.fill").frame(maxWidth: .infinity)
                    }.buttonStyle(CardButtonStyle(accent: accent, highlight: palette.highlight)).disabled(library.isBusy)
                }
                Button { selectTab(.engine) } label: {
                    HStack(spacing: 8) {
                        Circle().fill(library.isConnected ? Color.green : accent).frame(width: 7, height: 7)
                        Text(library.isConnected ? "engine_connected" : "engine_disconnected").foregroundStyle(.secondary)
                        Spacer()
                        Text("diagnostics").foregroundStyle(.white)
                    }.font(.caption.weight(.medium)).padding(.vertical, 4).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }.padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 24)
                .frame(maxWidth: 760).frame(maxWidth: .infinity)
        }
        .scrollContentBackground(.hidden).background(Color.clear)
    }

    private var engine: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 17) {
                pageTitle("system_access", subtitle: "engine_subtitle", eyebrow: "diagnostics")
                card {
                    VStack(alignment: .leading, spacing: 14) {
                        Label("state_heading", systemImage: "bolt.horizontal.circle.fill")
                            .font(.caption.bold()).foregroundStyle(accent)
                        HStack(spacing: 12) {
                            Image(systemName: "checkmark.shield.fill").font(.title3).foregroundStyle(accent)
                                .frame(width: 46, height: 46).background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 15))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(library.isConnected ? "engine_connected" : "engine_disconnected").font(.subheadline.bold())
                                Text(hd_kamui_has_app_group() ? LocalizedStringKey("app_group_available") : LocalizedStringKey("app_group_unavailable"))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if library.isConnecting { ProgressView() }
                        }
                        Text("engine_warning").font(.footnote).foregroundStyle(.secondary)
                        engineAvailability
                    }
                }
                Button { haptic(); library.connect() } label: {
                    Label("check_connection", systemImage: "bolt.fill").font(.subheadline.bold())
                        .frame(maxWidth: .infinity).padding(16)
                }.buttonStyle(PrimaryButtonStyle(accent: accent, deep: palette.deepAccent, highlight: palette.highlight, textColor: palette.actionText)).disabled(library.isBusy)
                card {
                    VStack(alignment: .leading, spacing: 12) {
                        Label("POSTERBOARD", systemImage: "rectangle.stack.fill").font(.caption.bold()).foregroundStyle(accent)
                        Text("refresh_help").font(.footnote).foregroundStyle(.secondary)
                        Button { haptic(); library.openPosterBoard() } label: {
                            Label("open_posterboard", systemImage: "arrow.up.right.square").font(.subheadline.bold())
                        }.buttonStyle(.plain).disabled(library.isBusy)
                    }
                }
                if !library.statusMessage.isEmpty { statusCard }
                Button { selectTab(.logs) } label: {
                    Label("view_logs", systemImage: "text.alignleft").font(.caption).foregroundStyle(.secondary)
                }
            }.padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 24)
                .frame(maxWidth: 760).frame(maxWidth: .infinity)
        }
        .scrollContentBackground(.hidden).background(Color.clear)
        .onAppear { autoConnectEngineIfNeeded() }
        .onChange(of: tab) { destination in
            if destination == .engine { autoConnectEngineIfNeeded() }
        }
    }

    @ViewBuilder
    private var engineAvailability: some View {
        switch library.engineManager.status {
        case .notChecked:
            Text("engine_probe_needed").font(.footnote).foregroundStyle(.secondary)
        case .initializationFailed(let reason):
            Text(String(format: String(localized: "engine_probe_failed"), reason)).font(.footnote).foregroundStyle(.secondary)
        case .needsSystemCapability:
            Text("engine_probe_store").font(.footnote).foregroundStyle(.secondary)
        case .readyForAttempt:
            Text("engine_probe_ready").font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var settings: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 17) {
                pageTitle("tab_settings", subtitle: "settings_subtitle", eyebrow: "studio_label")
                card {
                    VStack(alignment: .leading, spacing: 12) {
                        Label("engine_selection", systemImage: "cpu.fill").font(.caption.bold()).foregroundStyle(accent)
                        Picker("engine_selection", selection: Binding(
                            get: { library.engineManager.mode }, set: { library.setEngineMode($0) }
                        )) {
                            Text("engine_auto").tag(EngineManager.Mode.automatic)
                            Text("engine_manual").tag(EngineManager.Mode.manual)
                        }.pickerStyle(.menu).disabled(library.isBusy)
                        Text(library.engineManager.selectedID == nil ? "engine_none_selected" : "engine_legacy")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                card {
                    VStack(alignment: .leading, spacing: 14) {
                        Label("appearance_heading", systemImage: "paintpalette.fill").font(.caption.bold()).foregroundStyle(accent)
                        Text("color_theme").font(.subheadline.bold())
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 9) {
                                ForEach(ShenWallPalette.allCases) { option in accentOption(option) }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
                card {
                    VStack(spacing: 18) {
                        Toggle(isOn: $hapticsEnabled) { settingLabel("haptics_title", detail: "haptics_detail", icon: "waveform") }
                        Divider().overlay(.white.opacity(0.08))
                        Toggle(isOn: $refreshHelpEnabled) { settingLabel("refresh_setting", detail: "refresh_setting_detail", icon: "rectangle.stack") }
                        Divider().overlay(.white.opacity(0.08))
                        Toggle(isOn: $saveLogs) { settingLabel("save_logs", detail: "save_logs_detail", icon: "doc.text") }
                    }.tint(accent)
                }
                card {
                    VStack(alignment: .leading, spacing: 12) {
                        Label("settings_language", systemImage: "globe").font(.subheadline.bold())
                        Text("language_auto").font(.footnote).foregroundStyle(.secondary)
                        Text("languages_list").font(.caption).foregroundStyle(.secondary)
                    }
                }
                card {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("settings_about", systemImage: "info.circle").font(.subheadline.bold())
                        Text("ShenWall · \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—")")
                            .font(.footnote).foregroundStyle(.secondary)
                        Text("system_risk").font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }.padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 24)
                .frame(maxWidth: 760).frame(maxWidth: .infinity)
        }
        .scrollContentBackground(.hidden).background(Color.clear)
    }

    private var logs: some View {
        VStack(alignment: .leading, spacing: 16) {
            pageTitle("tab_logs", subtitle: "logs_subtitle", eyebrow: "diagnostics")
            card {
                ScrollView {
                    Text(library.logs.isEmpty ? String(localized: "logs_empty") : library.logs.joined(separator: "\n"))
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.8)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }.scrollContentBackground(.hidden).background(Color.clear)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            Text("logs_privacy").font(.caption2).foregroundStyle(.secondary)
            Button {
                haptic(); UIPasteboard.general.string = library.logs.joined(separator: "\n")
            } label: {
                Label("copy_logs", systemImage: "doc.on.doc.fill").frame(maxWidth: .infinity).padding(4)
            }.buttonStyle(CardButtonStyle(accent: accent, highlight: palette.highlight)).disabled(library.logs.isEmpty)
            Button(role: .destructive) { haptic(); library.clearLogs() } label: {
                Label("clear_logs", systemImage: "trash").font(.caption)
            }.disabled(library.logs.isEmpty)
        }.padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 24)
            .frame(maxWidth: 760).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.clear)
    }

    private var statusCard: some View {
        card {
            Label(library.statusMessage, systemImage: "info.circle")
                .font(.footnote).foregroundStyle(.white.opacity(0.8))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func glassGroup<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: 10) { content() }
        } else {
            content()
        }
        #else
        content()
        #endif
    }

    private func pageTitle(_ title: LocalizedStringKey, subtitle: LocalizedStringKey, eyebrow: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 34, weight: .heavy, design: .rounded))
            Text(subtitle).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.padding(.vertical, 5)
    }

    private func accentOption(_ option: ShenWallPalette) -> some View {
        let selected = themeManager.selected == option
        return Button {
            if reduceMotion { themeManager.selected = option }
            else { withAnimation(.easeInOut(duration: 0.2)) { themeManager.selected = option } }
            haptic()
        } label: {
            HStack(spacing: 8) {
                Circle().fill(option.accent).frame(width: 10, height: 10)
                    .shadow(color: option.accent.opacity(selected ? 0.8 : 0), radius: 6)
                Text(option.title).font(.system(size: 12, weight: .semibold, design: .rounded)).lineLimit(1)
                if selected { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(option.accent) }
            }
            .padding(.horizontal, 12).padding(.vertical, 12).fixedSize(horizontal: true, vertical: false)
            .modifier(ThemeOptionGlass(accent: option.accent, isSelected: selected, reduceTransparency: reduceTransparency))
            .overlay(Capsule().strokeBorder(selected ? option.accent : Color.white.opacity(0.10), lineWidth: selected ? 1.3 : 0.7))
            .shadow(color: option.accent.opacity(selected && !reduceTransparency ? 0.22 : 0), radius: 9)

        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("theme-" + option.rawValue)
        .accessibilityValue(Text(selected ? "theme_selected" : "theme_not_selected"))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func settingLabel(_ title: LocalizedStringKey, detail: LocalizedStringKey, icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(accent).frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content().padding(17).frame(maxWidth: .infinity, alignment: .leading)
            .background { cardSurface }
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(
                LinearGradient(colors: [accent.opacity(0.23), palette.highlight.opacity(0.08), .white.opacity(0.05)],
                               startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                .allowsHitTesting(false))
            .shadow(color: accent.opacity(reduceTransparency ? 0 : 0.06), radius: 16, y: 7)
    }

    @ViewBuilder private var cardSurface: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        if reduceTransparency {
            shape.fill(ShenTheme.panel)
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                Color.clear.glassEffect(.clear.tint(accent.opacity(0.07)), in: shape)
            } else {
                shape.fill(.ultraThinMaterial).overlay(shape.fill(accent.opacity(0.04)))
            }
            #else
            shape.fill(.ultraThinMaterial).overlay(shape.fill(accent.opacity(0.04)))
            #endif
        }
    }

    private func haptic() {
        if hapticsEnabled { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    }
}

private struct FloatingTabBarGlass: ViewModifier {
    let accent: Color
    let reduceTransparency: Bool

    @ViewBuilder func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *), !reduceTransparency {
            content.glassEffect(.regular.tint(.white.opacity(0.055)), in: Capsule())
                .overlay(Capsule().strokeBorder(accent.opacity(0.18), lineWidth: 0.8))
        } else {
            fallback(content)
        }
        #else
        fallback(content)
        #endif
    }

    private func fallback(_ content: Content) -> some View {
        content
            .background(reduceTransparency ? AnyShapeStyle(ShenTheme.panel) : AnyShapeStyle(.ultraThinMaterial), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.16), lineWidth: 0.8))
    }
}

private struct FloatingTabItemGlass: ViewModifier {
    let accent: Color
    let isSelected: Bool
    let reduceTransparency: Bool

    @ViewBuilder func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *), !reduceTransparency {
            if isSelected {
                content.glassEffect(.regular.tint(accent.opacity(0.22)).interactive(), in: Capsule())
            } else {
                content
            }
        } else {
            fallback(content)
        }
        #else
        fallback(content)
        #endif
    }

    private func fallback(_ content: Content) -> some View {
        content.background {
            if isSelected {
                Capsule().fill(accent.opacity(reduceTransparency ? 0.30 : 0.18))
            }
        }
    }
}

private struct FloatingImportGlass: ViewModifier {
    let accent: Color
    let reduceTransparency: Bool
    @ViewBuilder func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *), !reduceTransparency {
            content.buttonStyle(.glass).buttonBorderShape(.circle).tint(accent)
        } else {
            fallback(content)
        }
        #else
        fallback(content)
        #endif
    }
    private func fallback(_ content: Content) -> some View {
        content.buttonStyle(.plain).foregroundStyle(.white)
            .background(reduceTransparency ? AnyShapeStyle(ShenTheme.panel) : AnyShapeStyle(.regularMaterial), in: Circle())
            .overlay(Circle().strokeBorder(accent.opacity(0.45), lineWidth: 1))
    }
}

private struct ShenWallHeaderGlass: ViewModifier {
    let accent: Color
    let reduceTransparency: Bool

    @ViewBuilder func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *), !reduceTransparency {
            content.glassEffect(.regular.tint(accent.opacity(0.10)), in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 0.7))
        } else {
            fallback(content)
        }
        #else
        fallback(content)
        #endif
    }

    private func fallback(_ content: Content) -> some View {
        content
            .background {
                if reduceTransparency {
                    Capsule().fill(ShenTheme.panel)
                } else {
                    Capsule().fill(.ultraThinMaterial)
                        .overlay(Capsule().fill(accent.opacity(0.055)))
                }
            }
            .overlay(Capsule().strokeBorder(.white.opacity(0.12), lineWidth: 0.7))
    }
}

private struct ThemeOptionGlass: ViewModifier {
    let accent: Color
    let isSelected: Bool
    let reduceTransparency: Bool

    @ViewBuilder func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *), !reduceTransparency {
            content.glassEffect(.clear.tint(accent.opacity(isSelected ? 0.12 : 0.025)), in: Capsule())
        } else {
            fallback(content)
        }
        #else
        fallback(content)
        #endif
    }

    private func fallback(_ content: Content) -> some View {
        content.background {
            if reduceTransparency {
                Capsule().fill(ShenTheme.panel)
            } else {
                Capsule().fill(.ultraThinMaterial)
                    .overlay(Capsule().fill(accent.opacity(isSelected ? 0.10 : 0.025)))
            }
        }
    }
}

// Original ShenWall button treatments for the main interface and older iOS.
private struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let accent: Color
    var deep: Color? = nil
    var highlight: Color? = nil
    var textColor: Color = .white
    init(accent: Color, deep: Color? = nil, highlight: Color? = nil, textColor: Color = .white) {
        self.accent = accent; self.deep = deep; self.highlight = highlight; self.textColor = textColor
    }
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.foregroundStyle(textColor)
            .contentShape(Rectangle())
            .background(LinearGradient(colors: [highlight ?? accent, accent, deep ?? accent],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(.white.opacity(0.18), lineWidth: 1))
            .shadow(color: accent.opacity(reduceTransparency || !isEnabled ? 0 : 0.32), radius: 18, y: 7)
            .shadow(color: accent.opacity(reduceTransparency || !isEnabled ? 0 : 0.16), radius: 30, y: 9)
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.48)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: configuration.isPressed)
    }
}

private struct CardButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let accent: Color
    let highlight: Color
    init(accent: Color, highlight: Color) { self.accent = accent; self.highlight = highlight }
    @ViewBuilder func makeBody(configuration: Configuration) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *), !reduceTransparency {
            configuration.label.foregroundStyle(.white).padding(14)
                .contentShape(Rectangle())
                .glassEffect(.regular.tint(accent.opacity(0.12)).interactive(), in: RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(.white.opacity(0.10), lineWidth: 0.8))
                .opacity(isEnabled ? 1 : 0.48)
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: configuration.isPressed)
        } else { fallback(configuration) }
        #else
        fallback(configuration)
        #endif
    }
    private func fallback(_ configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return configuration.label.foregroundStyle(.white)
            .padding(14)
            .background {
                if reduceTransparency {
                    shape.fill(ShenTheme.panel)
                } else {
                    shape.fill(.ultraThinMaterial)
                        .overlay(shape.fill(accent.opacity(configuration.isPressed ? 0.10 : 0.055)))
                }
            }
            .overlay(shape.stroke(
                LinearGradient(colors: [accent.opacity(0.30), highlight.opacity(0.12)],
                               startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
            .shadow(color: accent.opacity(reduceTransparency ? 0 : 0.08), radius: 10, y: 4)
            .opacity(isEnabled ? 1 : 0.48)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: configuration.isPressed)
    }
}

// Keep system glass only for selected auxiliary controls, with the original
// button styles as the fallback for older iOS and older Swift compilers.
private struct SelectiveGlassButton: ViewModifier {
    enum Emphasis { case standard, prominent }
    let emphasis: Emphasis
    let accent: Color

    init(_ emphasis: Emphasis, accent: Color) { self.emphasis = emphasis; self.accent = accent }

    @ViewBuilder
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            if emphasis == .prominent {
                content.buttonStyle(.glassProminent).tint(accent)
                    .buttonBorderShape(.roundedRectangle(radius: 18))
            } else {
                content.buttonStyle(.glass).tint(accent)
                    .buttonBorderShape(.roundedRectangle(radius: 18))
            }
        } else {
            fallback(content)
        }
        #else
        fallback(content)
        #endif
    }

    @ViewBuilder
    private func fallback(_ content: Content) -> some View {
        if emphasis == .prominent {
            content.buttonStyle(PrimaryButtonStyle(accent: accent))
        } else {
            content.buttonStyle(CardButtonStyle(accent: accent, highlight: accent))
        }
    }
}

/// UIKit's document picker uses Files and third-party providers; this is not a custom browser.
private struct SystemDocumentPicker: UIViewControllerRepresentable {
    let onPresented: () -> Void
    let completion: ([URL]?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(completion: completion) }
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        // Match the working Nime picker: accept provider-specific types and ask
        // Files for a local copy. The import pipeline still validates the archive.
        let controller = TrackedDocumentPicker(forOpeningContentTypes: [.item], asCopy: true)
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
