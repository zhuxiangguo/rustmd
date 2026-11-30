#import <AppKit/AppKit.h>
#include <unistd.h>
#include <errno.h>
#include <fcntl.h>

#import <WebKit/WebKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static WKContentWorld *editorWorld(void) {
    return [WKContentWorld worldWithName:@"RustMDPreview"];
}

typedef void (*ReportPreview)(void *, const uint8_t *, size_t);
extern void rustmd_mermaid_script(void *, ReportPreview);
extern bool rustmd_render_preview(const uint8_t *, size_t, void *, ReportPreview, bool);
typedef void (*ReportHeading)(void *, size_t, uint8_t, const uint8_t *, size_t);
extern void rustmd_report_outline(const uint8_t *, size_t, void *, ReportHeading);

@interface RustMDWindow : NSObject <NSApplicationDelegate, NSWindowDelegate, NSTextViewDelegate, WKNavigationDelegate>
@property(nonatomic, strong) NSWindow *window;
@property(nonatomic, strong) NSTextView *editor;
@property(nonatomic, strong) NSScrollView *sourceScroll;
@property(nonatomic, strong) WKWebView *preview;
@property(nonatomic, strong) NSSegmentedControl *mode;
@property(nonatomic, strong) NSString *initialText;
@property(nonatomic, strong) NSURL *documentURL;
@property(nonatomic, strong) NSData *savedBytes;
@property(nonatomic, copy) NSString *previewBody;
@property(nonatomic) BOOL sourceMode;
@property(nonatomic) BOOL openingDocument;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) BOOL parseRunning;
@property(nonatomic) BOOL refreshPending;
@property(nonatomic) BOOL previewLoaded;
@property(nonatomic, strong) WKNavigation *previewNavigation;
- (void)buildWindow;
- (void)refresh;
- (void)toggleMode:(id)sender;
- (void)openDocument:(id)sender;
- (BOOL)applyPreviewEdit:(NSArray *)arguments;
- (IBAction)findDocument:(id)sender;
- (IBAction)showOutline:(id)sender;
- (IBAction)exportDocument:(id)sender;
@property(nonatomic) NSInteger previewScrollY;
@end

@interface PreviewEditHandler : NSObject <WKScriptMessageHandler>
@property(nonatomic, weak) RustMDWindow *windowController;
@end

@implementation PreviewEditHandler
- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message {
    if (message.frameInfo.mainFrame && [message.body isKindOfClass:NSArray.class]) {
        [self.windowController applyPreviewEdit:message.body];
    }
}
@end

static void collectPreview(void *context, const uint8_t *bytes, size_t length) {
    NSMutableData *output = (__bridge NSMutableData *)context;
    [output appendBytes:bytes length:length];
}

static NSString *parseMarkdown(NSString *source, BOOL editable) {
    if ([source lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > 5 * 1024 * 1024) return nil;
    NSData *bytes = [source dataUsingEncoding:NSUTF8StringEncoding];
    NSMutableData *html = [NSMutableData data];
    if (!bytes || !rustmd_render_preview(bytes.bytes, bytes.length, (__bridge void *)html, collectPreview, editable)) {
        return nil;
    }
    return [[NSString alloc] initWithData:html encoding:NSUTF8StringEncoding];
}

static NSString *previewPage(NSString *body) {
    NSString *head =
        @"<!doctype html><html lang='zh-CN'><head><meta charset='utf-8'>"
        "<meta name='viewport' content='width=device-width, initial-scale=1'>"
        "<meta http-equiv='Content-Security-Policy' content=\"default-src 'none'; style-src 'unsafe-inline'\">"
        "<style>"
        ":root {color-scheme:light dark;--paper:#fff;--ink:#20262e;--muted:#526171;--line:#dce3e9;"
        "--code:#f2f5f8;--accent:#1b65a4;--quote:#f4f8fb}"
        "@media(prefers-color-scheme:dark){:root{--paper:#20242a;--ink:#e6edf3;--muted:#a9b6c3;"
        "--line:#43505d;--code:#2b333c;--accent:#8cc8ff;--quote:#26313c}}"
        "*{box-sizing:border-box}body{margin:0;background:var(--paper);color:var(--ink);"
        "font:16px/1.8 -apple-system,BlinkMacSystemFont,sans-serif;overflow-wrap:anywhere}"
        "main{width:88%;margin:0 auto;padding:45px 0 56px}"
        "h1,h2,h3,h4,h5,h6{line-height:1.3;margin:1.45em 0 .58em;letter-spacing:-.02em}"
        "h1{font-size:42px}h2{font-size:26px;border-bottom:1px solid var(--line);padding-bottom:.35em}"
        "h3{font-size:21px}main>:first-child{margin-top:0}p,ul,ol,blockquote,pre,table{margin:0 0 1.15em}"
        "ul,ol{padding-left:1.6em}li p,li>ul,li>ol{margin:0}li+li{margin-top:.25em}"
        "blockquote{border-left:3px solid var(--accent);padding:.72em 1em;background:var(--quote);color:var(--muted)}"
        "blockquote>:last-child{margin-bottom:0}code{font:.88em ui-monospace,Menlo,monospace;"
        "background:var(--code);padding:.12em .32em;border-radius:4px}"
        "pre{background:var(--code);border:1px solid var(--line);border-radius:8px;padding:14px 16px;overflow:auto}"
        "pre code{background:none;padding:0;overflow-wrap:normal}"
        ".table-scroll{overflow-x:auto;margin-bottom:1.15em}.table-scroll table{margin:0;min-width:100%;border-collapse:collapse;overflow-wrap:normal}.table-scroll th,.table-scroll td{min-width:8em;overflow-wrap:anywhere}th,td{border:1px solid var(--line);padding:.5em .75em;text-align:start}"
        "th{background:var(--code)}hr{border:0;border-top:1px solid var(--line);margin:2em 0}"
        ".link{color:var(--accent);text-decoration:underline}.image,.notice{color:var(--muted)}"
        ".diagram{margin:0 0 1.15em;overflow-x:auto;text-align:center;padding:.4em 0}"
        ".diagram svg{display:block;margin:0 auto;height:auto;color:#20262e}"
        ".diagram-error{color:var(--muted)}"
        ".edit-block{position:relative}.edit-block:first-child>h1{margin-top:0}"
        ".block-edit{position:absolute;right:0;top:0;opacity:0;color:var(--accent);background:var(--paper);"
        "border:1px solid var(--line);border-radius:4px;padding:.25em .6em}"
        ".edit-block:hover>.block-edit,.block-edit:focus-visible{opacity:1}"
        ".block-input{width:100%;min-height:5em;resize:vertical;display:block;font:14px/1.6 ui-monospace,monospace;"
        "color:var(--ink);background:var(--code);border:1px solid var(--line);padding:.65em}"
        ".block-actions{margin:.35em 0 1em;display:flex;gap:.5em}"
        ".image:before{content:'[图片] '}"
        "</style></head><body><main>";
    return [NSString stringWithFormat:@"%@%@</main></body></html>", head, body];
}

static void renderMermaid(WKWebView *preview) {
    NSMutableData *mermaidBytes = [NSMutableData data];
    rustmd_mermaid_script((__bridge void *)mermaidBytes, collectPreview);
    NSString *mermaid = [[NSString alloc] initWithData:mermaidBytes encoding:NSUTF8StringEncoding];
    NSString *renderDiagrams =
        @"\n(async () => {"
        "const blocks = document.querySelectorAll('pre > code.language-mermaid');"
        "if (!blocks.length) return;"
        "mermaid.initialize({startOnLoad:false,securityLevel:'strict',htmlLabels:false,"
        "suppressErrorRendering:true,maxTextSize:16000,maxEdges:300});"
        "for (const [index, code] of Array.from(blocks).entries()) {"
        "const pre = code.parentElement;"
        "const output = document.createElement('div');"
        "output.className = 'diagram';"
        "try {"
        "if (index >= 32) throw new Error();"
        "pre.after(output);"
        "const result = await mermaid.render('rustmd-diagram-' + index, code.textContent, output);"
        "output.innerHTML = result.svg;"
        "pre.remove();"
        "} catch {"
        "output.remove();"
        "const notice = document.createElement('p');"
        "notice.className = 'diagram-error';"
        "notice.textContent = 'Mermaid 图表无法渲染，已保留源码。';"
        "pre.before(notice);"
        "}"
        "}"
        "})();";
    [preview evaluateJavaScript:[mermaid stringByAppendingString:renderDiagrams]
        inFrame:nil inContentWorld:editorWorld() completionHandler:nil];
}

static NSData *readMarkdownBytes(NSURL *url) {
    NSNumber *regular = nil;
    if (![url getResourceValue:&regular forKey:NSURLIsRegularFileKey error:NULL] || !regular.boolValue) {
        return nil;
    }
    NSFileHandle *file = [NSFileHandle fileHandleForReadingFromURL:url error:NULL];
    if (!file) return nil;
    const NSUInteger limit = 50 * 1024 * 1024;
    NSData *data = [file readDataUpToLength:limit + 1 error:NULL];
    [file closeAndReturnError:NULL];
    return data.length <= limit ? data : nil;
}

static BOOL hasBOM(NSData *data) {
    const uint8_t *bytes = data.bytes;
    return data.length >= 3 && bytes[0] == 0xef && bytes[1] == 0xbb && bytes[2] == 0xbf;
}

static NSString *decodeMarkdown(NSData *data) {
    if (!data) return nil;
    const uint8_t *bytes = data.bytes;
    NSUInteger bom = hasBOM(data) ? 3 : 0;
    if (data.length == bom) return @"";
    return [[NSString alloc] initWithBytes:bytes + bom length:data.length - bom encoding:NSUTF8StringEncoding];
}

@implementation RustMDWindow
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    [self buildWindow];
    [self.window makeKeyAndOrderFront:nil];
    [NSApp activate];
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender { return YES; }

- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)sender {
    if (!self.window.isVisible || [self windowShouldClose:self.window]) return NSTerminateNow;
    return NSTerminateCancel;
}

- (void)buildWindow {
    self.window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 880, 620)
                                             styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable | NSWindowStyleMaskMiniaturizable
                                               backing:NSBackingStoreBuffered defer:NO];
    self.window.title = @"RustMD · 预览";
    self.window.delegate = self;
    [self.window center];

    NSView *content = self.window.contentView;
    NSSegmentedControl *mode = [NSSegmentedControl segmentedControlWithLabels:@[@"预览", @"源码"]
        trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:@selector(toggleMode:)];
    mode.selectedSegment = 0;
    [mode setWidth:64 forSegment:0];
    [mode setWidth:64 forSegment:1];
    self.mode = mode;
    NSBox *divider = [NSBox new];
    divider.boxType = NSBoxSeparator;
    NSScrollView *scroll = [NSTextView scrollableTextView];
    self.sourceScroll = scroll;

    WKWebViewConfiguration *config = [WKWebViewConfiguration new];
    config.websiteDataStore = WKWebsiteDataStore.nonPersistentDataStore;
    config.defaultWebpagePreferences.allowsContentJavaScript = NO;
    PreviewEditHandler *handler = [PreviewEditHandler new];
    handler.windowController = self;
    [config.userContentController addScriptMessageHandler:handler contentWorld:editorWorld() name:@"applyEdit"];
    self.preview = [[WKWebView alloc] initWithFrame:NSZeroRect configuration:config];
    self.preview.navigationDelegate = self;
    [self.preview setAccessibilityLabel:@"Markdown 预览"];
    for (NSView *view in @[mode, divider, scroll, self.preview]) {
        view.translatesAutoresizingMaskIntoConstraints = NO;
        [content addSubview:view];
    }
    self.editor = (NSTextView *)scroll.documentView;
    self.editor.richText = NO;
    self.editor.allowsUndo = YES;
    self.editor.usesFindBar = YES;
    self.editor.automaticQuoteSubstitutionEnabled = NO;
    self.editor.automaticDashSubstitutionEnabled = NO;
    self.editor.automaticTextReplacementEnabled = NO;
    self.editor.automaticSpellingCorrectionEnabled = NO;
    self.editor.font = [NSFont monospacedSystemFontOfSize:15 weight:NSFontWeightRegular];
    self.editor.textContainerInset = NSMakeSize(24, 18);
    self.editor.string = self.initialText;
    self.editor.delegate = self;
    [self updateTitle];
    self.editor.backgroundColor = NSColor.textBackgroundColor;
    [self.editor setAccessibilityLabel:@"Markdown 源码编辑器"];
    scroll.hidden = YES;
    [NSLayoutConstraint activateConstraints:@[
        [mode.centerXAnchor constraintEqualToAnchor:content.centerXAnchor],
        [mode.topAnchor constraintEqualToAnchor:content.topAnchor constant:10],
        [divider.topAnchor constraintEqualToAnchor:mode.bottomAnchor constant:10],
        [divider.leadingAnchor constraintEqualToAnchor:content.leadingAnchor],
        [divider.trailingAnchor constraintEqualToAnchor:content.trailingAnchor],
        [scroll.topAnchor constraintEqualToAnchor:divider.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:content.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:content.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:content.bottomAnchor],
        [self.preview.topAnchor constraintEqualToAnchor:scroll.topAnchor],
        [self.preview.leadingAnchor constraintEqualToAnchor:scroll.leadingAnchor],
        [self.preview.trailingAnchor constraintEqualToAnchor:scroll.trailingAnchor],
        [self.preview.bottomAnchor constraintEqualToAnchor:scroll.bottomAnchor],
    ]];
    [self refresh];
}

- (void)toggleMode:(id)sender {
    BOOL showSource = sender == self.mode ? self.mode.selectedSegment == 1 : !self.sourceMode;
    if (showSource == self.sourceMode) return;
    if (!showSource && [self.editor hasMarkedText]) [self.editor unmarkText];
    self.sourceMode = showSource;
    self.generation++;
    self.previewLoaded = NO;
    self.previewNavigation = nil;
    self.mode.selectedSegment = showSource ? 1 : 0;
    self.sourceScroll.hidden = !showSource;
    self.preview.hidden = showSource;
    [self updateTitle];
    [self.window makeFirstResponder:showSource ? (NSView *)self.editor : self.preview];
    [self refresh];
}

- (void)refresh {
    if (self.sourceMode) return;
    if (self.parseRunning) {
        self.refreshPending = YES;
        return;
    }
    NSString *source = [self.editor.string copy];
    NSUInteger generation = self.generation;
    self.parseRunning = YES;
    __weak RustMDWindow *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *body = parseMarkdown(source, YES) ?: @"<p class='notice'>此文档超出预览预算，切换到源码模式可继续编辑。</p>";
        dispatch_async(dispatch_get_main_queue(), ^{
            RustMDWindow *controller = weakSelf;
            controller.parseRunning = NO;
            if (controller.generation == generation && !controller.sourceMode) {
                controller.previewBody = body;
                controller.previewLoaded = NO;
                controller.previewNavigation = [controller.preview loadHTMLString:previewPage(body) baseURL:nil];
            }
            if (controller.refreshPending) {
                controller.refreshPending = NO;
                [controller refresh];
            }
        });
    });
}

- (BOOL)applyPreviewEdit:(NSArray *)arguments {
    if (self.sourceMode || !self.previewLoaded || arguments.count != 5 ||
        ![arguments[0] isKindOfClass:NSNumber.class] || ![arguments[1] isKindOfClass:NSNumber.class] ||
        ![arguments[2] isKindOfClass:NSNumber.class] || ![arguments[3] isKindOfClass:NSString.class] ||
        ![arguments[4] isKindOfClass:NSNumber.class]) return NO;
    NSUInteger start = [arguments[1] unsignedIntegerValue], end = [arguments[2] unsignedIntegerValue];
    NSString *source = self.editor.string;
    if ([arguments[0] unsignedIntegerValue] != self.generation || start > end || end > source.length) return NO;
    NSRange range = NSMakeRange(start, end - start);
    NSString *old = [source substringWithRange:range];
    NSString *replacement = arguments[3];
    NSString *normalized = [[old stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"]
        stringByReplacingOccurrencesOfString:@"\r" withString:@"\n"];
    if ([normalized isEqualToString:replacement]) {
        [self refresh];
        return YES;
    }
    NSString *lineEnding = @"\n";
    NSRange firstBreak = [old rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"\r\n"]];
    if (firstBreak.location != NSNotFound && [old characterAtIndex:firstBreak.location] == '\r') {
        lineEnding = firstBreak.location + 1 < old.length && [old characterAtIndex:firstBreak.location + 1] == '\n'
            ? @"\r\n" : @"\r";
    }
    replacement = [replacement stringByReplacingOccurrencesOfString:@"\n" withString:lineEnding];
    NSUInteger size = [source lengthOfBytesUsingEncoding:NSUTF8StringEncoding] -
        [old lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    if ([replacement lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > 50 * 1024 * 1024 - MIN(size, 50 * 1024 * 1024)) {
        [self showSaveError:@"修改后文档将超过 50 MiB。"];
        return NO;
    }
    [self.editor insertText:replacement replacementRange:range];
    self.previewScrollY = MAX(0, [arguments[4] integerValue]);
    self.generation++;
    self.previewLoaded = NO;
    [self refresh];
    return YES;
}

- (void)enableBlockEditing:(WKWebView *)webView {
    NSString *script = [NSString stringWithFormat:
        @"(() => {window.scrollTo(0,%ld);const generation=%lu;"
        "document.addEventListener('click',event=>{"
        "const trigger=event.target.closest('.block-edit');if(!trigger||document.querySelector('.block-input'))return;"
        "const block=trigger.parentElement;const original=[...block.children];"
        "const input=document.createElement('textarea');input.className='block-input';"
        "input.setAttribute('aria-label','Markdown 源码');input.value=block.dataset.source;"
        "const actions=document.createElement('div');actions.className='block-actions';"
        "const apply=document.createElement('button'),cancel=document.createElement('button');"
        "apply.textContent='应用';cancel.textContent='取消';actions.append(apply,cancel);"
        "const close=()=>{input.remove();actions.remove();original.forEach(el=>el.hidden=false);trigger.focus();};"
        "apply.onclick=()=>{window.webkit.messageHandlers.applyEdit.postMessage([generation,Number(block.dataset.start),"
        "Number(block.dataset.end),input.value,window.scrollY]);};cancel.onclick=close;"
        "input.onkeydown=e=>{if(e.isComposing)return;if(e.key==='Escape'){e.preventDefault();close();}"
        "if(e.key==='Enter'&&(e.metaKey||e.ctrlKey)){e.preventDefault();apply.click();}};"
        "original.forEach(el=>el.hidden=true);block.append(input,actions);input.focus();"
        "});})();", (long)self.previewScrollY, (unsigned long)self.generation];
    [webView evaluateJavaScript:script inFrame:nil inContentWorld:editorWorld() completionHandler:nil];
}

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    if (navigation != self.previewNavigation) return;
    self.previewLoaded = YES;
    [self enableBlockEditing:webView];
    if ([self.previewBody containsString:@"<code class=\"language-mermaid\">"]) renderMermaid(webView);
}

- (void)webView:(WKWebView *)webView decidePolicyForNavigationAction:(WKNavigationAction *)action
    decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler {
    BOOL localPage = action.navigationType == WKNavigationTypeOther &&
        [action.request.URL.absoluteString isEqualToString:@"about:blank"];
    decisionHandler(localPage ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
}

- (void)updateTitle {
    NSString *name = self.documentURL.lastPathComponent ?: @"未命名";
    self.window.documentEdited = [self hasUnsavedChanges];
    self.window.title = [NSString stringWithFormat:@"%@ · %@", name, self.sourceMode ? @"源码" : @"预览"];
}

- (void)openDocument:(id)sender {
    if (!self.window.isVisible || self.openingDocument || self.window.attachedSheet) return;
    self.openingDocument = YES;
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.allowedContentTypes = @[
        [UTType typeWithFilenameExtension:@"md"],
        [UTType typeWithFilenameExtension:@"markdown"],
    ];
    panel.allowsMultipleSelection = NO;
    [panel beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse response) {
        if (response != NSModalResponseOK) {
            self.openingDocument = NO;
            return;
        }
        NSURL *url = panel.URL;
        if (self.documentURL && [url.URLByResolvingSymlinksInPath.URLByStandardizingPath
                isEqual:self.documentURL.URLByResolvingSymlinksInPath.URLByStandardizingPath] &&
                [self hasUnsavedChanges]) {
            self.openingDocument = NO;
            return;
        }
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSData *bytes = readMarkdownBytes(url);
            NSString *source = decodeMarkdown(bytes);
            dispatch_async(dispatch_get_main_queue(), ^{
                self.openingDocument = NO;
                if (!self.window.isVisible) return;
                if (!source) {
                    NSAlert *alert = [NSAlert new];
                    alert.messageText = @"无法打开 Markdown 文档";
                    alert.informativeText = @"请确认文件可读取、采用 UTF-8 编码且大小不超过 50 MiB。";
                    [alert beginSheetModalForWindow:self.window completionHandler:nil];
                    return;
                }
                if (![self windowShouldClose:self.window]) return;
                [self loadDocument:source url:url bytes:bytes];
            });
        });
    }];
}

- (void)loadDocument:(NSString *)source url:(NSURL *)url bytes:(NSData *)bytes {
    if ([self.editor hasMarkedText]) [self.editor unmarkText];
    self.documentURL = url;
    self.savedBytes = bytes;
    self.previewScrollY = 0;
    self.initialText = source;
    self.editor.string = source;
    [self.editor.undoManager removeAllActions];
    [self.editor setSelectedRange:NSMakeRange(0, 0)];
    [self.editor scrollRangeToVisible:NSMakeRange(0, 0)];
    self.generation++;
    self.previewLoaded = NO;
    self.previewNavigation = nil;
    [self.preview stopLoading];
    [self updateTitle];
    [self refresh];
}

static void collectHeading(void *context, size_t offset, uint8_t level, const uint8_t *bytes, size_t length) {
    NSMutableArray *entries = (__bridge NSMutableArray *)context;
    NSString *title = [[NSString alloc] initWithBytes:bytes length:length encoding:NSUTF8StringEncoding];
    [entries addObject:@[@(offset), @(level), title.length ? title : @"（空标题）"]];
}

- (void)findDocument:(id)sender {
    if (!self.sourceMode) [self toggleMode:nil];
    NSMenuItem *action = [NSMenuItem new];
    action.tag = NSTextFinderActionShowFindInterface;
    [self.editor performTextFinderAction:action];
}

- (void)showOutline:(id)sender {
    NSString *source = self.editor.string;
    NSMutableArray *entries = [NSMutableArray array];
    if ([source lengthOfBytesUsingEncoding:NSUTF8StringEncoding] <= 5 * 1024 * 1024) {
        NSData *data = [source dataUsingEncoding:NSUTF8StringEncoding];
        rustmd_report_outline(data.bytes, data.length, (__bridge void *)entries, collectHeading);
    }
    if (!entries.count) {
        NSAlert *notice = [NSAlert new];
        notice.messageText = @"当前文档没有可显示的大纲";
        [notice beginSheetModalForWindow:self.window completionHandler:nil];
        return;
    }
    NSPopUpButton *choices = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 320, 28) pullsDown:NO];
    for (NSArray *entry in entries) {
        NSUInteger level = [entry[1] unsignedIntegerValue];
        NSString *title = entry[2];
        if (title.length > 100) title = [[title substringToIndex:100] stringByAppendingString:@"…"];
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:NULL keyEquivalent:@""];
        item.indentationLevel = level ? level - 1 : 0;
        [choices.menu addItem:item];
    }
    [choices selectItemAtIndex:0];
    NSAlert *outline = [NSAlert new];
    outline.messageText = @"文档大纲";
    outline.accessoryView = choices;
    [outline addButtonWithTitle:@"跳转"];
    [outline addButtonWithTitle:@"取消"];
    if ([outline runModal] != NSAlertFirstButtonReturn) return;
    NSUInteger position = [entries[choices.indexOfSelectedItem][0] unsignedIntegerValue];
    if (!self.sourceMode) [self toggleMode:nil];
    NSRange caret = NSMakeRange(position, 0);
    [self.editor setSelectedRange:caret];
    [self.editor scrollRangeToVisible:caret];
}

- (void)exportDocument:(id)sender {
    if (self.window.attachedSheet) return;
    if ([self.editor hasMarkedText]) [self.editor unmarkText];
    NSString *body = parseMarkdown(self.editor.string, NO);
    if (!body) {
        [self showSaveError:@"文档超出 HTML 导出的解析预算。"];
        return;
    }
    NSSavePanel *panel = [NSSavePanel savePanel];
    panel.allowedContentTypes = @[UTTypeHTML];
    NSString *name = self.documentURL.lastPathComponent.stringByDeletingPathExtension ?: @"未命名";
    panel.nameFieldStringValue = [name stringByAppendingPathExtension:@"html"];
    panel.directoryURL = self.documentURL.URLByDeletingLastPathComponent;
    if ([panel runModal] != NSModalResponseOK) return;
    NSURL *target = panel.URL;
    if (![target.pathExtension.lowercaseString isEqualToString:@"html"] ||
        (self.documentURL && [target.URLByResolvingSymlinksInPath.URLByStandardizingPath
            isEqual:self.documentURL.URLByResolvingSymlinksInPath.URLByStandardizingPath])) {
        [self showSaveError:@"请选择独立的 .html 文件作为导出位置。"];
        return;
    }
    NSData *expected = readMarkdownBytes(target);
    NSData *output = [previewPage(body) dataUsingEncoding:NSUTF8StringEncoding];
    [self writeDocument:output toURL:target expected:expected];
}

- (BOOL)hasUnsavedChanges {
    return [self.editor.string compare:self.initialText options:NSLiteralSearch] != NSOrderedSame;
}

- (void)textDidChange:(NSNotification *)notification {
    self.window.documentEdited = [self hasUnsavedChanges];
}

- (void)newDocument:(id)sender {
    if (self.openingDocument || self.window.attachedSheet || ![self windowShouldClose:self.window]) return;
    [self loadDocument:@"" url:nil bytes:nil];
    if (!self.sourceMode) [self toggleMode:nil];
}

- (void)saveDocument:(id)sender {
    if (!self.window.attachedSheet) [self saveChoosingPath:NO];
}

- (void)saveDocumentAs:(id)sender {
    if (!self.window.attachedSheet) [self saveChoosingPath:YES];
}

- (BOOL)saveChoosingPath:(BOOL)choosePath {
    if ([self.editor hasMarkedText]) [self.editor unmarkText];
    NSURL *target = self.documentURL;
    NSData *expected = self.savedBytes;
    if (choosePath || !target) {
        NSSavePanel *panel = [NSSavePanel savePanel];
        panel.allowedContentTypes = @[[UTType typeWithFilenameExtension:@"md"],
                                      [UTType typeWithFilenameExtension:@"markdown"]];
        panel.nameFieldStringValue = target.lastPathComponent ?: @"未命名.md";
        panel.directoryURL = target.URLByDeletingLastPathComponent;
        if ([panel runModal] != NSModalResponseOK) return NO;
        target = panel.URL;
        if (![target isEqual:self.documentURL]) expected = readMarkdownBytes(target);
    }
    NSString *source = [self.editor.string copy];
    NSData *content = [source dataUsingEncoding:NSUTF8StringEncoding];
    NSMutableData *bytes = [NSMutableData data];
    if (hasBOM(self.savedBytes)) [bytes appendBytes:"\xef\xbb\xbf" length:3];
    if (content && content.length <= 50 * 1024 * 1024 - bytes.length) {
        [bytes appendData:content];
        if ([self writeDocument:bytes toURL:target expected:expected]) {
            self.documentURL = target;
            self.savedBytes = bytes;
            self.initialText = source;
            [self updateTitle];
            return YES;
        }
    } else {
        [self showSaveError:@"文档须为有效 UTF-8，且不超过 50 MiB。"];
    }
    return NO;
}

- (void)showSaveError:(NSString *)message {
    NSAlert *alert = [NSAlert new];
    alert.messageText = @"无法保存 Markdown 文档";
    alert.informativeText = message;
    [alert runModal];
}

- (BOOL)writeDocument:(NSData *)bytes toURL:(NSURL *)target expected:(NSData *)expected {
    NSFileCoordinator *coordinator = [[NSFileCoordinator alloc] initWithFilePresenter:nil];
    NSError *coordinationError = nil;
    __block NSError *writeError = nil;
    __block BOOL conflict = NO;
    __block BOOL saved = NO;
    [coordinator coordinateWritingItemAtURL:target options:NSFileCoordinatorWritingForReplacing
        error:&coordinationError byAccessor:^(NSURL *url) {
            NSNumber *link = nil;
            [url getResourceValue:&link forKey:NSURLIsSymbolicLinkKey error:NULL];
            NSData *current = readMarkdownBytes(url);
            if (link.boolValue || (expected && ![expected isEqualToData:current])) {
                conflict = YES;
                return;
            }
            if (expected && [bytes isEqualToData:current]) {
                saved = YES;
                return;
            }
            if (expected) {
                saved = [bytes writeToURL:url options:NSDataWritingAtomic error:&writeError];
                return;
            }
            NSURL *temporary = [url.URLByDeletingLastPathComponent
                URLByAppendingPathComponent:[@"." stringByAppendingString:NSUUID.UUID.UUIDString]];
            if (![bytes writeToURL:temporary options:NSDataWritingWithoutOverwriting error:&writeError]) return;
            saved = linkat(AT_FDCWD, temporary.fileSystemRepresentation, AT_FDCWD,
                           url.fileSystemRepresentation, 0) == 0;
            if (!saved) writeError = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:nil];
            [NSFileManager.defaultManager removeItemAtURL:temporary error:NULL];
        }];
    if (!saved) {
        NSString *message = conflict ? @"磁盘上的文件已改变或无法安全替换，请另存为其他文件。"
            : (writeError ?: coordinationError).localizedDescription;
        [self showSaveError:message ?: @"写入失败，当前编辑内容仍保留在窗口中。"];
    }
    return saved;
}

- (BOOL)windowShouldClose:(NSWindow *)sender {
    if ([self.editor hasMarkedText]) [self.editor unmarkText];
    if (![self hasUnsavedChanges]) return YES;
    NSAlert *alert = [NSAlert new];
    alert.messageText = @"保存当前文档的修改？";
    [alert addButtonWithTitle:@"保存"];
    [alert addButtonWithTitle:@"取消"];
    [alert addButtonWithTitle:@"放弃"];
    NSModalResponse response = [alert runModal];
    if (response == NSAlertFirstButtonReturn) return [self saveChoosingPath:NO];
    return response == NSAlertThirdButtonReturn;
}
@end

static void installMenu(NSApplication *app, RustMDWindow *controller) {
    NSMenu *menu = [NSMenu new];
    NSMenuItem *applicationItem = [NSMenuItem new];
    [menu addItem:applicationItem];
    applicationItem.submenu = [[NSMenu alloc] initWithTitle:@"RustMD"];
    NSMenuItem *quit = [applicationItem.submenu addItemWithTitle:@"退出 RustMD"
        action:@selector(terminate:) keyEquivalent:@"q"];
    quit.target = app;

    NSMenuItem *fileItem = [NSMenuItem new];
    [menu addItem:fileItem];
    fileItem.submenu = [[NSMenu alloc] initWithTitle:@"文件"];
    NSMenuItem *openItem = [fileItem.submenu addItemWithTitle:@"打开…" action:@selector(openDocument:) keyEquivalent:@"o"];
    openItem.target = controller;
    NSMenuItem *newItem = [fileItem.submenu addItemWithTitle:@"新建" action:@selector(newDocument:) keyEquivalent:@"n"];
    newItem.target = controller;
    NSMenuItem *save = [fileItem.submenu addItemWithTitle:@"保存" action:@selector(saveDocument:) keyEquivalent:@"s"];
    save.target = controller;
    NSMenuItem *saveAs = [fileItem.submenu addItemWithTitle:@"另存为…" action:@selector(saveDocumentAs:) keyEquivalent:@"s"];
    saveAs.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
    saveAs.target = controller;
    [fileItem.submenu addItemWithTitle:@"关闭窗口" action:@selector(performClose:) keyEquivalent:@"w"];

    NSMenuItem *export = [fileItem.submenu addItemWithTitle:@"导出 HTML…" action:@selector(exportDocument:) keyEquivalent:@""];
    export.target = controller;

    NSMenuItem *editItem = [NSMenuItem new];
    [menu addItem:editItem];
    editItem.submenu = [[NSMenu alloc] initWithTitle:@"编辑"];
    [editItem.submenu addItemWithTitle:@"撤销" action:@selector(undo:) keyEquivalent:@"z"];
    NSMenuItem *redo = [editItem.submenu addItemWithTitle:@"重做" action:@selector(redo:) keyEquivalent:@"z"];
    redo.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
    [editItem.submenu addItem:[NSMenuItem separatorItem]];
    [editItem.submenu addItemWithTitle:@"剪切" action:@selector(cut:) keyEquivalent:@"x"];
    [editItem.submenu addItemWithTitle:@"复制" action:@selector(copy:) keyEquivalent:@"c"];
    [editItem.submenu addItemWithTitle:@"粘贴" action:@selector(paste:) keyEquivalent:@"v"];
    [editItem.submenu addItemWithTitle:@"全选" action:@selector(selectAll:) keyEquivalent:@"a"];
    [editItem.submenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *find = [editItem.submenu addItemWithTitle:@"查找与替换…" action:@selector(findDocument:) keyEquivalent:@"f"];
    find.target = controller;
    NSMenuItem *outline = [editItem.submenu addItemWithTitle:@"文档大纲…" action:@selector(showOutline:) keyEquivalent:@"j"];
    outline.target = controller;
    NSMenuItem *toggle = [editItem.submenu addItemWithTitle:@"切换源码模式" action:@selector(toggleMode:) keyEquivalent:@"/"];
    toggle.target = controller;
    app.mainMenu = menu;
}

int rustmd_run(const uint8_t *bytes, size_t length, const char *path, bool smoke) {
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];
        RustMDWindow *controller = [RustMDWindow new];
        NSData *initialBytes = [NSData dataWithBytes:bytes length:length];
        controller.initialText = decodeMarkdown(initialBytes);
        if (path) {
            controller.documentURL = [NSURL fileURLWithFileSystemRepresentation:path isDirectory:NO relativeToURL:nil];
            controller.savedBytes = initialBytes;
        }
        if (!controller.initialText) return 1;
        if (smoke) {
            installMenu(app, controller);
            NSMenu *applicationMenu = [app.mainMenu itemAtIndex:0].submenu;
            NSMenuItem *quit = [applicationMenu itemWithTitle:@"退出 RustMD"];
            if (quit.target != app || quit.action != @selector(terminate:) ||
                ![quit.keyEquivalent isEqualToString:@"q"] ||
                quit.keyEquivalentModifierMask != NSEventModifierFlagCommand) return 16;
            NSMenu *fileMenu = [app.mainMenu itemAtIndex:1].submenu;
            NSMenuItem *close = [fileMenu itemWithTitle:@"关闭窗口"];
            if (close.action != @selector(performClose:) || ![close.keyEquivalent isEqualToString:@"w"] ||
                close.keyEquivalentModifierMask != NSEventModifierFlagCommand) return 17;
            NSMenu *editMenu = [app.mainMenu itemAtIndex:2].submenu;
            NSMenuItem *cut = [editMenu itemWithTitle:@"剪切"];
            if (cut.action != @selector(cut:) || ![cut.keyEquivalent isEqualToString:@"x"] ||
                cut.keyEquivalentModifierMask != NSEventModifierFlagCommand) return 18;
            NSMenuItem *open = fileMenu.itemArray.firstObject;
            if (open.action != @selector(openDocument:) || ![open.keyEquivalent isEqualToString:@"o"]) return 10;
            [controller buildWindow];
            NSTextView *editor = controller.editor;
            NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:3];
            while (!controller.previewLoaded && deadline.timeIntervalSinceNow > 0) {
                [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode
                                       beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
            }
            if (!controller.previewLoaded || controller.preview.hidden || !controller.sourceScroll.hidden ||
                ![controller.previewBody containsString:@"<h1>RustMD</h1>"] ||
                ![controller.previewBody containsString:@"<table>"]) return 3;
            [controller toggleMode:nil];
            if (controller.sourceScroll.hidden || !controller.preview.hidden ||
                ![editor.string isEqualToString:controller.initialText]) return 4;
            NSRange selection = [editor.string rangeOfString:@"**Markdown 编辑器**"];
            if (selection.location == NSNotFound) return 5;
            [editor setSelectedRange:selection];
            [controller toggleMode:nil];
            [controller toggleMode:nil];
            if (!NSEqualRanges(editor.selectedRange, selection) ||
                ![editor.string isEqualToString:controller.initialText]) return 6;
            [editor insertText:@"**更新内容**" replacementRange:selection];
            [controller toggleMode:nil];
            deadline = [NSDate dateWithTimeIntervalSinceNow:3];
            while ((controller.parseRunning || !controller.previewLoaded) && deadline.timeIntervalSinceNow > 0) {
                [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode
                                       beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
            }
            if (!controller.previewLoaded ||
                ![controller.previewBody containsString:@"<strong>更新内容</strong>"]) return 7;
            __block BOOL doubleClickHandled = NO;
            __block BOOL defaultAllowed = NO;
            NSString *click = @"document.querySelector('h2').dispatchEvent("
                "new MouseEvent('dblclick', { bubbles: true, cancelable: true }));";
            [controller.preview evaluateJavaScript:click inFrame:nil inContentWorld:editorWorld()
                completionHandler:^(id result, NSError *error) {
                    defaultAllowed = !error && [result boolValue];
                    doubleClickHandled = YES;
                }];
            deadline = [NSDate dateWithTimeIntervalSinceNow:3];
            while (!doubleClickHandled && deadline.timeIntervalSinceNow > 0) {
                [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode
                                       beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
            }
            if (!defaultAllowed || controller.sourceMode || controller.preview.hidden) return 9;
            deadline = [NSDate dateWithTimeIntervalSinceNow:10];
            __block BOOL diagramRendered = NO;
            while (!diagramRendered && deadline.timeIntervalSinceNow > 0) {
                __block BOOL checked = NO;
                [controller.preview evaluateJavaScript:@"Boolean(document.querySelector('.diagram svg'))"
                    inFrame:nil inContentWorld:editorWorld() completionHandler:^(id result, NSError *error) {
                        diagramRendered = !error && [result boolValue];
                        checked = YES;
                    }];
                do {
                    [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode
                                           beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.03]];
                } while (!checked && deadline.timeIntervalSinceNow > 0);
            }
            if (!diagramRendered) return 15;
            NSString *editBlock = @"(() => {document.querySelector('.block-edit').click();"
                "const input=document.querySelector('.block-input');if(!input)return false;"
                "input.value='# 就地编辑';document.querySelector('.block-actions button').click();return true;})()";
            [controller.preview evaluateJavaScript:editBlock inFrame:nil
                inContentWorld:editorWorld() completionHandler:nil];
            deadline = [NSDate dateWithTimeIntervalSinceNow:3];
            while (![controller.previewBody containsString:@"<h1>就地编辑</h1>"] &&
                deadline.timeIntervalSinceNow > 0) {
                [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode
                                       beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
            }
            if (controller.sourceMode || ![editor.string hasPrefix:@"# 就地编辑\n\n"] ||
                ![controller.previewBody containsString:@"<h1>就地编辑</h1>"]) return 25;
            NSString *exported = parseMarkdown(editor.string, NO);
            if (![exported containsString:@"<h1>就地编辑</h1>"] ||
                [exported containsString:@"data-source="]) return 26;
            NSMutableArray *outline = [NSMutableArray array];
            NSData *outlineData = [editor.string dataUsingEncoding:NSUTF8StringEncoding];
            rustmd_report_outline(outlineData.bytes, outlineData.length, (__bridge void *)outline, collectHeading);
            if (outline.count < 2 || ![outline[0][2] isEqualToString:@"就地编辑"]) return 27;
            NSURL *fixture = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:
                [NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"md"]]];
            NSString *expected = @"# 打开的文档\r\n";
            if (![[@"\uFEFF" stringByAppendingString:expected] writeToURL:fixture atomically:YES
                    encoding:NSUTF8StringEncoding error:NULL]) return 11;
            NSData *fixtureBytes = readMarkdownBytes(fixture);
            NSString *loaded = decodeMarkdown(fixtureBytes);
            if (![loaded isEqualToString:expected]) return 12;
            [controller loadDocument:loaded url:fixture bytes:fixtureBytes];
            if (![editor.string isEqualToString:expected] ||
                ![controller.window.title hasPrefix:fixture.lastPathComponent] ||
                editor.undoManager.canUndo) return 13;
            if (![controller saveChoosingPath:NO] ||
                ![readMarkdownBytes(fixture) isEqualToData:fixtureBytes]) return 19;
            [editor insertText:@"中文" replacementRange:NSMakeRange(2, 0)];
            if (![controller hasUnsavedChanges] || ![controller saveChoosingPath:NO]) return 20;
            NSData *updated = readMarkdownBytes(fixture);
            [NSFileManager.defaultManager removeItemAtURL:fixture error:NULL];
            if (!hasBOM(updated) || ![decodeMarkdown(updated) isEqualToString:@"# 中文打开的文档\r\n"] ||
                [controller hasUnsavedChanges]) return 21;
            [controller newDocument:nil];
            if (editor.string.length || controller.documentURL || !controller.sourceMode) return 22;
            if (![controller writeDocument:updated toURL:fixture expected:nil]) return 23;
            NSData *created = readMarkdownBytes(fixture);
            [NSFileManager.defaultManager removeItemAtURL:fixture error:NULL];
            if (![created isEqualToData:updated]) return 24;
            return 0;
        }
        installMenu(app, controller);
        app.delegate = controller;
        [app run];
        return 0;
    }
}
