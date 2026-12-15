// Standalone updater. The keyboard process never links third-party code.
#import <Cocoa/Cocoa.h>
#import <Sparkle/Sparkle.h>

@interface Updates : NSObject <NSApplicationDelegate, SPUUpdaterDelegate>
@end

@implementation Updates {
    SPUUpdater *updater;
    SPUStandardUserDriver *driver;
    BOOL probe;
}
- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    NSURL *url=NSBundle.mainBundle.bundleURL;
    for (int i=0;i<3;i++) url=url.URLByDeletingLastPathComponent;
    NSBundle *host=[NSBundle bundleWithURL:url];
    if (![host.bundleIdentifier isEqual:@"com.github.pybashc.KeyRinse"]) exit(2);
    NSString *mode=NSProcessInfo.processInfo.arguments.lastObject;
    BOOL automatic=[mode isEqual:@"--automatic"];
    probe=[mode isEqual:@"--probe"];
    if (!automatic && !probe && ![mode isEqual:@"--manual"]) exit(2);
    driver=[[SPUStandardUserDriver alloc] initWithHostBundle:host delegate:nil];
    updater=[[SPUUpdater alloc] initWithHostBundle:host applicationBundle:host userDriver:driver delegate:self];
    NSError *error=nil;
    if (![updater startUpdater:&error]) {
        if (!automatic && !probe) [[NSAlert alertWithError:error] runModal];
        exit(3);
    }
    if (probe) {
        [updater checkForUpdateInformation];
    } else if (automatic) {
        if (!updater.automaticallyDownloadsUpdates) exit(4);
        [updater checkForUpdatesInBackground];
    } else {
        [NSApp activateIgnoringOtherApps:YES];
        [updater checkForUpdates];
    }
}
- (void)updater:(SPUUpdater *)sender didFinishUpdateCycleForUpdateCheck:(SPUUpdateCheck)check error:(NSError *)error {
    if (probe) {
        if (error && !([error.domain isEqual:SUSparkleErrorDomain] && error.code==SUNoUpdateError)) {
            fprintf(stderr,"%s\n",error.description.UTF8String);
            exit(5);
        }
        puts("Signed update feed checked.");
    }
    dispatch_async(dispatch_get_main_queue(), ^{ [NSApp terminate:nil]; });
}
@end

int main(void) {
    @autoreleasepool {
        NSApplication *app=NSApplication.sharedApplication;
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];
        __attribute__((objc_precise_lifetime)) Updates *delegate=[Updates new];
        app.delegate=delegate;
        [app run];
    }
}
