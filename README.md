# RustMD

本地 Markdown 编辑器。需求和设计见 [PRD](docs/PRD.md) 和 [SDD](docs/SDD.md)。

## 运行 M0 原型

在 macOS 上使用 Rust 工具链和 Xcode 命令行工具。

```sh
cargo test --workspace
cargo run -p rustmd-macos
cargo run -p rustmd-macos -- path/to/document.md
cargo run -p rustmd-macos -- --smoke-test
```

窗口默认打开「预览」，显示排版后的标题、列表、引用、表格和代码块。在「源码」中编辑 Markdown，按 ⌘/ 快速切换。在预览中，将鼠标移到文档块上并点击「编辑」，即可在原地修改该块的 Markdown，点击「应用」刷新排版。双击文本仍用于选择。链接和图片以文本展示。用「文件 → 打开…」（⌘O）或命令行打开本地 Markdown。使用 ⌘N 新建、⌘S 保存、⇧⌘S 另存为。保存时会检查磁盘内容是否已改变，关闭、退出或换文件前会询问如何处理未保存的修改。草稿自动恢复尚未实现。

预览正文占窗口宽度的 88%。较宽的表格可横向滚动。使用 ```mermaid 围栏标记的图表在预览中离线渲染，无法渲染时保留源码。

运行 `./scripts/build-macos-app.sh` 可构建带应用图标的 `target/macos/RustMD.app`。

## 安装发布包

运行 `./scripts/package-macos-release.sh` 会做 ad-hoc 签名并生成 `dist/RustMD-<版本>-macos-<架构>.dmg`、同名 `.zip` 和 `.sha256` 校验文件。仓库的 `dist/` 中存放了当前版本的可安装包。

安装方式：双击 dmg，把 `RustMD.app` 拖进「应用程序」覆盖旧版本；或解压 zip 后移动应用。发布包未做公证，首次打开需在访达中右键「打开」，或执行 `xattr -dr com.apple.quarantine /Applications/RustMD.app`。

按 ⌘X 剪切，⌘W 关闭窗口，⌘Q 退出。关闭最后一个窗口时应用会退出。

使用 ⌘F 打开源码查找栏，可切换到替换；⌘J 打开大纲并跳到所选标题。「文件 → 导出 HTML…」生成独立的静态 HTML，当前保留 Mermaid 源码和图片替代文本。
