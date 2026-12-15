#import <Cocoa/Cocoa.h>
#import "permission.h"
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

static NSColor *tint(void);
@interface Dial : NSView
@property CGFloat fraction;
@end
@implementation Dial
- (void)drawRect:(NSRect)rect {
    for (int i=0;i<2;i++) {
        NSBezierPath *arc=[NSBezierPath bezierPath];
        arc.lineWidth=6;
        arc.lineCapStyle=NSLineCapStyleRound;
        [arc appendBezierPathWithArcWithCenter:NSMakePoint(68,68) radius:62
            startAngle:90 endAngle:90-360*(i?_fraction:1) clockwise:YES];
        [(i?tint():NSColor.quaternaryLabelColor) setStroke];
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

static NSColor *tint(void) {
    return [NSColor colorWithSRGBRed:0.07 green:0.78 blue:0.70 alpha:1];
}
static NSColor *buttonTint(void) {
    return [NSColor colorWithSRGBRed:0 green:0.46 blue:0.41 alpha:1];
}
static void textLine(NSView *view, NSString *title, CGFloat x, CGFloat y, CGFloat width, CGFloat size, BOOL bold) {
    NSTextField *line=label(view,title,y,size);
    line.frame=NSMakeRect(x,y,width,size+6);
    line.alignment=NSTextAlignmentLeft;
    if (!bold) {
        line.textColor=NSColor.secondaryLabelColor;
        line.font=[NSFont systemFontOfSize:size];
    }
}
static void separator(NSView *view, CGFloat y) {
    NSBox *rule=[[NSBox alloc] initWithFrame:NSMakeRect(22,y,292,1)];
    rule.boxType=NSBoxSeparator;
    [view addSubview:rule];
}
static void unlockHint(NSView *view, CGFloat y) {
    NSTextField *key=label(view,@"esc",y,13);
    key.frame=NSMakeRect(43,y,39,22);
    key.drawsBackground=YES;
    key.backgroundColor=NSColor.quaternaryLabelColor;
    key.wantsLayer=YES;
    key.layer.cornerRadius=6;
    key.layer.masksToBounds=YES;
    key.font=[NSFont monospacedSystemFontOfSize:13 weight:NSFontWeightMedium];
    textLine(view,@"Tap 3 times quickly to unlock",91,y+1,225,13,YES);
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
    NSView *home, *settings;
    NSSwitch *autoSwitch;
    NSButton *checkButton;
    NSTask *updateTask;
    NSTimer *updateTimer;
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
    [self scheduleUpdate];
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
        if ([NSProcessInfo.processInfo.arguments containsObject:@"--smoke-test"]) {
            BOOL light=[NSProcessInfo.processInfo.arguments containsObject:@"--light"];
            NSApp.appearance=[NSAppearance appearanceNamed:light?NSAppearanceNameAqua:NSAppearanceNameDarkAqua];
        }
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
    [self toggleSettings:nil];
    [self begin:nil];
    if (active || !chooser.shown || updateTask) exit(1);
    [self capture:chooser.contentViewController.view name:@"updates"];
    [self toggleSettings:nil];
    [self clicked:nil];
    if (chooser.shown || active) { fprintf(stderr,"Preview check failed at %d\n",__LINE__); exit(1); }
    for (NSInteger i=0;i<3;i++) {
        [self clicked:nil];
        choices.selectedSegment=i;
        [startButton performClick:nil];
        NSString *expected=[NSString stringWithFormat:@"%ld:00",1+2*i];
        if (chooser.shown || !panel.visible || ![counter.stringValue isEqual:expected] || seconds_left()) { fprintf(stderr,"Preview check failed at %d\n",__LINE__); exit(1); }
        if (i==1) {
            [self displaySeconds:136];
            [self capture:panel.contentView name:@"preview"];
        }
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
        [[NSBezierPath bezierPathWithRoundedRect:view.bounds xRadius:22 yRadius:22] addClip];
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
    if (_preview) chooser.appearance=NSApp.appearance;
    chooser.behavior=NSPopoverBehaviorTransient;
    chooser.animates=NO;
    NSViewController *controller=[NSViewController new];
    NSView *view=[[NSView alloc] initWithFrame:NSMakeRect(0,0,336,294)];
    if (_preview) view.appearance=NSApp.appearance;
    controller.view=view;
    chooser.contentViewController=controller;
    home=[[NSView alloc] initWithFrame:view.bounds];
    settings=[[NSView alloc] initWithFrame:view.bounds];
    [view addSubview:home];
    [view addSubview:settings];
    settings.hidden=YES;
    NSImageView *logo=[NSImageView imageViewWithImage:NSApp.applicationIconImage];
    logo.imageScaling=NSImageScaleProportionallyUpOrDown;
    logo.frame=NSMakeRect(13,220,60,60);
    [home addSubview:logo];
    textLine(home,@"KeyRinse",79,247,155,19,YES);
    textLine(home,@"Keyboard & pointer",79,227,160,13,NO);
    [self icon:@"gearshape" title:@"Updates" in:home x:239 y:233 action:@selector(toggleSettings:)];
    [self icon:@"power" title:@"Quit KeyRinse" in:home x:281 y:233 action:@selector(quit:)];
    separator(home,205);
    textLine(home,@"Cleaning time",22,171,200,13,YES);
    choices=[NSSegmentedControl segmentedControlWithLabels:@[@"1 min",@"3 min",@"5 min"]
        trackingMode:NSSegmentSwitchTrackingSelectOne target:nil action:NULL];
    choices.controlSize=NSControlSizeLarge;
    choices.selectedSegment=0;
    choices.accessibilityLabel=@"Cleaning time";
    choices.selectedSegmentBezelColor=buttonTint();
    choices.frame=NSMakeRect(19,122,298,40);
    [home addSubview:choices];
    startButton=[NSButton buttonWithTitle:@"Start cleaning" target:self action:@selector(begin:)];
    startButton.image=[NSImage imageWithSystemSymbolName:@"lock.fill" accessibilityDescription:nil];
    startButton.imagePosition=NSImageLeading;
    startButton.bezelStyle=NSBezelStyleRounded;
    startButton.controlSize=NSControlSizeLarge;
    startButton.bezelColor=buttonTint();
    startButton.frame=NSMakeRect(18,59,300,49);
    [home addSubview:startButton];
    unlockHint(home,20);

    [self icon:@"chevron.left" title:@"Back" in:settings x:16 y:238 action:@selector(toggleSettings:)];
    label(settings,@"Updates",243,17);
    separator(settings,222);
    textLine(settings,@"Automatic updates",22,180,226,15,YES);
    autoSwitch=[NSSwitch new];
    autoSwitch.frame=NSMakeRect(268,181,44,25);
    autoSwitch.accessibilityLabel=@"Automatic updates";
    autoSwitch.target=self;
    autoSwitch.action=@selector(changeAuto:);
    [settings addSubview:autoSwitch];
    textLine(settings,@"Check GitHub daily and install signed",22,151,305,13,NO);
    textLine(settings,@"updates on quit. You may need to grant",22,132,305,13,NO);
    textLine(settings,@"input access again after an update.",22,113,305,13,NO);
    checkButton=[NSButton buttonWithTitle:@"Check for updates…" target:self action:@selector(manual:)];
    checkButton.controlSize=NSControlSizeLarge;
    checkButton.frame=NSMakeRect(18,52,300,45);
    [settings addSubview:checkButton];
    NSString *version=[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    NSTextField *build=label(settings,[NSString stringWithFormat:@"KeyRinse  %@",version],18,12);
    build.textColor=NSColor.secondaryLabelColor;
}
- (void)icon:(NSString *)symbol title:(NSString *)title in:(NSView *)view
           x:(CGFloat)x y:(CGFloat)y action:(SEL)action {
    NSImage *image=[NSImage imageWithSystemSymbolName:symbol accessibilityDescription:title];
    NSButton *button=[NSButton buttonWithImage:image target:self action:action];
    button.bezelStyle=NSBezelStyleCircular;
    button.frame=NSMakeRect(x,y,36,36);
    button.toolTip=title;
    [view addSubview:button];
}
- (void)quit:(id)sender { [NSApp terminate:nil]; }
- (void)toggleSettings:(id)sender {
    home.hidden=!home.hidden;
    settings.hidden=!home.hidden;
    [self refreshButtons];
}
- (void)refreshButtons {
    BOOL busy=updateTask!=nil;
    checkButton.enabled=!busy;
    autoSwitch.enabled=!busy;
    autoSwitch.state=!_preview && [NSUserDefaults.standardUserDefaults boolForKey:@"SUAutomaticallyUpdate"];
    checkButton.title=busy?@"Checking…":@"Check for updates…";
    startButton.enabled=!busy;
    startButton.title=busy?@"Update in progress":@"Start cleaning";
}
- (void)changeAuto:(NSSwitch *)sender {
    if (_preview || active || updateTask) return;
    BOOL enabled=sender.state==NSControlStateValueOn;
    [NSUserDefaults.standardUserDefaults setBool:enabled forKey:@"SUAutomaticallyUpdate"];
    [self scheduleUpdate];
}
- (void)scheduleUpdate {
    [updateTimer invalidate];
    updateTimer=nil;
    NSUserDefaults *defaults=NSUserDefaults.standardUserDefaults;
    if (_preview || ![defaults boolForKey:@"SUAutomaticallyUpdate"]) return;
    NSTimeInterval last=[defaults doubleForKey:@"LastUpdateAttempt"];
    NSTimeInterval delay=MIN(86400,MAX(10,last+86400-NSDate.date.timeIntervalSince1970));
    updateTimer=[NSTimer scheduledTimerWithTimeInterval:delay target:self selector:@selector(automatic:) userInfo:nil repeats:NO];
    updateTimer.tolerance=MIN(300,delay*0.1);
}
- (void)automatic:(id)sender {
    if (![NSUserDefaults.standardUserDefaults boolForKey:@"SUAutomaticallyUpdate"]) return;
    if (active || chooser.shown || updateTask || NSApp.modalWindow) {
        updateTimer=[NSTimer scheduledTimerWithTimeInterval:300 target:self selector:@selector(automatic:) userInfo:nil repeats:NO];
        return;
    }
    [self runCheck:YES];
}
- (void)manual:(id)sender {
    if (_preview || active || updateTask) return;
    [chooser close];
    [self runCheck:NO];
}
- (void)runCheck:(BOOL)automatic {
    if (_preview || active || updateTask) return;
    NSTask *task=[NSTask new];
    task.executableURL=[NSBundle.mainBundle.bundleURL URLByAppendingPathComponent:
        @"Contents/Helpers/KeyRinse Updates.app/Contents/MacOS/Updates"];
    task.arguments=@[automatic?@"--automatic":@"--manual"];
    task.standardInput=NSFileHandle.fileHandleWithNullDevice;
    task.terminationHandler=^(NSTask *completed){
        dispatch_async(dispatch_get_main_queue(), ^{
            self->updateTask=nil;
            [self refreshButtons];
            if (!automatic && completed.terminationStatus!=0 && !self->active) {
                [self updateError];
            }
        });
    };
    NSError *error=nil;
    if ([task launchAndReturnError:&error]) {
        updateTask=task;
        [self refreshButtons];
    } else if (!automatic) {
        [self updateError];
    }
    [NSUserDefaults.standardUserDefaults setDouble:NSDate.date.timeIntervalSince1970 forKey:@"LastUpdateAttempt"];
    [self scheduleUpdate];
}
- (void)updateError {
    NSAlert *alert=[NSAlert new];
    alert.messageText=@"Couldn’t open the updater";
    alert.informativeText=@"Reinstall the complete KeyRinse app from the project’s GitHub releases.";
    [alert runModal];
}
- (void)clicked:(id)sender {
    if (active) return;
    if (!chooser) [self buildChooser];
    if (chooser.shown) { [chooser close]; return; }
    home.hidden=NO;
    settings.hidden=YES;
    [self refreshButtons];
    [NSApp activateIgnoringOtherApps:YES];
    [chooser showRelativeToRect:item.button.bounds ofView:item.button preferredEdge:NSRectEdgeMinY];
}
- (void)begin:(id)sender {
    if (active || updateTask || home.hidden || !chooser.shown || choices.selectedSegment<0) return;
    duration=(unsigned)(60+120*choices.selectedSegment);
    [chooser close];
    [self start];
}
- (void)buildPanel {
    panel=[[NSPanel alloc] initWithContentRect:NSMakeRect(0,0,336,294)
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
    dial=[[Dial alloc] initWithFrame:NSMakeRect(100,131,136,136)];
    [view addSubview:dial];
    NSImageView *lock=[NSImageView imageViewWithImage:[NSImage imageWithSystemSymbolName:@"lock.fill" accessibilityDescription:nil]];
    lock.frame=NSMakeRect(54,80,28,23);
    lock.contentTintColor=tint();
    [dial addSubview:lock];
    counter=label(dial,@"",38,32);
    counter.font=[NSFont monospacedDigitSystemFontOfSize:32 weight:NSFontWeightMedium];
    BOOL demo=_preview && ![NSProcessInfo.processInfo.arguments containsObject:@"--smoke-test"];
    label(view,demo?@"Preview • Inputs active":@"Cleaning mode",91,21);
    label(view,@"Keyboard, mouse & trackpad",66,13);
    unlockHint(view,23);
}
- (void)start {
    if (!panel) [self buildPanel];
    NSRect frame=(item.button.window.screen ?: NSScreen.mainScreen).visibleFrame;
    [panel setFrameTopLeftPoint:NSMakePoint(round(NSMidX(frame)-168),NSMaxY(frame)-26)];
    int result=_preview?0:begin_cleaning(duration);
    if (result) {
        NSAlert *alert=[NSAlert new];
        alert.messageText=@"Inputs are still active";
        NSString *permission=permissionName(NSProcessInfo.processInfo.operatingSystemVersion);
        switch(result) {
            case -2:
                alert.informativeText=[NSString stringWithFormat:
                    @"To block keyboard and mouse input, KeyRinse needs permission under Privacy & Security → %@. "
                     "Only approve apps you trust.\n\nIf KeyRinse already appears enabled, Reset & Request Again clears "
                     "only its previous input permission. You’ll need to approve this version in System Settings.", permission];
                break;
            case -3: alert.informativeText=@"Secure Input is active. Leave the password field or secure app and try again."; break;
            case -4: alert.informativeText=@"Release all keys and mouse buttons, then try again."; break;
            default: alert.informativeText=[NSString stringWithFormat:
                @"macOS couldn’t start the input filter. Check Privacy & Security → %@ and reopen KeyRinse.", permission];
        }
        if (result==-2) {
            [alert addButtonWithTitle:@"Request Access…"];
            [alert addButtonWithTitle:@"Reset & Request Again…"];
        }
        [alert addButtonWithTitle:@"Cancel"].keyEquivalent=@"\033";
        [NSApp activateIgnoringOtherApps:YES];
        NSModalResponse response=[alert runModal];
        if (result==-2 && !_preview && !active && !updateTask) {
            if (response==NSAlertFirstButtonReturn) requestInputAccess();
            if (response==NSAlertSecondButtonReturn) recoverInputAccess();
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
    [self displaySeconds:left];
}
- (void)displaySeconds:(unsigned)left {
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
