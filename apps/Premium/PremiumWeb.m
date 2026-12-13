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
@property(nonatomic,copy) NSString *script;
@property(nonatomic) BOOL completed;
@property(nonatomic) BOOL approving;
@property(nonatomic) BOOL failed;
@property(nonatomic) BOOL fixture;
@end
@implementation SEPanel
- (void)layoutSubviews {
    [super layoutSubviews];
    self.web.frame = self.bounds;
}
- (BOOL)allows:(NSURL *)url main:(BOOL)main {
    if (!url) return NO;
    if (self.fixture && [url.absoluteString isEqualToString:@"about:blank"]) return YES;
    if (!main && [url.absoluteString isEqualToString:@"about:blank"]) return YES;
    if (![url.scheme.lowercaseString isEqualToString:@"https"] || url.user || url.password || url.port) return NO;
    NSString *host = url.host.lowercaseString;
    if ([host isEqualToString:@"auth.streamea.st"]) {
        if (!main) return [url.path isEqualToString:@"/sso-frame.php"];
        return [@[@"/tv", @"/tv/", @"/login", @"/login/", @"/my-account", @"/my-account/", @"/device/login", @"/SsoHandoff.php", @"/"] containsObject:url.path];
    }
    if (![self.mirrors containsObject:host]) return NO;
    return !main || [url.path isEqual:self.requestedPath] || [url.path isEqual:@"/connect.php"] || [url.path isEqual:@"/"];
}
- (void)webView:(id)web decidePolicyForNavigationAction:(id)action decisionHandler:(void (^)(NSInteger))done {
    BOOL allowed = NO;
    @try {
        id frame = [action valueForKey:@"targetFrame"];
        NSURLRequest *request = [action valueForKey:@"request"];
        BOOL main = [[frame valueForKey:@"mainFrame"] boolValue];
        allowed = frame && ![[action valueForKey:@"shouldPerformDownload"] boolValue] && [self allows:request.URL main:main];
        if (main && allowed && [request.URL.host isEqual:@"auth.streamea.st"] && [request.URL.path isEqual:@"/device/login"])
            self.approving = YES;
        if (main && !allowed) self.failed = YES;
    } @catch (NSException *exception) { self.failed = YES; }
    done(allowed ? 1 : 0);
}
- (void)webView:(id)web decidePolicyForNavigationResponse:(id)navigation decisionHandler:(void (^)(NSInteger))done {
    BOOL allowed = NO;
    @try {
        NSURLResponse *response = [navigation valueForKey:@"response"];
        BOOL main = [[navigation valueForKey:@"forMainFrame"] boolValue];
        allowed = [self allows:response.URL main:main];
        if (main && [response isKindOfClass:NSHTTPURLResponse.class] && ((NSHTTPURLResponse *)response).statusCode >= 400) allowed = NO;
        if (main && !allowed) self.failed = YES;
    } @catch (NSException *exception) { self.failed = YES; }
    done(allowed ? 1 : 0);
}
- (void)webView:(id)web didStartProvisionalNavigation:(id)nav { self.completed = NO; }
- (void)webView:(id)web didFinishNavigation:(id)nav { self.completed = YES; }
- (void)webView:(id)web didFailNavigation:(id)nav withError:(NSError *)error {
    if (error.code != NSURLErrorCancelled) self.failed = YES;
}
- (void)webView:(id)web didFailProvisionalNavigation:(id)nav withError:(NSError *)error {
    if (error.code != NSURLErrorCancelled) self.failed = YES;
}
- (void)webViewWebContentProcessDidTerminate:(id)web { self.failed = YES; }
@end

#if DEBUG && TARGET_OS_SIMULATOR
static NSString *Fixture(NSURL *url) {
    BOOL linked = [NSProcessInfo.processInfo.arguments containsObject:@"--premium-linked"];
    NSString *head = @"<meta http-equiv='Content-Security-Policy' content=\"default-src 'none'\">";
    NSString *body;
    if ([url.host isEqual:@"auth.streamea.st"]) {
        if ([url.path isEqual:@"/tv"]) body = @"<div id='code-display'>ABC 123</div><div id='countdown-text'>4:29</div>";
        else body = linked ? @"<title>My Account</title><a href='/logout/'>Sign out</a>" :
            @"<input type='password' autocomplete='current-password'><a href='/auth/google'>Google</a>";
    } else if ([url.path isEqual:@"/"]) {
        body = @"<div id='se-live-matches'><a class='m-card--live' href='/nba/stars-waves/' data-team-names='Stars|Waves'></a></div>";
    } else {
        body = @"<li class='se-stream is-pro'><a class='se-stream__link' href='/nba/stars-waves/3'><span class='se-stream__name'>Stars HD</span></a></li>";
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
        if ([config respondsToSelector:@selector(setAllowsInlineMediaPlayback:)]) config.allowsInlineMediaPlayback = YES;
        if ([config respondsToSelector:@selector(setMediaTypesRequiringUserActionForPlayback:)])
            config.mediaTypesRequiringUserActionForPlayback = playback ? 0 : NSUIntegerMax;
        SEPanel *surface = [[SEPanel alloc] initWithFrame:CGRectZero];
        surface.mirrors = mirrors;
        surface.requestedPath = url.path;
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
        if (fixture) {
            surface.fixture = YES;
            [surface.web loadHTMLString:Fixture(url) baseURL:url];
            return surface;
        }
#endif
        [surface.web loadRequest:[NSURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:20]];
        return surface;
    } @catch (NSException *exception) { return nil; }
}

void PremiumRead(UIView *surface, NSString *command, void (^reply)(NSString *json)) {
    SEPanel *panel = (SEPanel *)surface;
    NSString *failure = @"{\"state\":\"failed\"}";
    if (panel.approving && (panel.completed || panel.failed)) { reply(@"{\"state\":\"check\"}"); return; }
    if (panel.failed || !panel.web) { reply(failure); return; }
    if (!panel.completed) { reply(@"{\"state\":\"wait\"}"); return; }
    @try {
        if (![panel allows:panel.web.URL main:YES] ||
            ![@[@"auth",@"home",@"game",@"status",@"toggle",@"mute",@"unmute"] containsObject:command]) {
            reply(failure);
            return;
        }
        NSString *source = [NSString stringWithFormat:@"JSON.stringify((%@)('%@'))",panel.script,command];
        [panel.web evaluateJavaScript:source completionHandler:^(id result, NSError *error) {
            reply([result isKindOfClass:NSString.class] && [result length] <= 400000 ? result : failure);
        }];
    } @catch (NSException *exception) { reply(failure); }
}

void PremiumClose(UIView *surface) {
    SEPanel *panel = (SEPanel *)surface;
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
