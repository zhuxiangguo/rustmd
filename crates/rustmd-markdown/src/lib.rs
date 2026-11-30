use pulldown_cmark::{CodeBlockKind, Event, Options, Parser, Tag};
use std::ops::Range;

const MAX_BYTES: usize = 5 * 1024 * 1024;
const MAX_LINE_BYTES: usize = 1024 * 1024;
const MAX_EVENTS: usize = 200_000;
const MAX_DEPTH: usize = 64;

#[derive(Debug, PartialEq, Eq)]
pub struct Heading {
    pub range: Range<usize>,
    pub level: u8,
    pub title: String,
}

#[derive(Debug, PartialEq, Eq)]
pub struct ParseLimit;

fn preview_parser(source: &str, file_bytes: usize) -> Result<Parser<'_>, ParseLimit> {
    if file_bytes.max(source.len()) > MAX_BYTES
        || source
            .split(['\r', '\n'])
            .any(|line| line.len() > MAX_LINE_BYTES)
    {
        return Err(ParseLimit);
    }
    let options =
        Options::ENABLE_TABLES | Options::ENABLE_TASKLISTS | Options::ENABLE_STRIKETHROUGH;
    Ok(Parser::new_ext(source, options))
}

pub fn render_preview(source: &str) -> Result<String, ParseLimit> {
    render(source, false)
}

pub fn render_editable_preview(source: &str) -> Result<String, ParseLimit> {
    render(source, true)
}

fn render(source: &str, editable: bool) -> Result<String, ParseLimit> {
    use pulldown_cmark::{TagEnd, html};
    use std::fmt::Write;

    let mut last_byte = 0;
    let mut position = 0;

    let mut exceeded_limit = false;
    let mut depth = 0;
    let events = preview_parser(source, source.len())?
        .into_offset_iter()
        .enumerate()
        .scan((), |_, (index, (event, range))| {
            let opening = editable && depth == 0 && matches!(event, Event::Start(_));
            let anchor = if opening {
                position += source[last_byte..range.start].encode_utf16().count();
                last_byte = range.start;
                let text = source[range.clone()].trim_end_matches(['\r', '\n']);
                let end = position + text.encode_utf16().count();
                let mut wrapper = format!(
                    r#"<div class="edit-block" data-start="{position}" data-end="{end}" data-source=""#
                );
                for ch in text.chars() {
                    match ch {
                        '&' => wrapper.push_str("&amp;"),
                        '"' => wrapper.push_str("&quot;"),
                        '<' => wrapper.push_str("&lt;"),
                        '>' => wrapper.push_str("&gt;"),
                        '\r' => wrapper.push_str("&#13;"),
                        '\n' => wrapper.push_str("&#10;"),
                        ch => { let _ = wrapper.write_char(ch); }
                    }
                }
                wrapper.push_str(r#""><button class="block-edit" type="button" aria-label="编辑此块">编辑</button>"#);
                Some(Event::Html(wrapper.into()))
            } else {
                None
            };
            match &event {
                Event::Start(_) => depth += 1,
                Event::End(_) => depth -= 1,
                _ => {}
            }
            if index >= MAX_EVENTS || depth > MAX_DEPTH {
                exceeded_limit = true;
                return None;
            }
            let end_block = (editable && depth == 0 && matches!(event, Event::End(_)))
                .then(|| Event::Html("</div>".into()));
            let diagram = matches!(&event, Event::Start(Tag::CodeBlock(CodeBlockKind::Fenced(info)))
                if info.split_whitespace().next().is_some_and(|name| name.eq_ignore_ascii_case("mermaid")));
            let table_open = matches!(&event, Event::Start(Tag::Table(_)))
                .then(|| Event::Html(r#"<div class="table-scroll" tabindex="0" aria-label="表格">"#.into()));
            let table_close = matches!(&event, Event::End(TagEnd::Table))
                .then(|| Event::Html("</div>".into()));
            let event = match event {
                Event::Start(Tag::CodeBlock(_)) if diagram =>
                    Event::Start(Tag::CodeBlock(CodeBlockKind::Fenced("mermaid".into()))),
                Event::Html(text) | Event::InlineHtml(text) => Event::Text(text),
                Event::Start(Tag::Link { .. }) => {
                    Event::InlineHtml(r#"<span class="link">"#.into())
                }
                Event::Start(Tag::Image { .. }) => {
                    Event::InlineHtml(r#"<span class="image">"#.into())
                }
                Event::End(TagEnd::Link | TagEnd::Image) => Event::InlineHtml("</span>".into()),
                other => other,
            };
            Some([anchor, table_open, Some(event), table_close, end_block])
        })
        .flatten()
        .flatten();
    let mut output = String::new();
    html::push_html(&mut output, events);
    if exceeded_limit {
        return Err(ParseLimit);
    }
    Ok(output)
}

pub fn headings(source: &str, file_bytes: usize) -> Result<Vec<Heading>, ParseLimit> {
    let mut result = Vec::new();
    let mut current: Option<Heading> = None;
    let mut depth = 0;

    for (index, (event, range)) in preview_parser(source, file_bytes)?
        .into_offset_iter()
        .enumerate()
    {
        if index >= MAX_EVENTS {
            return Err(ParseLimit);
        }
        match &event {
            Event::Start(_) => {
                depth += 1;
                if depth > MAX_DEPTH {
                    return Err(ParseLimit);
                }
            }
            Event::End(_) => depth -= 1,
            _ => {}
        }
        match event {
            Event::Start(Tag::Heading { level, .. }) => {
                current = Some(Heading {
                    range,
                    level: level as u8,
                    title: String::new(),
                });
            }
            Event::End(pulldown_cmark::TagEnd::Heading(_)) => {
                if let Some(heading) = current.take() {
                    result.push(heading);
                }
            }
            Event::Text(text) | Event::Code(text) => {
                if let Some(heading) = current.as_mut() {
                    heading.title.push_str(&text);
                }
            }
            Event::SoftBreak | Event::HardBreak => {
                if let Some(heading) = current.as_mut() {
                    heading.title.push(' ');
                }
            }
            _ => {}
        }
    }
    Ok(result)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn marks_mermaid_fences_and_scrollable_tables() {
        let source =
            "```Mermaid\nflowchart LR\nA --> B\n```\n\n| A | B |\n| --- | --- |\n| 1 | 2 |";
        let html = render_preview(source).unwrap();
        assert!(html.contains(r#"class="language-mermaid""#));
        assert!(html.contains(r#"class="table-scroll""#));
        assert!(html.contains("A --&gt; B"));
    }

    #[test]
    fn renders_document_structure_without_active_content() {
        let source = "# Title\n\n**bold** and [link](javascript:alert%281%29)\n\n![photo](https://example.com/p.png)\n\n<script>test</script>\n";
        let html = render_preview(source).unwrap();
        assert!(html.contains("<h1>Title</h1>"));
        assert!(html.contains("<strong>bold</strong>"));
        assert!(html.contains(r#"<span class="link">link</span>"#));
        assert!(html.contains(r#"<span class="image">photo</span>"#));
        assert!(html.contains("&lt;script&gt;test&lt;/script&gt;"));
        assert!(!html.contains("example.com") && !html.contains("javascript:"));
    }

    #[test]
    fn finds_real_headings_and_preserves_duplicate_ranges() {
        let source = "# **标题**\r\n\n```\n# hidden\n```\n\n## 标题";
        let headings = headings(source, source.len()).unwrap();
        assert_eq!(headings.len(), 2);
        assert_eq!(headings[0].title, "标题");
        assert_eq!(headings[1].title, "标题");
        assert_eq!(headings[1].level, 2);
        assert_eq!(&source[headings[1].range.clone()], "## 标题");
    }

    #[test]
    fn limits_pathological_lines_and_file_size() {
        assert_eq!(
            headings(&"x".repeat(MAX_LINE_BYTES + 1), 0),
            Err(ParseLimit)
        );
        assert_eq!(headings("", MAX_BYTES + 1), Err(ParseLimit));
    }
}
