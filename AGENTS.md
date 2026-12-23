# LxMine 项目开发、架构与发布总规矩（全端铁律）

> **公开构建范围**。公开版仅包含华为音乐的离线接口，未安装模块时不收集华为账号和密码，不连接华为音乐服务。涉及华为音乐私有实现的开发任务须暂停并请求所有者单次授权。禁止在聊天中索取密码、上传原始资料、将私有实现或解锁后的工作目录提交到 Git。其他功能使用公开版开发和测试。 下文的完整功能说明仅用于兼容性对照。

> 沉淀自 LxMine 从 `v0.1.0` 至 `v1.4.0` 全历程的架构定案与踩坑经验。  
> **所有在本仓库工作的 Agent、子 Agent 与协作者必须无条件遵守以下十二条铁律，违者视为验收失败。**

---

## 铁律一：先全量开发与本地自检，交由用户个人测试，未经明确指令严禁对外推送

- **云端开发与分支分工**。日常开发、修复和自动化测试以 Codex 云端的 `dev` 分支为准，`main` 保留正式稳定版本。本地 D 盘用于真机调试、签名、打包和备份。每次推送仍须用户明确授权，授权同步 `dev` 仅限该次源码同步，不包含合并到 `main`、发布或更新官网。公开分支严禁提交密钥、签名材料、账号数据、私人音源、设备截图或构建产物。

- 必须把当次所有需求全部开发、全端对齐并通过本地测试/构建自检后，**仅在本地产出安装包或推送安装到用户个人设备**（Windows 本机、`adb` 设备、`hdc` 手机或平板，及后续苹果端测试设备）供**用户亲自测试**。
- **在用户实测确认无误并明确下达“推送 / 发布”指令之前，绝对禁止执行以下任何对外操作**：
  - 禁止 `git push`（任何分支或 tag，包括 `main` 与 `gh-pages`）；
  - 禁止 `gh release create / upload / edit` 操作 GitHub Releases；
  - 禁止运行 `scripts/publish-website.ps1` 或更新线上更新清单推送给外部用户；
  - 禁止向华为开发者中心（AppGallery Connect）上传软件包或提交邀请测试审核。
- **发版先后顺序**：涉及鸿蒙应用市场邀请测试版本更新时，先由用户确认并提交 AGC 邀请测试；**待 AGC 审核通过、拿到新版邀测链接后**，再统一推送 GitHub Release 与更新官网，避免线上邀测链接错版或断档。

---

## 铁律二：多端更新通道严格物理隔离，杜绝跨端串推与更新死循环

当用户明确批准对外发布时，各端更新链路必须物理隔离、互不污染：

1. **鸿蒙 Store 邀测版（`com.lxmine.player`）**：应用内**移除「检查更新」入口与静默检测逻辑**，版本更新统一由华为应用市场 / AGC 邀请测试分发（外部官网与邀测清单仍独立维护 `store-release.json`，绝不接 GitHub 安装包或其他端补丁）。
2. **鸿蒙 HiCar 版（`cn.migu.music`）**：仅走 `harmony-hap-release.json`（仅校验 `.hap` 资产）。
3. **Android 端（`com.lxlia.player`）**：仅走 `android-release.json`（仅校验 `.apk` 资产）。
4. **Windows 端（`com.lxlia.player`）**：仅走 `windows-release.json`（仅校验 `.exe` 资产）；安装及静默更新必须写入已安装资产 SHA-256 回执并预填 NSIS `/S` `InstallLocation`，严禁出现重复弹窗的更新死循环。
5. **后续苹果端（iOS / iPadOS / macOS）**：接入后同样必须使用各自独立分发/更新通道（如 App Store / TestFlight 或独立 `macos-release.json`），绝不得与 Windows、Android 或鸿蒙通道交叉污染。

- 全端支持同版本热修补丁检测（结合版本与资产哈希/构建标识），但任何单端补丁绝不得触发其他端误推送或跨端串推。

---

## 铁律三：全端严格统一、鸿蒙 PC 与 Windows 对齐，以及苹果全生态对标鸿蒙铁律

- **无特殊说明即全端统一**：任何功能新增、Bug 修复、接口兜底、文案提示、设置分组与交互改动，只要用户未明确指定单端生效，必须在当前全部端——**Windows（`apps/desktop`）**、**Android（`apps/android`）**、**HarmonyOS（`apps/harmony`，含手机 / 平板 / `2in1` PC / HiCar / Store）**（及后续接入的 **Apple 苹果端：iOS / iPadOS / macOS**）同步完成并验证。
- **共享运行时与视觉层同步**：修改共享逻辑或舞台代码（`lx-discovery`、`lx-playlists`、`host.js`、`mine-stage`、`folia-stage`、`plain-stage`）后，必须同步到所有端对应目录，严禁只修一端遗漏其余端。
- **桌面形态双向强对齐（鸿蒙 PC `2in1` ↔ Windows ↔ 未来 macOS）**：
  - 在三端统一基础上，**鸿蒙 PC（`2in1`）必须与 Windows 端保持桌面级体验严格对齐**（后续 macOS 同样按此桌面基准对齐）：涵盖桌面歌词（多行/字体/颜色/锁定穿透/拖动缩放与位置持久化）、壁纸/桌面沉浸模式、宽屏列表行内直接操作、右键上下文菜单（替代移动端长按）、桌面音量调节、宽屏分栏与窗口化响应布局。
  - 仅操作系统底层专属能力保留合理平台边界：Windows 独有系统托盘、开机自启与 Wallpaper Engine 共存宿主；macOS 独有菜单栏/Dock 集成；移动端独有 HiCar 车机、智感握姿与低延迟耳返——上述专属能力不得在无系统支撑的端强加无效开关，非底层差异一律对齐。
- **后续苹果端开发铁律（iOS / iPadOS / macOS 对标对应鸿蒙设备，只换苹果原生液态玻璃控件）**：
  - **设备形态一一对标**：
    - **iOS（iPhone）↔ 鸿蒙手机**：导航结构、融合首页、快捷胶囊、底栏方向折叠、固定式独立页与「上模糊、下穿透」、播放详情横屏沉浸与双指手势、设置分组及文案流程完全一致；
    - **iPadOS（iPad）↔ 鸿蒙平板**：横竖屏宽屏适配、居中弹出独立页（最宽 580pt）、4 列曲库拼贴与板块网格、不锁方向策略、宽屏分栏底栏完全一致；
    - **macOS（Mac）↔ 鸿蒙 PC（`2in1`）& Windows**：桌面歌词、壁纸模式、宽屏行内操作、右键菜单、桌面音量与窗口化交互完全对齐。
  - **只换原生材质与控件，严禁擅自改版**：苹果端仅将交互控件与玻璃材质切换为**苹果原生 Liquid Glass（SwiftUI 原生液态玻璃控件/材质及原生按压形变反馈，低版本按规范平滑降级）**；页面信息架构、组件构成、歌曲行、顶栏几何、曲库时刻拼贴、独立页「上模糊、下穿透」、3D 舞台与局域网同步协议（兼容 `ios` / `ipados` / `macos` 标识）全部严格对齐既有鸿蒙基准，**严禁借开发苹果端私自改版或增删 UI 元素**。
- **严禁擅自改版或私加 UI 元素**：以鸿蒙端及 `docs/MOBILE_PC_PARITY.md` 为唯一视觉基准，严禁在任意端私自增加额外按钮、标题下多余卡片、重复顶栏管理球或不一致的列表/横滑卡片样式：
  - 全场景歌曲列表统一复用唯一 `SongRow` / `songRow` 与 `SongListTools` / `createListBar`（禁止自造第二套歌曲行或列表工具条，来源标注统一使用封面右上角平台角标，禁止文字平台小胶囊）；
  - 二级及以下页面顶栏统一 `PageHeader`（38vp 材质球 / 28sp 标题 / 12sp 副标题，视觉球顶 `statusInset + 6vp`；歌单库首页操作球严禁泄漏到任何二级页）；
  - 曲库顶部提供与首页胶囊一致的 6 平台筛选栏（`LM` / `华为音乐` / `QQ 音乐` / `网易云` / `酷狗` / `酷我`），**默认以常规列表形式展示**，并支持自由切换为单次持久化随机种子的时刻相册式 Bento 拼贴（右上角提供「随机排列」与视图切换）。

---

## 铁律四：独立页固定交互与「上模糊、下穿透」视觉铁律

- **独立页弹出即固定，严禁整页拖拽抽搐**：
  - Android 端**永久禁止使用 Material 3 `ModalBottomSheet` 与独立系统 `Dialog` 窗口**（会隔断 `LocalBackdrop` 变成不透明实心块，且 `AnchoredDraggable` / `verticalScaleUp` 会导致列表上滑撞顶抽搐）。
  - 所有独立页与对话框必须通过主窗口根宿主 `GlassModalHost` 渲染固定式半透毛玻璃 `GlassSurface(tone = GlassTone.Menu, nested = true, floating = true)`：入场后容器位置完全锁定，仅允许内部列表/表单滚动；内部禁用 Android 12+ 拉伸过滚（`LocalOverscrollFactory provides null`）。
  - 锚点/下拉毛玻璃菜单由位于 `GlassModalHost` 之上的 `GlassOverlayHost` 承载（如「选择动效」「音质」「行长按菜单」），不被独立页裁切且返回键优先收起菜单。
- **「上模糊、下穿透」视觉规范**：
  - 主页面、板块详情、歌曲评论及所有大型独立页（播放队列、更多、耳返监听、音效、批量下载、排序、编辑歌单、切换歌曲平台、自定义封面、本地扫描等）**只允许顶部悬浮标题区下方做单向渐进模糊**（鸿蒙 `linearGradientBlur`，Android `topProgressiveFade` + 轻盈 `TopProgressiveBlur`）。
  - **严禁在页面或独立页底部叠加模糊遮罩或深色暗幕**，内容必须通透直达底部/底栏（下穿透）；顶部也不得使用重度不透明色块压黑画面。
- **子独立页返回闭环与可点击性**：
  - 从父独立页进入子独立页（如 `播放队列 → 播放队列排序 / 切换歌曲平台`、`更多 → 音效 / 定时关闭`）必须先收起父页并记录 `returnSheetAfterSub`，子页完成、取消或按返回键后自动回到父页，严禁双层独立页堆叠或返回键失效。
  - 鸿蒙全屏浮层根节点**禁止** `HitTestMode.Block`（会阻断子节点点击/拖动）；菜单内开启全屏浮层必须等菜单收起后再触发。
- **深浅色全域自适应**：
  - 所有卡片、胶囊、输入框、滑块轨道、边框、分割线与选中态文字/图标必须走深浅色自适应语义色（Android 使用 `Theme.kt` 语义 token，鸿蒙使用资源色），严禁浅色模式硬编码白色低透明底；需要按 `ON_ACCENT` 着色的单色图标（如 `chip_*_on.svg`）严禁列入 `MULTICOLOR_ASSET_ICONS`。

---

## 铁律五：已标定液态玻璃与按压形变核心实现红线

- 未经用户明确要求，**绝对禁止改动**以下已真机标定并受门禁保护的核心材质与形变实现：
  - **Windows**：`apps/desktop/renderer/material.js`、`apps/desktop/renderer/popup-motion.js`、只读门禁基线 `releases/windows/runtime/bundle-eef7f60599fed7cb` 及 `qa/material/*` 门禁阈值与基准；
  - **HarmonyOS**：`apps/harmony/entry/src/main/ets/components/MaterialControls.ets`（保持官方 `systemMaterial` 上伸 16vp 补偿、`applyShadow: false`、可见图标置于承载材质组件内部、隐藏导航/沉浸控件使用 `BLOCK_DESCENDANTS` 退出命中树）；
  - **Android**：`apps/android/app/src/main/java/com/lxlia/player/ui/Glass.kt`（保持普通控件 1.03× 微放大、Android 13+ 折射滑块/导航水球 1.45× 弹性折射、Android 12 及以下稳定降级）；
  - **后续 Apple 端（iOS / iPadOS / macOS）**：交互控件与玻璃层统一采用苹果原生 Liquid Glass（SwiftUI 原生液态玻璃体系），严禁魔改自绘假毛玻璃替代原生控件，且界面结构不得偏离对应鸿蒙形态。
- Windows 侧每次构建安装包前，必须在无其他重负载并发的情况下**单独运行 `npm run test:material` 并通过**，禁止跳过门禁或降低阈值。

---

## 铁律六：坐标单位统一、横竖屏切换与滚动性能铁律

- **严禁混用 `px` 与 `dp / vp`**：
  - Android 端所有 `ScrollState.value`、`positionInParent().y`、`firstVisibleItemScrollOffset` 传入 ViewModel 计算锚点、快捷胶囊高亮、搜索条收起或底栏折叠前，**必须除以 `LocalDensity.current.density` 转为 `dp`**；调用 `scroll.animateScrollTo(...)` 时再乘回 `density`。
  - HarmonyOS 端 `getRectangleById` 返回值必须经 `px2vp` 换算后再用于滚动与命中判断。
- **横竖屏与沉浸切换丝滑无闪断**：
  - 播放详情展开时保留主页面状态树不销毁，Android 隐藏期间跳过主页面离线重排；唯一常驻底栏 `DockLayer` 在首页/二级页/搜索/详情/横竖屏间永不重建，视口宽高或横竖屏变化时直接 snap 落位避免拖尾。
  - 缓存的非活跃歌词/舞台 Web 层必须退出原生触摸命中（鸿蒙 `Hidden`，Android 移出命中区）；Android 歌词 `WebView` 必须直接作为兄弟节点绘制，禁止放入玻璃 `layerBackdrop` 录制层。
  - 沉浸态进出与双指手势仅作用于播放详情，退出详情立即恢复可见态，绝不把隐藏状态泄漏回首页/曲库/设置。
- **滚动零掉帧**：
  - 首页网络刷新结果先入待应用队列，仅在停止滚动空闲后且内容签名变化时静默替换，禁止滚动中整树重建或套 `animateTo`；
  - 播放进度更新按页面节流（列表页 1s、播放详情页 200ms）；播放快照按引用缓存队列 JSON，禁止每秒反复序列化大歌单；
  - 移动端滚动列表统一隐藏系统滚动条。

---

## 铁律七：3D 舞台、歌词引擎与音频/网络可靠性铁律

- **舞台与歌词一致体验**：
  - 动效与无动效歌词共享逐字时间轴、连续滚动轨迹、翻译/罗马音对齐；浅色模式保持高对比清晰字形，禁止在浅色播放页叠整屏增白雾层。
  - WebGL 舞台（含 Sonic Workshop、MineRadio、Folia）须维持 120Hz 平滑步进、移动端 DPR 像素预算、视口/方向变化时强制重同步 `viewport/scissor` 与 `ResizeObserver` 唤醒，防止二次切入冻结。
- **音频与公共接口兜底**：
  - 在线播放默认启用全导入音源并发竞速，并在试听截断或坏链时自动跨源/跨平台兜底恢复；大歌单导入与搜索按平台协议有界分页完整拉取，离开页面立即递增代次 token 作废过期请求。
  - 移动端 `LxHost` 网络代理转发网易云、QQ 等接口时必须保留 `Content-Type`、重定向 `Location` 与合规浏览器 `User-Agent`（禁止泄露 `okhttp` UA 或误走触发验证码的接口路径）。
  - 翻译/罗马音与平台公开数据均以真实数据源为准，禁止伪造假内容；启动默认恢复上次歌曲与进度但保持暂停（仅用户开启「启动时继续播放」时自动播放）；UI 错误提示一律转为清晰中文提示，严禁向用户暴露堆栈或底层英文异常码。

---

## 铁律八：华为音乐与多平台账号接入、零内置第三方音源与隐私红线

- **华为音乐可选接口与五平台账号会员优先竞速及双向同步**：
  - 全端统一提供「音乐平台账号」中心，按固定顺序排列五平台：**华为音乐 → QQ 音乐 → 网易云音乐 → 酷狗音乐 → 酷我音乐**（全平台采用官方内置网页登录 + Cookie 兜底，已彻底移除失效的网易云扫码登录）。
  - 公开版仅包含华为音乐的离线接口，未安装模块时不收集华为账号和密码，不连接华为音乐服务。涉及华为音乐私有实现的开发任务须暂停并请求所有者单次授权。禁止在聊天中索取密码、上传原始资料、将私有实现或解锁后的工作目录提交到 Git。其他功能使用公开版开发和测试。
  - 按「**会员账号优先 + 无会员/受限时与已导入音源并发竞速无缝切换**」策略播放；严禁逆向第三方应用、硬编码/泄露私钥、伪造会员状态或解密受保护音频流；登录凭证与同步数据仅保存在本机，不自建第三方自有账号体系。
- **严禁预置第三方非官方音源脚本**：所有对外分发包（Store `.app`、HiCar `.hap`、Android `.apk`、Windows 安装/便携包及后续苹果端 `.ipa` / `.dmg`）**严禁打包任何第三方音源脚本或种子文件**（`sources/`、`dev-source.js`、`lx-sources-default.json`、`private-test-sources.json`）。每次打包完成后必须执行压缩包资产审计，确认 **`BadSources = 0`**。
  - 仅个人私测包允许显式指定 `-Plxmine.privateTestSources=<本机快照>` 注入，且绝不覆盖用户已有/已删源，严禁流入任何对外产物。
- **零追踪与隐私保护**：全端不集成任何统计、广告或第三方崩溃上报 SDK，除用户主动授权的音乐平台本机会话外，歌单/音源/设置仅存本机或局域网点对点直连同步。
- **鸿蒙 Store 审核红线**：`com.lxmine.player` Store `.app` 包必须按 `buildMode=release`、`debug=false` 构建签名，设备类型仅限 `["phone","tablet","2in1"]`，自动剥离 `car` 与 `ACCESS_CAR_DISTRIBUTED_ENGINE` 权限，并隐藏全部车机 HiCar 入口与连接通知。

---

## 铁律九：版本同步、固定工具链与构建验真铁律

- **全端版本严格同步**：每次发版同步升级版本号——Windows `apps/desktop/package.json`、Android `apps/android/app/build.gradle.kts`（`versionName` / `versionCode`）、HarmonyOS `apps/harmony/AppScope/app.json5`（`versionName` / `versionCode`，AGC 要求每次提交 `versionCode` 严格递增），以及后续苹果端（iOS / iPadOS / macOS 的 `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION`）。
- **固定工具链与构建验收**：
  - **Android**：必须显式使用 **JDK 21**（`D:\Program Files\Java\jdk-21.0.9+10`）+ Gradle `8.14.3`（禁用 Java 25），通过单测与 `assembleRelease` 后执行 `zipalign` + `apksigner sign` + `apksigner verify --verbose`（v2/v3 签名通过）。
  - **HarmonyOS**：Store 包用 `scripts/build-store.ps1 -ReleaseSigning` 并校验 `.app` 内 `bundleName` / `deviceTypes` / 车机权限 / `buildMode` / `debug` / `BadSources=0`；HiCar 包用 `scripts/build-hicar.ps1`；真机验证同步覆盖已连接手机与平板。
  - **Windows**：先独占通过 `npm run test:material`，再执行 `npm run build:win`，并用 PowerShell 7 运行 `scripts/publish-local-runtime.ps1` 发布到固定运行目录并更新桌面快捷方式（绝不直接从临时 `dist` 运行，也不让快捷方式每次解压 Portable）。
- **脚本与声明严谨**：PowerShell 脚本调用外部原生命令后必须显式检查 `$LASTEXITCODE` 防止失败被静默吞掉；未连接实机验证的硬件能力（如实车 HiCar、折叠屏实体铰链）必须如实写明验证边界，严禁虚报验收结果。

---

## 铁律十：工作区整洁与规范持续维护

- 每次打包与本地验证完成后，**必须及时清理所有临时构建目录**（`apps/android/build`、`apps/android/app/build`、`apps/desktop/dist`、`apps/harmony/build`、`apps/harmony/entry/build` 等），保持仓库干净。
- 严禁污染或删除只读基线目录与回归证据；后续新增或变更任何跨端重要约定，必须同步更新本文件（`AGENTS.md`）与 [docs/MOBILE_PC_PARITY.md](docs/MOBILE_PC_PARITY.md)。

---

## 铁律十一：全端按钮沉浸材质统一与页面/步骤切换动画铁律

- **会员与音质刷新**。音质刷新按钮独立放在选择胶囊左侧，下拉项只放音质档位。忽略未生效和已失效的订阅，普通音乐会员及以上可选 Hi-Res，超高清和空间音频仅在明确识别超钻后提供。五平台以已核实且有效的权益和实际播放通道决定音质，刷新不切歌、不覆盖音质偏好，实际返回的音质与所选档位分开显示。
- **华为空间音频与本机音效互斥**。仅对当前媒体输出检查[适配耳机](https://consumer.huawei.com/cn/support/content/zh-cn15902980/)，移动端还要确认系统空间音频已启用。无法确认时提示佩戴指定耳机，保留原选择。选中华为空间音频时切回原声并保留自定义均衡器数据。开启 LxMine 空间音频或 3D 环绕、切换到不支持的输出时，华为音质回到无损 SQ（按有效权益限制），其他分源保持原值。超高清响应附带试听区间时，须排除明确试听标记，并以文件实际字节数唯一匹配曲目的完整 FLAC 档位表，无法核实时继续按原规则回退。高档请求降级时保留可播放结果并继续检查更高候选，不能把普通无损标为[华为原版的 AI 超高清增强](https://consumer.huawei.com/cn/support/content/zh-cn16011173/)。
- **接续提示按设备保存**。全端仅在「设置 → 局域网同步 → 跨设备接续播放」集中提供提醒开关和模拟岛校准。手机、平板默认使用模拟岛，Android 可选「原生灵动岛优先」，鸿蒙可选「系统通知」。仅使用系统允许的场景，未获支持时使用一条可操作系统通知，通知被禁用时回到应用内模拟岛。禁止把接续邀请伪装成本机播放、下载或导航。校准预览不得发送系统通知。Windows 和鸿蒙 2in1 仅提供模拟岛。

- **图标必须随按钮一起形变**。按下、拖动、松开或取消时，按钮图标与可交互的材质层必须共用位移和缩放。禁止在空按钮外叠加独立图标或重复缩放图标。收藏的空心与实心两态都要验证，保留实心 SVG 原色。鸿蒙圆形按钮执行 `node --test qa/harmony/button-content.test.cjs`，Windows 拖动验证执行 `node apps/desktop/tests/player-navigation-smoke.cjs`。

- **返回键与圆球操作按钮强制复用同一沉浸光感材质实现，严禁手搓平底/文字返回键**：
  - **HarmonyOS**：所有二级页、浮层与多步骤独立页（含 `PageHeader`、`AddToPlaylistSheet`、评论页、板块详情、设置子页等）的返回按钮必须直接复用 `MaterialBall({ icon: $r('app.media.ic_back'), diameter: 38, symbol: true, ... })`（自带 `Navigation` 标题宿主 + 16vp 材质上伸空间，承载容器须设 `.clip(false)` 避免裁切光感）；独立页右上角「关闭 / 完成」统一使用 `ButtonStyleMode.TEXTUAL` + `uiMaterial.Material.empty` + `.attributeModifier(musicButtonPress)`；所有可点按钮统一具备按压缩放反馈。
  - **Android**：所有二级页与多步骤独立页返回按钮必须直接复用 `MaterialIconButton(icon = "ic_back.svg", diameter = 38.dp, ...)`（与 `PageHeader` / `AppHeader` 同源液态玻璃与 1.03× 按压形变），配合 `AnimatedVisibility` 弹簧显隐；严禁使用扁平 `Box` + `Text("‹ 返回")` 替代；独立页右上角文字按钮统一使用 `SheetHeaderTextAction`，列表/卡片可点控件统一挂 `.pressDeform()`。
  - **Windows**：所有返回按钮与顶栏圆球必须直接复用 `iconButton('back', ...)`（`<button class="icon-btn glass light">` + `ic_back` SVG），享受 `material.js` 动态指针光感折射及与 `#back-btn` 同款的 `.back-off` 弹簧展开/收拢，并在显隐后调用 `window.LxGlass?.refresh?.()` 刷新光学表面；严禁手搓普通文字返回按钮。
  - **后续 Apple 端（iOS / iPadOS / macOS）**：全部返回键与圆球动作统一使用苹果原生 Liquid Glass 圆形导航控件，严禁混用无材质文字按钮。
- **全应用页面、子页、页签与多步骤独立页切换必须平滑过渡，严禁生硬瞬切**：
  - **一级 Tab 切换**：统一使用轻位移 + 淡入淡出弹簧过渡（HarmonyOS `TransitionEffect.OPACITY + translate({ y: 16..18 })`；Android `AnimatedContent` 纵向弹簧 + 淡入淡出；Windows `.view-in` / `transitionView`）。
  - **二级详情页 / 搜索与实体详情 / 歌单与下载 / 设置子页**：统一使用方向性水平滑动 + 淡入淡出（前进右进左出、返回左进右出；HarmonyOS `TransitionEffect.OPACITY + translate({ x: 24..42 })` + `curves.springMotion(0.36..0.46, 0.84..0.94)`，Android `AnimatedContent` 方向性 `slideInHorizontally + fadeIn`，Windows `transitionView` / `.view-in`）。
  - **多步骤独立页（如「添加到歌单」先选平台 → 再选歌单）与平台页签内容区（如「音乐平台账号」多平台切换）**：必须带方向性滑动 + 淡入淡出过渡，**严禁裸 `if/else` 替换节点或直接清空 `textContent` 生硬跳变**；且首次打开独立页第一步须保持静置（`IDENTITY`），仅在步骤实际推进/回退时触发方向动画。
  - **歌曲行内四项核心按钮直出不折叠**：全端常规歌曲列表行内直接并排展示 `下载`、`喜欢`、`下一首播放`、`添加到歌单` 四个核心按钮（移动端及窄窗不再把「添加到歌单」折入展开箭头）；仅在具备「切换歌曲平台 / 移除」额外操作的编辑态歌单与播放队列中按需显示扩展入口。
  - **灵动岛物理挖孔对齐、动效基准与缩小态可调设置**：全端统一 `500ms cubic-bezier(0.34, 1.38, 0.64, 1.0)` 涌出/展开与 `380ms cubic-bezier(0.24, 1.0, 0.38, 1.0)` 收拢/吸回；移动端必须读取真实硬件镜头坐标（HarmonyOS 始终以 `display.getDefaultDisplaySync().getCutoutInfo().boundingRects` 扣除窗口偏移为准；Android 12+ 优先 `DisplayCutout.cutoutPath` 裁剪顶部带并扣除 `getLocationOnScreen`），以物理镜头圆心同心对齐并保留适度黑边容错（`compactH ≈ lensH + 9`，居中挖孔 `compactW ≈ lensW + 96`、左右偏置挖孔 `compactW ≈ lensW + 76`）；缩小态所有内容（封面、音波条与描边外框）必须严格落在胶囊水平中轴线上且描边不挤压内容高度，**左/右偏置摄像头侧作为纯黑端点绝不放置内容，全部内容统一收敛在非摄像头一侧**；全端设置提供「灵动岛缩小态调节」（`自动/左/中/右`停靠位置、横向长度、纵向宽度、水平/垂直位置微调、单机实时校准预览、单项重置图标与一键「恢复默认」按钮），参数按设备本机持久化。

---

### v1.4.3 跨端补充约定

- Windows 全屏页面顶栏统一复用 `--page-top`、`--page-edge` 和 `--page-control`。返回、锁定、搜索与其他同排按钮不得进入窗口拖动区。Android 与 HarmonyOS 顶栏圆球采用 38dp/vp，顶部为状态栏下 6dp/vp，左右常规 20、宽屏 32，避开侧边安全区。
- 本地需要清理测试缓存与过期运行副本时，使用 PowerShell 7 运行 `scripts/clean-local-snapshots.ps1` 预览，加 `-Execute` 才执行。保留截图、报告、只读材质基线和所有仍在使用的运行目录。

- 三端从「设置 → 关于 → LxMine」进入「关于 LxMine」，软件介绍与开发者信息分开显示，GitHub 指向项目仓库 https://github.com/YuriLin1028/LxMine 。搜索历史支持单删和批量管理，统一复用原有页面导航及动效。
- 播放页「随心听」胶囊跟随返回键，窄屏优先压缩间距和标识，无需另起一行。随心听入口用播放器图标，锁只用于锁定。iPod 转盘默认调音量，长按中键或点模式名循环切到进度、切歌。切歌每次松手最多一首，锁定、取消或曲目变化均不得误操作。
- 音质入口统一按当前源和会员权益过滤，下载以文件头校验格式、位深与时长，不能单凭码率升级音质。酷狗封面优先采用相同文件标识的版本。
- 「同步听歌时长到原平台」只对当前曲目所属的已登录 QQ 音乐或网易云音乐账号提交。累计实听满 30 秒或实听满 15 秒后自然结束，同一次播放最多提交一次。不得向合并曲目的其他版本重复提交，不得以推荐算法阈值或整曲时长代替实听时长。详见 [跨端清单](docs/MOBILE_PC_PARITY.md)。

## 铁律十二：「官方多平台 + 第三方导入音源」双轨架构与新增官方平台全端接入铁律

LxMine 采用 **「官方直连多平台 + 用户自导入第三方音源」** 双轨架构：
- **当前官方直连五平台（固定默认顺序）**：`hw`（华为音乐）→ `tx`（QQ 音乐）→ `wy`（网易云音乐）→ `kg`（酷狗音乐）→ `kw`（酷我音乐）；加上本机域 `lm`（LxMine 本地歌单/自建曲库）与用户自主导入的第三方脚本音源 `sources`（对外安装包严格满足 `BadSources = 0`）。
- **核心架构原则**：官方平台负责「本人账号登录、真实会员权益识别、曲库/收藏/歌单/最近播放双向同步、发现/搜索/榜单/评论/歌词元数据与会员优先官方播控」；第三方导入音源作为独立竞速轨，在未登录、非会员或官方受限曲目时与官方链路并发竞速无缝兜底，且**音质选项严格按当前实际生效的平台/源隔离，绝不跨平台混选串源**。

**凡未来新增第 6 个及更多官方平台（记作新平台 `<pid>`），必须按以下 9 大模块在 Windows / Android / HarmonyOS（及后续 Apple 全端）逐项全量接入，缺一不可：**

| 序号 | 接入层级 | 必须同步覆盖的功能点 | 三端核心落地位置 |
| --- | --- | --- | --- |
| **1** | **平台标识、排序与视觉图标** | 统一平台短码 `<pid>`、中文显示名、固定排序数组、封面右上角角标映射（`sourceBadge` / `srcBadge`，禁止文字小胶囊）、256×256 圆角方形官方图标资产 | Win：`app.js`（`ACCOUNT_PLATFORM_ORDER` / `ACCOUNT_PLATFORM_INFO` / `BADGE_SOURCE_FILES`）+ `public/lxmine/logo-<pid>.png`<br>Android：`AppViewModel.kt` / `Theme.kt`（`ACCOUNT_PLATFORM_ORDER` / `accountPlatformName` / `sourceBadge`）+ `assets/ic_src_<pid>.png`<br>Harmony：`Theme.ets` / `LibraryView.ets` / `AlignedSettings.ets`（`ACCOUNT_PLATFORM_ORDER` / `LIBRARY_PLATFORM_TABS` / `sourceBadge`）+ `resources/base/media/ic_src_<pid>.png` |
| **2** | **设置 → 音乐平台账号中心** | 顶部横向无遮罩自适应平台胶囊栏（含 VIP/在线状态圆点）、官方内置网页登录 + Cookie 兜底（禁止不可靠扫码）、会员状态探测与刷新、本机私有沙箱凭证加密存储、独立 4 项同步开关（收藏歌曲 / 自建与收藏歌单 / 最近播放 / 登录后自动同步）、退出清理会话 | Win：`desktop/platform-accounts.cjs`（或专属直连服务）+ `desktop/lxmine-ipc.cjs` + `app.js` `renderAccountsSettings`<br>Android：`lx/PlatformAccountsService.kt` + `ui/ActionsAccounts.kt` + `ui/SettingsPage.kt`（`AccountsPlatformChips` / `AccountsSettingsPanel`）+ `ui/AppSheets.kt`（网页/Cookie 登录页）<br>Harmony：`services/PlatformAccountsService.ets` + `components/AlignedSettings.ets`（`AccountsPlatformChipsBar` / `accountsPanel`）+ `components/PlatformWebLoginSheet.ets` + `pages/Index.ets` |
| **3** | **曲库分栏、双向同步与合并策略** | 曲库顶部平台筛选胶囊栏（`lm + 全部官方平台`）、未登录引导登录卡片、云端「我喜欢 / 自建歌单 / 收藏歌单 / 最近播放」拉取与增量刷新、全局「合并收藏 / 合并最近播放」开关支持、分开收藏时「选择收藏位置」多平台弹窗、收藏/增删歌单/歌单增删曲目全量云端双向写回 | Win：`desktop/platform-accounts.cjs` + `desktop/lxmine-ipc.cjs` + `app.js`（`renderLibrary` / `platformOfPlaylist` / 收藏弹窗）<br>Android：`ui/Pages.kt`（`LibraryPlatformChips` / `LibraryPage`）+ `ui/ActionsAccounts.kt` + `ui/ActionsLibrary.kt` + `ui/AppSheets.kt`<br>Harmony：`components/LibraryView.ets`（`LIBRARY_PLATFORM_TABS` / `libraryPlaylistOwner`）+ `pages/Index.ets` |
| **4** | **「添加到歌单」两步独立页** | 第一步平台列表（`lm` + 已登录或有歌单的官方平台）→ 第二步该平台全部非收藏歌单（严格过滤 `isFavorite` / `:fav` / `:recent` / `local`），带沉浸光感返回球与方向性过渡动画，添加成功后触发该平台云端双向同步 | Win：`app.js`（`isAddTargetPlaylist` / `openAddMenu`）<br>Android：`ui/AppSheets.kt`（`AddToPlaylistSheetContent` / `addToPlaylistPlatformName` / `addToPlaylistPlatformIcon`）+ `ui/ActionsPlayback.kt`<br>Harmony：`components/AddToPlaylistSheet.ets` + `pages/Index.ets` |
| **5** | **搜索与发现首页 / 榜单 / 板块** | 搜索页「平台」下拉选项（聚合 + 各官方平台 + 对应音源）与类型路由（单曲 / 歌单 / 专辑 / 歌手）、发现首页推荐流/榜单/分类板块聚合与去重、实体详情页拉取（歌单/专辑/歌手全部歌曲有界分页）与按链接/ID 导入歌单 | Win：`desktop/lx/catalogue.cjs` + `desktop/lx/playlist.cjs` + `desktop/lxmine-ipc.cjs` + `app.js`<br>Android：`lx/SearchApi.kt` + `lx/CatalogueApi.kt` + `lx/HomeFeedApi.kt` + `ui/ActionsHome.kt`<br>Harmony：`services/SearchApi.ets` + `services/CatalogueApi.ets` + `services/HomeFeed.ets` + `pages/Index.ets` |
| **6** | **播放竞速、分源音质与歌词/评论** | 纳入「会员账号优先 + 无会员/受限时与第三方导入音源并发竞速」播放管线；音质列表与分源偏好设置（`qualityPrefs`）严格按平台/源键隔离，禁止同名音质跨平台误跳；接入该平台真实封面、逐字歌词/翻译/罗马音与热门/最新评论 | Win：`desktop/lxmine-ipc.cjs` + `app.js`（播放页音质菜单 & 设置分源音质）<br>Android：`lx/LxEngine.kt` + `ui/ActionsPlayback.kt` + `ui/PlayerMoreSheet.kt` + `ui/SettingsPage.kt`<br>Harmony：`services/QualityCatalog.ets` + `components/PlayerMoreSheet.ets` + `pages/Index.ets` |
| **7** | **切换歌曲平台与自动跨平台兜底** | 播放页、播放队列与可编辑歌单的「切换歌曲平台」独立页自动并发检索新平台候选版本（含曲名/歌手匹配度与时长校验），选择后原地替换歌曲并同步回写歌单与队列；试听截断/坏链自动跨平台兜底时纳入新平台候选池 | Win：`desktop/lxmine-ipc.cjs` + `app.js`（`openPlatformSwitch`）<br>Android：`ui/AppSheets.kt`（`SwitchPlatformDialog`）+ `ui/ActionsPlayback.kt`<br>Harmony：`components/PlatformSwitchDialog.ets` + `pages/Index.ets`（`openSwitchPlatform` / `confirmSwitchPlatform`） |
| **8** | **下载、局域网接续/同步与网络代理** | 单曲与批量下载复用「官方会员优先 + 音源竞速」真实流解析并保留平台元信息；局域网歌单同步与跨设备灵动岛接续播放兼容新平台 `source` 标识；移动端 `LxHost` 网络代理转发该平台域名时透传合规浏览器 UA、`Content-Type` 与重定向 `Location` | Win：`desktop/lansync/` + `desktop/lxmine-ipc.cjs`<br>Android：`lx/Lan.kt` + `lx/LxHost.kt` + `audio/`<br>Harmony：`services/LanDiscovery.ets` / `LanSyncClient.ets` + `services/LxRuntime.ets` |
| **9** | **合规边界、零预置源与验收清单** | 严禁硬编码私有密钥、逆向第三方客户端、伪造会员或解密受保护流；严禁内置任何第三方脚本源（打包审计 `BadSources = 0`）；新增平台后必须补充单测并在三端完成「登录 → 自动同步 → 曲库分栏 → 搜索 → 播放/切音质 → 切换平台 → 添加到歌单 → 双向增删同步」全链路自检 | 全端验收：桌面 Node 单测 + `npm run test:material`、Android JUnit + Release 签名验真、HarmonyOS HiCar `.hap` + Store `.app` 双包验真与 `BadSources = 0` 审计 |

执行华为私有模块任务前请阅读 [单次授权说明](docs/PRIVATE_MODULE.md)。公开版提交前运行 "node --test qa/privacy/public.test.cjs"。

### 苹果端开发与验收

- 从脱敏后的 `dev` 建立新工作区。公开版华为音乐入口仅显示未安装模块的提示，不创建登录网页或持久站点分区。其他四个平台独立验证。不得将旧版工程中的账号实现整文件覆盖到公开版。
- 云端先按 [苹果端开发记录](docs/APPLE.md) 复建共享资源并执行公开版测试。生成的 AppleResources、图标目录、个人签名、窗口截图和打包输出只供本地使用。
- 苹果三端共用 `apps/apple/LxMine.xcodeproj` 与 `Sources`。iPhone、iPad 和 Mac 依次对照鸿蒙手机、平板、2in1。复用原生玻璃控件、统一的 PageHeader、SongRow、SongListTools 和播放条。开发与验证进度见 [苹果端开发记录](docs/APPLE.md)。
- 文件和文件夹只通过用户选择器授权。本地移除和清空只操作应用的曲库数据和导入副本，保留原始文件。运行 `apps/apple/test.sh --play` 用临时静音样本验证。Mac 本机编译结果、iOS SDK 构建结果、真机连接和签名安装分别记录，不能互相替代。

- 共享资源从仓库内同步，按 apps/apple/Config/resources.sha256 检查内容。私测和分发都不能携带用户音源。公开资料请求、用户脚本和局域网信任信息分别管理。
- 验收原生玻璃必须查看系统合成后的本进程窗口。Mac 宽窄窗、iPhone 和 iPad 分别留证。共享代码与测试范围见 [开发记录](docs/APPLE.md)。
- 苹果端所有界面须与对应设备现有版本一比一像素级复刻。只替换原生 Liquid Glass 材质与控件反馈，复用原版图标。布局、方向、间距、字号、颜色、交互和选中态逐项核对。同尺寸截图对比完成前不得宣称像素一致。

### 苹果端导航内框和桌面横滑

- 苹果端底部导航的外胶囊常驻，内框是独立的选中项。按安卓 NavPill.kt、LiquidBottomTabs.kt、Glass.kt 核对。内框静止时为系统磨砂，按压或横拖才呈现原生液态玻璃。鸿蒙宽屏布局外框高 56，内框高 48，四边内缩 4，按压时内框放大到 1.45 倍并越过外框，禁止裁切。松手选中就近页签，取消回到原页并恢复磨砂。折叠导航球只负责展开。验收须覆盖静止、按住、拖动、松手、取消。
- Mac 和鸿蒙 PC 首页横向卡片行对齐 Windows addRowNav。每排独立控制，按钮直径 40，图标 16，距行内容边 12。每次平滑移动行宽的 60%，最少 360，首尾保留按钮。快捷胶囊和纵向歌曲行不加箭头，手机和平板保持原操作。
- 按安卓源码复核明暗关系。外框较暗，选中内框静止时为较亮的系统磨砂，按压时去掉白色提亮，水球和外框取同一玻璃底色。不能重复叠加两层玻璃把水球染暗。松开恢复较亮磨砂，分深浅色和中灰背景留证。

### 苹果端与 Android 播控对照

- Mac 使用 Windows 的窗口断点、宽度与边距。iPhone、iPad 使用对应鸿蒙设备的 DockLayer 尺寸。折叠和展开保持同一个导航容器与同一组图文，按压播放栏或导航栏只放大目标整栏。页面滚动手势不得接管播放栏的拖动。
- 水球在文字、图标和外框的上层，中心保留清晰内容，原生折射集中于边缘。Android 的 LiquidBottomTabs 在图文合成前模糊背景，静止和松手后保留磨砂。播放详情的采样层须保留舞台透光，WebView 保持独立绘制。不得采集整窗或将歌词录入玻璃背景。
- 曲库六平台与音乐平台账号五平台的横排胶囊固定在标题下方。内容滚动不移动胶囊，歌单和下载等下级页面隐藏该栏。账号网页登录按平台隔离。网页加载、登录确认、会员权益核实和云端同步须分别验证。
