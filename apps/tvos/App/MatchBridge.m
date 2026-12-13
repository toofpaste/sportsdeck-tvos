#import "MatchBridge.h"
#import <TargetConditionals.h>
#if TARGET_OS_TV
#import <dlfcn.h>
#else
#import <WebKit/WebKit.h>
#endif

// tvOS has no public WKWebView SDK. Resolve the same interfaces at runtime there,
// and fall back to the phone handoff when that runtime is missing.
@protocol MatchWeb <NSObject>
@property(nonatomic, weak) id navigationDelegate;
@property(nonatomic, readonly) NSString *title;
- (instancetype)initWithFrame:(CGRect)frame configuration:(id)configuration;
- (id)loadRequest:(NSURLRequest *)request;
- (void)stopLoading;
- (void)evaluateJavaScript:(NSString *)script completionHandler:(void (^)(id, NSError *))done;
@end
@protocol MatchConfig <NSObject>
@property(nonatomic) BOOL allowsInlineMediaPlayback;
@property(nonatomic) NSUInteger mediaTypesRequiringUserActionForPlayback;
@property(nonatomic, readonly) id userContentController;
@end
@protocol MatchScript
- (instancetype)initWithSource:(NSString *)source injectionTime:(NSInteger)time forMainFrameOnly:(BOOL)only;
- (void)addUserScript:(id)script;
@end

@interface MatchSurface : UIView
@property(nonatomic,strong) UIView<MatchWeb> *web;
@property(nonatomic,strong) NSURL *page;
@property(nonatomic,copy) NSString *failure;
@end

@implementation MatchSurface
- (void)layoutSubviews {
    [super layoutSubviews];
    self.web.frame = self.bounds;
}
- (void)webView:(id)web decidePolicyForNavigationAction:(id)action decisionHandler:(void (^)(NSInteger))done {
    @try {
        id target = [action valueForKey:@"targetFrame"];
        NSURLRequest *request = [action valueForKey:@"request"];
        NSURL *url = request.URL;
        if (!target || !url || ([[action valueForKey:@"shouldPerformDownload"] boolValue])) {
            done(0);
            return;
        }
        BOOL main = [[target valueForKey:@"mainFrame"] boolValue];
        BOOL allowed = main ? ([url isEqual:self.page] || [url.absoluteString isEqual:@"https://toofpaste.github.io/sportsdeck-tvos/"])
          : [@[@"https", @"about", @"blob", @"data"] containsObject:url.scheme.lowercaseString];
        done(allowed ? 1 : 0);
    } @catch (NSException *exception) { done(0); }
}
// Also check the final URL after redirects. WebKit's global ten-domain list
// cannot represent all Premium mirrors. This surface is still wrapper-only.
- (void)webView:(id)web decidePolicyForNavigationResponse:(id)navigation decisionHandler:(void (^)(NSInteger))done {
    BOOL allowed = NO;
    @try {
        NSURLResponse *response = [navigation valueForKey:@"response"];
        NSURL *url = response.URL;
        BOOL main = [[navigation valueForKey:@"forMainFrame"] boolValue];
        allowed = main ? ([url isEqual:self.page] || [url.absoluteString isEqual:@"https://toofpaste.github.io/sportsdeck-tvos/"])
            : [@[@"https", @"about", @"blob", @"data"] containsObject:url.scheme.lowercaseString];
        if (main && !allowed) self.failure = @"unavailable";
    } @catch (NSException *exception) { self.failure = @"unavailable"; }
    done(allowed ? 1 : 0);
}
- (void)webView:(id)web didFailProvisionalNavigation:(id)navigation withError:(NSError *)error {
    if (error.code != NSURLErrorCancelled) self.failure = @"unavailable";
}
- (void)webView:(id)web didFailNavigation:(id)navigation withError:(NSError *)error {
    if (error.code != NSURLErrorCancelled) self.failure = @"unavailable";
}
- (void)webViewWebContentProcessDidTerminate:(id)web { self.failure = @"unavailable"; }
@end

UIView *MatchViewCreate(NSURL *url) {
    if (![url.absoluteString hasPrefix:@"https://toofpaste.github.io/sportsdeck-tvos/#"]) return nil;
    @try {
#if TARGET_OS_TV
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            for (NSString *path in @[@"/System/Library/Frameworks/WebKit.framework/WebKit",
                                      @"/System/Library/PrivateFrameworks/WebKit.framework/WebKit",
                                      @"/System/Library/StagedFrameworks/Safari/WebKit.framework/WebKit"]) {
                if (NSClassFromString(@"WKWebView")) break;
                dlopen(path.UTF8String, RTLD_LAZY | RTLD_LOCAL);
            }
        });
        Class viewType = NSClassFromString(@"WKWebView");
        Class configType = NSClassFromString(@"WKWebViewConfiguration");
#else
        Class viewType = WKWebView.class;
        Class configType = WKWebViewConfiguration.class;
#endif
        if (!viewType || !configType || ![viewType isSubclassOfClass:UIView.class]) return nil;
        id<MatchConfig> config = [configType new];
        config.allowsInlineMediaPlayback = YES;
        config.mediaTypesRequiringUserActionForPlayback = 0;
#if TARGET_OS_TV
        // Only a Play/Pause press from our own parent frame can control the video.
        NSString *js = @"if(location.origin==='https://embedse.com'&&parent!==window){"
            "addEventListener('message',e=>{if(e.source!==parent||e.origin!=='https://toofpaste.github.io'||e.data!=='deck-toggle')return;"
            "const v=document.querySelector('video');if(v){if(v.paused)v.play().catch(()=>{});else v.pause()}"
            "else document.querySelector('button[aria-label=\"Play\"]')?.click()})}";
        Class scriptType = NSClassFromString(@"WKUserScript");
        if (scriptType) {
            id script = [(id<MatchScript>)[scriptType alloc] initWithSource:js injectionTime:0 forMainFrameOnly:NO];
            [(id<MatchScript>)config.userContentController addUserScript:script];
        }
#endif
        MatchSurface *surface = [[MatchSurface alloc] initWithFrame:CGRectZero];
        surface.page = url;
        surface.web = [(id<MatchWeb>)[viewType alloc] initWithFrame:CGRectZero configuration:config];
        if (!surface.web) return nil;
        surface.web.navigationDelegate = surface;
        [surface addSubview:surface.web];
        [surface.web loadRequest:[NSURLRequest requestWithURL:url]];
        return surface;
    } @catch (NSException *exception) { return nil; }
}

NSString *MatchViewStatus(UIView *view) {
    @try {
        MatchSurface *surface = (MatchSurface *)view;
        if (surface.failure) return surface.failure;
        NSString *title = surface.web.title;
        if ([title hasPrefix:@"SportsDeck • "]) return [title substringFromIndex:@"SportsDeck • ".length];
        return @"loading";
    } @catch (NSException *exception) { return @"unavailable"; }
}

void MatchViewToggle(UIView *view) {
    @try {
        [((MatchSurface *)view).web evaluateJavaScript:
            @"document.querySelector('iframe')?.contentWindow.postMessage('deck-toggle','https://embedse.com')"
            completionHandler:nil];
    } @catch (NSException *exception) {}
}

void MatchViewClose(UIView *view) {
    @try {
        MatchSurface *surface = (MatchSurface *)view;
        surface.web.navigationDelegate = nil;
        [surface.web stopLoading];
        [surface.web removeFromSuperview];
        surface.web = nil;
    } @catch (NSException *exception) {}
}
