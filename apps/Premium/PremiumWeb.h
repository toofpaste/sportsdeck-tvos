#import <UIKit/UIKit.h>
NS_ASSUME_NONNULL_BEGIN
// The public player, community browser and Premium account never share a data store.
FOUNDATION_EXPORT UIView * _Nullable PremiumCreate(NSURL *url, NSSet<NSString *> *mirrors, BOOL playback, BOOL fixture);
FOUNDATION_EXPORT BOOL PremiumNavigate(UIView *surface, NSURL *url, BOOL playback, BOOL handoff);
FOUNDATION_EXPORT void PremiumRead(UIView *surface, NSString *command, BOOL fill, void (^reply)(NSString *json));
FOUNDATION_EXPORT void PremiumClose(UIView *surface);
FOUNDATION_EXPORT void PremiumForget(void (^done)(BOOL success));
NS_ASSUME_NONNULL_END
