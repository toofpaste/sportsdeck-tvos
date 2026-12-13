#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
// This surface only displays the SportsDeck wrapper, never a provider's arbitrary URL.
FOUNDATION_EXPORT UIView * _Nullable MatchViewCreate(NSURL *url);
FOUNDATION_EXPORT NSString *MatchViewStatus(UIView *view);
FOUNDATION_EXPORT void MatchViewToggle(UIView *view);
FOUNDATION_EXPORT void MatchViewClose(UIView *view);
NS_ASSUME_NONNULL_END
