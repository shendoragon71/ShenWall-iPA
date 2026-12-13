#import "XPCProbe.h"

@implementation HDXPCProbe {
    NSLock *_lock;
    dispatch_semaphore_t _signal;
    NSDictionary<NSString *, id> *_result;
}

- (instancetype)init {
    if ((self = [super init])) {
        _lock = [NSLock new];
        _signal = dispatch_semaphore_create(0);
    }
    return self;
}

- (void)completeWithCount:(NSNumber *)count error:(NSError *)error {
    [_lock lock];
    if (_result) { [_lock unlock]; return; }
    if (error) {
        _result = @{@"ok": @NO, @"error": [NSString stringWithFormat:@"%@ %ld: %@", error.domain, (long)error.code, error.localizedDescription],
                    @"domain": error.domain, @"code": @(error.code)};
    } else if (count) {
        _result = @{@"ok": @YES, @"count": count};
    } else {
        _result = @{@"ok": @NO, @"error": @"VoiceShortcuts returned no shortcut list"};
    }
    [_lock unlock];
    dispatch_semaphore_signal(_signal);
}

- (NSDictionary<NSString *, id> *)waitForSeconds:(NSTimeInterval)seconds {
    dispatch_semaphore_wait(_signal, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)));
    [_lock lock];
    if (!_result) _result = @{@"ok": @NO, @"error": @"VoiceShortcuts did not respond within 8 seconds", @"timedOut": @YES};
    NSDictionary *result = _result;
    [_lock unlock];
    return result;
}
@end
