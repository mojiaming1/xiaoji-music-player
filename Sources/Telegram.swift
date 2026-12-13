import Foundation
import SwiftUI
import UIKit
import TDLibKit

enum TelegramPhase: Equatable {
    case booting
    case needsCredentials
    case needsPhone
    case needsCode(phone: String)
    case needsPassword(hint: String)
    case ready(name: String)
    case error(String)
}

struct TelegramTrack: Identifiable, Equatable {
    let id: String
    let fileID: Int
    let title: String
    let performer: String
    let fileName: String
    let mimeType: String
    let duration: Int
    let size: Int64
    let chatTitle: String
    let date: Int
}

@MainActor
final class TelegramService: ObservableObject {
    static let shared = TelegramService()

    @Published private(set) var phase: TelegramPhase = .booting
    @Published private(set) var tracks: [TelegramTrack] = []
    @Published private(set) var searching = false
    @Published private(set) var downloadingID: String?
    @Published private(set) var downloadProgress: Double = 0
    @Published private(set) var statusText = ""
    @Published var lastError: String?

    private var manager: TDLibClientManager?
    private var client: TDLibClient?
    private var chatTitleCache: [Int64: String] = [:]
    private var currentDownloadFileID: Int?

    private let apiIDKey = "telegram.apiID"
    private let apiHashKey = "telegram.apiHash"
    private let databaseKeyKey = "telegram.databaseKey"

    var savedAPIID: String {
        UserDefaults.standard.string(forKey: apiIDKey) ?? ""
    }

    var savedAPIHash: String {
        UserDefaults.standard.string(forKey: apiHashKey) ?? ""
    }

    private init() {
        phase = savedAPIID.isEmpty || savedAPIHash.isEmpty ? .needsCredentials : .booting
        startClient()
    }

    // MARK: - TDLib lifecycle

    private func startClient() {
        guard manager == nil else { return }
        let manager = TDLibClientManager()
        self.manager = manager
        let client = manager.createClient { [weak self] data, client in
            guard let self else { return }
            do {
                let update = try client.decoder.decode(Update.self, from: data)
                Task { @MainActor in
                    self.handle(update: update, client: client)
                }
            } catch {
                // Ignore malformed service updates.
            }
        }
        self.client = client
    }

    private func handle(update: Update, client: TDLibClient) {
        switch update {
        case .updateAuthorizationState(let value):
            handleAuthorization(value.authorizationState)
        case .updateFile(let value):
            let file = value.file
            guard file.id == currentDownloadFileID else { return }
            let total = file.size > 0 ? file.size : file.expectedSize
            if total > 0 {
                downloadProgress = min(1, Double(file.local.downloadedSize) / Double(total))
            } else {
                downloadProgress = file.local.isDownloadingCompleted ? 1 : 0
            }
        default:
            break
        }
    }

    private func handleAuthorization(_ state: AuthorizationState) {
        switch state {
        case .authorizationStateWaitTdlibParameters:
            if let id = Int(savedAPIID), !savedAPIHash.isEmpty {
                Task { await configureTDLib(apiID: id, apiHash: savedAPIHash) }
            } else {
                phase = .needsCredentials
            }

        case .authorizationStateWaitPhoneNumber:
            phase = .needsPhone

        case .authorizationStateWaitCode(let info):
            phase = .needsCode(phone: info.codeInfo.phoneNumber)

        case .authorizationStateWaitPassword(let info):
            phase = .needsPassword(hint: info.passwordHint)

        case .authorizationStateWaitOtherDeviceConfirmation:
            phase = .error("这个账号需要在另一台已登录设备上确认。请先在官方 Telegram 里完成确认。")

        case .authorizationStateWaitRegistration:
            phase = .error("这个手机号还没有注册 Telegram。请先在官方 Telegram 注册，再回来登录。")

        case .authorizationStateWaitPremiumPurchase:
            phase = .error("这个账号需要先完成 Telegram Premium 购买验证。")

        case .authorizationStateWaitEmailAddress, .authorizationStateWaitEmailCode:
            phase = .error("这个账号要求邮箱验证，当前版本先只支持手机号 + 验证码登录。")

        case .authorizationStateReady:
            phase = .ready(name: "Telegram")
            Task { await finishLogin() }

        case .authorizationStateLoggingOut:
            statusText = "正在退出 Telegram…"

        case .authorizationStateClosing, .authorizationStateClosed:
            phase = .needsPhone

        default:
            break
        }
    }

    private func configureTDLib(apiID: Int, apiHash: String) async {
        guard let client else { return }
        do {
            let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Telegram", isDirectory: true)
            let database = root.appendingPathComponent("db", isDirectory: true)
            let files = root.appendingPathComponent("files", isDirectory: true)
            try FileManager.default.createDirectory(at: database, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: files, withIntermediateDirectories: true)

            try await client.setTdlibParameters(
                apiHash: apiHash,
                apiId: apiID,
                applicationVersion: "1.5.0",
                databaseDirectory: database.path,
                databaseEncryptionKey: databaseEncryptionKey(),
                deviceModel: UIDevice.current.model,
                filesDirectory: files.path,
                systemLanguageCode: "zh",
                systemVersion: UIDevice.current.systemVersion,
                useChatInfoDatabase: true,
                useFileDatabase: true,
                useMessageDatabase: true,
                useSecretChats: false,
                useTestDc: false
            )
            statusText = "正在连接 Telegram…"
        } catch {
            phase = .error("TDLib 初始化失败：\(friendly(error))")
        }
    }

    private func databaseEncryptionKey() -> Data {
        if let value = UserDefaults.standard.string(forKey: databaseKeyKey),
           let data = Data(base64Encoded: value), data.count >= 16 {
            return data
        }
        let data = Data((0..<32).map { _ in UInt8.random(in: 0...255) })
        UserDefaults.standard.set(data.base64EncodedString(), forKey: databaseKeyKey)
        return data
    }

    private func finishLogin() async {
        guard let client else { return }
        do {
            let me = try await client.getMe()
            let name = me.firstName.trimmingCharacters(in: .whitespacesAndNewlines)
            phase = .ready(name: name.isEmpty ? "Telegram" : name)
            // Make the main chat list available for global message search.
            try? await client.loadChats(chatList: .chatListMain, limit: 100)
        } catch {
            phase = .ready(name: "Telegram")
        }
    }

    // MARK: - Login

    func saveCredentials(apiIDText: String, apiHash: String) async {
        let trimmedID = apiIDText.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedHash = apiHash.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let apiID = Int(trimmedID), apiID > 0, !trimmedHash.isEmpty else {
            lastError = "api_id 必须是数字，api_hash 不能为空。"
            return
        }
        UserDefaults.standard.set(trimmedID, forKey: apiIDKey)
        UserDefaults.standard.set(trimmedHash, forKey: apiHashKey)
        phase = .booting
        await configureTDLib(apiID: apiID, apiHash: trimmedHash)
    }

    func submitPhone(_ rawPhone: String) async {
        guard let client else { return }
        let phone = rawPhone.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "-", with: "")
        guard phone.hasPrefix("+"), phone.count >= 8 else {
            lastError = "手机号要写国际格式，例如 +8613800138000。"
            return
        }
        do {
            statusText = "正在发送验证码…"
            try await client.setAuthenticationPhoneNumber(phoneNumber: phone, settings: nil)
            statusText = ""
        } catch {
            lastError = "发送验证码失败：\(friendly(error))"
        }
    }

    func submitCode(_ code: String) async {
        guard let client else { return }
        let value = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        do {
            statusText = "正在验证…"
            try await client.checkAuthenticationCode(code: value)
            statusText = ""
        } catch {
            lastError = "验证码不对：\(friendly(error))"
        }
    }

    func submitPassword(_ password: String) async {
        guard let client else { return }
        guard !password.isEmpty else { return }
        do {
            statusText = "正在验证二步密码…"
            try await client.checkAuthenticationPassword(password: password)
            statusText = ""
        } catch {
            lastError = "二步密码不对：\(friendly(error))"
        }
    }

    func logout() async {
        guard let client else { return }
        do {
            try await client.logOut()
            tracks = []
            statusText = ""
        } catch {
            lastError = "退出失败：\(friendly(error))"
        }
    }

    // MARK: - Search

    func search(_ query: String) async {
        guard case .ready = phase, let client else { return }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            tracks = []
            return
        }

        searching = true
        statusText = "正在搜索音频…"
        lastError = nil
        defer { searching = false }

        do {
            let found = try await client.searchMessages(
                chatList: nil,
                chatTypeFilter: nil,
                filter: .searchMessagesFilterAudio,
                limit: 50,
                maxDate: 0,
                minDate: 0,
                offset: "",
                query: trimmed
            )

            var result: [TelegramTrack] = []
            var seen = Set<String>()
            for message in found.messages {
                guard message.canBeSaved,
                      case .messageAudio(let content) = message.content else { continue }
                let audio = content.audio
                let key = "\(message.chatId)-\(message.id)"
                guard !seen.contains(key) else { continue }
                seen.insert(key)
                let chatTitle = await chatTitle(for: message.chatId)
                result.append(
                    TelegramTrack(
                        id: key,
                        fileID: audio.audio.id,
                        title: audio.title.isEmpty ? audio.fileName : audio.title,
                        performer: audio.performer,
                        fileName: audio.fileName,
                        mimeType: audio.mimeType,
                        duration: audio.duration,
                        size: audio.audio.size,
                        chatTitle: chatTitle,
                        date: message.date
                    )
                )
            }
            tracks = result
            statusText = result.isEmpty ? "没搜到音频。换个关键词，或者确认已经加入对应频道。" : "找到 \(result.count) 个音频"
        } catch {
            tracks = []
            statusText = ""
            lastError = "搜索失败：\(friendly(error))"
        }
    }

    private func chatTitle(for chatID: Int64) async -> String {
        if let cached = chatTitleCache[chatID] { return cached }
        guard let client else { return "Telegram" }
        if let chat = try? await client.getChat(chatId: chatID) {
            chatTitleCache[chatID] = chat.title
            return chat.title
        }
        return "Telegram"
    }

    // MARK: - Download

    func download(_ track: TelegramTrack) async throws -> URL {
        guard let client else { throw TelegramError.notReady }
        downloadingID = track.id
        downloadProgress = 0
        currentDownloadFileID = track.fileID
        defer {
            downloadingID = nil
            currentDownloadFileID = nil
        }

        do {
            let file = try await client.downloadFile(
                fileId: track.fileID,
                limit: 0,
                offset: 0,
                priority: 32,
                synchronous: true
            )
            guard file.local.isDownloadingCompleted, !file.local.path.isEmpty else {
                throw TelegramError.downloadFailed
            }
            let source = URL(fileURLWithPath: file.local.path)
            let destination = try destinationURL(for: track, source: source)
            if !FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.copyItem(at: source, to: destination)
            }
            statusText = "已下载：\(destination.lastPathComponent)"
            return destination
        } catch {
            throw TelegramError.message("下载失败：\(friendly(error))")
        }
    }

    private func destinationURL(for track: TelegramTrack, source: URL) throws -> URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let music = documents.appendingPathComponent("Music", isDirectory: true)
        try FileManager.default.createDirectory(at: music, withIntermediateDirectories: true)

        var name = track.fileName.isEmpty
            ? "\(track.performer) - \(track.title)"
            : URL(fileURLWithPath: track.fileName).lastPathComponent
        name = sanitize(name)
        if name.isEmpty { name = "Telegram Audio" }

        var ext = URL(fileURLWithPath: name).pathExtension.lowercased()
        if ext.isEmpty {
            ext = extensionForMIME(track.mimeType, fallback: source.pathExtension)
            if !ext.isEmpty { name += ".\(ext)" }
        }
        if ext.isEmpty { name += ".m4a" }

        let base = URL(fileURLWithPath: name).deletingPathExtension().lastPathComponent
        let suffix = URL(fileURLWithPath: name).pathExtension
        var candidate = music.appendingPathComponent("\(base).\(suffix)")
        var index = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = music.appendingPathComponent("\(base) (\(index)).\(suffix)")
            index += 1
        }
        return candidate
    }

    private func sanitize(_ value: String) -> String {
        let invalid = CharacterSet(charactersIn: "/\\:?*\"<>|\n\r\t")
        var name = value.components(separatedBy: invalid).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if name.count > 160 { name = String(name.prefix(160)) }
        return name
    }

    private func extensionForMIME(_ mime: String, fallback: String) -> String {
        switch mime.lowercased() {
        case "audio/mpeg", "audio/mp3": return "mp3"
        case "audio/mp4", "audio/x-m4a", "audio/m4a": return "m4a"
        case "audio/aac": return "aac"
        case "audio/flac", "audio/x-flac": return "flac"
        case "audio/ogg": return "ogg"
        case "audio/opus": return "opus"
        case "audio/wav", "audio/x-wav": return "wav"
        default: return fallback.lowercased()
        }
    }

    private func friendly(_ error: Error) -> String {
        let text = String(describing: error)
        if text.contains("PHONE_NUMBER_INVALID") { return "手机号格式不对" }
        if text.contains("PHONE_CODE_INVALID") { return "验证码错误" }
        if text.contains("PASSWORD_HASH_INVALID") { return "二步密码错误" }
        if text.contains("PHONE_NUMBER_UNOCCUPIED") { return "这个手机号还没注册 Telegram" }
        return text
    }
}

enum TelegramError: LocalizedError {
    case notReady
    case downloadFailed
    case message(String)

    var errorDescription: String? {
        switch self {
        case .notReady: return "Telegram 还没登录"
        case .downloadFailed: return "文件下载没有完成"
        case .message(let text): return text
        }
    }
}

// MARK: - UI

struct TelegramView: View {
    @ObservedObject private var telegram = TelegramService.shared
    @EnvironmentObject private var player: Player

    @State private var apiID = ""
    @State private var apiHash = ""
    @State private var phone = ""
    @State private var code = ""
    @State private var password = ""
    @State private var query = ""
    @State private var localError: String?

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.06, green: 0.07, blue: 0.10),
                                    Color(red: 0.10, green: 0.08, blue: 0.14)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    content
                }
                .padding(18)
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle("Telegram 音源")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if case .ready = telegram.phase {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("退出") {
                        Task { await telegram.logout() }
                    }
                    .font(.footnote)
                }
            }
        }
        .alert("出错了", isPresented: Binding(
            get: { (localError ?? telegram.lastError) != nil },
            set: { if !$0 { localError = nil; telegram.lastError = nil } }
        )) {
            Button("好") { localError = nil; telegram.lastError = nil }
        } message: {
            Text(localError ?? telegram.lastError ?? "")
        }
        .onAppear {
            apiID = telegram.savedAPIID
            apiHash = telegram.savedAPIHash
        }
    }

    @ViewBuilder
    private var content: some View {
        switch telegram.phase {
        case .booting:
            statusCard(icon: "hourglass", title: "正在启动 Telegram", detail: "第一次启动会建立本地数据库，可能需要几秒。")

        case .needsCredentials:
            credentialsView

        case .needsPhone:
            phoneView

        case .needsCode(let sentPhone):
            codeView(phone: sentPhone)

        case .needsPassword(let hint):
            passwordView(hint: hint)

        case .ready(let name):
            searchView(name: name)

        case .error(let message):
            statusCard(icon: "exclamationmark.triangle", title: "Telegram 无法登录", detail: message)
            Button("重新开始") {
                telegram.lastError = nil
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var credentialsView: some View {
        VStack(alignment: .leading, spacing: 14) {
            statusCard(icon: "key.horizontal", title: "先填 Telegram API",
                       detail: "打开 my.telegram.org → API development tools，创建一个应用，把 api_id 和 api_hash 填在这里。它们只保存在这台手机上。")

            TextField("api_id，例如 12345678", text: $apiID)
                .keyboardType(.numberPad)
                .textContentType(.none)
                .textFieldStyle(.roundedBorder)

            SecureField("api_hash", text: $apiHash)
                .textContentType(.password)
                .textFieldStyle(.roundedBorder)

            Button {
                Task {
                    await telegram.saveCredentials(apiIDText: apiID, apiHash: apiHash)
                }
            } label: {
                Label("保存并连接", systemImage: "paperplane.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(apiID.isEmpty || apiHash.isEmpty)
        }
    }

    private var phoneView: some View {
        VStack(alignment: .leading, spacing: 14) {
            statusCard(icon: "phone", title: "登录 Telegram",
                       detail: "输入你的手机号，必须带国家区号，例如 +8613800138000。验证码会发到 Telegram 官方客户端。")

            TextField("+8613800138000", text: $phone)
                .keyboardType(.phonePad)
                .textContentType(.telephoneNumber)
                .textFieldStyle(.roundedBorder)

            Button {
                Task {
                    localError = nil
                    await telegram.submitPhone(phone)
                }
            } label: {
                Label("发送验证码", systemImage: "paperplane")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(phone.isEmpty)

            if !telegram.statusText.isEmpty {
                Text(telegram.statusText).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func codeView(phone: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            statusCard(icon: "message", title: "输入验证码",
                       detail: "验证码已发送到 \(phone)。去看 Telegram 官方客户端里的 Telegram 服务消息。")

            TextField("验证码", text: $code)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .textFieldStyle(.roundedBorder)

            Button {
                Task {
                    localError = nil
                    await telegram.submitCode(code)
                }
            } label: {
                Label("验证并登录", systemImage: "checkmark.circle")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(code.isEmpty)
        }
    }

    private func passwordView(hint: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            statusCard(icon: "lock", title: "二步验证密码",
                       detail: hint.isEmpty ? "这个账号开了二步验证，请输入 Telegram 的二步密码。" : "提示：\(hint)")

            SecureField("二步验证密码", text: $password)
                .textContentType(.password)
                .textFieldStyle(.roundedBorder)

            Button {
                Task {
                    localError = nil
                    await telegram.submitPassword(password)
                }
            } label: {
                Label("验证密码", systemImage: "lock.open")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(password.isEmpty)
        }
    }

    private func searchView(name: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("已登录：\(name)")
                        .font(.subheadline.weight(.semibold))
                    Text("只搜索你账号能看到的频道和群里的音频")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "checkmark.seal.fill")
                    .foregroundStyle(Color(red: 0.30, green: 0.78, blue: 0.62))
            }

            HStack(spacing: 10) {
                TextField("搜歌曲名，例如 孙燕姿", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .submitLabel(.search)
                    .onSubmit { Task { await runSearch() } }
                Button {
                    Task { await runSearch() }
                } label: {
                    Image(systemName: "magnifyingglass")
                        .frame(width: 42, height: 34)
                }
                .buttonStyle(.borderedProminent)
                .disabled(query.trimmingCharacters(in: .whitespaces).isEmpty || telegram.searching)
            }

            if telegram.searching {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(telegram.statusText).font(.footnote).foregroundStyle(.secondary)
                }
            } else if !telegram.statusText.isEmpty {
                Text(telegram.statusText).font(.footnote).foregroundStyle(.secondary)
            }

            LazyVStack(spacing: 10) {
                ForEach(telegram.tracks) { track in
                    trackRow(track)
                }
            }

            if telegram.tracks.isEmpty && !telegram.searching {
                statusCard(icon: "music.note", title: "还没有搜索结果",
                           detail: "输入歌名搜索。结果来自你已经加入的频道和群，不会搜整个 Telegram。")
            }
        }
    }

    private func trackRow(_ track: TelegramTrack) -> some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white.opacity(0.08))
                .frame(width: 48, height: 48)
                .overlay(Image(systemName: "waveform").foregroundStyle(.secondary))

            VStack(alignment: .leading, spacing: 4) {
                Text(track.title.isEmpty ? "未命名音频" : track.title)
                    .font(.system(size: 15, weight: .medium))
                    .lineLimit(1)
                Text([track.performer, track.chatTitle].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text("\(SongLibrary.formatted(Double(track.duration))) · \(formatBytes(track.size))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            if telegram.downloadingID == track.id {
                VStack(spacing: 4) {
                    ProgressView(value: telegram.downloadProgress)
                        .frame(width: 42)
                    Text("\(Int(telegram.downloadProgress * 100))%")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            } else {
                Button {
                    Task { await download(track) }
                } label: {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.title3)
                        .foregroundStyle(Color(red: 0.36, green: 0.76, blue: 0.90))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(Color.white.opacity(0.055)))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(Color.white.opacity(0.06), lineWidth: 1))
    }

    private func runSearch() async {
        localError = nil
        await telegram.search(query)
    }

    private func download(_ track: TelegramTrack) async {
        localError = nil
        do {
            _ = try await telegram.download(track)
            player.loadLibrary()
        } catch {
            localError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func statusCard(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(Color(red: 0.72, green: 0.64, blue: 0.95))
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline)
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(Color.white.opacity(0.06)))
    }

    private func formatBytes(_ bytes: Int64) -> String {
        guard bytes > 0 else { return "未知大小" }
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}
