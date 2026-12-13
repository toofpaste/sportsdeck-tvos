#import <UIKit/UIKit.h>
#import "MatchBridge.h"
#import "../../Premium/PremiumWeb.h"
NS_ASSUME_NONNULL_BEGIN
// No WebKit symbols are linked into the player target.
FOUNDATION_EXPORT UIView * _Nullable DeckBrowserCreate(NSURL *page);
FOUNDATION_EXPORT void DeckBrowserVideo(UIView *view, void (^completion)(NSString * _Nullable value));
NS_ASSUME_NONNULL_END
