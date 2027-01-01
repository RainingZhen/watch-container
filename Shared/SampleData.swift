import Foundation

/// 内置样品配置：拉不到在线配置、也没有缓存时用它。与仓库 modules.json 保持一致。
enum SampleData {
    static let config = AppConfig(
        version: 5,
        changelog: "中文日期、分档表冠、紧凑布局，胶囊距底与正文留白可分别调整",
        title: "我的助理",
        pages: [
            PageConfig(id: "glance", type: "glance", title: "负一屏", icon: "clock.fill"),
            PageConfig(
                id: "rail-ticket", type: "countdown", title: "抢票倒计时", icon: "tram.fill",
                subtitle: "1月16日 12:00 抢高铁票",
                body: "长春站开售，1/30 长春到延吉西",
                targetDate: "2027-01-16T12:00:00+08:00", image: "train"
            ),
            PageConfig(
                id: "skincare", type: "skincare", title: "护肤打卡", icon: "sparkles",
                subtitle: "点一项完成一项", image: "skincare",
                items: [
                    ChecklistItem(id: "cleanse", title: "SA 洁面"),
                    ChecklistItem(id: "cream", title: "尿素面霜"),
                    ChecklistItem(id: "body-lotion", title: "身体乳"),
                    ChecklistItem(id: "sunscreen", title: "防晒")
                ]
            ),
            PageConfig(
                id: "codex", type: "codex", title: "Codex", icon: "bolt.fill",
                subtitle: "额度重置盯守",
                body: "重置落地立刻震动通知",
                rows: [
                    InfoRow(label: "上次重置", value: "1月1日 09:00"),
                    InfoRow(label: "状态", value: "第六次已落地"),
                    InfoRow(label: "下次检查", value: "每6小时"),
                    InfoRow(label: "盯守", value: "开启中")
                ]
            ),
            PageConfig(
                id: "actions", type: "actions", title: "快捷按钮", icon: "square.grid.2x2.fill",
                subtitle: "点一下，我后台处理",
                body: "结果 Bark 推回手表",
                actions: [
                    ActionItem(id: "check-quota", title: "查额度", icon: "bolt.fill"),
                    ActionItem(id: "record-expense", title: "记一笔", icon: "pencil.and.list.clipboard"),
                    ActionItem(id: "summarize-today", title: "总结今天", icon: "doc.text.fill"),
                    ActionItem(id: "remind-me", title: "提醒我", icon: "bell.fill")
                ]
            ),
            PageConfig(
                id: "parcel", type: "parcel", title: "取快递", icon: "shippingbox.fill",
                subtitle: "潇影大厦 1号京小柜",
                body: "你发截图给我，我提取取件码更新到这里",
                code: "8-2-7315", location: "潇影大厦 1号京小柜",
                detail: "中通 · 良品壹面"
            ),
            PageConfig(
                id: "weather", type: "weather", title: "长沙", icon: "cloud.fill",
                subtitle: "阴 · 最高 8°C 最低 1°C",
                body: "早上抬腕就看",
                rows: [
                    InfoRow(label: "气温", value: "3°C"),
                    InfoRow(label: "穿衣", value: "厚外套+毛衣"),
                    InfoRow(label: "空气", value: "轻度污染，戴口罩")
                ],
                location: "长沙"
            ),
            PageConfig(
                id: "voice", type: "voice", title: "说给 Muse", icon: "mic.fill",
                subtitle: "灵感随口说，我后台办",
                body: "点输入框说话，发送后我后台处理，办完震动告诉你"
            ),
            PageConfig(
                id: "cooking", type: "cooking", title: "做饭 SOP", icon: "frying.pan.fill",
                subtitle: "一页一步 · 转表冠下一步，手湿不用碰屏",
                body: "计时预设：高压锅 20 分 · 焯水 3 分 · 静置 10 分",
                steps: [
                    CookStep(title: "牛腩切大块", note: "顺纹切 4-5cm，太小炖完会散"),
                    CookStep(title: "冷水下锅焯水", note: "加姜片料酒，水开撇沫后捞出"),
                    CookStep(title: "番茄去皮切块", note: "划十字开水烫，皮一撕就掉"),
                    CookStep(title: "炒糖色下牛腩", note: "小火炒到微黄，裹匀糖色"),
                    CookStep(title: "加水高压锅 20 分", note: "水没过肉面，压好自然泄压"),
                    CookStep(title: "下番茄土豆再炖 10 分", note: "土豆切滚刀，最后放不易碎"),
                    CookStep(title: "尝咸淡收汁", note: "少量多次加盐，汁浓了关火")
                ]
            ),
            PageConfig(
                id: "todo", type: "todo", title: "Muse 待办", icon: "checklist",
                items: [
                    ChecklistItem(id: "rail", title: "抢长春到延吉高铁", detail: "1月16日 12:00 开售", tag: "重要"),
                    ChecklistItem(id: "bath", title: "定长春洗浴过夜", detail: "1月29日晚", tag: "行程"),
                    ChecklistItem(id: "tibo", title: "Tibo 重置盯守", detail: "每6小时检查中", tag: "进行中"),
                    ChecklistItem(id: "skincare-start", title: "护肤方案开始", detail: "等产品到货", tag: "等待"),
                    ChecklistItem(id: "game", title: "冬日游戏确认立绘", detail: "第6集女主页", tag: "待确认"),
                    ChecklistItem(id: "dot", title: "dot 邮箱接力", detail: "等邮箱地址", tag: "等待")
                ]
            )
        ],
        widget: WidgetConfig(
            countdownPageId: "rail-ticket", todoPageId: "todo",
            skincarePageId: "skincare", codexPageId: "codex"
        ),
        channel: ChannelConfig(repo: "RainingZhen/watch-container", issueLabel: "watch-action"),
        layout: LayoutConfig(fontScale: 1.0, titleScale: 1.0, spacing: 7,
                             capsuleClearance: 34, capsuleBottomInset: 4)
    )
}
