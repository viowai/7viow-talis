import Foundation

struct AILocalSubscriptionService: Codable, Equatable {
    let owner: String
    let displayName: String
    let providerID: String
    let modelID: String
    let usesResponsesAPI: Bool
    var chatReasoningEffort: String? = nil
    var quotaProviders: [String]? = nil

    var quotaKeys: [String] {
        let values = (quotaProviders ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return values.isEmpty ? [owner] : Array(Set(values)).sorted()
    }
}

struct AILocalSubscriptionQuota: Codable, Equatable {
    enum State: String, Codable {
        case available
        case exhausted
        case unknown
    }

    struct Window: Codable, Equatable {
        var name: String
        var remaining: Double
    }

    var state: State
    var windows: [Window]
    var balance: String?
    var accountCount: Int
    var availableAccounts: Int
    var resetsAt: Date?

    init(state: State, windows: [Window] = [], balance: String? = nil,
         accountCount: Int = 1, availableAccounts: Int = 1, resetsAt: Date? = nil) {
        self.state = state
        self.windows = windows
        self.balance = balance
        self.accountCount = accountCount
        self.availableAccounts = availableAccounts
        self.resetsAt = resetsAt
    }

    private enum CodingKeys: String, CodingKey {
        case state, windows, balance, accountCount, availableAccounts, resetsAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        state = try container.decode(State.self, forKey: .state)
        windows = try container.decodeIfPresent([Window].self, forKey: .windows) ?? []
        balance = try container.decodeIfPresent(String.self, forKey: .balance)
        accountCount = try container.decodeIfPresent(Int.self, forKey: .accountCount) ?? 1
        availableAccounts = try container.decodeIfPresent(Int.self, forKey: .availableAccounts)
            ?? (state == .available ? 1 : 0)
        resetsAt = try container.decodeIfPresent(Date.self, forKey: .resetsAt)
    }
}

extension AILocalSubscriptionQuota {
    var localizedState: String {
        switch state {
        case .available: return L("可用")
        case .exhausted: return L("额度用尽")
        case .unknown: return L("额度未知")
        }
    }

    var localizedSummary: String {
        switch state {
        case .available:
            var parts: [String] = []
            if accountCount > 1 {
                parts.append(AppLocalization.format(
                    "%@/%@ 个账户可用",
                    String(availableAccounts),
                    String(accountCount)
                ))
            }
            if let balance, !balance.isEmpty {
                parts.append(AppLocalization.format("余额 %@", balance))
            }
            if !windows.isEmpty {
                parts.append(windows.map {
                    "\(Self.localizedWindowName($0.name)) \(Int($0.remaining.rounded()))%"
                }.joined(separator: " · "))
            }
            return parts.isEmpty ? L("可用") : parts.joined(separator: " · ")
        case .exhausted:
            var parts = [L("额度用尽")]
            if let balance, !balance.isEmpty {
                parts.append(AppLocalization.format("余额 %@", balance))
            }
            if let resetsAt {
                parts.append(AppLocalization.format("%@ 重置", Self.resetText(resetsAt)))
            }
            return parts.joined(separator: " · ")
        case .unknown:
            return L("额度状态未知")
        }
    }

    private static func localizedWindowName(_ name: String) -> String {
        switch name.lowercased() {
        case "5 hours", "5 小时":
            return L("5 小时")
        case "7 days", "7 天":
            return L("7 天")
        case "weekly":
            return L("本周")
        case "monthly", "本月":
            return L("本月")
        case "credits", "点数":
            return L("点数")
        case "today (local)", "today", "今日":
            return L("今日")
        default:
            return name
        }
    }

    private static func resetText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: date)
    }
}

enum AILocalSubscriptionCatalog {
    static let unavailableProviderID = "shared-gateway-unavailable"
    static let defaultGatewayURL = URL(string: "http://127.0.0.1:3425/v1")!
    private static let gatewayKey = "ai.shared-gateway"
    private static let cacheKeyPrefix = "ai.local-subscriptions.catalog.v2."
    private static let quotaCacheKeyPrefix = "ai.local-subscriptions.quotas.v2."
    private static let loopbackHosts: Set<String> = ["127.0.0.1", "localhost", "::1"]

    static var endpoint: URL { gatewayURL }

    static var gatewayURL: URL {
        guard let saved = AppIdentity.preferences.string(forKey: gatewayKey),
              let url = URL(string: saved),
              let normalized = normalizedGatewayURL(url) else {
            return defaultGatewayURL
        }
        return normalized
    }

    @discardableResult
    static func setGatewayURL(_ url: URL) -> Bool {
        guard let normalized = normalizedGatewayURL(url) else { return false }
        AppIdentity.preferences.set(normalized.absoluteString, forKey: gatewayKey)
        return true
    }

    static func normalizedGatewayURL(_ url: URL) -> URL? {
        guard let scheme = url.scheme?.lowercased(), let host = url.host?.lowercased(),
              !host.isEmpty, url.user == nil, url.password == nil,
              url.query == nil, url.fragment == nil else { return nil }
        if scheme == "http" {
            guard loopbackHosts.contains(host) else { return nil }
        } else if scheme != "https" {
            return nil
        }
        var text = url.absoluteString
        while text.hasSuffix("/") { text.removeLast() }
        return URL(string: text)
    }

    private static func cacheKey(for endpoint: URL) -> String {
        cacheKeyPrefix + (normalizedGatewayURL(endpoint) ?? defaultGatewayURL).absoluteString
    }

    private static func quotaCacheKey(for endpoint: URL) -> String {
        quotaCacheKeyPrefix + (normalizedGatewayURL(endpoint) ?? defaultGatewayURL).absoluteString
    }

    static var cachedServices: [AILocalSubscriptionService] {
        cachedServices(for: gatewayURL)
    }

    static func cachedServices(for endpoint: URL) -> [AILocalSubscriptionService] {
        let normalized = normalizedGatewayURL(endpoint) ?? defaultGatewayURL
        guard let data = AppIdentity.preferences.data(forKey: cacheKey(for: normalized)),
              let services = try? JSONDecoder().decode([AILocalSubscriptionService].self, from: data),
              !services.isEmpty else {
            return normalized == defaultGatewayURL ? fallbackServices : []
        }
        return services
    }

    static var cachedQuotas: [String: AILocalSubscriptionQuota] {
        cachedQuotas(for: gatewayURL)
    }

    static func cachedQuotas(for endpoint: URL) -> [String: AILocalSubscriptionQuota] {
        let normalized = normalizedGatewayURL(endpoint) ?? defaultGatewayURL
        guard let data = AppIdentity.preferences.data(forKey: quotaCacheKey(for: normalized)),
              let quotas = try? JSONDecoder().decode([String: AILocalSubscriptionQuota].self, from: data) else {
            return [:]
        }
        return quotas
    }

    static func providers(from services: [AILocalSubscriptionService] = cachedServices,
                          quotas: [String: AILocalSubscriptionQuota] = cachedQuotas,
                          endpoint: URL = gatewayURL) -> [AIProvider] {
        let entries = services.map { service in
            (service: service, quota: aggregateQuotas(service.quotaKeys, from: quotas))
        }
        let ordered = entries.enumerated().sorted { left, right in
            let leftRank = quotaStateRank(left.element.quota)
            let rightRank = quotaStateRank(right.element.quota)
            if leftRank != rightRank { return leftRank < rightRank }
            return left.offset < right.offset
        }.map(\.element)

        return ordered.map { entry in
            let service = entry.service
            return AIProvider(
                id: service.providerID,
                nameKey: service.displayName,
                initialModel: service.modelID,
                pattern: ".*",
                endpoints: [AIEndpoint("共享网关", endpoint.absoluteString)],
                keyURL: endpoint,
                apiProtocol: service.usesResponsesAPI ? .openAIResponses : .chatCompletions,
                requiresAPIKey: false,
                chatReasoningEffort: service.chatReasoningEffort,
                quota: entry.quota
            )
        }
    }

    static func provider(for providerID: String) -> AIProvider? {
        providers().first { $0.id == providerID }
    }

    @discardableResult
    static func discover(session: URLSession = .shared) async -> [AILocalSubscriptionService]? {
        await discover(endpoint: gatewayURL, session: session)
    }

    @discardableResult
    static func discover(endpoint: URL, session: URLSession = .shared) async -> [AILocalSubscriptionService]? {
        guard let normalized = normalizedGatewayURL(endpoint) else { return nil }
        guard let services = await fetchModels(endpoint: normalized, session: session), !services.isEmpty else { return nil }
        save(services, endpoint: normalized)
        if let quotas = await fetchQuotas(endpoint: normalized, session: session) {
            saveQuotas(quotas, endpoint: normalized)
        }
        return services
    }

    static func parseModelsData(_ data: Data) throws -> [AILocalSubscriptionService] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = root["data"] as? [[String: Any]] else {
            throw CocoaError(.fileReadCorruptFile)
        }

        struct Candidate {
            let id: String
            let endpoints: [String]
            let reasoningLevels: [String]
            let automatic: Bool
            let providerName: String?
            let quotaProviders: [String]
        }

        var grouped: [String: [Candidate]] = [:]
        for row in rows {
            guard let owner = row["owned_by"] as? String, !owner.isEmpty,
                  let id = row["id"] as? String, !id.isEmpty,
                  !id.hasPrefix("group/") else { continue }
            let endpoints = row["native_endpoints"] as? [String] ?? []
            let reasoningLevels = row["reasoning_levels"] as? [String] ?? []
            let providerName = (row["provider_name"] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let quotaProviders = stringArray(row["quota_providers"])
                + stringArray(row["quota_provider"])
            grouped[owner, default: []].append(Candidate(
                id: id,
                endpoints: endpoints,
                reasoningLevels: reasoningLevels,
                automatic: id.hasPrefix("auto/"),
                providerName: providerName?.isEmpty == false ? providerName : nil,
                quotaProviders: quotaProviders
            ))
        }

        let order = ["codex", "openai", "kimi-work", "deepseek"]
        let owners = grouped.keys.sorted {
            let left = order.firstIndex(of: $0) ?? Int.max
            let right = order.firstIndex(of: $1) ?? Int.max
            return left == right ? $0.localizedStandardCompare($1) == .orderedAscending : left < right
        }

        return owners.compactMap { owner in
            guard let candidates = grouped[owner], !candidates.isEmpty else { return nil }
            let direct = candidates.filter { !$0.automatic }
            let eligible = direct.isEmpty ? candidates : direct
            guard let preferred = eligible.first(where: { $0.id.lowercased().contains("terra") })
                ?? eligible.first(where: { !$0.id.lowercased().contains("preview") })
                ?? eligible.first else { return nil }
            let prefersResponses = owner == "codex" || owner == "openai"
            let usesResponses = preferred.endpoints.contains("/v1/responses")
                && (prefersResponses || !preferred.endpoints.contains("/v1/chat/completions"))
            var quotaProviders = candidates.flatMap(\.quotaProviders)
            if quotaProviders.isEmpty, owner == "minimax-code" {
                quotaProviders = ["minimax-code", "minimax-cn"]
            }
            return AILocalSubscriptionService(
                owner: owner,
                displayName: candidates.compactMap(\.providerName).first ?? displayName(for: owner),
                providerID: owner == "codex" ? AIProvider.codexSubscriptionID : "local-subscription-\(sanitize(owner))",
                modelID: preferred.id,
                usesResponsesAPI: usesResponses,
                chatReasoningEffort: preferred.reasoningLevels.contains("low") ? "low" : nil,
                quotaProviders: quotaProviders.isEmpty ? nil : Array(Set(quotaProviders)).sorted()
            )
        }
    }

    static func parseQuotasData(_ data: Data, now: Date = Date()) throws -> [String: AILocalSubscriptionQuota] {
        let object = try JSONSerialization.jsonObject(with: data)
        let rows: [[String: Any]]
        if let array = object as? [[String: Any]] {
            rows = array
        } else if let root = object as? [String: Any],
                  let data = root["data"] as? [[String: Any]] {
            rows = data
        } else {
            throw CocoaError(.fileReadCorruptFile)
        }

        var grouped: [String: [[String: Any]]] = [:]
        for row in rows {
            guard let provider = row["provider"] as? String, !provider.isEmpty else { continue }
            grouped[provider, default: []].append(row)
        }

        return grouped.mapValues { aggregate($0, now: now) }
    }

    static func save(_ services: [AILocalSubscriptionService], endpoint: URL = gatewayURL) {
        guard let data = try? JSONEncoder().encode(services) else { return }
        let normalized = normalizedGatewayURL(endpoint) ?? defaultGatewayURL
        AppIdentity.preferences.set(data, forKey: cacheKey(for: normalized))
    }

    static func saveQuotas(_ quotas: [String: AILocalSubscriptionQuota], endpoint: URL = gatewayURL) {
        guard let data = try? JSONEncoder().encode(quotas) else { return }
        let normalized = normalizedGatewayURL(endpoint) ?? defaultGatewayURL
        AppIdentity.preferences.set(data, forKey: quotaCacheKey(for: normalized))
    }

    private static func fetchModels(endpoint: URL, session: URLSession) async -> [AILocalSubscriptionService]? {
        var request = URLRequest(url: endpoint.appendingPathComponent("models"))
        request.timeoutInterval = 2
        request.cachePolicy = .reloadIgnoringLocalCacheData
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return nil }
            let services = try parseModelsData(data)
            return services.isEmpty ? nil : services
        } catch {
            return nil
        }
    }

    private static func fetchQuotas(endpoint: URL, session: URLSession) async -> [String: AILocalSubscriptionQuota]? {
        let standard = endpoint.appendingPathComponent("quotas")
        if let (status, data) = await requestQuotaData(standard, session: session) {
            if status == 200, let quotas = try? parseQuotasData(data) {
                return quotas
            }
            if status != 404 { return nil }
        }

        var components = URLComponents(
            url: endpoint.appendingPathComponent("magpie/quotas"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [URLQueryItem(name: "kept", value: "1")]
        guard let (status, data) = await requestQuotaData(components.url!, session: session),
              status == 200 else { return nil }
        return try? parseQuotasData(data)
    }

    private static func requestQuotaData(_ url: URL,
                                         session: URLSession) async -> (status: Int, data: Data)? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 2
        request.cachePolicy = .reloadIgnoringLocalCacheData
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { return nil }
            return (http.statusCode, data)
        } catch {
            return nil
        }
    }

    private struct Assessment {
        var state: AILocalSubscriptionQuota.State
        var windows: [AILocalSubscriptionQuota.Window] = []
        var balance: String? = nil
        var resetsAt: Date? = nil
        var headroom: Double = 0
    }

    private static func aggregate(_ rows: [[String: Any]], now: Date) -> AILocalSubscriptionQuota {
        let assessments = rows.map { assess($0, now: now) }
        let accountCount = max(rows.count, 1)
        let available = assessments.filter { $0.state == .available }
        if !available.isEmpty {
            let best = available.max { assessmentHeadroom($0) < assessmentHeadroom($1) }!
            return AILocalSubscriptionQuota(
                state: .available,
                windows: best.windows,
                balance: best.balance,
                accountCount: accountCount,
                availableAccounts: available.count
            )
        }
        if assessments.contains(where: { $0.state == .unknown }) {
            return AILocalSubscriptionQuota(
                state: .unknown,
                accountCount: accountCount,
                availableAccounts: 0
            )
        }
        return AILocalSubscriptionQuota(
            state: .exhausted,
            balance: assessments.compactMap(\.balance).first,
            accountCount: accountCount,
            availableAccounts: 0,
            resetsAt: assessments.compactMap(\.resetsAt).min()
        )
    }

    private static func merge(_ left: AILocalSubscriptionQuota,
                              _ right: AILocalSubscriptionQuota) -> AILocalSubscriptionQuota {
        let accountCount = left.accountCount + right.accountCount
        if left.state == .available || right.state == .available {
            let best = [left, right]
                .filter { $0.state == .available }
                .max { quotaHeadroom($0) < quotaHeadroom($1) }!
            return AILocalSubscriptionQuota(
                state: .available,
                windows: best.windows,
                balance: best.balance,
                accountCount: accountCount,
                availableAccounts: left.availableAccounts + right.availableAccounts
            )
        }
        if left.state == .unknown || right.state == .unknown {
            return AILocalSubscriptionQuota(
                state: .unknown,
                accountCount: accountCount,
                availableAccounts: 0
            )
        }
        return AILocalSubscriptionQuota(
            state: .exhausted,
            balance: left.balance ?? right.balance,
            accountCount: accountCount,
            availableAccounts: 0,
            resetsAt: [left.resetsAt, right.resetsAt].compactMap { $0 }.min()
        )
    }

    static func aggregateQuotas(_ keys: [String],
                                from quotas: [String: AILocalSubscriptionQuota]) -> AILocalSubscriptionQuota? {
        let values = keys.compactMap { quotas[$0] }
        guard let first = values.first else { return nil }
        return values.dropFirst().reduce(first, merge)
    }

    private static func assess(_ row: [String: Any], now: Date) -> Assessment {
        if let error = row["error"] as? String, !error.isEmpty {
            return Assessment(state: .unknown)
        }
        if let error = row["readError"] as? String, !error.isEmpty {
            return Assessment(state: .unknown)
        }

        let rowBalance = (row["balance"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawWindows = row["windows"] as? [[String: Any]] ?? []
        var windows: [AILocalSubscriptionQuota.Window] = []
        var hasNumericWindow = false
        var blocked = false
        var blockedUntil: Date?
        var sawTextReady = false
        var sawTextCooling = false

        for window in rawWindows {
            let name = window["name"] as? String ?? ""
            let display = (window["display"] as? String)?.lowercased() ?? ""
            if window["text"] as? Bool == true {
                if display.contains("ready") { sawTextReady = true }
                if display.contains("cooling") { sawTextCooling = true }
                continue
            }
            if window["unlimited"] as? Bool == true {
                hasNumericWindow = true
                windows.append(.init(name: name, remaining: 100))
                continue
            }
            if let remaining = number(window["remaining"]) {
                hasNumericWindow = true
                if remaining <= 0 {
                    if let reset = date(window["resetsAt"]) {
                        if reset > now {
                            blocked = true
                            blockedUntil = max(blockedUntil ?? reset, reset)
                        }
                    } else {
                        blocked = true
                    }
                } else {
                    windows.append(.init(name: name, remaining: remaining))
                }
                continue
            }
            if let balance = window["balance"] as? String, !balance.isEmpty {
                return balanceAssessment(balance)
            }
        }

        if hasNumericWindow {
            if blocked {
                let zeroBalance = rowBalance.flatMap { numericValue($0) == 0 ? $0 : nil }
                return Assessment(state: .exhausted, balance: zeroBalance, resetsAt: blockedUntil)
            }
            let sorted = windows.sorted { $0.remaining < $1.remaining }
            return Assessment(
                state: .available,
                windows: Array(sorted.prefix(3)),
                headroom: sorted.first?.remaining ?? 100
            )
        }
        if let rowBalance, !rowBalance.isEmpty {
            return balanceAssessment(rowBalance)
        }
        if sawTextReady {
            return Assessment(state: .available, headroom: 100)
        }
        if sawTextCooling {
            return Assessment(state: .exhausted)
        }
        return Assessment(state: .unknown)
    }

    private static func balanceAssessment(_ balance: String) -> Assessment {
        guard let value = numericValue(balance) else {
            return Assessment(state: .unknown, balance: balance)
        }
        return Assessment(
            state: value > 0 ? .available : .exhausted,
            balance: balance,
            headroom: value > 0 ? 100 : 0
        )
    }

    private static func quotaStateRank(_ quota: AILocalSubscriptionQuota?) -> Int {
        guard let quota else { return 1 }
        switch quota.state {
        case .available: return 0
        case .unknown: return 1
        case .exhausted: return 2
        }
    }

    private static func assessmentHeadroom(_ assessment: Assessment) -> Double {
        assessment.headroom
    }

    private static func quotaHeadroom(_ quota: AILocalSubscriptionQuota) -> Double {
        quota.windows.map(\.remaining).min() ?? 100
    }

    private static func number(_ value: Any?) -> Double? {
        if let value = value as? NSNumber { return value.doubleValue }
        if let value = value as? String { return Double(value) }
        return nil
    }

    private static func stringArray(_ value: Any?) -> [String] {
        let values: [String]
        if let array = value as? [String] {
            values = array
        } else if let string = value as? String {
            values = [string]
        } else {
            return []
        }
        return values
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private static func date(_ value: Any?) -> Date? {
        guard let text = value as? String, !text.isEmpty else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text)
    }

    private static func numericValue(_ text: String) -> Double? {
        guard let regex = try? NSRegularExpression(pattern: #"-?\d[\d,]*(?:\.\d+)?"#),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range, in: text) else { return nil }
        return Double(text[range].replacingOccurrences(of: ",", with: ""))
    }

    private static var fallbackServices: [AILocalSubscriptionService] {
        [
            AILocalSubscriptionService(
                owner: "codex",
                displayName: "Codex",
                providerID: AIProvider.codexSubscriptionID,
                modelID: "codex/gpt-6.1-terra",
                usesResponsesAPI: true,
                chatReasoningEffort: "low"
            )
        ]
    }

    private static func displayName(for owner: String) -> String {
        switch owner {
        case "codex": return "Codex"
        case "openai": return "OpenAI API"
        case "ai-studio": return "Google AI Studio"
        case "gemini-web": return "Gemini Web"
        case "gcp-ai": return "GCP AI"
        case "kimi-work": return "Kimi Work"
        case "zcode": return "ZCode"
        case "minimax-code": return "MiniMax Code"
        case "minimax-cn": return "MiniMax API"
        case "deepseek": return "DeepSeek"
        case "tencent-cloud": return "Tencent Cloud"
        case "devin": return "Devin"
        default:
            return owner
                .split(whereSeparator: { $0 == "-" || $0 == "_" })
                .map { $0.prefix(1).uppercased() + $0.dropFirst() }
                .joined(separator: " ")
        }
    }

    private static func sanitize(_ value: String) -> String {
        value.lowercased().map { character in
            character.isLetter || character.isNumber ? character : "-"
        }.reduce(into: "") { $0.append($1) }
    }
}
