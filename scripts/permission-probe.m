// Test-only, separate bundle ID. Never creates an input tap or reads events.
#define KEYRINSE_PERMISSION_TEST 1
#import "../src/permission.h"

int main(void) {
    @autoreleasepool {
        NSApplication *app=NSApplication.sharedApplication;
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];
        if (![NSBundle.mainBundle.bundleIdentifier isEqual:INPUT_BUNDLE_ID]) return 2;
        NSString *mode=NSProcessInfo.processInfo.arguments.lastObject;
        if ([mode isEqual:@"--request"]) {
            requestInputAccess();
            [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:2]];
        }
        if ([mode isEqual:@"--recover"]) {
            recoverInputAccess();
            [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:2]];
        }
        printf("build=%d trusted=%d\n",TEST_BUILD,AXIsProcessTrusted()?1:0);
    }
    return 0;
}
