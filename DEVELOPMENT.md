# LyricFloat 开发笔记

> 项目介绍、下载与安装请看 [README](README.md)。这份笔记保留较长的设计说明、来源接口、验证记录和文件地图。

> 作者：Luotongtime（项目发起 / 测试反馈）与 DeepSeek Harness（deepseek-flash，实现 / 文档）。

给 macOS **Apple Music** 用的桌面歌词小工具：一个置顶、无边框、可拖动的小面板，显示上一句 / 当前句 / 下一句；当前句最大最亮。没有官方 API 可抄，所以从播放状态到歌词来源都是自己接的。

**自动多来源匹配**：先用**网易云音乐**（有对应网易云 ID 时先查 AMLL TTML DB），找不到或暂时不可用再依次试 LRCLIB、QQ 音乐；面板底部会注明这次歌词的来源。v1.4 起把网易云放到第一位——LRCLIB 是海外站，不少中文歌词是繁体，网易云通常给简体。

**v1.2 起**：换句从瞬间对调变成 0.42 秒的平滑滚动过渡；没有背景时只剩歌词。

**v1.3 调整**：红绿灯按 Mac 习惯挪到**左上角**；删掉那个独立的“隐藏 / 显示背景”胶囊按钮，它的功能改到**绿灯**上（绿灯现在是背景开关，不再负责放大宽度）；顶部显示歌名与歌手，就在红绿灯右边。鼠标悬停时淡入上一曲 / 暂停 / 下一曲，**不再改变窗口大小**。

**v1.4 修复**：上一曲 / 暂停 / 下一曲移到顶部**正中间**；隐藏背景后，整个顶部栏（三颗红绿灯、歌名 · 歌手、播放控制）在鼠标移开时会消失，只剩歌词，鼠标移回才重新出现；歌词来源改为**网易云首选**，并把旧缓存作废重查。

![LyricFloat 预览（用真实 LyricsView 渲染的演示图）](docs/preview.png)

有背景时的顶部栏：左上角“红绿灯 + 歌名 · 歌手”，鼠标悬停时正中淡入播放控制：

![悬停工具栏](docs/preview-hover.png)

按绿灯隐藏背景、鼠标移开后（没有毛玻璃、没有按钮底，只剩歌词与文字阴影；顶栏随鼠标离开消失）：

![隐藏背景](docs/preview-transparent.png)

## 快速开始

要求：macOS 13+，装了 Command Line Tools（或 Xcode）。Swift 包没有第三方依赖。

不想自己编译的话，可以从 [Releases](https://github.com/wuuuuuuuuuuuut/LyricFloat/releases/latest) 下载 `LyricFloat-1.4.0.zip`，解压后把 `LyricFloat.app` 拖到 `/Applications`。这是 ad-hoc 签名，不是 Developer ID 公证版；首次打开若被 Gatekeeper 拦下，到 **系统设置 › 隐私与安全性** 里点「仍要打开」，或右键 App → 打开。

```bash
cd LyricFloat
bash scripts/build-app.sh      # 跑测试 → release 构建 → 组装 .app → ad-hoc 签名
open build/LyricFloat.app
```

第一次真正去读 Apple Music 时，系统会弹：

> **“LyricFloat”想要控制“音乐”**

点允许。macOS 的 TCC 权限只能你自己点，脚本/程序没法替用户点。想长期用，建议先把 `LyricFloat.app` 拖到 `/Applications` 再授权。

如果之前手滑点了拒绝：到 **系统设置 › 隐私与安全性 › 自动化** 里，给 LyricFloat 打开“音乐”，然后在菜单栏图标里点 **重新匹配歌词**。以后再启动就会自动恢复读取。

想先看界面、不想碰 Music 也不想联网：

```bash
open build/LyricFloat.app --args --demo
```

`--demo` 用内置的演示歌词循环模拟播放，不读取 Apple Music，也不发网络请求。正常模式下退出后，下次不要带 `--demo` 就行。

这是 **v1.4.0** 的首个公开快照；1.1–1.3 的本地开发备份和打包产物没有进仓库。

### 菜单栏

LSUIElement 应用，没有 Dock 图标。菜单栏的 `music.note.list` 图标：

- **显示 / 隐藏桌面歌词**
- **重新匹配歌词**（跳过本地缓存，重新按来源顺序问一次）
- **打开 Apple Music**
- **鼠标穿透（锁定位置）**——打开后鼠标事件穿透面板，不会挡住下面的窗口；位置也不会被动到
- **重置窗口位置**——回到主屏底部居中
- **隐藏背景（仅歌词）**——等价于点左上角绿灯，切换毛玻璃 / 透明模式
- **退出 LyricFloat**

面板本身直接用鼠标拖就能移动，位置写进 UserDefaults；重启后还在上次位置。高度随歌词行数（一行的翻译、长句折行、底部来源标注）变化，底边保持不动，向上生长。

## 顶部栏、绿灯背景开关与平滑滚动（v1.3 / v1.4）

### 40pt 顶部栏与歌名 · 歌手

窗口最上面固定留出 40pt。**有毛玻璃背景时它一直在；隐藏背景后，它会在鼠标移开时隐藏、悬停时带着深色胶囊底重新出现**（见下）。无论显示还是隐藏，这 40pt 的空间都保留，所以 hover 永远不会改变窗口高度：

- **左上角**是 macOS 标准顺序的红黄绿三颗圆点（约 13pt，鼠标停上去才在圆点里显示 × / − / 半圆字形）。
  - 红：关闭窗口。应用留在菜单栏，之后可用菜单「显示桌面歌词」打开。
  - 黄：最小化到 Dock；菜单「显示桌面歌词」会 `deminiaturize` 回来。
  - 绿：**隐藏 / 显示背景**（v1.3 从原来的放大宽度改成这个；放大功能已删掉）。背景隐藏时绿灯圆点里有一个小实心点、tooltip 变成「显示背景」。
- **红绿灯右边**是当前**歌名 · 歌手**：歌名 12pt semibold 白 92%，歌手 11pt 中等白 58%，中间是「·」。文字过长从尾部截断，悬停 tooltip 看全文；没有正在播放的歌时显示淡色的 “LyricFloat”。`LyricsEngine` 把当前快照的 `title / artist` 写进 `LyricsPanelModel.trackTitle / trackArtist`，`LyricsChromeView` 的 `TrackInfoLabel` 画出来——切歌、暂停、找词中都会一直在。
- **鼠标悬停在窗口上**：只有**正中间**的 `⏮ ⏯ ⏭` 会淡入（0.16 秒）；离开 0.22 秒后 0.12 秒淡出。按钮组水平居中（固定占 92pt），不再靠右。
- 鼠标停在按钮上时图标白度 78% → 98%，播放按钮有 14% 白的圆形 hover 底；红绿灯按钮的 glyph 也只在自己的 hover 里出现。
- 40pt 的标题栏从初始化起就写进 `lyricsView.topChromeHeight`，`requiredHeight(forWidth:)` 永远把它算在内——**hover 只改控制条透明度，不再调窗口 frame**。
- 背景隐藏时，歌词与标题文字用 5pt 黑阴影保持可读；顶部栏在鼠标移开时整条淡出（连红绿灯、歌名、播放控制一起），鼠标移回窗口时淡入，并在顶部画一层半透明深色胶囊来托住按钮。背景可见时没有这层胶囊。

### 绿灯：隐藏 / 显示背景

点左上角绿灯或菜单「隐藏背景（仅歌词）」：

- `NSVisualEffectView` 整个隐藏（毛玻璃、描边一起消失），`panel.hasShadow = false`；窗口底色本来就是透明，所以鼠标不悬停时只剩歌词文字像素（那 40pt 顶栏空间还在，但不显示任何控件）；
- 底部“来源 · …”小字也隐藏，`LyricsView.usesTextShadow = true` 给歌词文字加 6pt 黑色软阴影，放在亮壁纸上也能读；
- **鼠标离开后，三颗红绿灯、歌名和控制一起消失**；把鼠标移回窗口，它们会和深色胶囊底一起出现，再点绿灯（tooltip 已变成「显示背景」）即可恢复毛玻璃和来源标注。菜单「隐藏背景（仅歌词）」是鼠标穿透时的备用入口；
- 状态写进 UserDefaults (`backgroundHidden`)，启动时也会读回来（v1.4 补上）；背景隐藏时再点绿灯（先悬停让顶栏回来）恢复；
- 切换时用**固定窗口上边缘**重算高度（`resizeHeight(keepingTop:)`）：去掉来源行后窗口变矮，但歌词屏幕上位置不动；
- 窗口仍然可以拖，鼠标 hover 也照常工作（背景隐藏的时候）。

### 平滑滚动过渡

换句不再把“上一句 / 当前句 / 下一句”三张文字瞬间对调。`LyricsView` 现在保存旧模型和新模型，在 0.42 秒内对每个有身份的歌词行同时插值：

- **中心 y 坐标**、**字号**、**字重**、**透明度**、**行距**（`prev` 19pt / `current` 29pt semibold / `next` 19pt 之间过渡）；
- 旧当前句上移、变小、变淡，成为新的上一句；
- 旧下一句上移、放大、变亮，成为新的当前句；
- 新的下一句从下方（旧内容之外）带 0 透明度滑入；旧的上一句向上滑出并淡出；
- 反向（跳回上一句）方向完全对称：新上一句从上方进入，旧下一句向下退出；
- 只在 `index` 正好相差 1 时触发；大跨度 seek 或从“加载中”变成歌词时直接显示最终态；
- 缓动为 easeInOutCubic，`Timer` 以 60Hz 重绘，动画完成立刻停掉 timer（不空转）；系统开启“减弱动态效果”时跳过动画；
- 过渡中旧/新窗口高度可能不同：先按新的 `bounds.height` 重算目标布局，再把旧布局整体平移 `newHeight - oldHeight` 到新坐标系，保证起始帧就是用户刚才看到的屏幕位置。

`docs/preview-transition.png` 是通过 `--snapshot-transition` 在动画进行约 0.17 秒时截下来的中间帧（标题在变字号、上下句在移动），可以拿来肉眼看插值是否正常。

## 歌词来源（v1.4：网易云首选）

按顺序自动尝试，**前一个没有结果或暂时失败才会走到下一个**：

| 顺序 | 来源 | 接口（免费、匿名、无需 key） | 时间轴 | 备注 |
| --- | --- | --- | --- | --- |
| 1 | **网易云音乐** | `music.163.com/api/cloudsearch/pc` 搜索；`/api/song/lyric` 取词 | 行级 + `tlyric` 翻译 | **v1.4 起的首选**：中文歌词通常是简体；公开网页接口，非官方 API，可能被风控 |
| 1.5 | **AMLL TTML DB** | `raw.githubusercontent.com/amll-dev/amll-ttml-db/.../ncm-lyrics/<网易云ID>.ttml` 或 `.lrc`（jsDelivr 镜像） | 行级（TTML 里还有逐字，当前没画） | 社区开源；提交者自写部分 CC0；在网易云候选命中后先于网易云自己的词查询 |
| 2 | **LRCLIB** | `lrclib.net/api/get` → `/api/search` | 行级 | 开放文档；英文歌覆盖好，但海外站不少中文歌词是繁体，所以 v1.4 退到第二 |
| 3 | **QQ 音乐** | `smartbox_new.fcg` 搜索；`fcg_play_single_song.fcg` 补专辑/时长；`musicu.fcg` 的 `GetPlayLyricInfo` 取词 | 行级 + 翻译 | 匿名网页接口，非官方；用 `qrc=0, crypt=0` 拿 base64 LRC，**不做 QRC 解密** |

**为什么改了顺序**：LRCLIB 是海外站，很多中文歌曲只有繁体歌词（例如《晴天》的 42 行是繁体）。网易云的中文歌词通常是简体，所以 v1.4 把网易云（以及它候选后的 AMLL）放第一位；网易云找不到原版版权歌（如周杰伦）时仍会回落到 LRCLIB / QQ。没有接 Apple Music 的私有逐字接口，也没接 Musixmatch、Genius 等需要注册 key 的来源。

**结果打分**：每个来源都会用同一套宽松比对——标题去大小写/标点后必须相等或互相包含；歌手必须匹配；时长差超过 10 秒直接不要；专辑相同/互相包含加分；候选带 Live/现场/演唱会而查询没带则扣分。搜不到或者候选全是别的歌手时宁可不显示，也不硬套错词。

**失败不会打断链路**：比如网易云限流、LRCLIB 搜不到、QQ 的搜索被风控，都只会记一条失败信息并继续下一个来源。全部失败时面板会写“已尝试：网易云音乐 → LRCLIB → QQ 音乐”，并把前两个失败原因带上。成功时面板底部用很小的字写“来源 · 网易云音乐 / AMLL TTML DB / LRCLIB / QQ 音乐”。

**缓存**：缓存写成 `<sha256>.json`，里面包含已经合并好翻译的歌词行、来源和 record ID；同一首歌再切换回来不联网；点“重新匹配歌词”才强制重新查。v1.4 改了来源优先级，缓存键加了 `v2` 前缀哈希——**旧版（LRCLIB 首选时期）的缓存自动失效重查**，不然会继续看到旧的繁体结果；旧 `.lrc` 也不删除、只是不再读取。启动时也会从 `backgroundHidden` 恢复上次的背景开关状态。

## 思路

整条链路就四步：

```
Apple Music
   │  NSAppleScript：曲名 / 歌手 / 专辑 / 时长 / 播放位置 / 状态
   │  每 0.5 s 问一次
   ▼
TrackQuery（歌名、歌手、专辑、时长）
   │
   ├─ 1. 网易云音乐           cloudsearch/pc → 候选 → 取 ncm ID
   │      └─ 1.5 AMLL TTML DB  ncm-lyrics/<id>.ttml 或 .lrc（存在就用）
   │      └─ 网易云自己          /api/song/lyric（LRC + tlyric 翻译）
   ├─ 2. LRCLIB              /api/get → /api/search + 本地打分
   └─ 3. QQ 音乐              smartbox → 详情 → GetPlayLyricInfo（LRC + trans）
                      │
                      ▼
         LRCParser（+ TTMLParser 用于 AMLL）
         合并同时间戳翻译 / 去重 / 排序 / offset
                      │
                      ▼
         位置 = 上次采样位置 + 本地经过时间
         二分找「time ≤ 位置」的最后一个下标
                      │
                      ▼
         NSPanel 悬浮窗：上一句 / 当前句 / 下一句 + 来源
```

### 1. 读 Apple Music 的播放状态

在 [`MusicPlaybackSource`](Sources/LyricFloat/PlaybackSource.swift) 里用公共的 `NSAppleScript` 接口一次性取：

```applescript
tell application "Music"
    set currentState to player state
    set t to current track
    ...
    return stateName & (ASCII character 31) & name of t & ... & player position
end tell
```

- 先看 Music 是否在运行；没在运行就不发 AppleScript，避免顺便把 Music 启动起来。
- 字段用 ASCII 31（Unit Separator）拼成一个字符串返回，Swift 侧再拆。比逗号安全。
- 每 0.5 s 查一次。每 0.1 s 有一个本地渲染 tick：**播放中**就用 `上次的 player position + 距采样经过的时间` 做插值，所以两条歌词之间的切换不会卡半拍；暂停就停在原位，不累加时间。
- 为什么不用 `MediaRemote`？它是私有 API，能监听“正在播放”变化，也不用 Automation 权限，但在新 macOS 上符号/行为都不保证。对一个小作品，AppleScript 慢一点但稳定、可读、可调试。用 `NSRunningApplication` 先判断 Music 有没有运行也能挡住“没开 Music 却因为读状态把它拉起来”的坑。
- 为什么不要 Apple Music 自带歌词？它没有给第三方读取歌词时间轴的公开接口；那些歌词也和 Apple Music 的授权、播放器 UI 绑在一起。自己从开放来源拿一份带时间戳的歌词，反而自由得多。

### 2. 自动匹配多个来源

实现在 [`LyricsAggregator.swift`](Sources/LyricCore/LyricsAggregator.swift) 和各个 provider 里。v1.4 的顺序是**网易云音乐（AMLL 优先，然后网易云自己的词）→ LRCLIB → QQ 音乐**——中文歌先用简体来源，LRCLIB 留作后备。

**LRCLIB**（[`LRCLIBClient.swift`](Sources/LyricCore/LRCLIBClient.swift)）：

1. `GET /api/get?artist_name=&track_name=&album_name=&duration=` 用完整签名精确查；LRCLIB 会要求时长差在 ±2 秒内。
2. 404 / 只有纯文本 → 换 `GET /api/search?track_name=&artist_name=`。
3. 还没中：把标题里的 `(Live)`、`- Remastered 2015` 这类版本后缀去掉再试一次；最后用 `q=标题 歌手` 兜底。
4. 搜索返回结果不直接拿第一条，而是用同一套打分选；找不到宁可不显示。
5. 请求带自己的 `User-Agent`；搜索多次时中间 `sleep 250ms`；`429` 会解析 `Retry-After`。

**网易云音乐**（[`NeteaseLyricsClient.swift`](Sources/LyricCore/NeteaseLyricsClient.swift)）：

- 搜索用 `https://music.163.com/api/cloudsearch/pc?s=歌名 歌手&type=1&limit=20`，带 `Referer: https://music.163.com/` 和浏览器 User-Agent。
- 返回 `result.songs[]` 里的 `id / name / ar[] / al / dt`（兼容 `artists / album / duration` 两种结构）；转成 `TrackQuery` 候选打分，只取前 3 个候选依次取词。
- 歌词用 `https://music.163.com/api/song/lyric?id&lv=-1&tv=-1&rv=-1`；读 `lrc.lyric` 和 `tlyric.lyric`，翻译按最近时间戳合并；`nolyric/uncollected` 当没结果。
- 标题第一次用「歌名 歌手」搜，若清掉括号/横杠版本后缀后的标题不同，再用清理后的标题试一次。

**AMLL TTML DB**（[`AMLLLyricsClient.swift`](Sources/LyricCore/AMLLLyricsClient.swift) + [`TTML.swift`](Sources/LyricCore/TTML.swift)）：

- 用网易云搜到的候选 ID，请求 `ncm-lyrics/<id>.ttml`，没有就试 `ncm-lyrics/<id>.lrc`；GitHub raw 失败再用 jsDelivr 镜像，网络错误不阻塞回退。
- TTML 解析用 `XMLParser`：每个 `<p>` 一行，`begin` 为时间；`ttm:role="x-translation"` 的文字接在该行后面；`x-bg`（背景人声）和 `x-roman`（音译）跳过；`都 是勇敢的` 这种字间空格会去掉（CJK 之间不留空格，拉丁单词之间保留）。
- 目前只取行级时间，TTML 的逐字信息先不画，未来可以做卡拉 OK 效果。
- 为什么 AMLL 放在网易云候选之后：它没有按歌名搜索的接口，只能按平台 ID 直链取文件，所以要先知道网易云歌曲 ID。

**QQ 音乐**（[`QQMusicLyricsClient.swift`](Sources/LyricCore/QQMusicLyricsClient.swift)）：

- 搜索用 `c.y.qq.com/splcloud/fcgi-bin/smartbox_new.fcg?key=歌名 歌手`（普通 `client_search_cp` 匿名请求现在经常 500/风控）；候选字段是 `name / mid / singer`，只有 4 条。
- 对候选再请求 `c.y.qq.com/v8/fcg-bin/fcg_play_single_song.fcg?format=json&songmid=…&tpl=yqq_song_detail` 拿专辑和时长，再打分。
- 歌词用 `u.y.qq.com/cgi-bin/musicu.fcg` 的 `music.musichallSong.PlayLyricInfo / GetPlayLyricInfo`，发 `songMid` 并设置 `qrc=0, crypt=0, trans=1, roma=0`，返回的 `lyric`、`trans` 是 base64 的普通 LRC（不是加密 QRC，不需要实现 3DES 解密）。
- QQ 翻译里会有 `//` 占位行，合并时跳过纯标点行；翻译与原文时间戳差在 0.5 秒内就合并到最近的主句。

### 3. LRC 解析

实现在 [`LRC.swift`](Sources/LyricCore/LRC.swift)，专门处理真实世界里会碰到的东西：

- `[mm:ss.xx]`、`[mm:ss.xxx]`、`[mm:ss:xx]`，`[mm:ss]` 也接受；
- 一行多个时间标签：`[00:10.00][00:20.00]副歌` 生成两条；
- **同一时间戳的相邻行合并成一条**——双语歌词常见形式（原文一行、翻译一行，时间相同），解析后变成 `"Hello\n你好"`；
- `[offset:500]`：按社区惯例，正数是**提前** 500ms，所以实现里是 `timestamp -= offset / 1000`；负数相反；
- 去掉 `<mm:ss.xx>` 逐字时间标签，只保留文字；
- 处理 BOM、CRLF，跳过元数据 `[ti:]/[ar:]/[al:]`、空行和纯文本；
- 排序后按时间缓存二分查找，渲染时找位置是 O(log n)。

翻译 LRC 合并在 [`LyricsTranslation.swift`](Sources/LyricCore/LyricsTranslation.swift)：给每个翻译行找最近的主句，只要误差 ≤ 0.5s 就追加到该行后面（`Hello\n你好`）；找不到主子句、纯标点占位行会丢掉；已经存在的翻译不会重复添加。

### 4. 面板与渲染

[`LyricsPanelController.swift`](Sources/LyricFloat/LyricsPanelController.swift) + [`LyricsView.swift`](Sources/LyricFloat/LyricsView.swift)。

- `NSPanel`，无边框 + `.nonactivatingPanel`，`level = .floating`，`collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]`；点击不会抢走正在用的 App 的焦点，切 Space / 全屏也跟得上。
- 背景是 `NSVisualEffectView`（`.hudWindow`）+ 24pt 连续圆角、1pt 白色 12% 描边，透明窗口带系统阴影。
- 文字自己画，不用一堆 label：三行分别是 19pt / 29pt semibold / 19pt，底部再有一个很小的 11pt 来源标注“来源 · …”。当前句很大，左右句留一点存在感。顶部栏永久预留 40pt（红绿灯 + 歌名 · 歌手）；隐藏背景时来源标注隐藏，文字改为带软阴影。
- 窗口高度是按 `NSAttributedString.boundingRect` 量出来的，动态变高；宽度固定 640，随屏幕变窄最多压到屏幕宽 - 80。hover 不改变高度或宽度。
- `isMovableByWindowBackground` + 自定义 `mouseDownCanMoveWindow`：整块面板都是拖拽区域。
- 位置存 UserDefaults（`panel.origin.x` / `panel.origin.y`）。多屏拔掉/插上时 `didChangeScreenParameters` 会重新夹到可见区域。
- 普通换句时以底边为锚：只改高度，原点不变，40pt 顶部空间一直保留，所以歌词在屏幕上原地不动。悬停完全不动窗口 frame（背景隐藏时只是把顶栏淡出、空间还在）。隐藏/显示背景时固定上边缘（去掉来源行后窗口变矮，但歌词不动）。

### 5. 并发、状态与“不发疯”

[`LyricsEngine.swift`](Sources/LyricFloat/LyricsEngine.swift) 是主线程上的调度器：

- 两个 `Task` 循环：0.5 s 轮询 Music，0.1 s 重新算当前该显示哪句。**只有模型真的变化时**才更新 view（`Equatable`），不会每 100ms 重画。
- 切歌时立刻开始新的歌词查询，同时 `cancel` 旧的 Task；`fetchToken` / `activeKey` 做二次确认，晚到的旧结果不会覆盖新歌。用户点“重新匹配歌词”会带 `forceRefresh` 跳过缓存，但也会取消在途请求。
- 一次查询失败就把错误放进面板（限流、网络、没找到、已尝试来源列表），而不是把上一首的歌词硬留着。
- `LyricsStore` 是 actor：内存字典、磁盘 JSON 缓存和网络调用都排队；网络 await 时会让出，不会挡住新歌查询。
- 用 `ProcessInfo.beginActivity` 声明用户发起型活动，避免 App Nap 把这枚后台小工具降频到歌词漂——但不阻止系统睡眠。
- 状态文案覆盖：未运行 Music、停止、读取失败、没有授权、正在找词、没找到同步歌词（带已尝试来源/失败原因）、匹配失败。

### 6. 构建与打包

- Swift Package：`LyricCore`（LRC/TTML 解析、来源客户端、聚合器，纯逻辑可测）→ `LyricFloat`（AppKit 可执行文件）。
- [`scripts/build-app.sh`](scripts/build-app.sh)：`scripts/test.sh` 跑测试 → `swift build -c release` → 把二进制、`Info.plist`、`AppIcon.icns` 组装成 `build/LyricFloat.app` → `plutil -lint` → ad-hoc `codesign` 并 `--verify --strict`。
- [`Resources/Info.plist`](Resources/Info.plist)：`LSUIElement = true`（无 Dock 图标），`NSAppleEventsUsageDescription`（解释为什么需要控制 Music），`LSMinimumSystemVersion = 13.0`。
- `scripts/make-icon.swift` 画 1024px 源图 → `iconutil` 生成 `Resources/AppIcon.icns`。
- `--snapshot <path>` / `--snapshot-hover <path>` / `--snapshot-transparent <path>` / `--snapshot-transition <path>` 是开发用开关：用同一个 `LyricsView`、`LyricsChromeView` 和一段假墙纸画 PNG；上面的普通 / 悬停 / 透明预览与过渡中帧就是它们生成的（没有截用户屏幕，也不需要屏幕录制权限）。
- `LYRICFLOAT_DEBUG_HOVER=1`、`LYRICFLOAT_DEBUG_BACKGROUND=1`、`--debug-action minimize|close|background|hover|unhover` 是验证用的 debug 入口：不移动真实鼠标也能走同一段 hover / 按钮 / 背景逻辑。普通使用不需要它们。
- 只装了 Command Line Tools 没装完整 Xcode 时，`swift test` 会找不到 Swift Testing 的 framework。`scripts/test.sh` 会自动把 `Testing.framework` 和 `lib_TestingInterop.dylib` 的路径传进去；有 Xcode 的机器直接 `swift test` 即可。

## 文件地图

| 路径 | 作用 |
| --- | --- |
| `Sources/LyricCore/LRC.swift` | 宽容的 LRC 解析、时间索引、相邻行 |
| `Sources/LyricCore/LyricsTranslation.swift` | 按最近时间戳合并翻译、过滤占位行 |
| `Sources/LyricCore/TTML.swift` | AMLL TTML → 行级歌词，翻译/背景人声/音译处理 |
| `Sources/LyricCore/LRCLIBClient.swift` | LRCLIB 请求、重试搜索、候选打分、错误类型 |
| `Sources/LyricCore/NeteaseLyricsClient.swift` | 网易云搜索 + 歌词 + `tlyric` |
| `Sources/LyricCore/AMLLLyricsClient.swift` | AMLL TTML DB 直链读取（含镜像） |
| `Sources/LyricCore/QQMusicLyricsClient.swift` | QQ 音乐 smartbox 搜索 + 详情 + base64 LRC |
| `Sources/LyricCore/LyricsAggregator.swift` | 来源协议、顺序回退、失败记录 |
| `Sources/LyricCore/LyricsSource.swift` | 来源枚举、显示名、provider 错误 |
| `Sources/LyricFloat/PlaybackSource.swift` | Music 的 AppleScript 读取；`--demo` 假播放源 |
| `Sources/LyricFloat/LyricsStore.swift` | 聚合器 + 内存 / JSON 磁盘缓存 actor |
| `Sources/LyricFloat/LyricsEngine.swift` | 轮询、切歌、取消、渲染状态机 |
| `Sources/LyricFloat/LyricsPanelController.swift` | 浮动 NSPanel、常驻标题栏、悬停播放控制、背景透明、位置保存、穿透开关 |
| `Sources/LyricFloat/LyricsView.swift` | 文字布局、来源标注、文字阴影、平滑滚动过渡 |
| `Sources/LyricFloat/ChromeView.swift` | 悬停根视图、左上角红绿灯、歌名 · 歌手、悬停播放控制 |
| `Sources/LyricFloat/MusicTransport.swift` | 上一曲 / 播放暂停 / 下一曲 AppleScript |
| `Sources/LyricFloat/Preferences.swift` | 持久化用 UserDefaults key |
| `Sources/LyricFloat/AppDelegate.swift` | 状态栏图标和菜单 |
| `Sources/LyricFloat/PreviewRenderer.swift` | 普通 / 悬停 / 透明预览与过渡中帧渲染（`--snapshot*`） |
| `Tests/LyricCoreTests/` | 35 个 Swift Testing 测试 |
| `scripts/` | 测试、打包、图标生成脚本 |

## 验证

- `scripts/test.sh`：**35 个测试 / 5 个 suite 全过**。原有 17 个覆盖 LRC 解析、offset、双语合并、LRCLIB 候选打分与 `/api/get`→`/api/search` 回退；随后覆盖 TTML 行/翻译/背景人声/音译/中文空格、翻译合并（同时间、偏移 0.3s、最近句、占位符、去重、空翻译）、聚合器（命中即停、nil 继续、失败继续、AMLL 来源记录、缓存 round-trip）、来源 search terms 和 QQ base64 解码。v1.4 新增 1 个：默认来源顺序确实是 `网易云 → LRCLIB → QQ`。
- 实际联网验证（v1.4 新默认顺序）：
  - 默认聚合器：《孤勇者》→ 网易云音乐 → AMLL TTML DB 54 行（首句“都是勇敢的”）；《Shape of You》→ 网易云音乐 105 行；《晴天》网易云无原版匹配，回落 LRCLIB 42 行（attempted：网易云音乐 → LRCLIB）。
  - 旧顺序对比：此前三首歌都会先命中 LRCLIB（42 / 40 / 90 行）；现在只有《晴天》兜底落到 LRCLIB。直接测 AMLL ID 451703096 → 85 行（带中文翻译）。
  - QQ 音乐：《晴天》63 行、《孤勇者》69 行、《Shape of You》92 行，均带原文 + 翻译。
- 四个 `--snapshot*` 预览已按 v1.4 重生成：普通 / 悬停 / 过渡预览带左上角标题栏与居中播放控制，透明预览只有歌词（背景隐藏时鼠标离开顶栏就不画）。
- v1.4 界面验证（demo + 环境变量 debug 入口，不依赖屏幕录制）：
  - 悬停：窗口高度 175 保持不变（不再 +40），日志 `transport controls shown` / `hidden`；同一窗口换句时 175 → 209 → 233。
  - 隐藏背景（保持上边缘不变）：高度 175 → 158；`backgroundHidden = 1`。随后鼠标离场，日志按顺序出现 `chrome visibility -> hidden` 与 `transport controls hidden`（三颗红绿灯、歌名、播放控制一起消失）；再进入窗口会出现 `visible`。
  - 播放控制的布局：`transportX = (width - transportWidth) / 2`，在 640 宽窗口里三颗按钮正好居中；为此预留 92pt，歌名区域用省略号截断。
  - `LYRICFLOAT_DEBUG=1` 的 demo 日志在换句时打出 `scroll transition: ...`；`preview-transition.png` 是过渡中段的真实绘制结果。
  - 悬停触发 / 按钮动作仍走同一条 `hoverChanged` / `minimizeButtonPressed` 等代码的 debug 调用验证；**没有做真实鼠标点击自动化**，第一次请你自己 hover / 点绿灯确认手感。
- AppleScript 用 `osacompile` 离线编译检查过；**真正对 Apple Music 的读取没有在无人值守的情况下验证**——第一次的 TCC 弹窗必须你本人点。如果第一次打开看到“需要授权”文案，就是这件事。

## 已知限制

- 只支持 macOS 上的 **Apple Music 桌面 App**，不覆盖网页版、Spotify、网易云客户端等其它播放器（换 `PlaybackSource` 就能接）。
- 网易云和 QQ 音乐是网页接口、不是正式开放 API，可能随平台改版/风控/地区变化而失效；当前结构会把它记成“暂时不可用”并继续下一个来源。**v1.4 起网易云优先**；它不可用时还有 LRCLIB 兜底。
- AMLL TTML DB 只能在网易云搜索到候选 ID 后查询；GitHub raw 在国内可能慢，已有 jsDelivr 镜像和 4 秒超时、失败回退。TTML 的逐字时间当前没有用于渲染，只取行级。
- 网易云找不到原版周杰伦等版权受限歌曲（搜“晴天 周杰伦”时结果只有翻唱，已被歌手匹配过滤）；这类歌会落到 QQ 音乐或 LRCLIB。
- 有些来源的 LRC 开头带“作词/作曲/制作人/制作人 : Steve Mac”等制作信息行，或 QQ 的首行“晴天 - 周杰伦 (Jay Chou)”，会按时间轴照常显示；没做制作信息过滤，不喜欢的话可加一个过滤表。
- 歌词匹配是启发式：对同名不同版本（Live / Remaster / Cover）可能选错；找不到比错词好，所以门槛偏保守。
- 当前不支持手动调歌词偏移（`[` / `]` 这种 ±0.5s）、逐字染色、手动选歌词版本、本地 LRC 导入；offset 只信 LRC 里的 `[offset:]`。
- 只缓存成功的结果，不缓存“没找到”；同一首没有歌词的歌频繁切换时会重复查询。
- 面板没有“自动隐藏时暂停”这类细粒度策略；显示/隐藏全看你点菜单。鼠标穿透打开后，只能用菜单“重置窗口位置”或关掉穿透才能移动。
- 鼠标穿透打开时窗口会忽略鼠标事件，**悬停播放控制不会出现**；要切换背景、关闭，请用菜单或先关掉穿透。
- 滚动过渡只覆盖相邻一句（index ±1）的切换；大跨度 seek 会直接换到最终布局。系统“减弱动态效果”开启时不播放滚动，直接跳。
- 绿灯只负责背景开关，不负责放大 / 全屏；窗口宽度固定 640（受屏幕宽 - 80 的保护）。原来的独立“隐藏 / 显示背景”胶囊已删除，菜单里的同名入口还在，方便鼠标穿透时使用。
- 背景隐藏时来源标注也一并隐藏；重新显示背景会恢复。极长的折行歌词会让窗口继续向上生长，而不是在内部滚动。
- ad-hoc 签名只适合本机。改了二进制重新签后 TCC 可能还会重问权限；想发给别人要 Developer ID 签名 + 公证，并搬到 `/Applications` 固定位置（TCC 认的是签名身份/路径）。

## 可以接着做

- 手动歌词偏移的菜单项（每首歌记住）和上下句微调；
- 拖一个 `.lrc` 文件到面板、或从剪贴板读取；
- 用上 AMLL TTML 的逐字时间，做卡拉 OK 高亮；
- 在面板里切歌词版本（候选列表）并记住选择；
- 来源开关 / 排序（例如只用开放来源，或禁用某个平台）和结果可视化调试；
- 需要 key 的官方来源（Musixmatch、Genius 等）做成可选配置；
- 睡眠 / 静音时自动隐藏、全屏游戏时自动降低透明度；
- 登录项自启、全局快捷键；
- 把 `PlaybackSource` 抽象得更协议化，接 Spotify（需要 OAuth）等。

## 数据与致谢

- 歌词数据：[LRCLIB](https://lrclib.net)、[AMLL TTML DB](https://github.com/amll-dev/amll-ttml-db)、网易云音乐和 QQ 音乐网页接口。请保持合理请求频率；本项目已做缓存、来源优先级和请求间隔。
- 预览里的背景是渲染出来的假壁纸；演示歌词是我写的，不是任何真实歌曲的歌词。
- 与 Apple、网易云、腾讯都没有关系。

## 许可

[MIT](LICENSE) © 2026 LyricFloat contributors
