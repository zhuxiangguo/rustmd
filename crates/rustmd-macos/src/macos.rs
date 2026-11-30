use rustmd_editor::{Document, MAX_BYTES};
use std::{
    ffi::{c_int, c_void},
    io::Read,
};

const SAMPLE: &str = "# RustMD\n\n一个轻量的本地 **Markdown 编辑器**，适合写技术文档、笔记与长文。\n\n## 开始写作\n\n在「源码」中编辑，在「预览」中查看完整的文档排版。按 `⌘/` 快速切换。\n\n- **格式**包含粗体、*斜体*和行内代码\n- **结构**包含标题、列表、引用、表格和代码块\n\n> 文字是内容，排版让结构更清楚。\n\n## Markdown 示例\n\n| 功能 | 语法 |\n| --- | --- |\n| 标题 | `# 标题` |\n| 任务 | `- [x] 已完成` |\n\n```mermaid\nflowchart LR\n    A[写作] --> B[预览] --> C[发布]\n```\n\n```rust\nfn main() {\n    println!(\"Hello, RustMD!\");\n}\n```\n";

type ReportPreview = extern "C" fn(*mut c_void, *const u8, usize);

unsafe extern "C" {
    fn rustmd_run(bytes: *const u8, length: usize, smoke: bool) -> c_int;
}

pub fn run() {
    let argument = std::env::args_os().nth(1);
    let smoke = argument.as_deref() == Some(std::ffi::OsStr::new("--smoke-test"));
    let contents = if let Some(path) = argument.filter(|_| !smoke) {
        match std::fs::File::open(path).and_then(|file| {
            let mut bytes = Vec::new();
            file.take((MAX_BYTES + 1) as u64).read_to_end(&mut bytes)?;
            Ok(bytes)
        }) {
            Ok(bytes) => bytes,
            Err(error) => {
                eprintln!("{error}");
                std::process::exit(1);
            }
        }
    } else {
        SAMPLE.as_bytes().to_vec()
    };
    let Ok(document) = Document::from_bytes(&contents) else {
        eprintln!("Expected valid UTF-8, at most 50 MiB.");
        std::process::exit(1);
    };
    let source = document.snapshot().text().to_string();
    // AppKit copies the input before entering its event loop.
    let status = unsafe { rustmd_run(source.as_ptr(), source.len(), smoke) };
    if status != 0 {
        std::process::exit(status);
    }
}

#[unsafe(no_mangle)]
extern "C" fn rustmd_render_preview(
    bytes: *const u8,
    length: usize,
    context: *mut c_void,
    report: ReportPreview,
) -> bool {
    if length == 0 {
        return true;
    }
    if bytes.is_null() || length > 5 * 1024 * 1024 {
        return false;
    }
    // NSData owns the buffer throughout this synchronous call.
    let bytes = unsafe { std::slice::from_raw_parts(bytes, length) };
    let Ok(source) = str::from_utf8(bytes) else {
        return false;
    };
    let Ok(html) = rustmd_markdown::render_preview(source) else {
        return false;
    };
    report(context, html.as_ptr(), html.len());
    true
}

#[unsafe(no_mangle)]
extern "C" fn rustmd_mermaid_script(context: *mut c_void, report: ReportPreview) {
    let script = include_bytes!("../vendor/mermaid.min.js");
    report(context, script.as_ptr(), script.len());
}
