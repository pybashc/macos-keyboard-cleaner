// Only the explicit recovery action may clear a decision. Never target a
// different application or a broader service, even if packaging is broken.
#import <Cocoa/Cocoa.h>
#import <ApplicationServices/ApplicationServices.h>

#ifdef KEYRINSE_PERMISSION_TEST
#define INPUT_BUNDLE_ID @"com.github.pybashc.KeyRinse.PermissionTest"
#else
#define INPUT_BUNDLE_ID @"com.github.pybashc.KeyRinse"
#endif

static void requestInputAccess(void) {
    NSDictionary *options=@{(__bridge NSString *)kAXTrustedCheckOptionPrompt: @YES};
    AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)options);
}

static void recoverInputAccess(void) {
    if (AXIsProcessTrusted()) return;
    if (![NSBundle.mainBundle.bundleIdentifier isEqual:INPUT_BUNDLE_ID]) return;
    NSTask *task=[NSTask new];
    task.executableURL=[NSURL fileURLWithPath:@"/usr/bin/tccutil"];
    task.arguments=@[@"reset",@"Accessibility",INPUT_BUNDLE_ID];
    task.standardInput=NSFileHandle.fileHandleWithNullDevice;
    task.standardOutput=NSFileHandle.fileHandleWithNullDevice;
    if ([task launchAndReturnError:NULL]) {
        [task waitUntilExit];
        if (task.terminationReason==NSTaskTerminationReasonExit && task.terminationStatus==0) {
            requestInputAccess();
            return;
        }
    }
    NSAlert *alert=[NSAlert new];
    alert.messageText=@"Couldn’t reset input access";
    alert.informativeText=@"In System Settings → Privacy & Security, remove this app from the input control permission list with −, then add it again.";
    [alert runModal];
}
