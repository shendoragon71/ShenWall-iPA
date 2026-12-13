#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Collects exactly one XPC control outcome, even if a reply and an error race.
@interface HDXPCProbe : NSObject
- (void)completeWithCount:(nullable NSNumber *)count error:(nullable NSError *)error;
- (NSDictionary<NSString *, id> *)waitForSeconds:(NSTimeInterval)seconds;
@end

NS_ASSUME_NONNULL_END
