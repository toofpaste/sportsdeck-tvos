#import "PremiumWeb.h"
#import <TargetConditionals.h>
#if TARGET_OS_TV
#import <dlfcn.h>
#else
#import <WebKit/WebKit.h>
#endif

// tvOS has no public WebKit framework. Use the same runtime availability guard
// as the existing match player. Never fall back to a shared browser profile.
@protocol SEStore <NSObject>
+ (id)dataStoreForIdentifier:(NSUUID *)identifier;
+ (id)nonPersistentDataStore;
+ (NSSet *)allWebsiteDataTypes;
- (void)removeDataOfTypes:(NSSet *)types modifiedSince:(NSDate *)date completionHandler:(void (^)(void))done;
@end
@protocol SEConfig <NSObject>
@property(nonatomic,strong) id websiteDataStore;
@property(nonatomic) BOOL allowsInlineMediaPlayback;
@property(nonatomic) NSUInteger mediaTypesRequiringUserActionForPlayback;
@end
@protocol SEWeb <NSObject>
@property(nonatomic,weak) id navigationDelegate;
@property(nonatomic,readonly) NSURL *URL;
@property(nonatomic,readonly) UIScrollView *scrollView;
- (instancetype)initWithFrame:(CGRect)frame configuration:(id)config;
- (id)loadRequest:(NSURLRequest *)request;
- (id)loadHTMLString:(NSString *)html baseURL:(NSURL *)base;
- (void)stopLoading;
- (void)setAllMediaPlaybackSuspended:(BOOL)suspended completionHandler:(void (^)(void))completion;
- (void)evaluateJavaScript:(NSString *)script completionHandler:(void (^)(id,NSError *))completion;
@end

static id<SEStore> Store(void) {
    static id<SEStore> store;
    if (store) return store;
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
    Class<SEStore> cls = NSClassFromString(@"WKWebsiteDataStore");
#else
    Class<SEStore> cls = (Class<SEStore>)WKWebsiteDataStore.class;
#endif
    if ([cls respondsToSelector:@selector(dataStoreForIdentifier:)]) {
        NSUUID *profile = [[NSUUID alloc] initWithUUIDString:@"579973C8-111D-4335-A6A7-786F4EB4115C"];
        store = [cls dataStoreForIdentifier:profile];
    }
    if (!store) store = [cls nonPersistentDataStore];
    return store;
}

@interface SEPanel : UIView
@property(nonatomic,strong) UIView<SEWeb> *web;
@property(nonatomic,copy) NSSet<NSString *> *mirrors;
@property(nonatomic,copy) NSString *requestedPath;
@property(nonatomic) BOOL playback;
@property(nonatomic) BOOL canSuspend;
@property(nonatomic,copy) NSString *script;
@property(nonatomic) BOOL completed;
@property(nonatomic) BOOL approving;
@property(nonatomic,copy) NSString *failure;
@property(nonatomic) NSUInteger revision;
@property(nonatomic) BOOL committed;
@property(nonatomic) BOOL simulatedApproval;
@property(nonatomic) BOOL fixture;
@end
@implementation SEPanel
- (void)layoutSubviews {
    [super layoutSubviews];
    self.web.frame = self.bounds;
}
- (BOOL)allows:(NSURL *)url main:(BOOL)main {
    if (!url) return NO;
    if (self.fixture && ([url.absoluteString isEqualToString:@"about:blank"] ||
                         (!main && [url.absoluteString isEqualToString:@"about:srcdoc"]))) return YES;
    if (!main && [url.absoluteString isEqualToString:@"about:blank"]) return YES;
    if (![url.scheme.lowercaseString isEqualToString:@"https"] || url.user || url.password ||
        (url.port && url.port.integerValue != 443)) return NO;
    NSString *host = url.host.lowercaseString;
    // The provider chooses the path for each SSO redirect. Constrain origins
    // and methods instead of pinning the intermediate route names.
    if ([host isEqualToString:@"auth.streamea.st"]) return YES;
    if (!main && [host isEqualToString:@"challenges.cloudflare.com"]) return YES;
    return [self.mirrors containsObject:host];
}
- (void)webView:(id)web decidePolicyForNavigationAction:(id)action decisionHandler:(void (^)(NSInteger))done {
    BOOL allowed = NO;
    @try {
        id frame = [action valueForKey:@"targetFrame"];
        NSURLRequest *request = [action valueForKey:@"request"];
        BOOL main = [[frame valueForKey:@"mainFrame"] boolValue];
        allowed = frame && ![[action valueForKey:@"shouldPerformDownload"] boolValue] &&
            [self allows:request.URL main:main] && (!main || self.fixture || [request.HTTPMethod isEqual:@"GET"]);
        if (main && allowed && [request.URL.host.lowercaseString isEqual:@"auth.streamea.st"] &&
            [request.URL.path isEqual:@"/device/login"]) {
            // Invalidate the old page immediately, before WebKit starts the load.
            // A poll of the QR page must not tear down the approval request.
            self.revision++;
            self.completed = NO;
            self.committed = NO;
            self.approving = YES;
        }
        if (main && !allowed && !self.committed) self.failure = @"blocked";
    } @catch (NSException *exception) { allowed = NO; }
    done(allowed ? 1 : 0);
}
- (void)webView:(id)web decidePolicyForNavigationResponse:(id)navigation decisionHandler:(void (^)(NSInteger))done {
    BOOL allowed = NO;
    @try {
        NSURLResponse *response = [navigation valueForKey:@"response"];
        BOOL main = [[navigation valueForKey:@"forMainFrame"] boolValue];
        allowed = [self allows:response.URL main:main];
        if (main && !allowed) self.failure = @"blocked";
        if (main && allowed && [response isKindOfClass:NSHTTPURLResponse.class]) {
            NSInteger status = ((NSHTTPURLResponse *)response).statusCode;
            if (status >= 400) {
                self.failure = [NSString stringWithFormat:@"HTTP %ld", (long)status];
                allowed = NO;
            }
        }
    } @catch (NSException *exception) { allowed = NO; }
    done(allowed ? 1 : 0);
}
- (void)webView:(id)web didStartProvisionalNavigation:(id)nav {
    self.revision++;
    self.committed = NO;
    self.completed = NO;
    self.failure = nil;
}
- (void)webView:(id)web didCommitNavigation:(id)nav {
    self.committed = YES;
    self.failure = nil;
    if (self.canSuspend) {
        // Never start a player behind the schedule, feed picker or account page.
        BOOL selected = self.playback && [self.mirrors containsObject:self.web.URL.host.lowercaseString]
            && [self.web.URL.path isEqual:self.requestedPath];
#if DEBUG && TARGET_OS_SIMULATOR
        if (self.fixture) selected = self.playback;
#endif
        [self.web setAllMediaPlaybackSuspended:!selected completionHandler:nil];
    }
}
- (void)webView:(id)web didFinishNavigation:(id)nav { self.completed = YES; }
- (void)webView:(id)web didFailNavigation:(id)nav withError:(NSError *)error {
    if (error.code != NSURLErrorCancelled && !self.failure && !self.committed)
        self.failure = [NSString stringWithFormat:@"network %ld", (long)error.code];
}
- (void)webView:(id)web didFailProvisionalNavigation:(id)nav withError:(NSError *)error {
    [self webView:web didFailNavigation:nav withError:error];
}
- (void)webViewWebContentProcessDidTerminate:(id)web { self.failure = @"browser closed"; }
@end

#if DEBUG && TARGET_OS_SIMULATOR
static NSString *Fixture(NSURL *url, BOOL approved) {
    BOOL linked = approved || [NSProcessInfo.processInfo.arguments containsObject:@"--premium-linked"];
    NSString *head = @"<meta http-equiv='Content-Security-Policy' content=\"default-src 'none'\">";
    NSString *body;
    if ([url.host isEqual:@"auth.streamea.st"]) {
        if ([url.path isEqual:@"/tv"]) body = @"<div id='code-display'>ABC 123</div><div id='countdown-text'>4:29</div>";
        else body = linked ? @"<title>My Account</title><a href='/logout/'>Sign out</a>" :
            @"<input type='password' autocomplete='current-password'><a href='/auth/google'>Google</a>";
    } else if ([url.path isEqual:@"/"]) {
        NSString *account = approved ? @"<a href='https://auth.streamea.st/my-account/'>My Account</a>" : @"";
        body = [account stringByAppendingString:@"<a hidden class='se-mob-auth-login' href='/login/'>Sign In</a><div id='se-live-matches'><a class='m-card--live' href='/nba/stars-waves/' data-team-names='Stars|Waves'></a></div>"];
        if (approved) {
            NSString *teams = [NSString stringWithFormat:@"data-team-names='North Stars|City Waves' data-time='%.0f'",
                NSDate.date.timeIntervalSince1970 - 600];
            body = [body stringByReplacingOccurrencesOfString:@"data-team-names='Stars|Waves'" withString:teams];
        }
    } else if ([url.path isEqual:@"/nba/stars-waves/3"]) {
        if ([NSProcessInfo.processInfo.arguments containsObject:@"--premium-video"]) {
            // A real H.264 clip inside an offline frame. Return to the app only
            // after WebKit confirms the transition to iOS video fullscreen.
            NSURL *file = [NSBundle.mainBundle URLForResource:@"demo1" withExtension:@"mp4"];
            NSString *clip = [[NSData dataWithContentsOfURL:file] base64EncodedStringWithOptions:0];
            return [NSString stringWithFormat:
                @"<meta name='viewport' content='width=device-width,initial-scale=1,viewport-fit=cover'>"
                "<meta http-equiv='Content-Security-Policy' content=\"default-src 'none'; frame-src 'self' about:; media-src data:; script-src 'unsafe-inline'; style-src 'unsafe-inline'\">"
                "<div id='se-player-root' data-se-stream-user-premium='1'>"
                "<iframe id='iframe' allow='autoplay; fullscreen; picture-in-picture' allowfullscreen srcdoc=\""
                "<video playsinline preload='auto' loop src='data:video/mp4;base64,%@'></video>"
                "<script>const v=document.querySelector('video');const timer=setInterval(()=>{"
                "if(!v.webkitDisplayingFullscreen && v.webkitPresentationMode!=='fullscreen')return;"
                "clearInterval(timer);setTimeout(()=>v.webkitExitFullscreen(),7000)},250)</script>\"></iframe></div>",clip];
        }
        // A fixed header and a paint-contained parent once shifted the entire
        // player down despite a correct videoWidth. No network or autoplay.
        head = @"<meta name='viewport' content='width=device-width,initial-scale=1,viewport-fit=cover'>"
            "<meta http-equiv='Content-Security-Policy' content=\"default-src 'none'; frame-src 'self' about:; img-src data:; style-src 'unsafe-inline'\">";
        NSString *pattern = @"<svg xmlns='http://www.w3.org/2000/svg' width='1600' height='900'>"
            "<path fill='#117569' d='M0 0h1600v900H0z'/><path stroke='#6dffd7' fill='none' stroke-width='12' d='M6 6h1588v888H6z'/>"
            "<circle cx='800' cy='450' r='176' fill='none' stroke='white' stroke-width='7'/>"
            "<path stroke='white' stroke-width='4' d='M800 0v900M0 450h1600'/></svg>";
        NSString *poster = [[pattern dataUsingEncoding:NSUTF8StringEncoding] base64EncodedStringWithOptions:0];
        body = [NSString stringWithFormat:
            @"<header class='se-chrome' style='position:fixed;inset:0 0 auto;height:90px;z-index:2147483647;background:red'>Test navigation</header>"
            "<main style='transform:translateZ(0);contain:paint;overflow:hidden;margin:100px 60px;height:50vh'>"
            "<div data-se-stream-user-premium='1' id='se-player-root'>"
            "<iframe id='iframe' srcdoc=\"<div style='filter:brightness(1);padding-top:45px'>"
            "<video playsinline poster='data:image/svg+xml;base64,%@'></video></div>\"></iframe>"
            "</div></main>", poster];
    } else {
        body = @"<li class='se-stream is-pro' data-se-stream-user-premium='1'><a class='se-stream__link' href='/nba/stars-waves/3'><span class='se-stream__name'>Stars HD</span></a></li>";
    }
    if (approved && [url.host isEqual:@"auth.streamea.st"] && ![url.path isEqual:@"/tv"]) {
        // A signed-in mirror can be usable even if the optional account page is down.
        body = @"<title>Temporarily unavailable</title>";
    }
    return [head stringByAppendingString:body];
}
#endif

UIView *PremiumCreate(NSURL *url, NSSet<NSString *> *mirrors, BOOL playback, BOOL fixture) {
    @try {
        id<SEStore> store = Store();
        if (!store) return nil;
        Class type = NSClassFromString(@"WKWebView");
        id<SEConfig> config = [NSClassFromString(@"WKWebViewConfiguration") new];
        if (!type || !config) return nil;
        config.websiteDataStore = store;
#if TARGET_OS_IOS
        ((WKWebViewConfiguration *)config).allowsPictureInPictureMediaPlayback = YES;
#endif
        if ([config respondsToSelector:@selector(setAllowsInlineMediaPlayback:)]) config.allowsInlineMediaPlayback = YES;
        SEPanel *surface = [[SEPanel alloc] initWithFrame:CGRectZero];
        surface.canSuspend = [type instancesRespondToSelector:@selector(setAllMediaPlaybackSuspended:completionHandler:)];
        surface.playback = playback;
        if ([config respondsToSelector:@selector(setMediaTypesRequiringUserActionForPlayback:)])
            config.mediaTypesRequiringUserActionForPlayback = (playback || surface.canSuspend) ? 0 : NSUIntegerMax;
        surface.mirrors = mirrors;
        if (![surface allows:url main:YES] || url.query || url.fragment) return nil;
        NSURL *script = [NSBundle.mainBundle URLForResource:@"StreamEast" withExtension:@"js"];
        if (script) surface.script = [NSString stringWithContentsOfURL:script encoding:NSUTF8StringEncoding error:nil];
        if (!surface.script.length) return nil;
        surface.web = (UIView<SEWeb> *)[(id<SEWeb>)[type alloc] initWithFrame:surface.bounds configuration:config];
        if (!surface.web) return nil;
        surface.web.navigationDelegate = surface;
        surface.web.scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
        surface.web.scrollView.scrollEnabled = NO;
        surface.web.userInteractionEnabled = NO;
        surface.web.accessibilityElementsHidden = YES;
        [surface addSubview:surface.web];
#if DEBUG && TARGET_OS_SIMULATOR
        surface.fixture = fixture;
#endif
        return PremiumNavigate(surface, url, playback, NO) ? surface : nil;
    } @catch (NSException *exception) { return nil; }
}

BOOL PremiumNavigate(UIView *surface, NSURL *url, BOOL playback, BOOL handoff) {
    SEPanel *panel = (SEPanel *)surface;
    @try {
        if (!panel.web || ![panel allows:url main:YES] || url.query || url.fragment) return NO;
        if (!panel.canSuspend && panel.playback != playback) return NO;
        NSURL *target = url;
        if (handoff) {
            // Re-enter the same provider handoff as a fresh visit to the selected
            // game. Only the allowlisted mirror and public game path leave this view.
            if (![panel.mirrors containsObject:url.host] || ![url.path isEqual:panel.requestedPath]) return NO;
            NSString *path = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:YES].percentEncodedPath;
            if ([path rangeOfString:@"^/[a-z0-9-]+/[a-z0-9_-]+/([1-9][0-9]{0,2}/?)?$"
                            options:NSRegularExpressionSearch].location == NSNotFound) return NO;
            NSString *encoded = [path stringByReplacingOccurrencesOfString:@"/" withString:@"%2F"];
            target = [NSURL URLWithString:[NSString stringWithFormat:
                @"https://auth.streamea.st/SsoHandoff.php?h=%@&p=%@",url.host,encoded]];
            if (![panel allows:target main:YES]) return NO;
        }
        if (panel.canSuspend) [panel.web setAllMediaPlaybackSuspended:YES completionHandler:nil];
        panel.playback = playback;
        panel.revision++;
        panel.completed = NO;
        panel.committed = NO;
        panel.failure = nil;
        panel.approving = NO;
        panel.requestedPath = url.path;
#if DEBUG && TARGET_OS_SIMULATOR
        if (panel.fixture) {
            static NSUInteger outages = 0;
            if ([url.path isEqual:@"/"] && [NSProcessInfo.processInfo.arguments containsObject:@"--premium-recovery"]
                && outages++ < 3) {
                panel.failure = @"browser closed";
                return YES;
            }
            if (panel.simulatedApproval && [url.host isEqual:@"v2.streameast.ph"]) {
                panel.failure = @"HTTP 503";
                return YES;
            }
            if ([url.path hasPrefix:@"/nba/"]) {
                if ([NSProcessInfo.processInfo.arguments containsObject:@"--premium-transition"] && !panel.simulatedApproval) {
                    panel.failure = @"browser closed";
                    return YES;
                }
                if ([NSProcessInfo.processInfo.arguments containsObject:@"--premium-login-loop"]
                    || (!handoff && [NSProcessInfo.processInfo.arguments containsObject:@"--premium-recovery"])) {
                    [panel.web loadHTMLString:@"<title>Log In</title>" baseURL:[NSURL URLWithString:@"https://auth.streamea.st/login/"]];
                    return YES;
                }
            }
            [panel.web loadHTMLString:Fixture(url, panel.simulatedApproval) baseURL:url];
            return YES;
        }
#endif
        return [panel.web loadRequest:[NSURLRequest requestWithURL:target cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:20]] != nil;
    } @catch (NSException *exception) { return NO; }
}

void PremiumRead(UIView *surface, NSString *command, BOOL fill, void (^reply)(NSString *json)) {
    SEPanel *panel = (SEPanel *)surface;
    NSString *waiting = @"{\"state\":\"wait\"}";
    if (panel.approving) {
        reply(panel.completed || panel.failure ? @"{\"state\":\"check\"}" : waiting);
        return;
    }
    if (panel.failure) {
        // Only fixed labels and numeric codes, never URLs or error descriptions.
        reply([NSString stringWithFormat:@"{\"state\":\"failed\",\"reason\":\"%@\"}", panel.failure]);
        return;
    }
    if (!panel.web || !panel.committed) { reply(waiting); return; }
    @try {
        BOOL picture = [command isEqual:@"pip"] || [command isEqual:@"restore"] ||
            [command isEqual:@"pipStatus"] || [command isEqual:@"iosFullscreen"];
        if (![panel allows:panel.web.URL main:YES] ||
            (picture ? !panel.playback :
             ![@[@"auth",@"home",@"game",@"status",@"toggle",@"mute",@"unmute",@"connect",@"fullscreen"] containsObject:command])) {
            reply(@"{\"state\":\"failed\",\"reason\":\"blocked\"}");
            return;
        }
        // The website sometimes opens its default numbered feed when entering
        // a game. Accept only a numeric child of this game, never a different feed
        // during playback. Allow intermediate account pages time to redirect.
        NSString *currentPath = panel.web.URL.path;
        NSString *parent = [panel.requestedPath stringByAppendingString:@"/"];
        BOOL sameGame = !panel.playback && [currentPath hasPrefix:parent] &&
            [[currentPath substringFromIndex:parent.length] rangeOfString:@"^[1-9][0-9]{0,2}$"
                options:NSRegularExpressionSearch].location != NSNotFound;
        if (![command isEqual:@"auth"] && ![command isEqual:@"home"] &&
            ![panel.web.URL.host.lowercaseString isEqual:@"auth.streamea.st"] &&
            ![currentPath isEqual:panel.requestedPath] && !sameGame && !panel.fixture) {
            if ([currentPath isEqual:@"/connect.php"]) { reply(waiting); return; }
            reply(panel.completed ? @"{\"state\":\"failed\",\"reason\":\"game redirected\"}" : waiting);
            return;
        }
        NSUInteger revision = panel.revision;
        NSString *source = [NSString stringWithFormat:@"JSON.stringify((%@)('%@',%@))",
                            panel.script, command, fill ? @"true" : @"false"];
        [panel.web evaluateJavaScript:source completionHandler:^(id result, NSError *error) {
            if (panel.revision != revision || !panel.web) { reply(waiting); return; }
            if (error || ![result isKindOfClass:NSString.class] || [result length] > 400000) {
                reply(@"{\"state\":\"reading\"}");
                return;
            }
#if DEBUG && TARGET_OS_SIMULATOR
            if (panel.fixture && !panel.simulatedApproval && [panel.requestedPath isEqual:@"/tv"] &&
                [NSProcessInfo.processInfo.arguments containsObject:@"--premium-transition"]) {
                panel.simulatedApproval = YES;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 4 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                    if (!panel.web || panel.revision != revision) return;
                    panel.approving = YES;
                    panel.completed = NO;
                    panel.revision++;
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                        panel.completed = YES;
                    });
                });
            }
#endif
            reply(result);
        }];
    } @catch (NSException *exception) { reply(@"{\"state\":\"reading\"}"); }
}

void PremiumClose(UIView *surface) {
    SEPanel *panel = (SEPanel *)surface;
#if TARGET_OS_IOS
    if (panel.playback) [(WKWebView *)panel.web pauseAllMediaPlaybackWithCompletionHandler:nil];
#endif
    panel.web.navigationDelegate = nil;
    [panel.web stopLoading];
    [panel.web removeFromSuperview];
    panel.web = nil;
}
void PremiumForget(void (^done)(BOOL success)) {
    @try {
        id<SEStore> store = Store();
        if (!store) { done(NO); return; }
        Class<SEStore> cls = NSClassFromString(@"WKWebsiteDataStore");
        [store removeDataOfTypes:[cls allWebsiteDataTypes] modifiedSince:NSDate.distantPast completionHandler:^{ done(YES); }];
    } @catch (NSException *exception) { done(NO); }
}
