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
    NSPopover *chooser;
    NSSegmentedControl *choices;
    NSButton *startButton;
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
        [self performSelector:@selector(clicked:) withObject:nil afterDelay:0.3];
        if ([NSProcessInfo.processInfo.arguments containsObject:@"--smoke-test"]) {
            [self performSelector:@selector(smokeTest) withObject:nil afterDelay:0.8];
        }
    }
}
- (void)smokeTest {
    if (![permissionName((NSOperatingSystemVersion){26, 0, 0}) isEqual:@"Accessibility"] ||
        ![permissionName((NSOperatingSystemVersion){27, 2, 1}) isEqual:@"Device Control and Data Access"] ||
        ![permissionName((NSOperatingSystemVersion){27, 3, 0}) isEqual:@"System & App Protection Override"]) { fprintf(stderr,"Preview check failed at %d\n",__LINE__); exit(1); }
    if (!chooser.shown || active || seconds_left() || choices.segmentCount!=3) { fprintf(stderr,"Preview check failed at %d\n",__LINE__); exit(1); }
    [self capture:chooser.contentViewController.view name:@"chooser"];
    [self clicked:nil];
    if (chooser.shown || active) { fprintf(stderr,"Preview check failed at %d\n",__LINE__); exit(1); }
    for (NSInteger i=0;i<3;i++) {
        [self clicked:nil];
        choices.selectedSegment=i;
        [startButton performClick:nil];
        NSString *expected=[NSString stringWithFormat:@"%ld:00",1+2*i];
        if (chooser.shown || !panel.visible || ![counter.stringValue isEqual:expected] || seconds_left()) { fprintf(stderr,"Preview check failed at %d\n",__LINE__); exit(1); }
        [self capture:panel.contentView name:@"preview"];
        [self finish:nil];
        if (panel.visible || active || timer) { fprintf(stderr,"Preview check failed at %d\n",__LINE__); exit(1); }
    }
    [NSApp terminate:nil];
}
- (void)capture:(NSView *)view name:(NSString *)name {
    NSBitmapImageRep *bitmap=[view bitmapImageRepForCachingDisplayInRect:view.bounds];
    [view cacheDisplayInRect:view.bounds toBitmapImageRep:bitmap];
    NSBitmapImageRep *composite=[view bitmapImageRepForCachingDisplayInRect:view.bounds];
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext=[NSGraphicsContext graphicsContextWithBitmapImageRep:composite];
    [view.effectiveAppearance performAsCurrentDrawingAppearance:^{
        [NSColor.windowBackgroundColor setFill];
        NSRectFill(view.bounds);
        [bitmap drawInRect:view.bounds fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:NO hints:nil];
    }];
    [NSGraphicsContext restoreGraphicsState];
    NSData *png=[composite representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    if (![png writeToFile:[NSString stringWithFormat:@"target/%@.png",name] atomically:YES]) { fprintf(stderr,"Preview check failed at %d\n",__LINE__); exit(1); }
}
- (void)applicationWillTerminate:(NSNotification *)note { [self finish:nil]; }
- (void)finish:(id)sender {
    stop_cleaning();
    active=NO;
    [timer invalidate];
    timer=nil;
    [panel orderOut:nil];
    [chooser close];
    item.button.title=@"";
    item.button.image=[NSImage imageWithSystemSymbolName:@"keyboard" accessibilityDescription:@"KeyRinse"];
    item.button.toolTip=@"KeyRinse • Choose cleaning time";
}
- (void)buildChooser {
    chooser=[NSPopover new];
    chooser.behavior=NSPopoverBehaviorTransient;
    chooser.animates=NO;
    NSViewController *controller=[NSViewController new];
    NSView *view=[[NSView alloc] initWithFrame:NSMakeRect(0,0,302,242)];
    controller.view=view;
    chooser.contentViewController=controller;
    NSImageView *logo=[NSImageView imageViewWithImage:NSApp.applicationIconImage];
    logo.imageScaling=NSImageScaleProportionallyUpOrDown;
    logo.frame=NSMakeRect(14,180,52,52);
    [view addSubview:logo];
    NSTextField *name=label(view,@"KeyRinse",207,17);
    NSTextField *devices=label(view,@"Keyboard, mouse & trackpad",188,12);
    devices.font=[NSFont systemFontOfSize:12];
    devices.textColor=NSColor.secondaryLabelColor;
    for (NSTextField *field in @[name,devices]) {
        field.alignment=NSTextAlignmentLeft;
        field.frame=NSMakeRect(73,NSMinY(field.frame),218,NSHeight(field.frame));
    }
    choices=[NSSegmentedControl segmentedControlWithLabels:@[@"1 min",@"3 min",@"5 min"]
        trackingMode:NSSegmentSwitchTrackingSelectOne target:nil action:NULL];
    choices.controlSize=NSControlSizeLarge;
    choices.selectedSegment=0;
    choices.frame=NSMakeRect(18,131,266,38);
    [view addSubview:choices];
    NSTextField *hint=label(view,@"Tap Esc 3 times quickly to unlock",100,12);
    hint.font=[NSFont systemFontOfSize:12];
    hint.textColor=NSColor.secondaryLabelColor;
    startButton=[NSButton buttonWithTitle:@"Start cleaning" target:self action:@selector(begin:)];
    startButton.bezelStyle=NSBezelStyleRounded;
    startButton.controlSize=NSControlSizeLarge;
    startButton.bezelColor=NSColor.systemTealColor;
    startButton.frame=NSMakeRect(17,46,268,45);
    [view addSubview:startButton];
    NSButton *quit=[NSButton buttonWithTitle:@"Quit KeyRinse" target:NSApp action:@selector(terminate:)];
    quit.bordered=NO;
    quit.font=[NSFont systemFontOfSize:12];
    quit.contentTintColor=NSColor.secondaryLabelColor;
    quit.frame=NSMakeRect(91,10,120,26);
    [view addSubview:quit];
}
- (void)clicked:(id)sender {
    if (active) return;
    if (!chooser) [self buildChooser];
    if (chooser.shown) { [chooser close]; return; }
    [NSApp activateIgnoringOtherApps:YES];
    [chooser showRelativeToRect:item.button.bounds ofView:item.button preferredEdge:NSRectEdgeMinY];
}
- (void)begin:(id)sender {
    if (active || !chooser.shown || choices.selectedSegment<0) return;
    duration=(unsigned)(60+120*choices.selectedSegment);
    [chooser close];
    [self start];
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
    label(view,_preview?@"Preview • Inputs active":@"Cleaning mode",103,20);
    NSTextField *hint=label(view,@"Keyboard, mouse & trackpad",78,13);
    hint.textColor=NSColor.labelColor;
    hint.font=[NSFont systemFontOfSize:13];
    label(view,@"Tap Esc 3 times quickly to unlock",29,14);
}
- (void)start {
    if (!panel) [self buildPanel];
    NSRect frame=(item.button.window.screen ?: NSScreen.mainScreen).visibleFrame;
    [panel setFrameTopLeftPoint:NSMakePoint(round(NSMidX(frame)-155),NSMaxY(frame)-26)];
    int result=_preview?0:begin_cleaning(duration);
    if (result) {
        NSAlert *alert=[NSAlert new];
        alert.messageText=@"Inputs are still active";
        NSString *permission=permissionName(NSProcessInfo.processInfo.operatingSystemVersion);
        switch(result) {
            case -2:
                alert.informativeText=[NSString stringWithFormat:
                    @"To block keyboard and mouse input, KeyRinse needs permission under Privacy & Security → %@. "
                     "This grants broad control of your Mac. KeyRinse never saves keystrokes. "
                     "After enabling it, click the keyboard again.", permission];
                break;
            case -3: alert.informativeText=@"Secure Input is active. Leave the password field or secure app and try again."; break;
            case -4: alert.informativeText=@"Release all keys and mouse buttons, then try again."; break;
            default: alert.informativeText=[NSString stringWithFormat:
                @"macOS couldn’t start the input filter. Check Privacy & Security → %@ and reopen KeyRinse.", permission];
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
    item.button.image=[NSImage imageWithSystemSymbolName:@"lock.fill" accessibilityDescription:@"Cleaning mode"];
    item.button.toolTip=@"Tap Esc 3 times quickly to unlock";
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
