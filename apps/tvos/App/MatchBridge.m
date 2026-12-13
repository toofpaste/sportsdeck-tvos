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
@property(nonatomic, copy) NSString *customUserAgent;
- (id)loadHTMLString:(NSString *)html baseURL:(NSURL *)base;
- (instancetype)initWithFrame:(CGRect)frame configuration:(id)configuration;
- (id)loadRequest:(NSURLRequest *)request;
- (void)stopLoading;
- (void)evaluateJavaScript:(NSString *)script completionHandler:(void (^)(id, NSError *))done;
@end
@protocol MatchPreferences <NSObject>
- (void)_setMediaSourceEnabled:(BOOL)enabled;
- (void)_setManagedMediaSourceEnabled:(BOOL)enabled;
@end

@protocol MatchConfig <NSObject>
@property(nonatomic) BOOL allowsInlineMediaPlayback;
@property(nonatomic) NSUInteger mediaTypesRequiringUserActionForPlayback;
@property(nonatomic) BOOL limitsNavigationsToAppBoundDomains;
@property(nonatomic, readonly) id userContentController;
@property(nonatomic, readonly) id<MatchPreferences> preferences;
@end
@protocol MatchScript
- (instancetype)initWithSource:(NSString *)source injectionTime:(NSInteger)time forMainFrameOnly:(BOOL)only;
- (void)addUserScript:(id)script;
@end

@interface MatchSurface : UIView
@property(nonatomic,strong) UIView<MatchWeb> *web;
@property(nonatomic,strong) NSURL *page;
@property(nonatomic,copy) NSString *failure;
@property(nonatomic,copy) NSString *capabilities;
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
#if TARGET_OS_TV
- (void)webView:(id)web didFinishNavigation:(id)navigation {
    // Probe the real engine. A selector existing on WKPreferences does not imply
    // that Media Source was compiled into this tvOS WebKit build.
    NSString *probe = @"(() => {"
        "const v=document.createElement('video'), codec='video/mp4; codecs=\"avc1.42E01E\"';"
        "function supports(t){try{return !!t?.isTypeSupported(codec)}catch{return false}}"
        "return [/iPhone/.test(navigator.userAgent),"
        "!!(v.canPlayType('application/vnd.apple.mpegurl')||v.canPlayType('application/x-mpegURL')),"
        "supports(window.MediaSource),supports(window.ManagedMediaSource)].map(Number).join('')})()";
    __weak MatchSurface *owner = self;
    [self.web evaluateJavaScript:probe completionHandler:^(id value, NSError *error) {
        if ([value isKindOfClass:NSString.class] && [value length] == 4 &&
            [value rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"01"] invertedSet]].location == NSNotFound) {
            owner.capabilities = value;
        } else {
            owner.capabilities = @"unknown";
        }
    }];
}
#endif
- (void)webView:(id)web didFailProvisionalNavigation:(id)navigation withError:(NSError *)error {
    if (error.code != NSURLErrorCancelled) self.failure = @"unavailable";
}
- (void)webView:(id)web didFailNavigation:(id)navigation withError:(NSError *)error {
    if (error.code != NSURLErrorCancelled) self.failure = @"unavailable";
}
- (void)webViewWebContentProcessDidTerminate:(id)web { self.failure = @"unavailable"; }
@end

#if TARGET_OS_TV
NSString *MatchViewCapabilities(UIView *view) {
    return ((MatchSurface *)view).capabilities ?: @"";
}

// Only ask for features actually provided by this runtime. Leave the default
// settings intact if a particular preference can't be changed.
static void ConfigureTVMedia(id<MatchConfig> config) {
    if (![config respondsToSelector:@selector(preferences)]) return;
    id<MatchPreferences> prefs = config.preferences;
    @try {
        if ([prefs respondsToSelector:@selector(_setMediaSourceEnabled:)])
            [prefs _setMediaSourceEnabled:YES];
    } @catch (NSException *exception) {}
    @try {
        if ([prefs respondsToSelector:@selector(_setManagedMediaSourceEnabled:)])
            [prefs _setManagedMediaSourceEnabled:YES];
    } @catch (NSException *exception) {}
}

UIView *MatchViewCreate(NSURL *url, BOOL mobile) {
#else
UIView *MatchViewCreate(NSURL *url) {
#endif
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
        if ([config respondsToSelector:@selector(setLimitsNavigationsToAppBoundDomains:)]) {
            config.limitsNavigationsToAppBoundDomains = YES;
        }
        if ([config respondsToSelector:@selector(setAllowsInlineMediaPlayback:)])
            config.allowsInlineMediaPlayback = YES;
        if ([config respondsToSelector:@selector(setMediaTypesRequiringUserActionForPlayback:)])
            config.mediaTypesRequiringUserActionForPlayback = 0;
#if TARGET_OS_TV
        ConfigureTVMedia(config);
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
        surface.web = (UIView<MatchWeb> *)[(id<MatchWeb>)[viewType alloc] initWithFrame:CGRectZero configuration:config];
        if (!surface.web) return nil;
        surface.web.navigationDelegate = surface;
        [surface addSubview:surface.web];
#if TARGET_OS_TV
        // Ask for the mobile WebKit layout only in this dedicated player. Never
        // change the user agent of the system, API calls or the general browser.
        if (mobile && [surface.web respondsToSelector:@selector(setCustomUserAgent:)]) {
            NSString *version = [UIDevice.currentDevice.systemVersion stringByReplacingOccurrencesOfString:@"." withString:@"_"];
            surface.web.customUserAgent = [NSString stringWithFormat:
                @"Mozilla/5.0 (iPhone; CPU iPhone OS %@ like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148", version];
        }
#if DEBUG
        if ([NSProcessInfo.processInfo.arguments containsObject:@"--tv-web-probe"]) {
            [surface.web loadHTMLString:@"<!doctype html><title>SportsDeck • ready</title><video playsinline></video>"
                                baseURL:url];
            return surface;
        }
#endif
#endif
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
