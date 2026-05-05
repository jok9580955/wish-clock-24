import SwiftUI
import PhotosUI
import AVKit
import UserNotifications
import UniformTypeIdentifiers
import Combine
import Foundation

struct ContentView: View {
    @StateObject private var store: WishStore
    @State private var selectedTab: AppTab
    @State private var showComposer = false

    init() {
        let requestedMode = UserDefaults.standard.integer(forKey: "ScreenshotMode")
        _selectedTab = State(initialValue: AppTab(rawValue: requestedMode) ?? .current)
        _store = StateObject(wrappedValue: WishStore())
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            CurrentWishView(store: store, showComposer: $showComposer)
                .tabItem { Label("当前愿望", systemImage: "timer") }
                .tag(AppTab.current)

            ArchiveView(store: store)
                .tabItem { Label("档案馆", systemImage: "archivebox") }
                .tag(AppTab.archive)

            PersonalityView(store: store)
                .tabItem { Label("性格问卷", systemImage: "sparkles") }
                .tag(AppTab.personality)

            SettingsView(store: store)
                .tabItem { Label("设置", systemImage: "gearshape") }
                .tag(AppTab.settings)
        }
        .tint(.white)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showComposer) {
            WishComposerView(store: store)
        }
    }
}

enum AppTab: Int, Hashable {
    case current = 0
    case archive = 1
    case personality = 2
    case settings = 3
}

@MainActor
final class WishStore: ObservableObject {
    @Published var entries: [WishEntry] = [] {
        didSet { saveEntries() }
    }

    @Published var questionnaireAnswers: [Int] = Array(repeating: 1, count: PersonalityQuestion.samples.count) {
        didSet { UserDefaults.standard.set(questionnaireAnswers, forKey: Self.answersKey) }
    }

    @Published var reminderEnabled: Bool = UserDefaults.standard.object(forKey: "wish_reminder_enabled") as? Bool ?? true {
        didSet { UserDefaults.standard.set(reminderEnabled, forKey: Self.reminderKey) }
    }

    @Published var dailyPromptEnabled: Bool = UserDefaults.standard.object(forKey: "wish_daily_prompt_enabled") as? Bool ?? true {
        didSet { UserDefaults.standard.set(dailyPromptEnabled, forKey: Self.dailyPromptKey) }
    }

    private static let entriesKey = "wish_clock_entries_v1"
    private static let answersKey = "wish_clock_personality_answers_v1"
    private static let reminderKey = "wish_reminder_enabled"
    private static let dailyPromptKey = "wish_daily_prompt_enabled"

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.entriesKey),
           let decoded = try? JSONDecoder().decode([WishEntry].self, from: data) {
            entries = decoded
        }

        if let savedAnswers = UserDefaults.standard.array(forKey: Self.answersKey) as? [Int],
           savedAnswers.count == PersonalityQuestion.samples.count {
            questionnaireAnswers = savedAnswers
        }

        if ProcessInfo.processInfo.arguments.contains("-FASTLANE_SNAPSHOT") {
            seedScreenshotData()
        }
    }

    var activeWish: WishEntry? {
        entries
            .filter { !$0.isClosed }
            .sorted { $0.createdAt > $1.createdAt }
            .first
    }

    var completedWishes: [WishEntry] {
        entries
            .filter(\.isClosed)
            .sorted { ($0.completedAt ?? $0.revealAt) > ($1.completedAt ?? $1.revealAt) }
    }

    var personalityResult: PersonalityResult {
        let score = questionnaireAnswers.reduce(0, +)
        switch score {
        case 0...5:
            return .quietDestiny
        case 6...9:
            return .opportunitySeeker
        default:
            return .braveBuilder
        }
    }

    func create(title: String, note: String, category: WishCategory, imageData: Data?, videoPath: String?) {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let entry = WishEntry(
            title: cleanTitle.isEmpty ? "未命名愿望" : cleanTitle,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            category: category,
            imageData: imageData,
            videoPath: videoPath,
            createdAt: .now,
            revealAt: .now.addingTimeInterval(24 * 60 * 60),
            resultName: personalityResult.title,
            proofNote: dailyPromptEnabled ? "这 24 小时是最温柔的见证。愿你从容迈步，去实现它。" : ""
        )
        entries.insert(entry, at: 0)
        scheduleRevealNotification(for: entry)
    }

    func update(_ entry: WishEntry) {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        entries[index] = entry
    }

    func complete(_ entry: WishEntry, proofNote: String) {
        var updated = entry
        updated.completedAt = .now
        updated.proofNote = proofNote.trimmingCharacters(in: .whitespacesAndNewlines)
        update(updated)
    }

    func reawaken(_ entry: WishEntry) {
        var updated = entry
        updated.createdAt = .now
        updated.revealAt = .now.addingTimeInterval(24 * 60 * 60)
        updated.completedAt = nil
        update(updated)
        scheduleRevealNotification(for: updated)
    }

    func delete(_ entry: WishEntry) {
        entries.removeAll { $0.id == entry.id }
    }

    private func saveEntries() {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        UserDefaults.standard.set(data, forKey: Self.entriesKey)
    }

    private func seedScreenshotData() {
        questionnaireAnswers = [2, 1, 2, 2]
        reminderEnabled = true
        dailyPromptEnabled = true

        let now = Date()
        entries = [
            WishEntry(
                title: String(localized: "截图愿望标题"),
                note: String(localized: "截图愿望说明"),
                category: .life,
                imageData: nil,
                videoPath: nil,
                createdAt: now.addingTimeInterval(-12 * 60 * 60),
                revealAt: now.addingTimeInterval(12 * 60 * 60),
                resultName: String(localized: "勇气创造型"),
                proofNote: String(localized: "截图复盘提示")
            ),
            WishEntry(
                title: String(localized: "截图归档标题一"),
                note: String(localized: "截图归档说明一"),
                category: .wealth,
                imageData: nil,
                videoPath: nil,
                createdAt: now.addingTimeInterval(-3 * 24 * 60 * 60),
                revealAt: now.addingTimeInterval(-2 * 24 * 60 * 60),
                completedAt: now.addingTimeInterval(-2 * 24 * 60 * 60),
                resultName: String(localized: "财运机遇型"),
                proofNote: String(localized: "截图归档复盘一")
            ),
            WishEntry(
                title: String(localized: "截图归档标题二"),
                note: String(localized: "截图归档说明二"),
                category: .courage,
                imageData: nil,
                videoPath: nil,
                createdAt: now.addingTimeInterval(-6 * 24 * 60 * 60),
                revealAt: now.addingTimeInterval(-5 * 24 * 60 * 60),
                completedAt: now.addingTimeInterval(-5 * 24 * 60 * 60),
                resultName: String(localized: "静谧宿命型"),
                proofNote: String(localized: "截图归档复盘二")
            )
        ]
    }

    private func scheduleRevealNotification(for entry: WishEntry) {
        guard reminderEnabled else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = String(localized: "愿望倒计时完成")
            content.body = String(localized: "\(entry.title) 已经走过 24 小时，回来见证此刻。")
            content.sound = .default

            let interval = max(entry.revealAt.timeIntervalSinceNow, 5)
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            let request = UNNotificationRequest(identifier: entry.id.uuidString, content: content, trigger: trigger)
            UNUserNotificationCenter.current().add(request)
        }
    }
}

struct WishEntry: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var note: String
    var category: WishCategory
    var imageData: Data?
    var videoPath: String?
    var createdAt: Date
    var revealAt: Date
    var completedAt: Date?
    var resultName: String
    var proofNote: String

    var isClosed: Bool {
        completedAt != nil
    }

    var isReadyToReveal: Bool {
        Date() >= revealAt
    }

    var shareText: String {
        String(localized: "我的愿望「\(title)」完成了一段 24 小时倒计时。\(proofNote)")
    }
}

enum WishCategory: String, CaseIterable, Codable, Identifiable {
    case life
    case wealth
    case love
    case courage
    case study
    case health

    var id: String { rawValue }

    var title: String {
        switch self {
        case .life: String(localized: "生活愿望")
        case .wealth: String(localized: "财运机遇")
        case .love: String(localized: "关系心愿")
        case .courage: String(localized: "勇气挑战")
        case .study: String(localized: "学习成长")
        case .health: String(localized: "身心健康")
        }
    }

    var icon: String {
        switch self {
        case .life: "house"
        case .wealth: "sparkles"
        case .love: "heart"
        case .courage: "flame"
        case .study: "book"
        case .health: "figure.mind.and.body"
        }
    }
}

struct CurrentWishView: View {
    @ObservedObject var store: WishStore
    @Binding var showComposer: Bool
    @State private var proofNote = ""
    @State private var showCamera = false
    @State private var pickerItem: PhotosPickerItem?

    var body: some View {
        NavigationStack {
            ZStack {
                WishBackground()

                ScrollView {
                    VStack(spacing: 24) {
                        header

                        if let wish = store.activeWish {
                            activeWishCard(wish)
                        } else {
                            emptyState
                        }

                        quickTools
                    }
                    .padding(20)
                    .padding(.bottom, 96)
                }
            }
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showComposer = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("新建愿望")
                }
            }
            .sheet(isPresented: $showCamera) {
                CameraCapture(source: .camera) { image, videoURL in
                    attach(image: image, videoURL: videoURL)
                }
                .ignoresSafeArea()
            }
            .onChange(of: pickerItem) { _, item in
                Task { await attach(item: item) }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("愿望时钟-遇见24小时后的自己")
                .font(.largeTitle.bold())
                .lineLimit(2)
                .minimumScaleFactor(0.72)
            Text("自拍录像许愿，倒计时见证")
                .font(.title2.bold())
            Text("只保存到本机。记录今天的愿望，24 小时后把答案交还给未来的自己。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func activeWishCard(_ wish: WishEntry) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let remaining = max(wish.revealAt.timeIntervalSince(timeline.date), 0)

            VStack(spacing: 22) {
                mediaPreview(for: wish)

                WishDial(remaining: remaining)
                    .frame(width: 260, height: 260)
                    .padding(.top, 4)

                VStack(spacing: 8) {
                    Label(wish.category.title, systemImage: wish.category.icon)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    Text(wish.title)
                        .font(.title3.bold())
                        .multilineTextAlignment(.center)

                    if !wish.note.isEmpty {
                        Text(wish.note)
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                }

                if wish.isReadyToReveal {
                    revealPanel(wish)
                } else {
                    actionButtons(wish)
                }
            }
            .padding(18)
            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(.white.opacity(0.14), lineWidth: 1)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 18) {
            WishDial(remaining: 24 * 60 * 60)
                .frame(width: 230, height: 230)
                .opacity(0.72)

            Text("还没有正在倒计时的愿望")
                .font(.headline)

            Text("写下一个清晰的小愿望，留下自拍或视频证据，让 24 小时后的自己来回应。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Button {
                showComposer = true
            } label: {
                Label("创建愿望", systemImage: "plus.circle.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(20)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var quickTools: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
            GridRow {
                toolTile("本机隐私", "数据不上传", "lock.shield")
                toolTile("24 小时提醒", "到点通知", "bell.badge")
            }
            GridRow {
                toolTile("性格命盘", store.personalityResult.title, "moon.stars")
                toolTile("愿望复盘", "\(store.completedWishes.count) 条记录", "chart.line.uptrend.xyaxis")
            }
        }
    }

    private func toolTile(_ title: String, _ subtitle: String, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon)
                .font(.title3)
            Text(title)
                .font(.headline)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 88, alignment: .leading)
        .padding(14)
        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    @ViewBuilder
    private func mediaPreview(for wish: WishEntry) -> some View {
        if let imageData = wish.imageData,
           let image = UIImage(data: imageData) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(height: 220)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(alignment: .bottomLeading) {
                    Label("许愿影像", systemImage: "camera.fill")
                        .font(.caption.weight(.semibold))
                        .padding(10)
                        .background(.black.opacity(0.5), in: Capsule())
                        .padding(10)
                }
        } else if wish.videoPath != nil {
            Label("已保存愿望视频", systemImage: "video.fill")
                .frame(maxWidth: .infinity, minHeight: 120)
                .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    private func actionButtons(_ wish: WishEntry) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Button {
                    showCamera = true
                } label: {
                    Label("自拍视频", systemImage: "camera")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                PhotosPicker(selection: $pickerItem, matching: .any(of: [.images, .videos])) {
                    Label("相册导入", systemImage: "photo.on.rectangle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }

            ShareLink(item: wish.shareText) {
                Label("分享当前愿望", systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)

            Button(role: .destructive) {
                var updated = wish
                updated.completedAt = .now
                updated.proofNote = "我提前结束了这次 24 小时见证。"
                store.update(updated)
            } label: {
                Label("停止本轮", systemImage: "xmark.circle")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
    }

    private func revealPanel(_ wish: WishEntry) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("24 小时已完成", systemImage: "checkmark.seal.fill")
                .font(.headline)

            TextField("写下这次愿望的结果", text: $proofNote, axis: .vertical)
                .lineLimit(3...5)
                .textFieldStyle(.roundedBorder)

            Button {
                store.complete(wish, proofNote: proofNote.isEmpty ? "已完成这次 24 小时见证。" : proofNote)
                proofNote = ""
            } label: {
                Label("归档本条许愿视频", systemImage: "archivebox.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(16)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func attach(image: UIImage?, videoURL: URL?) {
        guard var wish = store.activeWish else { return }
        if let image, let data = image.jpegData(compressionQuality: 0.82) {
            wish.imageData = data
        }
        if let videoURL, let copiedPath = MediaFileStore.copyVideoToLibrary(videoURL) {
            wish.videoPath = copiedPath
        }
        store.update(wish)
    }

    private func attach(item: PhotosPickerItem?) async {
        guard let item, var wish = store.activeWish else { return }
        if let data = try? await item.loadTransferable(type: Data.self) {
            if UIImage(data: data) != nil {
                wish.imageData = data
            } else if let path = MediaFileStore.writeVideoData(data) {
                wish.videoPath = path
            }
            store.update(wish)
        }
        pickerItem = nil
    }
}

struct WishComposerView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store: WishStore

    @State private var title = ""
    @State private var note = ""
    @State private var category: WishCategory = .life
    @State private var selectedItem: PhotosPickerItem?
    @State private var imageData: Data?
    @State private var videoPath: String?
    @State private var showCamera = false

    var body: some View {
        NavigationStack {
            ZStack {
                WishBackground()

                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("新建愿望")
                                .font(.largeTitle.bold())
                            Text("倒计时从创建的这一刻开始。把愿望说清楚，未来的你才知道该如何回应。")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }

                        VStack(spacing: 14) {
                            TextField("愿望标题", text: $title)
                                .textFieldStyle(.roundedBorder)

                            TextField("给 24 小时后的自己留一句话", text: $note, axis: .vertical)
                                .lineLimit(4...7)
                                .textFieldStyle(.roundedBorder)
                        }

                        categoryPicker
                        mediaControls
                        reminderControls
                    }
                    .padding(20)
                    .padding(.bottom, 96)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("开始") {
                        store.create(title: title, note: note, category: category, imageData: imageData, videoPath: videoPath)
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .sheet(isPresented: $showCamera) {
                CameraCapture(source: .camera) { image, videoURL in
                    if let image {
                        imageData = image.jpegData(compressionQuality: 0.82)
                    }
                    if let videoURL {
                        videoPath = MediaFileStore.copyVideoToLibrary(videoURL)
                    }
                }
                .ignoresSafeArea()
            }
            .onChange(of: selectedItem) { _, item in
                Task { await attach(item: item) }
            }
        }
    }

    private var categoryPicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("愿望类型")
                .font(.headline)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 10)], spacing: 10) {
                ForEach(WishCategory.allCases) { item in
                    Button {
                        category = item
                    } label: {
                        Label(item.title, systemImage: item.icon)
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .tint(category == item ? .white : .secondary)
                }
            }
        }
    }

    private var mediaControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("自拍或证据")
                .font(.headline)

            if let imageData, let image = UIImage(data: imageData) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(height: 190)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else if videoPath != nil {
                Label("已添加视频", systemImage: "video.fill")
                    .frame(maxWidth: .infinity, minHeight: 92)
                    .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            HStack(spacing: 12) {
                Button {
                    showCamera = true
                } label: {
                    Label("自拍", systemImage: "camera.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                PhotosPicker(selection: $selectedItem, matching: .any(of: [.images, .videos])) {
                    Label("相册", systemImage: "photo")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private var reminderControls: some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle("24 小时后提醒我", isOn: $store.reminderEnabled)
            Toggle("归档时生成复盘提示", isOn: $store.dailyPromptEnabled)
        }
        .padding(16)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func attach(item: PhotosPickerItem?) async {
        guard let item else { return }
        if let data = try? await item.loadTransferable(type: Data.self) {
            if UIImage(data: data) != nil {
                imageData = data
            } else {
                videoPath = MediaFileStore.writeVideoData(data)
            }
        }
        selectedItem = nil
    }
}

struct ArchiveView: View {
    @ObservedObject var store: WishStore
    @State private var layout = ArchiveLayout.list

    var body: some View {
        NavigationStack {
            ZStack {
                WishBackground()

                VStack(spacing: 14) {
                    Picker("显示方式", selection: $layout) {
                        ForEach(ArchiveLayout.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 20)
                    .padding(.top, 12)

                    stats

                    if store.completedWishes.isEmpty {
                        ContentUnavailableView("暂无归档愿望", systemImage: "archivebox", description: Text("完成一轮 24 小时见证后，它会留在这里。"))
                            .foregroundStyle(.white)
                    } else if layout == .list {
                        List {
                            ForEach(store.completedWishes) { wish in
                                ArchiveRow(wish: wish, store: store)
                                    .listRowBackground(Color.clear)
                            }
                            .onDelete { offsets in
                                offsets.map { store.completedWishes[$0] }.forEach(store.delete)
                            }
                        }
                        .scrollContentBackground(.hidden)
                    } else {
                        ScrollView {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12)], spacing: 12) {
                                ForEach(store.completedWishes) { wish in
                                    ArchiveTile(wish: wish, store: store)
                                }
                            }
                            .padding(20)
                            .padding(.bottom, 96)
                        }
                    }
                }
            }
            .navigationTitle("愿望档案馆")
        }
    }

    private var stats: some View {
        HStack(spacing: 12) {
            StatPill(title: "总愿望", value: "\(store.entries.count)", icon: "sparkles")
            StatPill(title: "已归档", value: "\(store.completedWishes.count)", icon: "checkmark.seal")
            StatPill(title: "当前命盘", value: store.personalityResult.shortTitle, icon: "moon")
        }
        .padding(.horizontal, 20)
    }
}

enum ArchiveLayout: String, CaseIterable, Identifiable {
    case list
    case grid

    var id: String { rawValue }
    var title: String { self == .list ? "列表" : "影像墙" }
}

struct ArchiveRow: View {
    let wish: WishEntry
    @ObservedObject var store: WishStore

    var body: some View {
        HStack(spacing: 14) {
            WishThumbnail(wish: wish)
                .frame(width: 64, height: 64)

            VStack(alignment: .leading, spacing: 5) {
                Text(wish.title)
                    .font(.headline)
                Text(wish.category.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(wish.createdAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            Spacer()

            Menu {
                Button("再来一轮", systemImage: "arrow.clockwise") {
                    store.reawaken(wish)
                }
                ShareLink(item: wish.shareText) {
                    Label("分享", systemImage: "square.and.arrow.up")
                }
                Button("删除", systemImage: "trash", role: .destructive) {
                    store.delete(wish)
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
        }
        .padding(.vertical, 6)
    }
}

struct ArchiveTile: View {
    let wish: WishEntry
    @ObservedObject var store: WishStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WishThumbnail(wish: wish)
                .frame(height: 150)

            Text(wish.title)
                .font(.headline)
                .lineLimit(2)

            Text(wish.proofNote.isEmpty ? wish.resultName : wish.proofNote)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(3)

            HStack {
                Button {
                    store.reawaken(wish)
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.bordered)

                ShareLink(item: wish.shareText) {
                    Image(systemName: "square.and.arrow.up")
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(12)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

struct PersonalityView: View {
    @ObservedObject var store: WishStore

    var body: some View {
        NavigationStack {
            ZStack {
                WishBackground()

                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("心愿性格问卷")
                                .font(.largeTitle.bold())
                            Text("不是占卜结论，而是帮你选择更适合自己的愿望行动节奏。")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }

                        resultCard

                        ForEach(PersonalityQuestion.samples.indices, id: \.self) { index in
                            QuestionCard(
                                question: PersonalityQuestion.samples[index],
                                answer: $store.questionnaireAnswers[index]
                            )
                        }
                    }
                    .padding(20)
                    .padding(.bottom, 96)
                }
            }
            .navigationTitle("性格问卷")
        }
    }

    private var resultCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: store.personalityResult.icon)
                .font(.largeTitle)
            Text(store.personalityResult.title)
                .font(.title2.bold())
            Text(store.personalityResult.detail)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(.white.opacity(0.14), lineWidth: 1)
        }
    }
}

struct QuestionCard: View {
    let question: PersonalityQuestion
    @Binding var answer: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(question.title)
                .font(.headline)

            Picker(question.title, selection: $answer) {
                ForEach(0..<question.options.count, id: \.self) { index in
                    Text(question.options[index]).tag(index)
                }
            }
            .pickerStyle(.segmented)
        }
        .padding(16)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

struct SettingsView: View {
    @ObservedObject var store: WishStore

    private let locales = SupportedLocale.all

    var body: some View {
        NavigationStack {
            ZStack {
                WishBackground()

                List {
                    Section("发布设置") {
                        Label("免费版本，无内购模块", systemImage: "checkmark.seal")
                        Label("价格请在 App Store Connect 的价格与销售范围中设置", systemImage: "tag")
                        Label("已准备 39 个语言市场的本地化占位", systemImage: "globe")
                    }

                    Section("隐私") {
                        Label("愿望、照片和问卷只保存在本机", systemImage: "lock")
                        Toggle("24 小时后提醒", isOn: $store.reminderEnabled)
                        Toggle("归档复盘提示", isOn: $store.dailyPromptEnabled)
                    }

                    Section("语言市场") {
                        ForEach(locales) { locale in
                            HStack {
                                Text(locale.displayName)
                                Spacer()
                                Text(locale.code)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("设置")
        }
    }
}

struct WishDial: View {
    let remaining: TimeInterval

    private var progress: Double {
        1 - min(max(remaining / (24 * 60 * 60), 0), 1)
    }

    private var timeText: String {
        let seconds = Int(remaining)
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        let secs = seconds % 60
        return String(format: "%02d:%02d:%02d", hours, minutes, secs)
    }

    var body: some View {
        ZStack {
            ForEach(0..<48, id: \.self) { index in
                Circle()
                    .fill(indexProgress(index) <= progress ? .white : .white.opacity(0.26))
                    .frame(width: index % 2 == 0 ? 5 : 3, height: index % 2 == 0 ? 5 : 3)
                    .offset(y: -112)
                    .rotationEffect(.degrees(Double(index) * 7.5))
            }

            Circle()
                .trim(from: 0, to: progress)
                .stroke(.white.opacity(0.8), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(28)

            VStack(spacing: 8) {
                Image(systemName: remaining <= 0 ? "checkmark" : "sparkle")
                    .font(.title2)
                Text(remaining <= 0 ? "可见证" : timeText)
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text("未来的自己")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func indexProgress(_ index: Int) -> Double {
        Double(index + 1) / 48.0
    }
}

struct WishThumbnail: View {
    let wish: WishEntry

    var body: some View {
        ZStack {
            if let imageData = wish.imageData,
               let image = UIImage(data: imageData) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                LinearGradient(colors: [.white.opacity(0.18), .white.opacity(0.04)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: wish.videoPath == nil ? wish.category.icon : "video.fill")
                    .font(.title)
                    .foregroundStyle(.white)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

struct StatPill: View {
    let title: String
    let value: String
    let icon: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
            Text(value)
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 76)
        .padding(8)
        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

struct WishBackground: View {
    var body: some View {
        LinearGradient(
            colors: [
                Color.black,
                Color(red: 0.08, green: 0.08, blue: 0.07),
                Color.black
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
    }
}

struct CameraCapture: UIViewControllerRepresentable {
    let source: UIImagePickerController.SourceType
    let onCapture: (UIImage?, URL?) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onCapture: onCapture)
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        let resolvedSource: UIImagePickerController.SourceType = UIImagePickerController.isSourceTypeAvailable(source) ? source : .photoLibrary
        picker.sourceType = resolvedSource
        picker.delegate = context.coordinator
        picker.allowsEditing = false

        if let mediaTypes = UIImagePickerController.availableMediaTypes(for: resolvedSource), !mediaTypes.isEmpty {
            picker.mediaTypes = mediaTypes.filter { $0 == UTType.image.identifier || $0 == UTType.movie.identifier }
        }

        if resolvedSource == .camera {
            picker.cameraCaptureMode = .photo
            picker.videoQuality = .typeHigh
        }

        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let onCapture: (UIImage?, URL?) -> Void

        init(onCapture: @escaping (UIImage?, URL?) -> Void) {
            self.onCapture = onCapture
        }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            let image = info[.originalImage] as? UIImage
            let videoURL = info[.mediaURL] as? URL
            onCapture(image, videoURL)
            picker.dismiss(animated: true)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            picker.dismiss(animated: true)
        }
    }
}

enum MediaFileStore {
    static func writeVideoData(_ data: Data) -> String? {
        let directory = libraryDirectory()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("\(UUID().uuidString).mov")
        do {
            try data.write(to: url, options: .atomic)
            return url.path
        } catch {
            return nil
        }
    }

    static func copyVideoToLibrary(_ url: URL) -> String? {
        let directory = libraryDirectory()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent("\(UUID().uuidString).mov")
        do {
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.copyItem(at: url, to: destination)
            return destination.path
        } catch {
            return nil
        }
    }

    private static func libraryDirectory() -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("WishMedia", isDirectory: true)
    }
}

struct PersonalityQuestion: Identifiable {
    let id = UUID()
    let title: String
    let options: [String]

    static let samples = [
        PersonalityQuestion(title: "当愿望出现时，你通常会怎么开始？", options: ["先感受", "列计划", "立刻做"]),
        PersonalityQuestion(title: "你最需要 24 小时后的自己提醒什么？", options: ["别着急", "抓机会", "要勇敢"]),
        PersonalityQuestion(title: "遇到阻力时，你更容易相信什么？", options: ["时机会来", "行动会变", "我能突破"]),
        PersonalityQuestion(title: "这次愿望更像哪种能量？", options: ["安静生长", "遇见好运", "主动创造"])
    ]
}

enum PersonalityResult {
    case quietDestiny
    case opportunitySeeker
    case braveBuilder

    var title: String {
        switch self {
        case .quietDestiny: "静谧宿命型"
        case .opportunitySeeker: "财运机遇型"
        case .braveBuilder: "勇气创造型"
        }
    }

    var shortTitle: String {
        switch self {
        case .quietDestiny: "静谧"
        case .opportunitySeeker: "机遇"
        case .braveBuilder: "勇气"
        }
    }

    var icon: String {
        switch self {
        case .quietDestiny: "moon.stars.fill"
        case .opportunitySeeker: "sparkles"
        case .braveBuilder: "flame.fill"
        }
    }

    var detail: String {
        switch self {
        case .quietDestiny:
            "你习惯让愿望慢慢成形。适合把目标拆成温柔的小动作，并给自己留出安静确认的时间。"
        case .opportunitySeeker:
            "你对变化和机会很敏感。适合在 24 小时内主动联系、尝试、观察外界给你的反馈。"
        case .braveBuilder:
            "你靠行动把愿望推向现实。适合设置一个明确挑战，让明天的自己看到今天的勇气。"
        }
    }
}

struct SupportedLocale: Identifiable {
    let code: String
    let name: String

    var id: String { code }
    var displayName: String {
        Locale.current.localizedString(forIdentifier: code) ?? name
    }

    static let all = [
        SupportedLocale(code: "zh-Hans", name: "简体中文"),
        SupportedLocale(code: "zh-Hant", name: "繁體中文"),
        SupportedLocale(code: "en-US", name: "English (US)"),
        SupportedLocale(code: "en-GB", name: "English (UK)"),
        SupportedLocale(code: "en-CA", name: "English (Canada)"),
        SupportedLocale(code: "ja", name: "日本語"),
        SupportedLocale(code: "ko", name: "한국어"),
        SupportedLocale(code: "fr-FR", name: "Français"),
        SupportedLocale(code: "fr-CA", name: "Français canadien"),
        SupportedLocale(code: "de-DE", name: "Deutsch"),
        SupportedLocale(code: "it", name: "Italiano"),
        SupportedLocale(code: "es-ES", name: "Español"),
        SupportedLocale(code: "es-MX", name: "Español mexicano"),
        SupportedLocale(code: "pt-BR", name: "Português brasileiro"),
        SupportedLocale(code: "pt-PT", name: "Português"),
        SupportedLocale(code: "nl-NL", name: "Nederlands"),
        SupportedLocale(code: "sv", name: "Svenska"),
        SupportedLocale(code: "da", name: "Dansk"),
        SupportedLocale(code: "fi", name: "Suomi"),
        SupportedLocale(code: "no", name: "Norsk"),
        SupportedLocale(code: "pl", name: "Polski"),
        SupportedLocale(code: "cs", name: "Čeština"),
        SupportedLocale(code: "sk", name: "Slovenčina"),
        SupportedLocale(code: "hu", name: "Magyar"),
        SupportedLocale(code: "ro", name: "Română"),
        SupportedLocale(code: "hr", name: "Hrvatski"),
        SupportedLocale(code: "el", name: "Ελληνικά"),
        SupportedLocale(code: "ru", name: "Русский"),
        SupportedLocale(code: "uk", name: "Українська"),
        SupportedLocale(code: "tr", name: "Türkçe"),
        SupportedLocale(code: "ar-SA", name: "العربية"),
        SupportedLocale(code: "he", name: "עברית"),
        SupportedLocale(code: "hi", name: "हिन्दी"),
        SupportedLocale(code: "th", name: "ไทย"),
        SupportedLocale(code: "vi", name: "Tiếng Việt"),
        SupportedLocale(code: "id", name: "Bahasa Indonesia"),
        SupportedLocale(code: "ms", name: "Bahasa Melayu"),
        SupportedLocale(code: "ca", name: "Català"),
        SupportedLocale(code: "en-AU", name: "English (Australia)")
    ]
}

#Preview {
    ContentView()
}
