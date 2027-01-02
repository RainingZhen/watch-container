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
    /// 布局参数（在线可调）。旧配置无此段时为 nil，渲染用默认值。
    var layout: LayoutConfig? = nil

    /// 解析后的布局参数（缺失/越界都钳制到安全范围，解码失败不崩）。
    var resolvedLayout: LayoutConfig {
        var value = layout ?? LayoutConfig()
        // 原版的 50pt 是给旧胶囊热区预留的。只兼容这一种缓存，不改用户数据。
        if version <= 4, value.capsuleClearance == 50, value.capsuleBottomInset == nil {
            value.capsuleClearance = nil
        }
        return value
    }

    func page(id: String) -> PageConfig? { pages.first { $0.id == id } }
    func page(type: String) -> PageConfig? { pages.first { $0.type == type } }

    /// 负一屏承载设置，彩绘页承载首页。不能用损坏的在线配置替换它们。
    var isUsable: Bool {
        func nonblank(_ text: String) -> Bool {
            !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        func unique(_ ids: [String]) -> Bool {
            Set(ids).count == ids.count && ids.allSatisfy(nonblank)
        }
        guard version > 0, nonblank(title), unique(pages.map(\.id)),
              pages.filter({ $0.type == "glance" }).count == 1,
              let home = page(id: "rail-ticket"), home.type == "countdown",
              home.parsedTargetDate != nil else { return false }
        return pages.allSatisfy { page in
            nonblank(page.type) && nonblank(page.title)
                && unique((page.items ?? []).map(\.id))
                && unique((page.actions ?? []).map(\.id))
                && unique((page.rows ?? []).map(\.id))
                && unique((page.steps ?? []).map(\.id))
        }
    }

    /// 提取配置时，保留仅存于旧缓存中的包裹。新单号有自己的完成状态。
    mutating func keepLocalParcels(from previous: AppConfig) {
        for index in pages.indices where pages[index].type == "parcel" {
            guard pages[index].parcelCode.isEmpty,
                  let old = previous.page(id: pages[index].id),
                  old.type == "parcel", !old.parcelCode.isEmpty else { continue }
            pages[index].code = old.code
            pages[index].location = old.location
            pages[index].subtitle = old.subtitle
            pages[index].detail = old.detail
        }
    }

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

/// 兼容旧配置。新版本的发件目标仅来自手表上的本地设置。
struct ChannelConfig: Codable {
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
    /// nil 兼容旧单件记录；空数组表示已明确清空。
    var parcels: [ParcelItem]?

    var symbolName: String { icon ?? "square.grid.2x2" }
    var parcelCode: String { (code ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }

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

/// 布局参数段：全部 optional，缺哪个用哪个的默认值。
/// 改这些只算「数据更新」，混合模式自动同步，不等用户确认。
struct LayoutConfig: Codable {
    /// 字号缩放，默认 1.0，钳制 0.8–1.2
    var fontScale: Double?
    /// 标题字号额外缩放，默认 1.0，钳制 0.8–1.3
    var titleScale: Double?
    /// 页面元素间距（pt），默认 7，钳制 0–16
    var spacing: Double?
    /// 卡片圆角（pt）。nil 时各卡片用自身默认圆角；设了则统一覆盖，钳制 0–32
    var cardCornerRadius: Double?
    /// 正文为胶囊保留的高度（pt），默认 34，钳制 0–80
    var capsuleClearance: Double?
    /// 胶囊可见外缘到屏幕底边的距离，独立于正文留白和点击区域。
    var capsuleBottomInset: Double?

    init(fontScale: Double? = nil, titleScale: Double? = nil,
         spacing: Double? = nil, cardCornerRadius: Double? = nil,
         capsuleClearance: Double? = nil, capsuleBottomInset: Double? = nil) {
        self.fontScale = fontScale
        self.titleScale = titleScale
        self.spacing = spacing
        self.cardCornerRadius = cardCornerRadius
        self.capsuleClearance = capsuleClearance
        self.capsuleBottomInset = capsuleBottomInset
    }

    private func clamped(_ value: Double?, _ fallback: Double,
                         _ range: ClosedRange<Double>) -> Double {
        guard let value, value.isFinite else { return fallback }
        return min(max(value, range.lowerBound), range.upperBound)
    }

    var resolvedFontScale: Double { clamped(fontScale, 1.0, 0.8...1.2) }
    var resolvedTitleScale: Double { clamped(titleScale, 1.0, 0.8...1.3) }
    var resolvedSpacing: Double { clamped(spacing, 7, 0...16) }
    var resolvedCapsuleClearance: Double { clamped(capsuleClearance, 34, 0...80) }
    var resolvedCapsuleBottomInset: Double { clamped(capsuleBottomInset, 4, 0...24) }

    /// 卡片圆角：配置设了用配置值（钳制），没设用该卡片自身默认值。
    func cornerRadius(default fallback: Double) -> Double {
        clamped(cardCornerRadius, fallback, 0...32)
    }
}
