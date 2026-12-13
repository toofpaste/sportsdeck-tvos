#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
// This surface only displays the SportsDeck wrapper, never a provider's arbitrary URL.
#if TARGET_OS_TV
FOUNDATION_EXPORT UIView * _Nullable MatchViewCreate(NSURL *url, BOOL mobile, BOOL muted);
FOUNDATION_EXPORT void MatchViewSetMuted(UIView *view, BOOL muted);
FOUNDATION_EXPORT void MatchViewSetFullscreen(UIView *view, BOOL fullscreen);
FOUNDATION_EXPORT void MatchViewReadSound(UIView *view, void (^reply)(NSString *state));
FOUNDATION_EXPORT NSString *MatchViewCapabilities(UIView *view);
#else
FOUNDATION_EXPORT UIView * _Nullable MatchViewCreate(NSURL *url);
#endif
FOUNDATION_EXPORT NSString *MatchViewStatus(UIView *view);
FOUNDATION_EXPORT void MatchViewToggle(UIView *view);
FOUNDATION_EXPORT void MatchViewClose(UIView *view);
NS_ASSUME_NONNULL_END
