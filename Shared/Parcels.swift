import Foundation

struct ParcelItem: Codable, Identifiable, Equatable {
    var id: String
    var product: String
    var location: String
    var code: String
    var detail: String?
}

struct ParcelLocation: Identifiable, Equatable {
    var location: String
    var items: [ParcelItem]
    var id: String { location }
}

enum ParcelList {
    static let legacyPrefix = "legacy:"

    /// 缺少新清单时沿用 v6 的优先级。明确传入空数组后不再显示旧件，原缓存保持不变。
    static func effective(page: PageConfig, legacy: PageConfig? = nil) -> [ParcelItem] {
        if let items = page.parcels { return items }
        let source: PageConfig
        if let legacy, legacy.id == page.id, legacy.type == "parcel", !legacy.parcelCode.isEmpty {
            source = legacy
        } else {
            source = page
        }
        guard !source.parcelCode.isEmpty else { return [] }
        return [ParcelItem(id: legacyPrefix + page.id, product: "包裹",
                           location: source.location ?? "", code: source.parcelCode, detail: source.detail)]
    }

    /// 沿用清单内首次出现的地点顺序，勾选后位置保持不变，方便撤销。
    static func grouped(_ items: [ParcelItem]) -> [ParcelLocation] {
        var groups: [ParcelLocation] = []
        var positions: [String: Int] = [:]
        for item in items {
            let name = item.location.trimmingCharacters(in: .whitespacesAndNewlines)
            if let index = positions[name] {
                groups[index].items.append(item)
            } else {
                positions[name] = groups.count
                groups.append(ParcelLocation(location: name, items: [item]))
            }
        }
        return groups
    }
}

extension LocalState {
    static func isPickedUp(_ item: ParcelItem) -> Bool {
        let defaults = SharedStorage.defaults
        let match = [item.code, item.location]
        if let value = defaults.stringArray(forKey: "parcelPicked.\(item.id)") {
            return value == match
        }
        guard item.id.hasPrefix(ParcelList.legacyPrefix) else { return false }
        let oldID = item.id.dropFirst(ParcelList.legacyPrefix.count)
        return defaults.stringArray(forKey: "pickedUp.\(oldID)") == match
    }

    static func setPickedUp(_ done: Bool, item: ParcelItem) {
        guard isPickedUp(item) != done else { return }
        // 撤销时用空数组覆盖本地判断，不修改或重新启用 v6 已取记录。
        SharedStorage.defaults.set(done ? [item.code, item.location] : [], forKey: "parcelPicked.\(item.id)")
        guard !item.id.hasPrefix(ParcelList.legacyPrefix) else { return }
        recordSyncChange(kind: "parcel", pageID: "parcel", itemID: item.id, done: done)
    }
}
