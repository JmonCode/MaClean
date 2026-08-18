import AppKit
import SwiftUI

@MainActor
final class CleanupModel: ObservableObject {
    @Published var junk: [CleanupItem] = []
    @Published var processes: [CleanupItem] = []
    @Published var applications: [CleanupItem] = []
    @Published var selected: Set<String> = []
    @Published var isScanning = false
    @Published var isCleaning = false
    @Published var needsFullDiskAccess = false
    @Published var message = "스캔을 시작합니다"
    @Published var panelErrors: [ItemKind: String] = [:]
    @Published var systemUsage: SystemUsage
    private var previousCPUTicks: CPUTicks?
    private var applicationCacheSizes: [String: Int64] = [:]
    private var isRefreshingLiveData = false

    init() {
        let snapshot = Scanner.systemUsage(previousCPU: nil)
        systemUsage = snapshot.usage
        previousCPUTicks = snapshot.cpuTicks
    }

    var allItems: [CleanupItem] { junk + processes + applications }
    var selectedItems: [CleanupItem] { allItems.filter { selected.contains($0.id) } }
    var selectedBytes: Int64 {
        selectedItems.compactMap { $0.kind == .process ? nil : $0.size }.reduce(0, +)
    }

    func scan(completionMessage: String? = nil) {
        if completionMessage == nil { needsFullDiskAccess = false }
        isScanning = true
        message = "정리할 항목을 찾는 중입니다"
        panelErrors = [:]
        selected.removeAll()
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Scanner.scanDisk()
            let processUsage = Scanner.processUsageByPID()
            DispatchQueue.main.async {
                self.junk = result.junk
                self.applications = result.applications
                self.applicationCacheSizes = result.applicationCacheSizes
                self.processes = Scanner.runningApplications(
                    applicationCacheSizes: self.applicationCacheSizes,
                    usage: processUsage
                )
                self.needsFullDiskAccess = self.needsFullDiskAccess || result.needsFullDiskAccess
                self.panelErrors = result.errors
                self.isScanning = false
                self.message = completionMessage ?? (result.errors.isEmpty
                    ? "스캔 완료 · 삭제할 항목을 직접 선택하세요"
                    : "일부 항목은 측정하지 못했습니다 · 패널 경고를 확인하세요")
            }
        }
    }

    func toggle(_ item: CleanupItem) {
        if selected.contains(item.id) { selected.remove(item.id) }
        else { selected.insert(item.id) }
    }

    func refreshLiveData() {
        guard !isRefreshingLiveData else { return }
        isRefreshingLiveData = true
        let previousCPUTicks = previousCPUTicks
        let applicationCacheSizes = applicationCacheSizes
        DispatchQueue.global(qos: .utility).async {
            let snapshot = Scanner.systemUsage(previousCPU: previousCPUTicks)
            let processUsage = Scanner.processUsageByPID()
            DispatchQueue.main.async {
                self.systemUsage = snapshot.usage
                self.previousCPUTicks = snapshot.cpuTicks
                self.processes = Scanner.runningApplications(
                    applicationCacheSizes: applicationCacheSizes,
                    usage: processUsage
                )
                let activeProcesses = Set(self.processes.map(\.id))
                self.selected = self.selected.filter { !$0.hasPrefix("process:") || activeProcesses.contains($0) }
                self.isRefreshingLiveData = false
            }
        }
    }

    func clean(_ kind: ItemKind) {
        let items = selectedItems.filter { $0.kind == kind }
        guard !items.isEmpty else { return }
        isCleaning = true
        message = "선택한 항목을 정리하는 중입니다"
        DispatchQueue.global(qos: .userInitiated).async {
            let errors = Cleaner.clean(items)
            DispatchQueue.main.async {
                self.isCleaning = false
                let permissionBlocked = errors.contains { $0.contains(Cleaner.protectedFileMessage) }
                let otherErrors = errors.filter { !$0.contains(Cleaner.protectedFileMessage) }
                self.needsFullDiskAccess = permissionBlocked
                self.scan(completionMessage: errors.isEmpty
                    ? "정리가 완료되었습니다"
                    : permissionBlocked && otherErrors.isEmpty
                        ? "접근 가능한 캐시는 정리했습니다 · 보호된 캐시에는 전체 디스크 접근 권한이 필요할 수 있습니다"
                        : "일부 항목을 정리하지 못했습니다: \(otherErrors.joined(separator: " · "))")
            }
        }
    }

    func cleanStorage(for item: CleanupItem) {
        isCleaning = true
        message = "\(item.name) 캐시를 정리하는 중입니다"
        DispatchQueue.global(qos: .userInitiated).async {
            let errors = Cleaner.cleanApplicationStorage(for: item)
            DispatchQueue.main.async {
                self.isCleaning = false
                let permissionBlocked = errors.contains { $0.contains(Cleaner.protectedFileMessage) }
                let otherErrors = errors.filter { !$0.contains(Cleaner.protectedFileMessage) }
                self.needsFullDiskAccess = permissionBlocked
                self.scan(completionMessage: errors.isEmpty
                    ? "\(item.name) 캐시 정리가 완료되었습니다"
                    : permissionBlocked && otherErrors.isEmpty
                        ? "\(item.name)의 접근 가능한 캐시는 정리했습니다 · 전체 정리에는 전체 디스크 접근 권한이 필요할 수 있습니다"
                        : "캐시를 정리하지 못했습니다: \(otherErrors.joined(separator: " · "))")
            }
        }
    }
}

enum PixelTheme {
    static let ink = Color(red: 0.08, green: 0.08, blue: 0.29)
    static let violet = Color(red: 0.29, green: 0.31, blue: 0.65)
    static let sky = Color(red: 0.26, green: 0.79, blue: 0.93)
    static let skyLight = Color(red: 0.61, green: 0.92, blue: 0.98)
    static let lavender = Color(red: 0.71, green: 0.54, blue: 0.95)
    static let mint = Color(red: 0.53, green: 0.85, blue: 0.69)
    static let paper = Color(red: 0.96, green: 0.98, blue: 1.00)
    static let shadow = Color(red: 0.13, green: 0.15, blue: 0.40)
    static let blue = Color(red: 0.15, green: 0.46, blue: 0.85)
    static let yellow = Color(red: 1.00, green: 0.83, blue: 0.24)
    static let green = Color(red: 0.31, green: 0.82, blue: 0.36)
    static let orange = Color(red: 1.00, green: 0.62, blue: 0.18)
    static let red = Color(red: 0.94, green: 0.29, blue: 0.29)
    static let text = Color(red: 0.09, green: 0.14, blue: 0.30)
    static let onDark = Color.white

    static let border: CGFloat = 3
    static let line: CGFloat = 2
    static let hairline: CGFloat = 1
    static let depth: CGFloat = 4
    static let spaceXS: CGFloat = 2
    static let spaceS: CGFloat = 8
    static let spaceM: CGFloat = 12
    static let spaceL: CGFloat = 16
    static let focusOuterInset: CGFloat = 4
    static let focusInnerInset: CGFloat = 6
    static let shellRadius: CGFloat = 28
    static let railRadius: CGFloat = 22
    static let shellInset: CGFloat = 10
    static let railInset: CGFloat = 18
    static let sceneInset: CGFloat = 24
    static let metricWidth: CGFloat = 190
    static let systemMetricLabelWidth: CGFloat = 58
    static let systemMetricValueWidth: CGFloat = 170
    static let meterHeight: CGFloat = 16
    static let toggleSize: CGFloat = 17
    static let iconSize: CGFloat = 26
    static let appIconInset: CGFloat = 2
    static let brandMarkSize: CGFloat = 32
    static let menuBarIconSize: CGFloat = 18
    static let rowHeight: CGFloat = 34
    static let dividerIndent: CGFloat = 42
    static let windowMinWidth: CGFloat = 720
    static let windowMinHeight: CGFloat = 620
    static let windowWidth: CGFloat = 1180
    static let windowHeight: CGFloat = 760
    static let memoryHUDWidth: CGFloat = 760
    static let memoryHUDHeight: CGFloat = 620
    static let panelMinWidth: CGFloat = 280
    static let workspaceRegularMinWidth: CGFloat = 897

    static let disabledAlpha = 0.45
    static let trackAlpha = 0.18
    static let surfaceAlpha = 0.96
    static let mutedAlpha = 0.72
    static let iconAlpha = 0.65
    static let detailAlpha = 0.78
    static let statAlpha = 0.84
    static let sceneryAlpha = 0.22
    static let sceneryStrongAlpha = 0.24

    static let hudTitle = Font.system(size: 16, weight: .black, design: .monospaced)
    static let panelTitle = Font.system(size: 13, weight: .black, design: .monospaced)
    static let body = Font.system(size: 12, weight: .semibold)
    static let detail = Font.system(size: 10, weight: .medium)
    static let meter = Font.system(size: 10, weight: .black, design: .monospaced)
    static let score = Font.system(size: 36, weight: .black, design: .monospaced)
    static let status = Font.system(size: 11, weight: .semibold)
    static let caption = Font.system(size: 11, weight: .bold)
    static let count = Font.system(size: 11, weight: .bold, design: .monospaced)
    static let itemSize = Font.system(size: 10, weight: .bold, design: .monospaced)
    static let itemIcon = Font.system(size: 12, weight: .black)
    static let checkmark = Font.system(size: 10, weight: .black)
}

struct PixelFocusRing: ViewModifier {
    @FocusState private var isFocused: Bool

    func body(content: Content) -> some View {
        content
            .focusable()
            .focused($isFocused)
            .overlay {
                if isFocused {
                    Rectangle().stroke(PixelTheme.paper, lineWidth: PixelTheme.line).padding(-PixelTheme.focusOuterInset)
                    Rectangle().stroke(PixelTheme.ink, lineWidth: PixelTheme.hairline).padding(-PixelTheme.focusInnerInset)
                }
            }
    }
}

struct PixelButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    let color: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(PixelTheme.body)
            .foregroundStyle(PixelTheme.text)
            .padding(.horizontal, PixelTheme.spaceM)
            .padding(.vertical, PixelTheme.spaceS)
            .background {
                ZStack {
                    Rectangle()
                        .fill(PixelTheme.shadow)
                        .offset(x: PixelTheme.border, y: configuration.isPressed ? 1 : PixelTheme.border)
                    Rectangle().fill(color.opacity(isEnabled ? 1 : PixelTheme.disabledAlpha))
                }
            }
            .overlay(Rectangle().stroke(PixelTheme.ink, lineWidth: PixelTheme.border))
            .offset(y: configuration.isPressed ? PixelTheme.line : 0)
    }
}

struct PixelToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: PixelTheme.spaceS) {
                ZStack {
                    Rectangle()
                        .fill(configuration.isOn ? PixelTheme.green : PixelTheme.paper)
                    Rectangle()
                        .stroke(PixelTheme.ink, lineWidth: PixelTheme.line)
                    if configuration.isOn {
                        Image(systemName: "checkmark")
                            .font(PixelTheme.checkmark)
                            .foregroundStyle(PixelTheme.ink)
                    }
                }
                .frame(width: PixelTheme.toggleSize, height: PixelTheme.toggleSize)
                configuration.label
            }
        }
        .buttonStyle(.plain)
        .modifier(PixelFocusRing())
    }
}

struct PixelBackdrop: View {
    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(PixelTheme.sky))

            func block(_ x: Double, _ y: Double, _ width: Double, _ height: Double, _ color: Color) {
                context.fill(Path(CGRect(x: size.width * x, y: size.height * y, width: size.width * width, height: size.height * height)), with: .color(color))
            }

            block(0.04, 0.60, 0.25, 0.28, PixelTheme.lavender.opacity(PixelTheme.sceneryStrongAlpha))
            block(0.18, 0.48, 0.30, 0.40, PixelTheme.mint.opacity(PixelTheme.sceneryStrongAlpha))
            block(0.68, 0.54, 0.28, 0.34, PixelTheme.lavender.opacity(PixelTheme.sceneryAlpha))
            block(0, 0.88, 1, 0.04, PixelTheme.ink)
            block(0, 0.92, 1, 0.08, PixelTheme.green)
        }
        .accessibilityHidden(true)
    }
}

struct MaCleanMenuBarIcon: View {
    private var image: NSImage? {
        guard let url = Bundle.main.url(forResource: "MaCleanMascotHeader", withExtension: "png"),
              let image = NSImage(contentsOf: url) else { return nil }
        image.size = NSSize(width: PixelTheme.menuBarIconSize, height: PixelTheme.menuBarIconSize)
        return image
    }

    var body: some View {
        if let image {
            Image(nsImage: image)
                .interpolation(.none)
        } else {
            Image(systemName: "sparkles.rectangle.stack.fill")
        }
    }
}

@main
struct MaCleanApp: App {
    init() {
        guard ProcessInfo.processInfo.arguments.contains("--self-test") else { return }
        do {
            try SelfCheck.run()
            print("MaClean self-check passed")
            exit(EXIT_SUCCESS)
        } catch {
            fputs("MaClean self-check failed: \(error)\n", stderr)
            exit(EXIT_FAILURE)
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .frame(minWidth: PixelTheme.windowMinWidth, minHeight: PixelTheme.windowMinHeight)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: PixelTheme.windowWidth, height: PixelTheme.windowHeight)

        MenuBarExtra {
            Text("MaClean이 실행 중입니다")
            Divider()
            Button("MaClean 종료") { NSApp.terminate(nil) }
        } label: {
            MaCleanMenuBarIcon()
                .accessibilityLabel("MaClean")
        }
    }
}

struct ContentView: View {
    @StateObject private var model = CleanupModel()
    @State private var confirmingKind: ItemKind?
    @State private var storageCleanupTarget: CleanupItem?
    @State private var showingMemory = false
    @State private var compactKind = ItemKind.junk

    var body: some View {
        ZStack {
            PixelTheme.ink.ignoresSafeArea()
            RoundedRectangle(cornerRadius: PixelTheme.shellRadius)
                .fill(PixelTheme.violet)
                .padding(PixelTheme.shellInset)
            RoundedRectangle(cornerRadius: PixelTheme.railRadius)
                .fill(PixelTheme.sky)
                .overlay(RoundedRectangle(cornerRadius: PixelTheme.railRadius).stroke(PixelTheme.skyLight, lineWidth: PixelTheme.depth))
                .padding(PixelTheme.railInset)
            PixelBackdrop().padding(PixelTheme.sceneInset)

            VStack(spacing: PixelTheme.spaceM) {
                summary
                GeometryReader { geometry in
                    if geometry.size.width < PixelTheme.workspaceRegularMinWidth {
                        compactWorkspace
                    } else {
                        HStack(alignment: .top, spacing: PixelTheme.spaceM) {
                            reviewPanel(.junk)
                            reviewPanel(.process)
                            reviewPanel(.application)
                        }
                    }
                }
                footer
            }
            .padding(PixelTheme.spaceL * 2)
        }
        .task {
            model.scan()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard !Task.isCancelled else { break }
                model.refreshLiveData()
            }
        }
        .confirmationDialog(
            confirmationTitle,
            isPresented: Binding(
                get: { confirmingKind != nil },
                set: { if !$0 { confirmingKind = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(confirmationAction, role: .destructive) {
                guard let kind = confirmingKind else { return }
                confirmingKind = nil
                model.clean(kind)
            }
            Button("취소", role: .cancel) { confirmingKind = nil }
        } message: {
            Text(confirmationMessage)
        }
        .alert(
            "\(storageCleanupTarget?.name ?? "앱")의 캐시를 정리할까요?",
            isPresented: Binding(
                get: { storageCleanupTarget != nil },
                set: { if !$0 { storageCleanupTarget = nil } }
            )
        ) {
            Button("캐시 정리") {
                guard let item = storageCleanupTarget else { return }
                storageCleanupTarget = nil
                model.cleanStorage(for: item)
            }
            .keyboardShortcut(.defaultAction)
            Button("취소", role: .cancel) { storageCleanupTarget = nil }
        } message: {
            Text("앱에 종료를 요청합니다.\n전용 캐시만 휴지통으로 이동합니다.\n로그인·웹 데이터·설정은 유지됩니다.")
        }
        .sheet(isPresented: $showingMemory) {
            MemoryHUD(model: model)
        }
    }

    private var compactWorkspace: some View {
        VStack(spacing: PixelTheme.spaceS) {
            Picker("정리 종류", selection: $compactKind) {
                Text("정크 정리").tag(ItemKind.junk)
                Text("프로세스 정리").tag(ItemKind.process)
                Text("앱 삭제").tag(ItemKind.application)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityLabel("정리 종류")
            reviewPanel(compactKind)
        }
    }

    @ViewBuilder
    private func reviewPanel(_ kind: ItemKind) -> some View {
        switch kind {
        case .junk:
            ReviewPanel(
                title: "정크 정리", symbol: "doc.badge.clock", items: model.junk,
                error: model.panelErrors[.junk], model: model,
                actionTitle: "정크 삭제", actionColor: PixelTheme.orange,
                onAction: { confirmingKind = .junk }
            )
        case .process:
            ReviewPanel(
                title: "프로세스 정리", symbol: "waveform.path.ecg", items: model.processes,
                error: nil, model: model,
                actionTitle: "프로세스 종료", actionColor: PixelTheme.yellow,
                onAction: { confirmingKind = .process },
                onCleanStorage: { storageCleanupTarget = $0 }
            )
        case .application:
            ReviewPanel(
                title: "앱 삭제", symbol: "app.badge", items: model.applications,
                error: model.panelErrors[.application], model: model,
                actionTitle: "앱 삭제", actionColor: PixelTheme.red,
                onAction: { confirmingKind = .application }
            )
        }
    }

    private var confirmationItems: [CleanupItem] {
        model.selectedItems.filter { $0.kind == confirmingKind }
    }

    private var confirmationTitle: String {
        switch confirmingKind {
        case .junk: "선택한 정크 \(confirmationItems.count)개를 삭제할까요?"
        case .process: "선택한 프로세스 \(confirmationItems.count)개를 종료할까요?"
        case .application: "선택한 앱 \(confirmationItems.count)개를 삭제할까요?"
        case nil: "선택 항목을 처리할까요?"
        }
    }

    private var confirmationAction: String {
        switch confirmingKind {
        case .junk: "정크 삭제"
        case .process: "프로세스 종료"
        case .application: "앱 삭제"
        case nil: "실행"
        }
    }

    private var confirmationMessage: String {
        switch confirmingKind {
        case .junk: "선택한 캐시와 로그 파일을 즉시 삭제합니다. macOS가 보호하는 파일은 건너뜁니다."
        case .process: "선택한 앱에 종료를 요청합니다. 앱과 관련 파일은 삭제하지 않으며, 저장하지 않은 작업은 사라질 수 있습니다."
        case .application: "선택한 앱만 휴지통으로 이동합니다.\n설정과 사용자 데이터는 유지됩니다.\n휴지통을 비우기 전까지 복구 가능합니다."
        case nil: ""
        }
    }

    @ViewBuilder
    private var brandMark: some View {
        if let url = Bundle.main.url(forResource: "MaCleanMascotHeader", withExtension: "png"),
           let image = NSImage(contentsOf: url) {
            Image(nsImage: image)
                .resizable()
                .interpolation(.none)
        } else {
            Image(systemName: "sparkles.rectangle.stack.fill")
                .resizable()
        }
    }

    private var summary: some View {
        VStack(spacing: 0) {
            HStack {
                HStack(spacing: PixelTheme.spaceS) {
                    brandMark
                        .frame(width: PixelTheme.brandMarkSize, height: PixelTheme.brandMarkSize)
                        .accessibilityHidden(true)
                    Text("MACLEAN QUEST")
                        .font(PixelTheme.hudTitle)
                }
                .foregroundStyle(PixelTheme.onDark)
                Spacer()
                if model.isScanning { ProgressView().tint(PixelTheme.onDark).controlSize(.small) }
                Button("다시 스캔", systemImage: "arrow.clockwise") { model.scan() }
                    .buttonStyle(PixelButtonStyle(color: PixelTheme.green))
                    .modifier(PixelFocusRing())
                    .disabled(model.isScanning || model.isCleaning)
            }
            .padding(.horizontal, PixelTheme.spaceM)
            .padding(.vertical, PixelTheme.spaceS)
            .background(PixelTheme.violet)

            HStack(alignment: .center, spacing: PixelTheme.spaceL) {
                VStack(alignment: .leading, spacing: PixelTheme.spaceXS) {
                    Text("확보 가능한 공간")
                        .font(PixelTheme.body)
                    Text(model.selectedBytes.fileSize)
                        .font(PixelTheme.score)
                        .monospacedDigit()
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("확보 가능한 공간")
                .accessibilityValue("\(model.selectedBytes.fileSize), \(model.message)")
                .frame(width: PixelTheme.metricWidth, alignment: .leading)

                VStack(alignment: .leading, spacing: PixelTheme.spaceS) {
                    HStack(spacing: PixelTheme.spaceS) {
                        SystemMeter(
                            title: "CPU",
                            accessibilityTitle: "CPU 사용량",
                            value: String(format: "%.1f%% / 100%%", model.systemUsage.cpuPercent),
                            fraction: model.systemUsage.cpuPercent / 100,
                            color: PixelTheme.blue
                        )
                        Text("상세")
                            .font(PixelTheme.body)
                            .padding(.horizontal, PixelTheme.spaceM)
                            .padding(.vertical, PixelTheme.spaceS)
                            .hidden()
                            .accessibilityHidden(true)
                    }
                    HStack(spacing: PixelTheme.spaceS) {
                        SystemMeter(
                            title: "RAM",
                            accessibilityTitle: "RAM 사용량",
                            value: "\(model.systemUsage.memoryBytes.fileSize) / \(model.systemUsage.totalMemoryBytes.fileSize)",
                            fraction: model.systemUsage.totalMemoryBytes > 0
                                ? Double(model.systemUsage.memoryBytes) / Double(model.systemUsage.totalMemoryBytes)
                                : 0,
                            color: PixelTheme.green
                        )
                        Button("상세") { showingMemory = true }
                            .buttonStyle(PixelButtonStyle(color: PixelTheme.skyLight))
                            .modifier(PixelFocusRing())
                            .accessibilityLabel("RAM 현황 열기")
                            .accessibilityHint("RAM 구성과 앱별 사용량을 봅니다")
                    }
                    Text(model.message)
                        .font(PixelTheme.status)
                        .foregroundStyle(PixelTheme.text)
                        .lineLimit(1)
                    if model.needsFullDiskAccess {
                        Button("권한 설정 열기") {
                            if let settings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                                NSWorkspace.shared.open(settings)
                            }
                        }
                        .font(PixelTheme.detail)
                        .buttonStyle(.plain)
                        .foregroundStyle(PixelTheme.ink)
                        .modifier(PixelFocusRing())
                        .accessibilityHint("전체 디스크 접근 설정을 엽니다")
                    }
                }
            }
            .foregroundStyle(PixelTheme.text)
            .padding(.horizontal, PixelTheme.spaceL)
            .padding(.vertical, PixelTheme.spaceS)
            .background(PixelTheme.paper.opacity(PixelTheme.surfaceAlpha))
        }
        .overlay(Rectangle().stroke(PixelTheme.ink, lineWidth: PixelTheme.border))
        .background(Rectangle().fill(PixelTheme.shadow).offset(x: PixelTheme.depth, y: PixelTheme.depth))
    }

    private var footer: some View {
        HStack {
            Label("시스템 파일은 정리 대상에서 제외됩니다", systemImage: "checkmark.shield")
                .font(PixelTheme.caption)
                .foregroundStyle(PixelTheme.onDark)
            Spacer()
            Text("정크 삭제 · 프로세스 종료 · 앱 삭제는 각각 실행됩니다")
                .font(PixelTheme.count.monospacedDigit())
                .foregroundStyle(PixelTheme.skyLight)
        }
        .padding(PixelTheme.spaceM)
        .background(PixelTheme.ink.opacity(PixelTheme.surfaceAlpha))
        .overlay(Rectangle().stroke(PixelTheme.violet, lineWidth: PixelTheme.border))
        .overlay(alignment: .top) { Rectangle().fill(PixelTheme.orange).frame(height: PixelTheme.depth) }
    }
}

struct SystemMeter: View {
    let title: String
    let accessibilityTitle: String
    let value: String
    let fraction: Double
    let color: Color

    var body: some View {
        HStack(spacing: PixelTheme.spaceS) {
            Text(title)
                .font(PixelTheme.meter)
                .frame(width: PixelTheme.systemMetricLabelWidth, alignment: .leading)
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Rectangle().fill(PixelTheme.shadow.opacity(PixelTheme.trackAlpha))
                    Rectangle()
                        .fill(color)
                        .frame(width: geometry.size.width * min(1, max(0, fraction)))
                }
                .overlay(Rectangle().stroke(PixelTheme.ink, lineWidth: PixelTheme.line))
            }
            .frame(height: PixelTheme.meterHeight)
            Text(value)
                .font(PixelTheme.meter.monospacedDigit())
                .frame(width: PixelTheme.systemMetricValueWidth, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityTitle)
        .accessibilityValue(value)
    }
}

struct MemoryHUD: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var model: CleanupModel

    private var usagePercent: Double {
        guard model.systemUsage.totalMemoryBytes > 0 else { return 0 }
        return 100 * Double(model.systemUsage.memoryBytes) / Double(model.systemUsage.totalMemoryBytes)
    }

    var body: some View {
        let processes = model.processes.sorted { ($0.memoryBytes ?? 0) > ($1.memoryBytes ?? 0) }
        let listedApplicationBytes = processes.compactMap(\.memoryBytes).reduce(0, +)
        let visibleApplicationBytes = min(listedApplicationBytes, model.systemUsage.activeMemoryBytes)
        let backgroundMemoryBytes = max(0, model.systemUsage.activeMemoryBytes - visibleApplicationBytes)
        let lastProcessID = processes.last?.id

        VStack(spacing: 0) {
            HStack {
                Label("RAM 현황", systemImage: "memorychip")
                    .font(PixelTheme.hudTitle)
                Spacer()
                Button("닫기") { dismiss() }
                    .buttonStyle(PixelButtonStyle(color: PixelTheme.skyLight))
                    .modifier(PixelFocusRing())
            }
            .foregroundStyle(PixelTheme.onDark)
            .padding(PixelTheme.spaceM)
            .background(PixelTheme.violet)

            VStack(spacing: PixelTheme.spaceM) {
                SystemMeter(
                    title: "RAM",
                    accessibilityTitle: "전체 RAM 사용률",
                    value: String(format: "%.1f%% · %@ / %@", usagePercent, model.systemUsage.memoryBytes.fileSize, model.systemUsage.totalMemoryBytes.fileSize),
                    fraction: usagePercent / 100,
                    color: PixelTheme.green
                )

                VStack(spacing: 0) {
                    HStack {
                        Text("왜 이만큼 사용 중인가요?")
                            .font(PixelTheme.panelTitle)
                        Spacer()
                        Text("합계 \(model.systemUsage.memoryBytes.fileSize) · 여유 \(model.systemUsage.availableMemoryBytes.fileSize)")
                            .font(PixelTheme.meter.monospacedDigit())
                    }
                    .foregroundStyle(PixelTheme.onDark)
                    .padding(PixelTheme.spaceS)
                    .background(PixelTheme.violet)

                    MemoryBreakdownBar(
                        total: model.systemUsage.memoryBytes,
                        values: [
                            (visibleApplicationBytes, PixelTheme.blue),
                            (backgroundMemoryBytes, PixelTheme.mint),
                            (model.systemUsage.wiredMemoryBytes, PixelTheme.orange),
                            (model.systemUsage.compressedMemoryBytes, PixelTheme.lavender)
                        ]
                    )
                    .padding(.horizontal, PixelTheme.spaceM)
                    .padding(.top, PixelTheme.spaceM)

                    MemoryBreakdownRow(title: "일반 앱", detail: "메인 화면 ‘프로세스 정리’에서 종료", value: visibleApplicationBytes, color: PixelTheme.blue)
                    MemoryBreakdownRow(title: "백그라운드·캐시", detail: "필요할 때 macOS가 자동 회수", value: backgroundMemoryBytes, color: PixelTheme.mint)
                    MemoryBreakdownRow(title: "시스템 고정", detail: "커널·드라이버 사용 · 직접 정리 불가", value: model.systemUsage.wiredMemoryBytes, color: PixelTheme.orange)
                    MemoryBreakdownRow(title: "압축", detail: "macOS가 자동으로 압축·해제", value: model.systemUsage.compressedMemoryBytes, color: PixelTheme.lavender)
                }
                .background(PixelTheme.paper)
                .overlay(Rectangle().stroke(PixelTheme.ink, lineWidth: PixelTheme.border))

                Text("백그라운드·캐시는 추정치이며 macOS가 필요할 때 자동 회수합니다. 디스크의 앱 캐시는 메인 화면의 ‘앱 캐시 정리’에서 지울 수 있습니다.")
                    .font(PixelTheme.detail)
                    .foregroundStyle(PixelTheme.text.opacity(PixelTheme.mutedAlpha))
                    .frame(maxWidth: .infinity, alignment: .leading)

                VStack(spacing: 0) {
                    HStack {
                        Text("실행 앱 RAM")
                            .font(PixelTheme.panelTitle)
                        Spacer()
                        Text("목록 합계 \(listedApplicationBytes.fileSize) · 2초마다 갱신")
                            .font(PixelTheme.detail)
                    }
                    .foregroundStyle(PixelTheme.onDark)
                    .padding(PixelTheme.spaceS)
                    .background(PixelTheme.violet)

                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(processes) { item in
                                HStack(spacing: PixelTheme.spaceS) {
                                    if let url = item.url {
                                        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                            .resizable()
                                            .interpolation(.high)
                                            .scaledToFit()
                                            .frame(width: PixelTheme.iconSize, height: PixelTheme.iconSize)
                                            .accessibilityHidden(true)
                                    }
                                    Text(item.name)
                                        .font(PixelTheme.body)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Spacer()
                                    Text((item.memoryBytes ?? 0).fileSize)
                                        .font(PixelTheme.itemSize.monospacedDigit())
                                }
                                .padding(.horizontal, PixelTheme.spaceM)
                                .padding(.vertical, PixelTheme.spaceS)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel("\(item.name), RAM \((item.memoryBytes ?? 0).fileSize)")
                                if item.id != lastProcessID {
                                    Rectangle().fill(PixelTheme.blue.opacity(PixelTheme.trackAlpha)).frame(height: PixelTheme.hairline)
                                }
                            }
                        }
                    }
                }
                .background(PixelTheme.paper)
                .overlay(Rectangle().stroke(PixelTheme.ink, lineWidth: PixelTheme.border))

                HStack {
                    Text("앱 종료는 메인 화면의 ‘프로세스 정리’에서 실행합니다")
                        .font(PixelTheme.status)
                        .foregroundStyle(PixelTheme.text.opacity(PixelTheme.mutedAlpha))
                    Spacer()
                }
            }
            .padding(PixelTheme.spaceL)
        }
        .frame(width: PixelTheme.memoryHUDWidth, height: PixelTheme.memoryHUDHeight)
        .background(PixelTheme.paper)
        .overlay(Rectangle().stroke(PixelTheme.ink, lineWidth: PixelTheme.border))
    }
}

struct MemoryBreakdownBar: View {
    let total: Int64
    let values: [(Int64, Color)]

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 0) {
                ForEach(Array(values.enumerated()), id: \.offset) { _, item in
                    Rectangle()
                        .fill(item.1)
                        .frame(width: total > 0 ? geometry.size.width * CGFloat(item.0) / CGFloat(total) : 0)
                }
            }
        }
        .frame(height: PixelTheme.meterHeight)
        .overlay(Rectangle().stroke(PixelTheme.ink, lineWidth: PixelTheme.line))
        .accessibilityHidden(true)
    }
}

struct MemoryBreakdownRow: View {
    let title: String
    let detail: String
    let value: Int64
    let color: Color

    var body: some View {
        HStack(spacing: PixelTheme.spaceS) {
            Rectangle().fill(color).frame(width: PixelTheme.spaceS, height: PixelTheme.spaceS)
            Text(title).font(PixelTheme.caption).frame(width: PixelTheme.metricWidth, alignment: .leading)
            Text(detail).font(PixelTheme.detail).foregroundStyle(PixelTheme.text.opacity(PixelTheme.mutedAlpha))
            Spacer()
            Text(value.fileSize).font(PixelTheme.meter.monospacedDigit())
        }
        .padding(.horizontal, PixelTheme.spaceM)
        .padding(.vertical, PixelTheme.spaceXS)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(detail)")
        .accessibilityValue(value.fileSize)
    }
}

struct ReviewPanel: View {
    let title: String
    let symbol: String
    let items: [CleanupItem]
    let error: String?
    @ObservedObject var model: CleanupModel
    let actionTitle: String
    let actionColor: Color
    let onAction: () -> Void
    var onCleanStorage: ((CleanupItem) -> Void)?

    private var selectedItems: [CleanupItem] { items.filter { model.selected.contains($0.id) } }
    private var selectedBytes: Int64 {
        selectedItems.compactMap { $0.kind == .process ? nil : $0.size }.reduce(0, +)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label(title, systemImage: symbol)
                    .font(PixelTheme.panelTitle)
                Spacer()
                Text(selectedBytes.fileSize)
                    .font(PixelTheme.meter.monospacedDigit())
            }
            .foregroundStyle(PixelTheme.onDark)
            .padding(.horizontal, PixelTheme.spaceM)
            .padding(.vertical, PixelTheme.spaceS)
            .background(PixelTheme.violet)
            Rectangle().fill(PixelTheme.ink).frame(height: PixelTheme.border)
            if model.isScanning && items.isEmpty {
                Spacer()
                ProgressView().tint(PixelTheme.blue).controlSize(.small)
                Spacer()
            } else if items.isEmpty, let error {
                Spacer()
                ContentUnavailableView("접근할 수 없음", systemImage: "lock.trianglebadge.exclamationmark", description: Text(error))
                Spacer()
            } else if items.isEmpty {
                Spacer()
                ContentUnavailableView("항목 없음", systemImage: "checkmark.circle", description: Text("정리할 항목이 없습니다"))
                Spacer()
            } else {
                VStack(spacing: 0) {
                    if let error {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .font(PixelTheme.detail)
                            .foregroundStyle(PixelTheme.text)
                            .padding(PixelTheme.spaceS)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(items) { item in
                                itemRow(item)
                                if item.id != items.last?.id {
                                    Rectangle().fill(PixelTheme.blue.opacity(PixelTheme.trackAlpha)).frame(height: PixelTheme.line).padding(.leading, PixelTheme.dividerIndent)
                                }
                            }
                        }
                    }
                }
            }
            Rectangle().fill(PixelTheme.ink).frame(height: PixelTheme.line)
            HStack {
                Text("\(selectedItems.count)개 선택")
                Spacer()
                Text("총 \(items.count)개")
                Button(selectedItems.isEmpty ? "선택 필요" : actionTitle, action: onAction)
                    .buttonStyle(PixelButtonStyle(color: actionColor))
                    .modifier(PixelFocusRing())
                    .disabled(selectedItems.isEmpty || model.isScanning || model.isCleaning)
                    .accessibilityLabel(selectedItems.isEmpty ? "\(actionTitle), 항목을 먼저 선택하세요" : actionTitle)
                    .accessibilityHint(selectedItems.isEmpty ? "목록에서 항목을 선택하면 사용할 수 있습니다" : "선택한 항목의 확인창을 엽니다")
            }
            .font(PixelTheme.caption)
            .foregroundStyle(PixelTheme.text.opacity(PixelTheme.mutedAlpha))
            .padding(PixelTheme.spaceS)
        }
        .frame(minWidth: PixelTheme.panelMinWidth, maxWidth: .infinity, maxHeight: .infinity)
        .background(PixelTheme.paper.opacity(PixelTheme.surfaceAlpha))
        .overlay(Rectangle().stroke(PixelTheme.ink, lineWidth: PixelTheme.border))
        .background(Rectangle().fill(PixelTheme.shadow).offset(x: PixelTheme.depth, y: PixelTheme.depth))
    }

    private func itemRow(_ item: CleanupItem) -> some View {
        HStack(spacing: PixelTheme.spaceS) {
            Toggle(isOn: Binding(
                get: { model.selected.contains(item.id) },
                set: { _ in model.toggle(item) }
            )) {
                HStack(spacing: PixelTheme.spaceS) {
                itemIcon(item)
                    .frame(width: PixelTheme.iconSize, height: PixelTheme.iconSize)
                    .background(PixelTheme.skyLight.opacity(PixelTheme.iconAlpha))
                    .overlay(Rectangle().stroke(PixelTheme.blue, lineWidth: PixelTheme.hairline))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: PixelTheme.spaceXS) {
                    Text(item.name)
                        .font(PixelTheme.body)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(item.detail)
                        .font(PixelTheme.detail)
                        .foregroundStyle(PixelTheme.text.opacity(PixelTheme.detailAlpha))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .frame(minHeight: PixelTheme.rowHeight, alignment: .leading)
                Spacer(minLength: PixelTheme.depth)
                if let size = item.size {
                    Text("\(item.kind == .process ? "캐시" : "저장") \(size.fileSize)")
                        .font(PixelTheme.itemSize.monospacedDigit())
                        .foregroundStyle(PixelTheme.text.opacity(PixelTheme.statAlpha))
                }
                }
                .contentShape(Rectangle())
            }
            .toggleStyle(PixelToggleStyle())
            .accessibilityLabel("\(item.name), \(item.detail)\(item.size.map { ", \(item.kind == .process ? "정리 가능한 캐시" : "저장 공간") \($0.fileSize)" } ?? "")")
            if item.kind == .process, let onCleanStorage {
                Button("앱 캐시 정리") { onCleanStorage(item) }
                    .font(PixelTheme.detail)
                    .buttonStyle(.plain)
                    .padding(.horizontal, PixelTheme.spaceS)
                    .padding(.vertical, PixelTheme.spaceXS)
                    .background(PixelTheme.yellow)
                    .overlay(Rectangle().stroke(PixelTheme.ink, lineWidth: PixelTheme.line))
                    .modifier(PixelFocusRing())
                    .disabled(model.isScanning || model.isCleaning)
                    .accessibilityLabel("\(item.name) 앱 캐시 정리")
            }
        }
        .padding(.horizontal, PixelTheme.spaceM)
        .padding(.vertical, PixelTheme.spaceS)
        .background(model.selected.contains(item.id) ? PixelTheme.skyLight.opacity(PixelTheme.mutedAlpha) : .clear)
        .foregroundStyle(PixelTheme.text)
    }

    @ViewBuilder
    private func itemIcon(_ item: CleanupItem) -> some View {
        if item.kind != .junk, let url = item.url {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .padding(PixelTheme.appIconInset)
        } else {
            Image(systemName: item.symbol)
                .font(PixelTheme.itemIcon)
                .foregroundStyle(PixelTheme.blue)
        }
    }
}
