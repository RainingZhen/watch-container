import SwiftUI

struct ContentView: View {
    @AppStorage("configURLMemo") private var configURLMemo = ConfigStore.defaultConfigURL

    var body: some View {
        NavigationStack {
            Form {
                Section("Apple Watch") {
                    Label("在手表打开 Assistant", systemImage: "applewatch")
                        .font(.headline)
                    Text("首页是高铁抢票倒计时。向右滑动打开总览，向左滑动或转动表冠浏览其他页面。轻点底部胶囊回首页，按住拖动快速选页。")
                    Text("点开做饭或待办后，表冠切换到步骤或列表。关闭详情就能继续翻页。")
                }
                Section("表盘入口") {
                    Text("长按支持复杂功能的表盘，轻点「编辑」，为一个位置选取 Assistant 的「打开 Assistant」。也可以在智能叠放里添加。")
                }
                Section("配置地址备忘") {
                    TextField("modules.json 的网址", text: $configURLMemo)
                        .font(.footnote).autocorrectionDisabled().textInputAutocapitalization(.never)
                    Text("仅保存在这部 iPhone。请在手表首页右滑进入「设置」填写实际配置地址。在线配置可更新已有页面的内容和布局，新增功能需安装新版。")
                        .font(.footnote).foregroundStyle(.secondary)
                    Text("不要将取件码、位置或私人消息写入公开配置。取件码可直接在手表上录入。")
                        .font(.footnote)
                }
            }.navigationTitle("Assistant")
        }
    }
}
