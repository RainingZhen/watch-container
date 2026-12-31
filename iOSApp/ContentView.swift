import SwiftUI

/// iOS 伴侣 App 极简版：真正的容器在手表上，这里只放说明和配置地址备忘。
/// 注意：iPhone 和手表各自存自己的 UserDefaults，这里改的地址不会同步到手表，
/// 手表上的配置地址请在手表 App 的「设置」里填。
struct ContentView: View {
    @AppStorage("configURLMemo") private var configURLMemo = ConfigStore.defaultConfigURL

    var body: some View {
        NavigationStack {
            Form {
                Section("这是干什么的") {
                    Text("个人助理容器：手表 App 是壳子，功能模块靠在线 modules.json 下发。加新模块不用重装 App，改配置推仓库，手表打开 App 自动拉取。")
                }
                Section("配置地址（备忘）") {
                    TextField("modules.json 的 URL", text: $configURLMemo)
                        .font(.footnote)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    Text("把这个地址填到手表 App 的「设置」里。默认已指向 RainingZhen/watch-container 仓库。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section("手表上怎么装") {
                    Text("1. 打开 iPhone 的 Watch App\n2. 找到「我的助理」，点安装\n3. 长按表盘 → 编辑 → 选小组件格子 → 添加本 App 的小组件")
                }
            }
            .navigationTitle("我的助理")
        }
    }
}
