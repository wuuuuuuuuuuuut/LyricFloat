# LyricFloat

给 macOS Apple Music 用的桌面歌词：置顶、无边框、可拖动，三行歌词跟着播放走。

![LyricFloat 1.4.0](docs/preview-hover.png)

[下载最新版](https://github.com/wuuuuuuuuuuuut/LyricFloat/releases/latest) · [开发笔记](DEVELOPMENT.md)

## 功能

- 左上角红绿灯，右侧显示当前 **歌名 · 歌手**（有背景时）；悬停窗口时，正中间淡入上一曲 / 播放暂停 / 下一曲。
- 红：关闭窗口（应用留在菜单栏）；黄：最小化；绿：**隐藏 / 显示背景**。
- 隐藏背景后只剩带阴影的歌词；鼠标移开时顶栏也隐藏，移回再出现。悬停不会改变窗口大小。
- 换句用 0.42 秒平滑滚动（位置 / 字号 / 字重 / 透明度插值），开“减弱动态效果”时不播放。
- 歌词来源：**网易云音乐（先查 AMLL）→ LRCLIB → QQ 音乐**，中文歌优先简体；已有缓存，可随时“重新匹配歌词”。
- 常驻菜单栏，无 Dock 图标：显示 / 隐藏、重新匹配歌词、打开 Apple Music、鼠标穿透、隐藏背景、重置位置、退出。

## 安装

从 [Releases](https://github.com/wuuuuuuuuuuuut/LyricFloat/releases/latest) 下载 `LyricFloat-1.4.0.zip`，解压后把 `LyricFloat.app` 移到 `/Applications`。

首次读取 Apple Music 时，请在系统弹窗里允许 **LyricFloat 控制“音乐”**。若拒绝过，到 **系统设置 › 隐私与安全性 › 自动化** 重新打开。

> Ad-hoc 签名，未经过 Developer ID 公证。首次打开若被 Gatekeeper 拦截，请到 **系统设置 › 隐私与安全性** 点「仍要打开」，或右键 App → 打开。

从源码构建（macOS 13+，需要 Swift 工具链）：

```bash
bash scripts/build-app.sh   # 测试 → release 构建 → 组装 .app → ad-hoc 签名
open build/LyricFloat.app
```

不连 Music、不联网看界面：`open build/LyricFloat.app --args --demo`

## 歌词来源

| 顺序 | 来源 | 备注 |
| --- | --- | --- |
| 1 | 网易云音乐 | 中文歌词通常为简体；有候选时先查 AMLL TTML DB |
| 2 | LRCLIB | 英文歌覆盖好；部分中文歌词为繁体 |
| 3 | QQ 音乐 | 网易云 / LRCLIB 都没结果时兜底 |

来源都是免费、无需 key 的公开接口；网易云和 QQ 是非官方网页接口，可能因风控或改版失效。

## 限制

- 仅支持 macOS 的 **Apple Music**，不覆盖 Spotify、网页版等。
- 歌词匹配是启发式；同名不同版本可能选错。
- 暂不支持逐字高亮、手动偏移、本地 LRC 导入。
- 需要 macOS 13+。测试：`bash scripts/test.sh`（35 个 Swift Testing 测试）。

更多实现细节、验证数据和版本变化见 [DEVELOPMENT.md](DEVELOPMENT.md)。

## 谁做的

- **Luotongtime**（[@wuuuuuuuuuuuut](https://github.com/wuuuuuuuuuuuut)）：项目发起、产品方向、测试反馈
- **DeepSeek Harness（deepseek-flash）**：代码实现、界面、调试与文档

觉得有用的话，欢迎在仓库点个 ⭐，或分享给同样用 Mac 听歌的朋友。

[其他截图](docs/) · [MIT 许可](LICENSE) © 2026 LyricFloat contributors
