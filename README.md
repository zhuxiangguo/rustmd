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

窗口默认打开「预览」，显示排版后的标题、列表、引用、表格和代码块。在「源码」中编辑 Markdown，按 ⌘/ 快速切换。双击预览中的段落、标题或其他块，可跳到该块的源码开头继续编辑。预览内的文字暂不能直接修改，链接和图片以文本展示。用「文件 → 打开…」（⌘O）或命令行打开本地 Markdown，文件内容读入编辑缓冲，窗口关闭前可以复制修改内容。原型尚无保存和恢复。

预览正文占窗口宽度的 88%。较宽的表格可横向滚动。使用 ```mermaid 围栏标记的图表在预览中离线渲染，无法渲染时保留源码。

运行 `./scripts/build-macos-app.sh` 可构建带应用图标的 `target/macos/RustMD.app`。
