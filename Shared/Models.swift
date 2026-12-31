import Foundation

/// 在线配置 modules.json 的根结构（v2）。
/// version 递增触发更新提示；changelog 在负一屏/设置里展示。
struct AppConfig: Codable {
    var version: Int
    var changelog: String?
    var title: String
    var pages: [PageConfig]
    var widget: WidgetConfig?
    var channel: ChannelConfig?

    func page(id: String) -> PageConfig? { pages.first { $0.id == id } }
    func page(type: String) -> PageConfig? { pages.first { $0.type == type } }

    /// 页面结构签名：页 id+type 的有序组合。签名变了算「结构更新」，
    /// 只变数据（取件码、待办内容等）算「数据更新」，混合模式据此决定是否等用户确认。
    var structureSignature: String {
        pages.map { "\($0.id):\($0.type)" }.joined(separator: "|")
    }
}

/// 小组件取数引用（按页面 id）。
struct WidgetConfig: Codable {
    var countdownPageId: String?
    var todoPageId: String?
    var skincarePageId: String?
    var codexPageId: String?
}

/// 双向通道配置。token 不进配置、不硬编码，用户在设置里填，存本地。
struct ChannelConfig: Codable {
    /// GitHub 仓库 "owner/repo"，按钮动作/语音以 Issue 形式写入，Muse 轮询处理。
    var repo: String?
    var issueLabel: String?
}

struct ChecklistItem: Codable, Identifiable {
    var id: String
    var title: String
    var detail: String?
    var tag: String?
}

struct InfoRow: Codable, Identifiable {
    var id: String { label }
    var label: String
    var value: String
}

struct ActionItem: Codable, Identifiable {
    var id: String
    var title: String
    var icon: String?
    var symbolName: String { icon ?? "bolt.fill" }
}

struct CookStep: Codable, Identifiable {
    var id: String { title }
    var title: String
    var note: String?
}

/// 一页。type 决定渲染：glance / countdown / skincare / codex / actions /
/// parcel / weather / voice / cooking / todo。未知 type 显示占位，不崩溃。
struct PageConfig: Codable, Identifiable {
    var id: String
    var type: String
    var title: String
    var icon: String?
    var subtitle: String?
    var body: String?
    /// countdown 目标时间 ISO8601，如 2027-01-16T12:00:00+08:00
    var targetDate: String?
    /// 本地资源图名（Assets），如 train / skincare
    var image: String?
    var items: [ChecklistItem]?
    var rows: [InfoRow]?
    var actions: [ActionItem]?
    var steps: [CookStep]?
    /// parcel 取件码
    var code: String?
    /// parcel 柜子位置 / weather 城市等
    var location: String?
    var detail: String?

    var symbolName: String { icon ?? "square.grid.2x2" }

    var parsedTargetDate: Date? {
        guard let targetDate else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: targetDate)
    }

    /// 距目标整天数（向上取整，与 demo 一致：16 天是抢票倒计时）。
    var daysRemaining: Int? {
        guard let target = parsedTargetDate else { return nil }
        return max(0, Int(ceil(target.timeIntervalSinceNow / 86400)))
    }
}
