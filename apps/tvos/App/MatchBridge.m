#import "MatchBridge.h"
#import <TargetConditionals.h>
#if TARGET_OS_TV
#import <dlfcn.h>
#if DEBUG && TARGET_OS_SIMULATOR && __has_include("HLSFixture.h")
#import "HLSFixture.h"
#endif
#else
#import <WebKit/WebKit.h>
#endif

// tvOS has no public WKWebView SDK. Resolve the same interfaces at runtime there,
// and fall back to the phone handoff when that runtime is missing.
@protocol MatchWorld <NSObject>
+ (id)pageWorld;
@end

@protocol MatchWeb <NSObject>
@property(nonatomic, weak) id navigationDelegate;
@property(nonatomic, readonly) NSString *title;
@property(nonatomic, copy) NSString *customUserAgent;
- (id)loadHTMLString:(NSString *)html baseURL:(NSURL *)base;
- (instancetype)initWithFrame:(CGRect)frame configuration:(id)configuration;
- (id)loadRequest:(NSURLRequest *)request;
- (void)stopLoading;
- (void)evaluateJavaScript:(NSString *)script inFrame:(id)frame inContentWorld:(id)world
         completionHandler:(void (^)(id, NSError *))done;
- (void)evaluateJavaScript:(NSString *)script completionHandler:(void (^)(id, NSError *))done;
@end
@protocol MatchPreferences <NSObject>
- (void)_setMediaSourceEnabled:(BOOL)enabled;
- (void)_setManagedMediaSourceEnabled:(BOOL)enabled;
@end

@protocol MatchConfig <NSObject>
@property(nonatomic) BOOL allowsInlineMediaPlayback;
@property(nonatomic) NSUInteger mediaTypesRequiringUserActionForPlayback;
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
@property(nonatomic,strong) id playerFrame;
@property(nonatomic) NSUInteger audioRevision;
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
#if TARGET_OS_TV
        if (main) self.playerFrame = nil;
        else if (allowed && self.page.fragment.length &&
                 [url.absoluteString isEqualToString:[@"https://embedse.com/m/" stringByAppendingString:self.page.fragment]]) {
            self.playerFrame = target;
        }
#endif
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

UIView *MatchViewCreate(NSURL *url, BOOL mobile, BOOL muted) {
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
        if ([config respondsToSelector:@selector(setAllowsInlineMediaPlayback:)])
            config.allowsInlineMediaPlayback = YES;
        if ([config respondsToSelector:@selector(setMediaTypesRequiringUserActionForPlayback:)])
            config.mediaTypesRequiringUserActionForPlayback = 0;
#if TARGET_OS_TV
        ConfigureTVMedia(config);
        NSURL *scriptURL = [NSBundle.mainBundle URLForResource:@"MatchTV" withExtension:@"js"];
        NSString *controls = scriptURL ? [NSString stringWithContentsOfURL:scriptURL encoding:NSUTF8StringEncoding error:nil] : nil;
        NSString *js = controls.length ? [NSString stringWithFormat:
            @"(() => {\n%@\nconnectTVPlayer(%@);})();", controls, muted ? @"true" : @"false"] : nil;
        NSURL *nativeURL = [NSBundle.mainBundle URLForResource:@"NativeHLS" withExtension:@"js"];
        NSString *adapter = nativeURL ? [NSString stringWithContentsOfURL:nativeURL encoding:NSUTF8StringEncoding error:nil] : nil;
        if (!mobile && adapter.length) {
            NSString *native = [NSString stringWithFormat:
                @"\nif(location.origin==='https://embedse.com' && location.pathname.startsWith('/m/')"
                " && window!==top && parent===top){(%@)(url=>url.protocol==='https:');}", adapter];
            js = [js stringByAppendingString:native];
        }
        Class scriptType = NSClassFromString(@"WKUserScript");
        if (scriptType && js.length) {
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
        // Keep focus on the native remote controls and let video reach the TV edges.
        surface.web.userInteractionEnabled = NO;
        surface.web.accessibilityElementsHidden = YES;
        if ([surface.web respondsToSelector:@selector(scrollView)]) {
            UIScrollView *scroll = [surface.web valueForKey:@"scrollView"];
            scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
            scroll.scrollEnabled = NO;
        }
        // Ask for the mobile WebKit layout only in this dedicated player. Never
        // change the user agent of the system, API calls or the general browser.
        if (mobile && [surface.web respondsToSelector:@selector(setCustomUserAgent:)]) {
            NSString *version = [UIDevice.currentDevice.systemVersion stringByReplacingOccurrencesOfString:@"." withString:@"_"];
            surface.web.customUserAgent = [NSString stringWithFormat:
                @"Mozilla/5.0 (iPhone; CPU iPhone OS %@ like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148", version];
        }
#if DEBUG
        if ([NSProcessInfo.processInfo.arguments containsObject:@"--tv-hls-probe"]) {
#ifdef DECK_DEMO_PORT
            NSString *html = [NSString stringWithFormat:
                @"<!doctype html><title>SportsDeck • preparing</title>"
                "<style>body{margin:0;background:black}video{width:50vw;height:50vh}</style>"
                "<video muted loop playsinline></video><script>"
                "const src='http://127.0.0.1:%d/demo.m3u8';"
                "window.Hls=class {static isSupported(){return false} static Events={MANIFEST_PARSED:'ready',ERROR:'failed'}};"
                "(%@)(url=>url.href===src);"
                "const v=document.querySelector('video');"
                "let sound='waiting';"
                "%@\nconst remote=connectTVMedia(s=>sound=s==='deck-sound'?'sound':'muted',false);"
                "window.deckTV=cmd=>cmd==='status'?sound:remote(cmd);"
                "v.ontimeupdate=()=>{if(v.videoWidth===160 && v.currentTime>0.25)document.title='SportsDeck • decoded'};"
                "v.onerror=()=>document.title='SportsDeck • error-'+v.error.code;"
                "const h=new Hls();h.on('ready',()=>v.play().catch(()=>document.title='SportsDeck • blocked'));"
                "h.loadSource(src);h.attachMedia(v);</script>", DECK_DEMO_PORT, adapter, controls];
#else
            NSString *html = @"<!doctype html><title>SportsDeck • nofixture</title>";
#endif
            [surface.web loadHTMLString:html baseURL:url];
            return surface;
        }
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

#if TARGET_OS_TV
static void TVCommand(UIView *view, NSString *script) {
    @try {
        [((MatchSurface *)view).web evaluateJavaScript:script completionHandler:nil];
    } @catch (NSException *exception) {}
}

void MatchViewSetMuted(UIView *view, BOOL muted) {
    MatchSurface *surface = (MatchSurface *)view;
    NSUInteger revision = ++surface.audioRevision;
    // Deliver a real Unmute press directly to the game frame when possible.
    // A cross-frame postMessage may lose the original user interaction.
    if (!muted && surface.playerFrame) {
        @try {
            Class<MatchWorld> world = NSClassFromString(@"WKContentWorld");
            if ([world respondsToSelector:@selector(pageWorld)] &&
                [surface.web respondsToSelector:@selector(evaluateJavaScript:inFrame:inContentWorld:completionHandler:)]) {
                __weak MatchSurface *owner = surface;
                [surface.web evaluateJavaScript:
                    @"location.origin==='https://embedse.com' && parent===top && window!==top && window.deckTVUnmute?.()"
                    inFrame:surface.playerFrame inContentWorld:[world pageWorld]
                    completionHandler:^(id result, NSError *error) {
                        MatchSurface *current = owner;
                        if (current.web && current.audioRevision == revision && ![result isEqual:@YES])
                            TVCommand(current, @"window.deckTV?.('deck-unmute')");
                    }];
                return;
            }
        } @catch (NSException *exception) {}
    }
    TVCommand(surface, muted ? @"window.deckTV?.('deck-mute')" : @"window.deckTV?.('deck-unmute')");
}

void MatchViewSetFullscreen(UIView *view, BOOL fullscreen) {
    TVCommand(view, fullscreen ? @"window.deckTV?.('deck-full')" : @"window.deckTV?.('deck-inline')");
}

void MatchViewReadSound(UIView *view, void (^reply)(NSString *state)) {
    @try {
        [((MatchSurface *)view).web evaluateJavaScript:@"window.deckTV?.('status')"
            completionHandler:^(id value, NSError *error) {
                if ([value isEqual:@"muted"] || [value isEqual:@"sound"]) reply(value);
            }];
    } @catch (NSException *exception) {}
}

void MatchViewToggle(UIView *view) {
    TVCommand(view, @"window.deckTV?.('deck-toggle')");
}
#else
void MatchViewToggle(UIView *view) {
    @try {
        [((MatchSurface *)view).web evaluateJavaScript:
            @"document.querySelector('iframe')?.contentWindow.postMessage('deck-toggle','https://embedse.com')"
            completionHandler:nil];
    } @catch (NSException *exception) {}
}

#endif

void MatchViewClose(UIView *view) {
    @try {
        MatchSurface *surface = (MatchSurface *)view;
        surface.playerFrame = nil;
        surface.web.navigationDelegate = nil;
        [surface.web stopLoading];
        [surface.web removeFromSuperview];
        surface.web = nil;
    } @catch (NSException *exception) {}
}
