#import "BrowserBridge.h"
#import <dlfcn.h>

@protocol DeckWebSurface
- (instancetype)initWithFrame:(CGRect)frame configuration:(id)configuration;
- (id)loadRequest:(NSURLRequest *)request;
- (void)evaluateJavaScript:(NSString *)script completionHandler:(void (^)(id,NSError *))done;
@end

UIView *DeckBrowserCreate(NSURL *page) {
    if (![page.scheme.lowercaseString isEqualToString:@"https"] || !page.host.length) return nil;
    @try {
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            dlopen("/System/Library/Frameworks/WebKit.framework/WebKit", RTLD_LAZY | RTLD_LOCAL);
        });
        Class type=NSClassFromString(@"WKWebView");
        Class configuration=NSClassFromString(@"WKWebViewConfiguration");
        if (!type || !configuration || ![type isSubclassOfClass:UIView.class] ||
            ![type instancesRespondToSelector:@selector(initWithFrame:configuration:)] ||
            ![type instancesRespondToSelector:@selector(loadRequest:)] ||
            ![type instancesRespondToSelector:@selector(evaluateJavaScript:completionHandler:)]) return nil;
        id<DeckWebSurface> web=[(id<DeckWebSurface>)[type alloc] initWithFrame:CGRectMake(0,0,1440,720) configuration:[configuration new]];
        if (!web) return nil;
        [web loadRequest:[NSURLRequest requestWithURL:page]];
        return (UIView *)web;
    } @catch (NSException *exception) {
        return nil;
    }
}
void DeckBrowserVideo(UIView *view, void (^completion)(NSString *)) {
    @try {
        [(id<DeckWebSurface>)view evaluateJavaScript:@"document.querySelector('video')?.currentSrc || ''" completionHandler:^(id result, NSError *error) {
            completion([result isKindOfClass:NSString.class] ? result:nil);
        }];
    } @catch (NSException *exception) { completion(nil); }
}
