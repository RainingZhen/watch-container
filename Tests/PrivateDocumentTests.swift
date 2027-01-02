import Foundation

enum PrivateDocumentTests {
    static func run() throws {
        func data(_ json: String) -> Data { Data(json.utf8) }
        var base = SampleData.config
        let index = base.pages.firstIndex { $0.type == "parcel" }!
        base.pages[index].code = "old"
        base.layout = LayoutConfig(fontScale: 0.95, spacing: 3, capsuleBottomInset: 6)
        let empty = Dictionary(uniqueKeysWithValues: PrivateDocuments.paths.map { ($0, data("{}")) })
        let untouched = try PrivateDocuments.applying(empty, to: base)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let originalData = try encoder.encode(base)
        let untouchedData = try encoder.encode(untouched)
        precondition(untouchedData == originalData)
        let defaultOrder = try PrivateDocuments.pageOrder(empty)
        precondition(defaultOrder == nil)

        let source: [String: Data] = [
            "parcels.json": data(#"{"parcels":[{"id":"p1","product":"样品","location":"测试点","code":"002"}]}"#),
            "tasks.json": data(#"{"items":[{"id":"t1","title":"待办"}]}"#),
            "skincare.json": data(#"{"items":[{"id":"s1","title":"洁面"}]}"#),
            "cooking.json": data(#"{"detail":"新菜","steps":[{"title":"准备食材","note":"洗净"}]}"#),
            "countdown.json": data(#"{"targetDate":"2030-02-01T11:00:00+08:00","subtitle":"开售"}"#),
            "weather.json": data(#"{"title":"天气","rows":[{"label":"温度","value":"23°C"}]}"#),
            "codex.json": data(#"{"subtitle":"完成","rows":[{"label":"状态","value":"通过"}]}"#),
            "layout.json": data(#"{"spacing":6,"cardCornerRadius":13}"#),
            "settings.json": data(#"{"pageOrder":["glance","todo","rail-ticket","cooking"],"actions":[{"id":"remind-me","title":"提醒"}]}"#)
        ]
        precondition(Set(source.keys) == PrivateDocuments.paths)
        let result = try PrivateDocuments.applying(source, to: base)
        precondition(result.isUsable && result.structureSignature == base.structureSignature)
        precondition(result.version == base.version && result.channel?.repo == base.channel?.repo)
        precondition(result.pages[index].parcels?.first?.code == "002")
        precondition(result.page(type: "todo")?.items?.first?.id == "t1")
        precondition(result.page(type: "skincare")?.items?.first?.id == "s1")
        precondition(result.page(type: "cooking")?.steps?.first?.note == "洗净")
        precondition(result.page(type: "cooking")?.body == nil)
        precondition(result.page(id: "rail-ticket")?.targetDate == "2030-02-01T11:00:00+08:00")
        precondition(result.page(type: "weather")?.title == "天气")
        precondition(WeatherSnapshot(page: base.page(type: "weather")!) == nil)
        precondition(WeatherSnapshot(page: result.page(type: "weather")!) == nil)
        let forecast = data(#"{"title":"长沙","subtitle":"雨夹雪 · -3°C · -10~1°C","rows":[{"label":"降雨","value":"午后转阴"},{"label":"AI 建议","value":"带伞"},{"label":"更新","value":"2027-01-02 10:30"}]}"#)
        let fresh = try PrivateDocuments.applying(["weather.json":forecast], to: base)
        var weather = fresh.page(type: "weather")!
        let snapshot = WeatherSnapshot(page: weather)!
        let now = ISO8601DateFormatter().date(from: "2027-01-02T02:30:00Z")!
        precondition(snapshot.temperature == "-3°C" && snapshot.range == "-10° ~ 1°" && snapshot.updatedAt == now)
        precondition(!snapshot.isStale(at: now.addingTimeInterval(7199)))
        precondition(snapshot.isStale(at: now.addingTimeInterval(7200)))
        precondition(snapshot.isStale(at: now.addingTimeInterval(-301)))
        weather.rows?[2].value = "2027-01-02 23:30"
        let late = WeatherSnapshot(page: weather)!
        precondition(late.isStale(at: late.updatedAt.addingTimeInterval(1800)))
        weather.rows?[2].value = "2027-02-30 12:00"
        precondition(WeatherSnapshot(page: weather) == nil)
        print("Weather snapshot tests passed")
        precondition(result.page(type: "codex")?.rows?.first?.value == "通过")
        precondition(result.resolvedLayout.fontScale == 0.95 && result.resolvedLayout.capsuleBottomInset == 6)
        precondition(result.resolvedLayout.spacing == 6 && result.resolvedLayout.cardCornerRadius == 13)
        precondition(result.page(type: "actions")?.actions?.map(\.id) == ["remind-me"])
        let order = try PrivateDocuments.pageOrder(source)
        precondition(order == ["todo", "cooking"])

        let keep = try PrivateDocuments.applying(["parcels.json": data(#"{"parcels":null}"#)], to: base)
        precondition(keep.pages[index].parcels == nil && keep.pages[index].code == "old")
        let clear = try PrivateDocuments.applying(["parcels.json": data(#"{"parcels":[]}"#)], to: base)
        precondition(ParcelList.effective(page: clear.pages[index]).isEmpty)
        precondition(clear.page(type: "todo")?.items?.map(\.id) == base.page(type: "todo")?.items?.map(\.id))

        func reject(_ name: String, _ json: String) {
            do {
                var invalid = source
                invalid[name] = data(json)
                _ = try PrivateDocuments.applying(invalid, to: base)
                preconditionFailure("Invalid input accepted for \(name)")
            } catch {
                precondition(error.localizedDescription.contains(name))
                precondition(!error.localizedDescription.contains("private-sample"))
            }
        }
        reject("parcels.json", #"{"parcels":[{"id":"legacy:p1","product":"test","location":"test","code":"private-sample"}]}"#)
        reject("parcels.json", #"{"parcels":[{"id":"p1","location":"test","code":"private-sample"}]}"#)
        reject("parcels.json", #"{"parcels":[{"id":"","product":"test","location":"test","code":"001"}]}"#)
        reject("tasks.json", #"{"items":[{"id":"a","title":"A"},{"id":"a","title":"B"}]}"#)
        reject("skincare.json", #"{"items":[{"id":"a","title":" "}]}"#)
        reject("countdown.json", #"{"targetDate":"tomorrow"}"#)
        reject("weather.json", #"{"rows":[{"label":"a","value":"x"},{"label":"a","value":"y"}]}"#)
        reject("cooking.json", #"{"steps":[]}"#)
        reject("layout.json", #"{"fontScale":500}"#)
        reject("settings.json", #"{"actions":[{"id":"arbitrary","title":"New"}]}"#)
        reject("settings.json", #"{"pageOrder":["todo","todo"]}"#)
        reject("settings.json", #"{"channel":{"repo":"private-sample"}}"#)
        reject("settings.json", String(repeating: " ", count: 128 * 1024) + "{}")
        print("Private document validation and overlay checks passed")
    }
}
