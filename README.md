# 我的助理 · Apple Watch 容器 App

个人向助理容器：手表上装一个壳子，功能模块靠在线 `modules.json` 配置下发。
以后加模块不用重装 App——改配置推到 GitHub，手表打开 App 自动拉取。

- 你是 Windows、无 Mac：编译交给 GitHub Actions 免费 macOS runner，出未签名 IPA
- 签名安装在你 Windows 上用 AltStore + 免费 Apple ID 完成
- 免费签名 7 天过期，AltServer 同 Wi-Fi 自动续签

---

## 第一步：建 GitHub 仓库并上传

- [ ] 打开 github.com，登录（没有账号先注册，免费）
- [ ] 右上角 `+` → New repository，仓库名填 `watch-container`，选 Public，点 Create
- [ ] 把本项目所有文件上传到仓库根目录。两种方法选一：
  - 网页上传：仓库页 `Add file` → `Upload files`，把文件拖进去（注意 `.github/workflows/build.yml` 这个隐藏目录，网页拖拽可能漏掉，漏了就用 `Add file` → `Create new file`，文件名写 `.github/workflows/build.yml`，内容粘贴进去）
  - Git 命令行（Windows 装了 Git 的话）：`git init` → `git add .` → `git commit -m init` → 按仓库页提示 push
- [ ] 上传后打开仓库的 Actions 页签，看到 `Build unsigned IPA` 在跑，等它变绿（约 5–10 分钟）
- [ ] 点进这次运行，页面底部 Artifacts 里下载 `WatchContainer-unsigned-ipa`，解压得到 `WatchContainer-unsigned.ipa`

> 仓库必须是 Public，手表才能免登录拉 `modules.json` 的 raw 地址。
> 配置里不要放任何隐私内容。

## 第二步：Windows 装 AltServer + iPhone 装 AltStore

- [ ] Windows 上从 altstore.io 下载 AltServer（Windows 版），安装
- [ ] 同时需要 iCloud（苹果官网版，不要微软商店版）和 iTunes（苹果官网版），AltServer 靠它们和手机通信
- [ ] iPhone 用数据线连电脑，手机上点「信任此电脑」
- [ ] 系统托盘右键 AltServer 图标 → Install AltStore → 选你的 iPhone
- [ ] 弹出框里输入你的 Apple ID 和密码。**密码只输在你自己电脑的这个框里，不要发给任何人、不要发到聊天里**
- [ ] iPhone 桌面出现 AltStore 图标后：设置 → 通用 → VPN 与设备管理 → 信任你的 Apple ID 开发者证书
- [ ] iPhone 设置 → 隐私与安全性 → 开发者模式 → 打开（会重启一次）

## 第三步：签名安装容器 App

- [ ] 把 `WatchContainer-unsigned.ipa` 传到 iPhone（微信文件传输、iCloud、数据线都行）
- [ ] iPhone 打开 AltStore → My Apps → 左上角 `+` → 选这个 IPA
- [ ] 等它签名安装完成，桌面出现「我的助理」
- [ ] 打开一次 iPhone 上的「我的助理」，看说明页

## 第四步：装到手表 + 加小组件

- [ ] iPhone 打开 Watch App →「我的手表」往下翻到可用 App 列表 → 找到「我的助理」→ 点安装
- [ ] 手表上打开「我的助理」，先看到内置样品模块（抢票倒计时、护肤打卡等）
- [ ] 进 App 的「设置」，把配置地址改成你的仓库 raw 地址：
      `https://raw.githubusercontent.com/<你的GitHub用户名>/watch-container/main/modules.json`
      点「立即刷新」，状态显示「已更新到最新配置」就通了
- [ ] 长按表盘 → 编辑 → 滑到小组件页 → 点一个格子 → 选「我的助理」
      - 长条格：抢票倒计时（数字实时跳）
      - 圆形格：今日待办剩余数
      - 也可以在智能叠放（表盘下方的卡片叠）里加

## 第五步：7 天续签

- 免费 Apple ID 签名有效期 7 天，过期 App 打不开（数据不丢）
- 保持 Windows 开着 AltServer、iPhone 和电脑连同一 Wi-Fi，AltStore 会自动续签
- 忘了续、过期了：连上电脑打开 AltStore → My Apps → 点 App 旁边的刷新按钮即可

---

## 以后加模块（日常用法）

不用碰代码、不用重装：

1. 你跟 Muse 说想加什么（比如「加个记账计数」「加个图片卡片」）
2. Muse 改好 `modules.json` 发你，你上传覆盖仓库里的同名文件（网页编辑也行：打开文件 → 铅笔图标 → 粘贴 → Commit）
   - 如果以后你授权 Muse 直接推仓库，这步也省了
3. 手表打开「我的助理」，自动拉新配置，新模块直接出现；小组件跟着刷新

### modules.json 格式

```json
{
  "title": "我的助理",
  "widget": { "countdownModuleId": "rail-ticket", "checklistModuleId": "today-todo" },
  "modules": [
    { "id": "rail-ticket", "title": "抢高铁票", "icon": "tram.fill",
      "type": "countdown", "body": "说明文字",
      "targetDate": "2027-01-16T12:00:00+08:00" }
  ]
}
```

每个模块字段：`id`（唯一，本地状态按它存，改了等于新模块）、`title`、`icon`（SF Symbol 名）、`type`，其余按 type 取用：

| type | 用途 | 字段 |
|---|---|---|
| `text` | 文字卡片 | `body` |
| `image` | 网络图片 + 文字 | `imageURL`, `body` |
| `countdown` | 倒计时 | `targetDate`（ISO8601 带时区）, `body` |
| `checklist` | 勾选清单（本地存） | `items: [{id, title}]` |
| `counter` | 计数器（本地存） | `body` |
| `button` | 按钮 | `buttonTitle`, `action`, `actionValue` |
| `note` | 记事（语音听写，本地存） | `body` |

`button` 的 `action` 支持：`openURL`（actionValue 是网址）、`haptic`（震一下）、
`incrementCounter`（actionValue 是要 +1 的 counter 模块 id）。

`widget.countdownModuleId` / `checklistModuleId` 决定小组件显示哪个模块，改 id 就换内容。
未知 type 显示占位提示不崩溃——加新组件类型需要升级壳子重新走一遍打包安装。

---

## 已知风险与备选

1. **未签名打包**：CI 用 `CODE_SIGNING_ALLOWED=NO` 直接 build 后把 .app 塞进 Payload 打 IPA。
   正常情况下 watch App 会嵌在 `Payload/WatchContainer.app/Watch/` 里（CI 日志会打印检查结果）。
   如果某天 Xcode 版本变化导致 build 不嵌入 watch App，备选是改用 archive：
   `xcodebuild archive -archivePath build.xcarchive ...` 后从
   `build.xcarchive/Products/Applications/` 取 .app 同样打包。
2. **App Group 与免费签名**：工程声明了 App Group（App 与小组件共享配置缓存和勾选状态）。
   免费个人团队的 provisioning profile 可能不包含这个 entitlement，AltStore 签名时
   一般会剥掉不支持的 entitlement 后继续装（装得上），但这样 App 和小组件就共享不了数据：
   小组件读不到在线配置缓存和勾选状态，会显示内置样品（抢票倒计时仍准，
   圆形待办数会显示总数而非剩余数）。App 本体功能不受影响。
   如果 AltStore 直接报错装不上，把三个 `.entitlements` 文件里的
   `com.apple.security.application-groups` 删掉、重新推仓库出包再装。
3. **小组件刷新**：内容变化靠系统刷新预算（约十几二十分钟一次）或打开 App 时主动刷新；
   倒计时数字由系统计时文本实时跳，不受刷新预算影响。
4. **bundle id 占位**：`com.zhen.watchcontainer`。要改的话同步改 `project.yml`、
   `Shared/ConfigStore.swift` 的 `appGroupId` 和三个 entitlements 文件里的 group id。
5. 本项目代码在 Linux 上编写、未在本机编译验证（无 Swift 工具链），
   第一次 CI 构建就是第一次真编译；如果 Actions 报错，把日志发给 Muse 修。

## 正式版（v2，2026-12-31）
十页：负一屏 / 抢票倒计时（雪夜高铁彩绘）/ 护肤打卡 / Codex / 快捷按钮 /
取快递 / 天气 / 说给 Muse / 做饭 SOP / Muse 待办。
在线更新：modules.json 带 version+changelog，三种模式（自动/手动确认/混合，默认混合），
负一屏可检查更新，结构变化在手动/混合模式下等确认；离线用缓存。
小组件：抢票倒计时（圆形/长条/角落/内联）、待办（圆形/长条）、护肤环、Codex 角落，
点小组件深链进对应页。Siri：打开待办 / 说给 Muse / 抢票倒计时。
双向通道：按钮与语音经 GitHub Issue 发出，token 在手表设置里自己填（不硬编码）；
没填 token 时动作进本地队列。Live Activities 本版未包含（二期，需 iOS 小组件扩展 target）。
