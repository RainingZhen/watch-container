import SwiftUI
import WatchKit

/// 地点与取件码分组点按翻看，表冠和屏幕横滑仍由外层用于切页。
struct ParcelView: View {
    @Environment(\.watchLayout) private var layout
    @EnvironmentObject private var store: ConfigStore
    let page: PageConfig
    @State private var selected: String?
    @State private var locationPage = 0
    @State private var codePage = 0

    private var gap: CGFloat { min(6, layout.spacingValue) }
    private var parcels: [ParcelItem] {
        if let items = page.parcels { return items }
        let local = UserDefaults.standard.data(forKey: "localParcel." + page.id)
            .flatMap { try? JSONDecoder().decode(PageConfig.self, from: $0) }
        return ParcelList.effective(page: page, legacy: local)
    }

    var body: some View {
        let items = parcels
        let places = ParcelList.grouped(items)
        let picked = Set(items.filter { LocalState.isPickedUp($0) }.map(\.id))
        let current = places.count == 1 ? places.first : places.first { $0.id == selected }
        VStack(spacing: gap) {
            if let current {
                codes(current, back: places.count > 1, picked: picked)
            } else {
                Label(page.title, systemImage: page.symbolName)
                    .font(layout.titleFont(15)).watchHeading()
                if items.isEmpty {
                    VStack(spacing: gap) {
                        Image(systemName: "shippingbox").font(layout.font(37)).foregroundStyle(.mint)
                        Text("暂无待取包裹").font(layout.titleFont(16))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    overview(places, remaining: items.count - picked.count, picked: picked)
                }
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.65)
        .padding(.top, 11)
        .padding(.horizontal, 7)
        .padding(.bottom, layout.capsuleClearanceValue)
        .background {
            if let current {
                RadialGradient(colors: [current.tint.opacity(0.17), Color(white: 0.035)],
                               center: .topTrailing, startRadius: 0, endRadius: 210)
                    .background(Color(white: 0.045))
            }
        }
        .onChange(of: items) { _, _ in
            // 自动更新清单时保留正在查看的地点，组数缩减才回退。
            if let selected, !places.contains(where: { $0.id == selected }) { self.selected = nil }
            locationPage = min(locationPage, max(0, places.count - 1) / 6)
            codePage = min(codePage, max(0, (current?.items.count ?? 0) - 1) / 2)
        }
        #if targetEnvironment(simulator)
        .onAppear {
            if WatchPreview.scene == "parcel-detail" { selected = places.first?.id }
        }
        #endif
    }

    @ViewBuilder
    private func overview(_ places: [ParcelLocation], remaining: Int, picked: Set<String>) -> some View {
        let groups = (places.count + 5) / 6
        let start = min(locationPage, groups - 1) * 6
        let visible = places.dropFirst(start).prefix(6)
        let dense = visible.count > 3
        HStack(spacing: 5) {
            Text("\(remaining)").font(layout.font(24, .bold)).foregroundStyle(.mint)
            Text("件待取").font(layout.font(13, .semibold))
            Spacer(minLength: 0)
            if groups > 1 { nextGroup($locationPage, count: groups, label: "切换取件地点") }
        }
        .padding(.horizontal, 7)
        .frame(height: 24)

        GeometryReader { area in
            let height = max(1, (area.size.height - 2 * gap) / 3)
            let column = GridItem(.flexible(), spacing: gap)
            LazyVGrid(columns: dense ? [column, column] : [column], spacing: gap) {
                ForEach(visible) { place in
                    let pending = place.items.filter { !picked.contains($0.id) }
                    Button {
                        codePage = 0
                        selected = place.id
                    } label: {
                        locationTile(place, pending: pending, dense: dense, height: height)
                    }
                    .buttonStyle(PageTapStyle())
                }
            }
        }
    }

    private func locationTile(_ place: ParcelLocation, pending: [ParcelItem],
                              dense: Bool, height: CGFloat) -> some View {
        let color = pending.isEmpty ? Color.secondary : place.tint
        let count = Text(pending.isEmpty ? "已取" : "\(pending.count) 件")
            .font(layout.font(dense ? 11 : 13, .semibold)).foregroundStyle(color)
        let icon = Image(systemName: place.symbol).foregroundStyle(color)
        let title = Text(place.location).font(layout.font(dense ? 11.5 : 14, .semibold))
        return Group {
            if dense {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 2) {
                        icon.font(layout.font(12))
                        Spacer(minLength: 0)
                        count
                    }
                    title
                }
            } else {
                HStack(spacing: 5) {
                    icon.font(layout.font(15))
                        .frame(width: min(28, height), height: min(28, height))
                        .background(color.opacity(0.15), in: Circle())
                    VStack(alignment: .leading, spacing: 1) {
                        title
                        Text((pending.isEmpty ? place.items : pending).map(\.product).joined(separator: "、"))
                            .font(layout.font(10.5)).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    count.layoutPriority(1)
                    Image(systemName: "chevron.right").font(layout.font(10, .bold)).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
        .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: layout.radius(dense ? 13 : 17)))
        .privacySensitive()
    }

    @ViewBuilder
    private func codes(_ place: ParcelLocation, back: Bool, picked: Set<String>) -> some View {
        let groups = (place.items.count + 1) / 2
        let start = min(codePage, groups - 1) * 2
        let visible = place.items.dropFirst(start).prefix(2)
        let pending = place.items.filter { !picked.contains($0.id) }.count
        HStack(spacing: 5) {
            if back {
                Button { selected = nil } label: {
                    Image(systemName: "chevron.left").font(layout.font(15, .bold))
                        .frame(width: 30, height: 30).background(.white.opacity(0.13), in: Circle())
                }
                .buttonStyle(PageTapStyle())
                .accessibilityLabel("返回取件地点")
            } else {
                Image(systemName: place.symbol).foregroundStyle(place.tint)
            }
            Text(place.location.isEmpty ? page.title : place.location).privacySensitive()
        }
        .font(layout.titleFont(14))
        .watchHeading()
        HStack(spacing: 3) {
            Text(visible.first?.detail ?? "取件码").foregroundStyle(.secondary).privacySensitive()
            Spacer(minLength: 0)
            Text(pending == 0 ? "已全部取完" : "\(pending) 件待取").foregroundStyle(place.tint)
                .layoutPriority(1)
            if groups > 1 { nextGroup($codePage, count: groups, label: "切换取件码") }
        }
        .font(layout.font(12, .medium))
        .padding(.horizontal, 6)
        .frame(height: 22)
        GeometryReader { area in
            let height = visible.count == 1 ? area.size.height : max(1, (area.size.height - gap) / 2)
            VStack(spacing: gap) {
                ForEach(visible) { item in
                    codeCard(item, color: place.tint, single: visible.count == 1,
                             height: height, done: picked.contains(item.id))
                }
            }
        }
    }

    private func codeCard(_ item: ParcelItem, color: Color, single: Bool, height: CGFloat, done: Bool) -> some View {
        let action = done ? "撤销已取" : "标记已取"
        let check = Button {
            let next = !LocalState.isPickedUp(item)
            LocalState.setPickedUp(next, item: item)
            store.objectWillChange.send()
            WKInterfaceDevice.current().play(next ? .success : .click)
        } label: {
            if single {
                Label(action, systemImage: done ? "arrow.uturn.backward" : "checkmark.circle")
                    .font(layout.font(13, .semibold))
                    .frame(maxWidth: .infinity, minHeight: min(height * 0.3, 35))
                    .foregroundStyle(done ? color : .black)
                    .background(done ? Color.white.opacity(0.1) : color, in: Capsule())
            } else {
                Image(systemName: done ? "checkmark.circle.fill" : "checkmark.circle")
                    .font(layout.font(26)).foregroundStyle(color)
                    .frame(width: 38, height: min(44, height))
            }
        }
        .buttonStyle(PageTapStyle())
        .accessibilityLabel(action + item.product)
        let info = VStack(alignment: single ? .center : .leading, spacing: 1) {
            Text(item.product + (done ? " · 已取" : ""))
                .font(layout.font(single ? 14 : 11, .medium))
                .foregroundStyle(done ? color : Color.white.opacity(0.84))
            codeText(item.code, single: single, done: done)
        }
        return Group {
            if single {
                VStack(spacing: gap) {
                    info
                    check
                }
                .padding(.horizontal, 17)
            } else {
                HStack(spacing: 0) {
                    info
                    Spacer(minLength: 0)
                    check
                }
                .padding(.leading, 12).padding(.trailing, 6)
            }
        }
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
        .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: layout.radius(19)))
        .privacySensitive()
    }

    private func codeText(_ code: String, single: Bool, done: Bool) -> some View {
        // 长码分两行，避免末尾数字被省略。前导零和分隔符原样保留。
        let split = code.count > 12
        let half = (code.count + 1) / 2
        let value = split ? "\(code.prefix(half))\n\(code.dropFirst(half))" : code
        let size: CGFloat = split ? (single ? 18 : 14) : (single ? 35 : 25)
        return Text(verbatim: value).font(layout.font(size, .bold)).monospacedDigit()
            .strikethrough(done).opacity(done ? 0.6 : 1)
            .lineLimit(split ? 2 : 1).minimumScaleFactor(0.32).layoutPriority(1)
            .accessibilityLabel(code)
    }

    private func nextGroup(_ index: Binding<Int>, count: Int, label: String) -> some View {
        Button { index.wrappedValue = (index.wrappedValue + 1) % count } label: {
            HStack(spacing: 3) {
                Text("\(min(index.wrappedValue + 1, count))/\(count)")
                Image(systemName: "chevron.right")
            }
            .font(layout.font(12, .semibold)).foregroundStyle(.mint)
            .frame(minWidth: 38, minHeight: 28)
        }
        .buttonStyle(PageTapStyle())
        .accessibilityLabel(label)
    }
}

private extension ParcelLocation {
    var symbol: String {
        if location.contains("柜") { return "square.grid.2x2" }
        if location.contains("物业") || location.contains("大厅") { return "building.2" }
        return "storefront"
    }

    var tint: Color {
        switch symbol {
        case "square.grid.2x2": return Color(red: 0.66, green: 0.69, blue: 1)
        case "building.2": return Color(red: 1, green: 0.76, blue: 0.49)
        default: return Color(red: 0.33, green: 0.94, blue: 0.82)
        }
    }
}
