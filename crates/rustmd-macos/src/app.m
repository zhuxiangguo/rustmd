#import <AppKit/AppKit.h>

#import <WebKit/WebKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static NSString *const EditBlockMessage = @"editBlock";

static WKContentWorld *editorWorld(void) {
    return [WKContentWorld worldWithName:@"RustMDPreview"];
}

typedef void (*ReportPreview)(void *, const uint8_t *, size_t);
extern void rustmd_mermaid_script(void *, ReportPreview);
extern bool rustmd_render_preview(const uint8_t *, size_t, void *, ReportPreview);

@interface RustMDWindow : NSObject <NSApplicationDelegate, NSWindowDelegate, WKNavigationDelegate>
@property(nonatomic, strong) NSWindow *window;
@property(nonatomic, strong) NSTextView *editor;
@property(nonatomic, strong) NSScrollView *sourceScroll;
@property(nonatomic, strong) WKWebView *preview;
@property(nonatomic, strong) NSSegmentedControl *mode;
@property(nonatomic, strong) NSString *initialText;
@property(nonatomic, strong) NSURL *documentURL;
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
- (void)editPreviewBlock:(NSNumber *)offset;
- (void)openDocument:(id)sender;
@end

@interface RustMDPreviewHandler : NSObject <WKScriptMessageHandler>
@property(nonatomic, weak) RustMDWindow *controller;
@end

@implementation RustMDPreviewHandler
- (void)userContentController:(WKUserContentController *)contentController
      didReceiveScriptMessage:(WKScriptMessage *)message {
    if (message.frameInfo.mainFrame && [message.body isKindOfClass:NSNumber.class]) {
        [self.controller editPreviewBlock:message.body];
    }
}
@end

static void collectPreview(void *context, const uint8_t *bytes, size_t length) {
    NSMutableData *output = (__bridge NSMutableData *)context;
    [output appendBytes:bytes length:length];
}

static NSString *parsePreview(NSString *source) {
    NSString *fallback = @"<p class='notice'>此文档超出预览预算，切换到源码模式可继续编辑。</p>";
    if ([source lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > 5 * 1024 * 1024) return fallback;
    NSData *bytes = [source dataUsingEncoding:NSUTF8StringEncoding];
    NSMutableData *html = [NSMutableData data];
    if (!bytes || !rustmd_render_preview(bytes.bytes, bytes.length, (__bridge void *)html, collectPreview)) {
        return fallback;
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
        "h3{font-size:21px}.source-block:first-child>:first-child{margin-top:0}p,ul,ol,blockquote,pre,table{margin:0 0 1.15em}"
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

static NSString *readMarkdown(NSURL *url) {
    NSNumber *regular = nil;
    if (![url getResourceValue:&regular forKey:NSURLIsRegularFileKey error:NULL] || !regular.boolValue) {
        return nil;
    }
    NSFileHandle *file = [NSFileHandle fileHandleForReadingFromURL:url error:NULL];
    if (!file) return nil;
    const NSUInteger limit = 50 * 1024 * 1024;
    NSData *data = [file readDataUpToLength:limit + 1 error:NULL];
    [file closeAndReturnError:NULL];
    if (!data || data.length > limit) return nil;
    const uint8_t *bytes = data.bytes;
    NSUInteger bom = data.length >= 3 && bytes[0] == 0xef && bytes[1] == 0xbb && bytes[2] == 0xbf ? 3 : 0;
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
    [mode setToolTip:@"双击预览中的内容可定位到对应源码" forSegment:0];
    self.mode = mode;
    NSBox *divider = [NSBox new];
    divider.boxType = NSBoxSeparator;
    NSScrollView *scroll = [NSTextView scrollableTextView];
    self.sourceScroll = scroll;

    WKWebViewConfiguration *config = [WKWebViewConfiguration new];
    config.websiteDataStore = WKWebsiteDataStore.nonPersistentDataStore;
    config.defaultWebpagePreferences.allowsContentJavaScript = NO;
    RustMDPreviewHandler *handler = [RustMDPreviewHandler new];
    handler.controller = self;
    [config.userContentController addScriptMessageHandler:handler contentWorld:editorWorld() name:EditBlockMessage];
    NSString *script = @"document.addEventListener('dblclick', event => {"
        "const block = event.target.closest('[data-source-offset]');"
        "if (!block) return;"
        "event.preventDefault();"
        "window.webkit.messageHandlers.editBlock.postMessage(Number(block.dataset.sourceOffset));"
        "});";
    WKUserScript *userScript = [[WKUserScript alloc] initWithSource:script
        injectionTime:WKUserScriptInjectionTimeAtDocumentEnd forMainFrameOnly:YES inContentWorld:editorWorld()];
    [config.userContentController addUserScript:userScript];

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
    self.editor.automaticQuoteSubstitutionEnabled = NO;
    self.editor.automaticDashSubstitutionEnabled = NO;
    self.editor.automaticTextReplacementEnabled = NO;
    self.editor.automaticSpellingCorrectionEnabled = NO;
    self.editor.font = [NSFont monospacedSystemFontOfSize:15 weight:NSFontWeightRegular];
    self.editor.textContainerInset = NSMakeSize(24, 18);
    self.editor.string = self.initialText;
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
        NSString *body = parsePreview(source);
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

- (void)editPreviewBlock:(NSNumber *)offset {
    if (self.sourceMode || !self.previewLoaded) return;
    double index = offset.doubleValue;
    if (!isfinite(index) || index < 0 || index > self.editor.string.length || floor(index) != index) return;

    [self toggleMode:nil];
    NSRange caret = NSMakeRange((NSUInteger)index, 0);
    [self.editor setSelectedRange:caret];
    [self.editor scrollRangeToVisible:caret];
}

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    if (navigation != self.previewNavigation) return;
    self.previewLoaded = YES;
    if ([self.previewBody containsString:@"<code class=\"language-mermaid\">"]) renderMermaid(webView);
}

- (void)webView:(WKWebView *)webView decidePolicyForNavigationAction:(WKNavigationAction *)action
    decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler {
    BOOL localPage = action.navigationType == WKNavigationTypeOther &&
        [action.request.URL.absoluteString isEqualToString:@"about:blank"];
    decisionHandler(localPage ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
}

- (void)updateTitle {
    NSString *name = self.documentURL.lastPathComponent ?: @"RustMD";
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
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSString *source = readMarkdown(url);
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
                [self loadDocument:source url:url];
            });
        });
    }];
}

- (void)loadDocument:(NSString *)source url:(NSURL *)url {
    if ([self.editor hasMarkedText]) [self.editor unmarkText];
    self.documentURL = url;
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

- (BOOL)windowShouldClose:(NSWindow *)sender {
    if ([self.editor.string isEqualToString:self.initialText]) return YES;
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = @"放弃此窗口的编辑？";
    alert.informativeText = @"此原型仅用于验证编辑和排版，当前内容尚未保存。";
    [alert addButtonWithTitle:@"继续编辑"];
    [alert addButtonWithTitle:@"放弃"];
    return [alert runModal] == NSAlertSecondButtonReturn;
}
@end

static void installMenu(NSApplication *app, RustMDWindow *controller) {
    NSMenu *menu = [NSMenu new];
    NSMenuItem *applicationItem = [NSMenuItem new];
    [menu addItem:applicationItem];
    applicationItem.submenu = [[NSMenu alloc] initWithTitle:@"RustMD"];
    [applicationItem.submenu addItemWithTitle:@"退出 RustMD" action:@selector(terminate:) keyEquivalent:@"q"];

    NSMenuItem *fileItem = [NSMenuItem new];
    [menu addItem:fileItem];
    fileItem.submenu = [[NSMenu alloc] initWithTitle:@"文件"];
    NSMenuItem *openItem = [fileItem.submenu addItemWithTitle:@"打开…" action:@selector(openDocument:) keyEquivalent:@"o"];
    openItem.target = controller;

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
    NSMenuItem *toggle = [editItem.submenu addItemWithTitle:@"切换源码模式" action:@selector(toggleMode:) keyEquivalent:@"/"];
    toggle.target = controller;
    app.mainMenu = menu;
}

int rustmd_run(const uint8_t *bytes, size_t length, bool smoke) {
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];
        RustMDWindow *controller = [RustMDWindow new];
        controller.initialText = [[NSString alloc] initWithBytes:bytes length:length encoding:NSUTF8StringEncoding];
        if (!controller.initialText) return 1;
        if (smoke) {
            installMenu(app, controller);
            NSMenuItem *open = [app.mainMenu itemAtIndex:1].submenu.itemArray.firstObject;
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
            NSRange heading = [editor.string rangeOfString:@"## Markdown 示例"];
            if (heading.location == NSNotFound) return 8;
            NSString *click = @"[...document.querySelectorAll('h2')].find(node => node.textContent === 'Markdown 示例')"
                ".dispatchEvent(new MouseEvent('dblclick', { bubbles: true }));";
            [controller.preview evaluateJavaScript:click inFrame:nil inContentWorld:editorWorld() completionHandler:nil];
            deadline = [NSDate dateWithTimeIntervalSinceNow:3];
            while (!controller.sourceMode && deadline.timeIntervalSinceNow > 0) {
                [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode
                                       beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
            }
            if (!controller.sourceMode || !NSEqualRanges(editor.selectedRange, NSMakeRange(heading.location, 0))) return 9;
            [controller toggleMode:nil];
            deadline = [NSDate dateWithTimeIntervalSinceNow:10];
            while (!controller.previewLoaded && deadline.timeIntervalSinceNow > 0) {
                [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode
                                       beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
            }
            if (!controller.previewLoaded) return 14;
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
            NSURL *fixture = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:
                [NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"md"]]];
            NSString *expected = @"# 打开的文档\r\n";
            if (![[@"\uFEFF" stringByAppendingString:expected] writeToURL:fixture atomically:YES
                    encoding:NSUTF8StringEncoding error:NULL]) return 11;
            NSString *loaded = readMarkdown(fixture);
            [NSFileManager.defaultManager removeItemAtURL:fixture error:NULL];
            if (![loaded isEqualToString:expected]) return 12;
            [controller loadDocument:loaded url:fixture];
            if (![editor.string isEqualToString:expected] ||
                ![controller.window.title hasPrefix:fixture.lastPathComponent] ||
                editor.undoManager.canUndo) return 13;
            return 0;
        }
        installMenu(app, controller);
        app.delegate = controller;
        [app run];
        return 0;
    }
}
