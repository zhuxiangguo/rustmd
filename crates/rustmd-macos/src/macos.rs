use rustmd_editor::{Document, MAX_BYTES};
use std::{
    ffi::{CString, c_char, c_int, c_void},
    io::Read,
    os::unix::ffi::OsStrExt,
};

const SAMPLE: &str = "# RustMD\n\n一个轻量的本地 **Markdown 编辑器**，适合写技术文档、笔记与长文。\n\n## 开始写作\n\n在「源码」中编辑，在「预览」中查看完整的文档排版。按 `⌘/` 快速切换。\n\n- **格式**包含粗体、*斜体*和行内代码\n- **结构**包含标题、列表、引用、表格和代码块\n\n> 文字是内容，排版让结构更清楚。\n\n## Markdown 示例\n\n| 功能 | 语法 |\n| --- | --- |\n| 标题 | `# 标题` |\n| 任务 | `- [x] 已完成` |\n\n```mermaid\nflowchart LR\n    A[写作] --> B[预览] --> C[发布]\n```\n\n```rust\nfn main() {\n    println!(\"Hello, RustMD!\");\n}\n```\n";

type ReportPreview = extern "C" fn(*mut c_void, *const u8, usize);

unsafe extern "C" {
    fn rustmd_run(bytes: *const u8, length: usize, path: *const c_char, smoke: bool) -> c_int;
}

pub fn run() {
    let argument = std::env::args_os().nth(1);
    let smoke = argument.as_deref() == Some(std::ffi::OsStr::new("--smoke-test"));
    let path = argument.filter(|_| !smoke);
    let contents = if let Some(path) = &path {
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
    if Document::from_bytes(&contents).is_err() {
        eprintln!("Expected valid UTF-8, at most 50 MiB.");
        std::process::exit(1);
    }
    let path = path.map(|path| CString::new(path.as_bytes()).expect("OS arguments contain no NUL"));
    // AppKit copies the input before entering its event loop.
    let status = unsafe {
        rustmd_run(
            contents.as_ptr(),
            contents.len(),
            path.as_ref().map_or(std::ptr::null(), |path| path.as_ptr()),
            smoke,
        )
    };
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
    editable: bool,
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
    let result = if editable {
        rustmd_markdown::render_editable_preview(source)
    } else {
        rustmd_markdown::render_preview(source)
    };
    let Ok(html) = result else {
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

type ReportHeading = extern "C" fn(*mut c_void, usize, u8, *const u8, usize);

#[unsafe(no_mangle)]
extern "C" fn rustmd_report_outline(
    bytes: *const u8,
    length: usize,
    context: *mut c_void,
    report: ReportHeading,
) {
    if bytes.is_null() || length > 5 * 1024 * 1024 {
        return;
    }
    // The NSData backing this buffer remains alive during the synchronous call.
    let Ok(source) = str::from_utf8(unsafe { std::slice::from_raw_parts(bytes, length) }) else {
        return;
    };
    let Ok(headings) = rustmd_markdown::headings(source, length) else {
        return;
    };
    let mut previous = 0;
    let mut offset = 0;
    for heading in headings {
        offset += source[previous..heading.range.start].encode_utf16().count();
        previous = heading.range.start;
        report(
            context,
            offset,
            heading.level,
            heading.title.as_ptr(),
            heading.title.len(),
        );
    }
}
