#import <Foundation/Foundation.h>
#import "XPCProbe.h"

static void expect(BOOL condition, NSString *message) {
    if (!condition) { fprintf(stderr, "FAIL: %s\n", message.UTF8String); exit(1); }
}

int main(void) { @autoreleasepool {
    HDXPCProbe *success = [HDXPCProbe new];
    [success completeWithCount:@0 error:nil];
    NSDictionary *result = [success waitForSeconds:1];
    expect([result[@"ok"] boolValue] && [result[@"count"] intValue] == 0, @"empty list is successful");

    HDXPCProbe *failure = [HDXPCProbe new];
    NSError *error = [NSError errorWithDomain:NSCocoaErrorDomain code:4097 userInfo:@{NSLocalizedDescriptionKey: @"helper connection failed"}];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{ [failure completeWithCount:nil error:error]; });
    result = [failure waitForSeconds:1];
    expect(![result[@"ok"] boolValue] && [result[@"code"] intValue] == 4097, @"XPC error surfaced promptly");
    [failure completeWithCount:@3 error:nil];
    expect(![[failure waitForSeconds:0][@"ok"] boolValue], @"late success must not overwrite error");

    HDXPCProbe *timeout = [HDXPCProbe new];
    result = [timeout waitForSeconds:0.01];
    expect([result[@"timedOut"] boolValue], @"timeout when no callback arrives");
    [timeout completeWithCount:@1 error:nil];
    expect([[timeout waitForSeconds:0][@"timedOut"] boolValue], @"late reply must not overwrite timeout");

    HDXPCProbe *missing = [HDXPCProbe new];
    [missing completeWithCount:nil error:nil];
    result = [missing waitForSeconds:0];
    expect(![result[@"ok"] boolValue] && result[@"error"] != nil, @"nil reply is not success");
    puts("XPC probe callback tests passed");
} return 0; }
