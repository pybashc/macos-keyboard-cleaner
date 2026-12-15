#import <Cocoa/Cocoa.h>
#import <Carbon/Carbon.h>
#import <mach/mach_time.h>

extern int begin_cleaning(unsigned seconds);
extern unsigned seconds_left(void);
extern void stop_cleaning(void);

uint64_t monotonic_ms(void) {
    static mach_timebase_info_data_t scale;
    if (!scale.denom) mach_timebase_info(&scale);
    return (uint64_t)((__uint128_t)mach_continuous_time()*scale.numer/scale.denom/1000000);
}

bool media_key(CGEventRef event) {
    return [NSEvent eventWithCGEvent:event].subtype == NX_SUBTYPE_AUX_CONTROL_BUTTONS;
}

@interface Dial : NSView
@property CGFloat fraction;
@end
@implementation Dial
- (void)drawRect:(NSRect)rect {
    for (int i=0;i<2;i++) {
        NSBezierPath *arc=[NSBezierPath bezierPath];
        arc.lineWidth=5;
        arc.lineCapStyle=NSLineCapStyleRound;
        [arc appendBezierPathWithArcWithCenter:NSMakePoint(46,46) radius:41
            startAngle:90 endAngle:90-360*(i?_fraction:1) clockwise:YES];
        [(i?NSColor.systemTealColor:NSColor.quaternaryLabelColor) setStroke];
        [arc stroke];
    }
}
@end

static NSTextField *label(NSView *view, NSString *text, CGFloat y, CGFloat size) {
    NSTextField *field=[NSTextField labelWithString:text];
    field.frame=NSMakeRect(0,y,view.bounds.size.width,size+6);
    field.alignment=NSTextAlignmentCenter;
    field.font=[NSFont systemFontOfSize:size weight:NSFontWeightSemibold];
    [view addSubview:field];
    return field;
}

static NSString *permissionName(NSOperatingSystemVersion os) {
    if (os.majorVersion < 27) return @"Accessibility";
    if (os.majorVersion == 27 && os.minorVersion < 3) return @"Device Control and Data Access";
    return @"System & App Protection Override";
}

@interface Menu : NSObject <NSApplicationDelegate>
@property BOOL preview;
@end
@implementation Menu {
    NSStatusItem *item;
    NSPanel *panel;
    NSTimer *timer;
    Dial *dial;
    NSTextField *counter;
    unsigned duration;
    BOOL active;
}
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    // A second copy could swallow the first copy's Escape shortcut.
    NSString *identifier=NSBundle.mainBundle.bundleIdentifier;
    if (!_preview && identifier &&
        [NSRunningApplication runningApplicationsWithBundleIdentifier:identifier].count>1) {
        [NSApp terminate:nil];
        return;
    }
    duration=60;
    item=[NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
    item.button.target=self;
    item.button.imagePosition=NSImageLeading;
    item.button.action=@selector(clicked:);
    [item.button sendActionOn:NSEventMaskLeftMouseUp|NSEventMaskRightMouseUp];
    [self finish:nil];
    NSNotificationCenter *center=NSWorkspace.sharedWorkspace.notificationCenter;
    for (NSString *name in @[NSWorkspaceWillSleepNotification,NSWorkspaceScreensDidSleepNotification,
          NSWorkspaceSessionDidResignActiveNotification,NSWorkspaceDidWakeNotification]) {
        [center addObserver:self selector:@selector(finish:) name:name object:nil];
    }
    [NSDistributedNotificationCenter.defaultCenter addObserver:self selector:@selector(finish:)
        name:@"com.apple.screenIsLocked" object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(finish:)
        name:NSApplicationDidChangeScreenParametersNotification object:nil];
    if (_preview) {
        [self start];
        if ([NSProcessInfo.processInfo.arguments containsObject:@"--smoke-test"]) {
            [self performSelector:@selector(smokeTest) withObject:nil afterDelay:0.4];
        }
    }
}
- (void)smokeTest {
    if (![permissionName((NSOperatingSystemVersion){26, 0, 0}) isEqual:@"Accessibility"] ||
        ![permissionName((NSOperatingSystemVersion){27, 2, 1}) isEqual:@"Device Control and Data Access"] ||
        ![permissionName((NSOperatingSystemVersion){27, 3, 0}) isEqual:@"System & App Protection Override"]) abort();
    if (!panel.visible || ![counter.stringValue isEqual:@"1:00"] || seconds_left()) abort();
    NSView *view=panel.contentView;
    NSBitmapImageRep *bitmap=[view bitmapImageRepForCachingDisplayInRect:view.bounds];
    [view cacheDisplayInRect:view.bounds toBitmapImageRep:bitmap];
    NSData *png=[bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    if (![png writeToFile:@"target/preview.png" atomically:YES]) abort();
    [self clicked:nil];
    if (panel.visible || active || timer) abort();
    [NSApp terminate:nil];
}
- (void)applicationWillTerminate:(NSNotification *)note { [self finish:nil]; }
- (void)finish:(id)sender {
    stop_cleaning();
    active=NO;
    [timer invalidate];
    timer=nil;
    [panel orderOut:nil];
    item.button.title=@"";
    item.button.image=[NSImage imageWithSystemSymbolName:@"keyboard" accessibilityDescription:@"KeyRinse"];
    item.button.toolTip=@"KeyRinse • Click to clean • Right-click for options";
}
- (void)choose:(NSMenuItem *)sender { duration=(unsigned)sender.tag; }
- (void)clicked:(id)sender {
    if (active) { [self finish:nil]; return; }
    NSEvent *event=NSApp.currentEvent;
    if (event.type!=NSEventTypeRightMouseUp && !(event.modifierFlags & NSEventModifierFlagControl)) {
        [self start]; return;
    }
    NSMenu *options=[NSMenu new];
    [options addItemWithTitle:@"KeyRinse  •  Cleaning time" action:nil keyEquivalent:@""];
    for (NSNumber *value in @[@30,@60,@120]) {
        NSMenuItem *entry=[options addItemWithTitle:[value.stringValue stringByAppendingString:@" seconds"]
            action:@selector(choose:) keyEquivalent:@""];
        entry.tag=value.integerValue;
        entry.target=self;
        entry.state=entry.tag==duration?NSControlStateValueOn:NSControlStateValueOff;
    }
    [options addItem:NSMenuItem.separatorItem];
    [options addItemWithTitle:@"Quit KeyRinse" action:@selector(terminate:) keyEquivalent:@"q"];
    item.menu=options;
    [item.button performClick:nil];
    item.menu=nil;
}
- (void)buildPanel {
    panel=[[NSPanel alloc] initWithContentRect:NSMakeRect(0,0,310,246)
        styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskFullSizeContentView|NSWindowStyleMaskNonactivatingPanel
        backing:NSBackingStoreBuffered defer:NO];
    panel.titleVisibility=NSWindowTitleHidden;
    panel.titlebarAppearsTransparent=YES;
    panel.hidesOnDeactivate=NO;
    panel.level=NSFloatingWindowLevel;
    panel.collectionBehavior=NSWindowCollectionBehaviorCanJoinAllSpaces|NSWindowCollectionBehaviorFullScreenAuxiliary;
    NSVisualEffectView *view=[[NSVisualEffectView alloc] initWithFrame:panel.contentView.bounds];
    view.material=NSVisualEffectMaterialHUDWindow;
    view.state=NSVisualEffectStateActive;
    panel.contentView=view;
    dial=[[Dial alloc] initWithFrame:NSMakeRect(109,138,92,92)];
    [view addSubview:dial];
    counter=label(dial,@"",30,23);
    counter.font=[NSFont monospacedDigitSystemFontOfSize:23 weight:NSFontWeightMedium];
    label(view,_preview?@"Preview • Keys active":@"Cleaning mode",103,20);
    NSTextField *hint=label(view,@"Press Esc 3 times quickly to stop",79,13);
    hint.textColor=NSColor.secondaryLabelColor;
    hint.font=[NSFont systemFontOfSize:13];
    NSButton *done=[NSButton buttonWithTitle:@"Done cleaning" target:self action:@selector(finish:)];
    done.bezelStyle=NSBezelStyleRounded;
    done.controlSize=NSControlSizeLarge;
    done.bezelColor=NSColor.systemTealColor;
    done.frame=NSMakeRect(39,18,232,43);
    [view addSubview:done];
}
- (void)start {
    if (!panel) [self buildPanel];
    NSRect frame=(item.button.window.screen ?: NSScreen.mainScreen).visibleFrame;
    [panel setFrameTopLeftPoint:NSMakePoint(round(NSMidX(frame)-155),NSMaxY(frame)-26)];
    int result=_preview?0:begin_cleaning(duration);
    if (result) {
        NSAlert *alert=[NSAlert new];
        alert.messageText=@"Keyboard is still active";
        NSString *permission=permissionName(NSProcessInfo.processInfo.operatingSystemVersion);
        switch(result) {
            case -2:
                alert.informativeText=[NSString stringWithFormat:
                    @"To block keys while cleaning, KeyRinse needs permission under Privacy & Security → %@. "
                     "This grants broad control of your Mac. KeyRinse never saves keystrokes. "
                     "After enabling it, click the keyboard again.", permission];
                break;
            case -3: alert.informativeText=@"Secure Input is active. Leave the password field or secure app and try again."; break;
            case -4: alert.informativeText=@"Release all keys, then click again."; break;
            default: alert.informativeText=[NSString stringWithFormat:
                @"macOS couldn’t start the keyboard filter. Check Privacy & Security → %@ and reopen KeyRinse.", permission];
        }
        if (result==-2) [alert addButtonWithTitle:@"Request Access…"];
        [alert addButtonWithTitle:@"Cancel"];
        [NSApp activateIgnoringOtherApps:YES];
        if ([alert runModal]==NSAlertFirstButtonReturn && result==-2) {
            // Register a user-initiated request so macOS can list this app by name.
            NSDictionary *options=@{(__bridge NSString *)kAXTrustedCheckOptionPrompt: @YES};
            AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)options);
        }
        return;
    }
    counter.stringValue=@"";
    active=YES;
    item.button.image=[NSImage imageWithSystemSymbolName:@"lock.fill" accessibilityDescription:@"Stop cleaning"];
    item.button.toolTip=@"Click to stop cleaning";
    [self tick:nil];
    if (!active) return;
    [panel orderFrontRegardless];
    timer=[NSTimer timerWithTimeInterval:0.2 target:self selector:@selector(tick:) userInfo:nil repeats:YES];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
}
- (void)tick:(id)sender {
    unsigned left=_preview?duration:seconds_left();
    if (!left) { [self finish:nil]; return; }
    NSString *time=[NSString stringWithFormat:@"%u:%02u",left/60,left%60];
    if (![counter.stringValue isEqual:time]) {
        counter.stringValue=time;
        item.button.title=[@" " stringByAppendingString:time];
        dial.fraction=(CGFloat)left/duration;
        dial.needsDisplay=YES;
    }
}
@end

void run_menu(bool preview) {
    @autoreleasepool {
        NSApplication *app=NSApplication.sharedApplication;
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];
        __attribute__((objc_precise_lifetime)) Menu *delegate=[Menu new];
        delegate.preview=preview;
        app.delegate=delegate;
        [app run];
    }
}
