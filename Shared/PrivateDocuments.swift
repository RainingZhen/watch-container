import Foundation

/// 只覆盖已存在的内容。每轮从基础配置重新合成，不将私人资料写回公共配置。
/// 缺少文件、空对象或 parcels 为 null 都沿用基础数据。数组则表示完整清单。
enum PrivateDocuments {
    private enum File: String, CaseIterable {
        case parcels = "parcels.json"
        case tasks = "tasks.json"
        case skincare = "skincare.json"
        case cooking = "cooking.json"
        case countdown = "countdown.json"
        case weather = "weather.json"
        case codex = "codex.json"
        case layout = "layout.json"
        case settings = "settings.json"
    }

    static let paths: Set<String> = Set(File.allCases.map(\.rawValue))

    private struct Invalid: LocalizedError {
        let file: File
        var errorDescription: String? { "\(file.rawValue) 数据无效，保留上次内容" }
    }

    private struct Parcels: Decodable { let parcels: [ParcelItem]? }
    private struct Checklist: Decodable { let items: [ChecklistItem] }
    private struct Recipe: Decodable {
        let steps: [CookStep]
        let detail: String?
        let subtitle: String?
        let body: String?
    }
    private struct Countdown: Decodable {
        let targetDate: String
        let subtitle: String?
        let body: String?
    }
    private struct Snapshot: Decodable {
        let title: String?
        let subtitle: String?
        let rows: [InfoRow]
    }
    private struct Settings: Decodable {
        let pageOrder: [String]?
        let actions: [ActionItem]?
    }

    private static func decode<T: Decodable>(_ type: T.Type, file: File, data: Data,
                                              keys: Set<String>) throws -> T? {
        let error = Invalid(file: file)
        guard data.count <= 128 * 1024,
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else { throw error }
        if object.isEmpty { return nil }
        guard Set(object.keys).isSubset(of: keys),
              let result = try? JSONDecoder().decode(type, from: data)
        else { throw error }
        return result
    }

    private static func text(_ value: String, max: Int = 128) -> Bool {
        value.count <= max && !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func unique(_ ids: [String], limit: Int = 128) -> Bool {
        ids.count <= limit && Set(ids).count == ids.count && ids.allSatisfy {
            text($0) && $0 == $0.trimmingCharacters(in: .whitespacesAndNewlines)
                && $0.rangeOfCharacter(from: .controlCharacters) == nil
        }
    }

    private static func settings(_ data: Data) throws -> Settings? {
        guard let patch = try decode(Settings.self, file: .settings, data: data,
                                     keys: ["pageOrder", "actions"]) else { return nil }
        let actions = patch.actions ?? []
        guard unique(patch.pageOrder ?? [], limit: 64), unique(actions.map(\.id), limit: 16),
              actions.allSatisfy({ text($0.title, max: 40) && ($0.icon?.count ?? 0) <= 80 })
        else { throw Invalid(file: .settings) }
        return patch
    }

    /// nil 表示不改动手表排序，空数组表示恢复其余页面的默认顺序。
    static func pageOrder(_ files: [String: Data]) throws -> [String]? {
        guard let data = files[File.settings.rawValue] else { return nil }
        return try settings(data)?.pageOrder?.filter { $0 != "glance" && $0 != "rail-ticket" }
    }

    static func applying(_ files: [String: Data], to base: AppConfig) throws -> AppConfig {
        var result = base
        for file in File.allCases {
            guard let data = files[file.rawValue] else { continue }
            let invalid = Invalid(file: file)
            func index(_ type: String) throws -> Int {
                guard let i = result.pages.firstIndex(where: {
                    $0.type == type && (type != "countdown" || $0.id == "rail-ticket")
                }) else { throw invalid }
                return i
            }
            switch file {
            case .parcels:
                guard let items = try decode(Parcels.self, file: file, data: data,
                                             keys: ["parcels"])?.parcels else { continue }
                guard unique(items.map(\.id)), items.allSatisfy({
                    !$0.id.hasPrefix(ParcelList.legacyPrefix) && text($0.product) && text($0.location)
                        && text($0.code, max: 32) && ($0.detail?.count ?? 0) <= 256
                }) else { throw invalid }
                let i = try index("parcel")
                result.pages[i].parcels = items
            case .tasks, .skincare:
                guard let list = try decode(Checklist.self, file: file, data: data,
                                            keys: ["items"]) else { continue }
                guard unique(list.items.map(\.id)), list.items.allSatisfy({
                    text($0.title) && ($0.detail?.count ?? 0) <= 512 && ($0.tag?.count ?? 0) <= 48
                }) else { throw invalid }
                let i = try index(file == .tasks ? "todo" : "skincare")
                result.pages[i].items = list.items
            case .cooking:
                guard let recipe = try decode(Recipe.self, file: file, data: data,
                                              keys: ["steps", "detail", "subtitle", "body"]) else { continue }
                guard !recipe.steps.isEmpty, unique(recipe.steps.map(\.title), limit: 64),
                      recipe.steps.allSatisfy({ ($0.note?.count ?? 0) <= 1024 }),
                      (recipe.detail?.count ?? 0) <= 128, (recipe.subtitle?.count ?? 0) <= 128,
                      (recipe.body?.count ?? 0) <= 512 else { throw invalid }
                let i = try index("cooking")
                result.pages[i].steps = recipe.steps
                // 新菜谱不可继承旧菜名、时长或计时器预设。
                result.pages[i].detail = recipe.detail
                result.pages[i].subtitle = recipe.subtitle
                result.pages[i].body = recipe.body
            case .countdown:
                guard let event = try decode(Countdown.self, file: file, data: data,
                                             keys: ["targetDate", "subtitle", "body"]) else { continue }
                let i = try index("countdown")
                result.pages[i].targetDate = event.targetDate
                guard event.targetDate.count <= 48, result.pages[i].parsedTargetDate != nil,
                      (event.subtitle?.count ?? 0) <= 128, (event.body?.count ?? 0) <= 512
                else { throw invalid }
                result.pages[i].subtitle = event.subtitle
                result.pages[i].body = event.body
            case .weather, .codex:
                guard let info = try decode(Snapshot.self, file: file, data: data,
                                            keys: ["rows", "title", "subtitle"]) else { continue }
                guard unique(info.rows.map(\.label), limit: 32),
                      info.rows.allSatisfy({ text($0.value, max: 256) }),
                      info.title.map({ text($0, max: 64) }) ?? true,
                      (info.subtitle?.count ?? 0) <= 128 else { throw invalid }
                let i = try index(file == .weather ? "weather" : "codex")
                result.pages[i].rows = info.rows
                if let title = info.title { result.pages[i].title = title }
                result.pages[i].subtitle = info.subtitle
            case .layout:
                let fields: [String: (WritableKeyPath<LayoutConfig, Double?>, ClosedRange<Double>)] = [
                    "fontScale": (\.fontScale, 0.8...1.2), "titleScale": (\.titleScale, 0.8...1.3),
                    "spacing": (\.spacing, 0...16), "cardCornerRadius": (\.cardCornerRadius, 0...32),
                    "capsuleClearance": (\.capsuleClearance, 0...80),
                    "capsuleBottomInset": (\.capsuleBottomInset, 0...24)
                ]
                guard let patch = try decode(LayoutConfig.self, file: file, data: data,
                                             keys: Set(fields.keys)) else { continue }
                var layout = result.resolvedLayout
                for (key, range) in fields.values {
                    if let value = patch[keyPath: key] {
                        guard range.contains(value) else { throw invalid }
                        layout[keyPath: key] = value
                    }
                }
                result.layout = layout
            case .settings:
                guard let actions = try settings(data)?.actions else { continue }
                let i = try index("actions")
                let allowed = Set((base.pages[i].actions ?? []).map(\.id))
                guard actions.allSatisfy({ allowed.contains($0.id) }) else { throw invalid }
                result.pages[i].actions = actions
            }
        }
        return result
    }
}
