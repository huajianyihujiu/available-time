#import "TimeUI.h"
#import <os/log.h>

@interface ATApp : NSObject <NSApplicationDelegate>
@property NSUserDefaults *defaults;
@property NSDictionary *preferences;
@property ATDay *day;
@property ATMilestones *milestones;
@property ATPresence *presence;
@property NSStatusItem *status;
@property ATPanel *panel;
@property ATLineController *line;
@property NSMutableDictionary<NSString *,NSControl *> *controls;
@property NSMutableArray *observers;
@property NSTimer *timer;
@property NSTimer *dismissTimer;
@property(nullable) NSDate *previewDate;
@property(nullable) NSString *diagnosticPath;
@property(nullable) NSString *renderPath;
@property(nullable) NSString *reason;
@property NSString *lastBattery;
@property BOOL locked;
@property BOOL asleep;
@property BOOL inactive;
@property BOOL automatic;
@property BOOL editing;
@property os_log_t log;
@end

@implementation ATApp
- (NSDate *)now { return self.previewDate ?: NSDate.date; }
- (BOOL)suspended { return self.locked || self.asleep || self.inactive; }
- (NSCalendar *)calendar { return NSCalendar.currentCalendar; }
- (NSString *)clock:(NSDate *)d { return ATClock(d,self.calendar); }

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    NSArray *args=NSProcessInfo.processInfo.arguments;
    BOOL show=NO, showSettings=NO; NSString *initialPrompt=nil;
    for (NSString *arg in args) {
        if ([arg hasPrefix:@"--preview-clock="]) self.previewDate=[[NSISO8601DateFormatter new] dateFromString:[arg substringFromIndex:16]];
        if ([arg hasPrefix:@"--diagnostics="]) self.diagnosticPath=[arg substringFromIndex:14];
        if ([arg hasPrefix:@"--render="]) self.renderPath=[arg substringFromIndex:9];
        if ([arg hasPrefix:@"--preview-prompt="]) initialPrompt=[arg substringFromIndex:17];
        if ([arg isEqual:@"--show-panel"]) show=YES;
        if ([arg isEqual:@"--preview-settings"]) showSettings=YES;
    }
    self.log=os_log_create("com.lishangrong.availabletime","Lifecycle");
    self.defaults=self.previewDate ? [[NSUserDefaults alloc] initWithSuiteName:@"com.lishangrong.availabletime.preview"] : NSUserDefaults.standardUserDefaults;
    NSDictionary *saved=[self.defaults dictionaryForKey:@"preferences.v1"];
    self.preferences=ATPreferencesValid(saved) ? saved : ATDefaultPreferences();
    self.milestones=[[ATMilestones alloc] initWithSaved:[self.defaults dictionaryForKey:@"milestones.v1"]];
    self.presence=[ATPresence new]; self.presence.lastNotice=[self.defaults objectForKey:@"lastReturnNotice"];
    self.observers=[NSMutableArray new]; self.controls=[NSMutableDictionary new]; self.lastBattery=@"";
    NSDictionary *session=CFBridgingRelease(CGSessionCopyCurrentDictionary());
    // Notifications cover subsequent transitions; the session snapshot seeds a launch while locked.
    self.locked=[session[@"CGSSessionScreenIsLocked"] boolValue];
    self.inactive=session[(__bridge NSString *)kCGSessionOnConsoleKey] && ![session[(__bridge NSString *)kCGSessionOnConsoleKey] boolValue];
    self.line=[ATLineController new];
    self.status=[NSStatusBar.systemStatusBar statusItemWithLength:72];
    self.status.button.target=self; self.status.button.action=@selector(toggle:);
    self.panel=[[ATPanel alloc] initWithContentRect:NSZeroRect styleMask:NSWindowStyleMaskBorderless|NSWindowStyleMaskNonactivatingPanel backing:NSBackingStoreBuffered defer:NO];
    self.panel.title=@"余时 · 可用时间"; self.panel.backgroundColor=NSColor.clearColor;
    self.panel.opaque=NO; self.panel.hasShadow=YES; self.panel.hidesOnDeactivate=NO; self.panel.releasedWhenClosed=NO;
    self.panel.level=NSPopUpMenuWindowLevel;
    self.panel.collectionBehavior=NSWindowCollectionBehaviorCanJoinAllSpaces|NSWindowCollectionBehaviorFullScreenAuxiliary|NSWindowCollectionBehaviorTransient|NSWindowCollectionBehaviorIgnoresCycle|NSWindowCollectionBehaviorCanJoinAllApplications;
    __weak ATApp *weak=self;
    [self observe:NSWorkspaceScreensDidSleepNotification center:NSWorkspace.sharedWorkspace.notificationCenter block:^{ weak.asleep=YES; [weak depart]; }];
    [self observe:NSWorkspaceWillSleepNotification center:NSWorkspace.sharedWorkspace.notificationCenter block:^{ weak.asleep=YES; [weak depart]; }];
    [self observe:NSWorkspaceScreensDidWakeNotification center:NSWorkspace.sharedWorkspace.notificationCenter block:^{ weak.asleep=NO; [weak tick]; }];
    [self observe:NSWorkspaceDidWakeNotification center:NSWorkspace.sharedWorkspace.notificationCenter block:^{ weak.asleep=NO; [weak tick]; }];
    [self observe:NSWorkspaceSessionDidResignActiveNotification center:NSWorkspace.sharedWorkspace.notificationCenter block:^{ weak.inactive=YES; [weak depart]; }];
    [self observe:NSWorkspaceSessionDidBecomeActiveNotification center:NSWorkspace.sharedWorkspace.notificationCenter block:^{ weak.inactive=NO; [weak tick]; }];
    [self observe:@"com.apple.screenIsLocked" center:NSDistributedNotificationCenter.defaultCenter block:^{ weak.locked=YES; [weak depart]; }];
    [self observe:@"com.apple.screenIsUnlocked" center:NSDistributedNotificationCenter.defaultCenter block:^{ weak.locked=NO; [weak tick]; }];
    id global=[NSEvent addGlobalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown|NSEventMaskRightMouseDown handler:^(NSEvent *e) { [weak dismissIfOutside]; }];
    if (global) [self.observers addObject:global];
    id local=[NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown|NSEventMaskRightMouseDown|NSEventMaskKeyDown handler:^NSEvent *(NSEvent *e) {
        if (e.type==NSEventTypeKeyDown && e.keyCode==53) { [weak close:nil]; return nil; }
        if (e.type!=NSEventTypeKeyDown) [weak dismissIfOutside]; return e;
    }];
    if (local) [self.observers addObject:local];
    [self tick];
    self.timer=[NSTimer timerWithTimeInterval:2 repeats:YES block:^(NSTimer *t) { [weak tick]; }];
    self.timer.tolerance=0.3; [NSRunLoop.mainRunLoop addTimer:self.timer forMode:NSRunLoopCommonModes];
    [self event:@"started" extra:@{@"preview":@(self.previewDate!=nil)}];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC/2),dispatch_get_main_queue(),^{
        if (showSettings && weak.previewDate) [weak settings:nil];
        else if (initialPrompt && weak.previewDate) [weak prompt:initialPrompt]; else if (show) [weak showManual:nil];
        if (weak.renderPath) dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC/2),dispatch_get_main_queue(),^{ [weak renderPanel]; });
    });
}

- (void)observe:(NSNotificationName)name center:(NSNotificationCenter *)center block:(void(^)(void))block {
    id token=[center addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) { block(); }];
    [self.observers addObject:token];
}
- (void)depart { [self.presence suspend:self.now]; [self close:nil]; [self.line hide]; [self event:@"presence.suspended" extra:@{}]; }

- (void)tick {
    ATDay *current=[ATDay at:self.now preferences:self.preferences calendar:self.calendar];
    double idle=CGEventSourceSecondsSinceLastEventType(kCGEventSourceStateCombinedSessionState,kCGAnyInputEventType);
    NSMutableDictionary *presenceSettings=[self.preferences mutableCopy];
    presenceSettings[@"returnReminder"]=@([self.preferences[@"returnReminder"] boolValue] && current.active && !self.previewDate);
    BOOL returned=[self.presence update:self.now idle:idle suspended:self.suspended preferences:presenceSettings];
    BOOL eligible=!self.suspended && idle<[self.preferences[@"away"] integerValue]*60 && !self.editing && !self.previewDate;
    NSDictionary *oldLedger=self.milestones.saved;
    NSString *milestone=[self.milestones evaluate:current preferences:self.preferences canPresent:eligible];
    if (![oldLedger isEqual:self.milestones.saved]) [self.defaults setObject:self.milestones.saved forKey:@"milestones.v1"];
    if (returned) [self.defaults setObject:self.presence.lastNotice forKey:@"lastReturnNotice"];
    BOOL changed=!self.day || current.minutes!=self.day.minutes || ![current.windowID isEqual:self.day.windowID] || current.preparing!=self.day.preparing;
    self.day=current;
    NSTimeInterval statusRemaining=current.active ? current.remaining : current.restRemaining;
    double statusFraction=current.active ? current.fraction : current.restFraction;
    NSString *key=[NSString stringWithFormat:@"%@-%ld-%ld-%@",ATStatusLabel(current),(NSInteger)ceil(statusRemaining/60),(NSInteger)(statusFraction*100),self.status.button.effectiveAppearance.name];
    if (![key isEqual:self.lastBattery]) {
        self.status.button.image=ATStatusImage(current,self.status.button.effectiveAppearance);
        self.status.length=self.status.button.image.size.width+4;
        self.status.button.toolTip=[NSString stringWithFormat:@"余时 · %@ · %@",ATStatusDescription(current),current.active ? [NSString stringWithFormat:@"%@ 入睡",[self clock:current.end]] : [NSString stringWithFormat:@"%@ 起床",[self clock:current.nextStart]]];
        self.status.button.accessibilityLabel=self.status.button.toolTip;
        self.lastBattery=key;
    }
    [self.line update:current preferences:self.preferences suspended:self.suspended];
    if (changed && self.panel.visible && !self.editing) [self buildHome];
    if (eligible && (milestone || returned)) [self prompt:milestone ?: @"returned"];
    [self diagnostic:idle];
}

- (void)event:(NSString *)name extra:(NSDictionary *)extra {
    os_log_info(self.log,"%{public}@ %{public}@",name,extra);
    if (!self.diagnosticPath) return;
    NSMutableDictionary *event=[extra mutableCopy]; event[@"event"]=name;
    event[@"time"]=[[NSISO8601DateFormatter new] stringFromDate:NSDate.date];
    event[@"foreground"]=NSWorkspace.sharedWorkspace.frontmostApplication.bundleIdentifier ?: @"";
    NSData *json=[NSJSONSerialization dataWithJSONObject:event options:NSJSONWritingSortedKeys error:nil];
    NSString *path=[self.diagnosticPath stringByAppendingString:@".events.jsonl"];
    if (![NSFileManager.defaultManager fileExistsAtPath:path]) [NSFileManager.defaultManager createFileAtPath:path contents:nil attributes:nil];
    NSFileHandle *file=[NSFileHandle fileHandleForWritingAtPath:path]; [file seekToEndOfFile]; [file writeData:json]; [file writeData:[@"\n" dataUsingEncoding:NSUTF8StringEncoding]]; [file closeFile];
}
- (void)diagnostic:(double)idle {
    if (!self.diagnosticPath) return;
    NSDictionary *d=@{@"version":NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"] ?: @"unknown",@"preview":@(self.previewDate!=nil),@"label":self.day.compactLabel,
        @"clock":[[NSISO8601DateFormatter new] stringFromDate:self.now],@"remainingSeconds":@(self.day.remaining),
        @"fraction":@(self.day.fraction),@"restFraction":@(self.day.restFraction),@"restRemainingSeconds":@(self.day.restRemaining),
        @"statusLabel":ATStatusLabel(self.day),@"statusItemLength":@(self.status.length),@"statusIsTemplate":@(self.status.button.image.template),
        @"statusAppearance":self.status.button.effectiveAppearance.name,@"statusImageDescription":self.status.button.image.accessibilityDescription ?: @"",
        @"lowResource":@(self.day.lowResource),@"blocks":@(self.day.blocks.count),@"preferences":self.preferences,
        @"suspended":@(self.suspended),@"idleSeconds":@(isfinite(idle)?idle:0),@"panelVisible":@(self.panel.visible),
        @"automatic":@(self.automatic),@"editing":@(self.editing),@"panelKey":@(self.panel.keyWindow),@"panelFrame":NSStringFromRect(self.panel.frame),
        @"statusFrame":NSStringFromRect(self.status.button.window.frame),@"statusWindowNumber":@(self.status.button.window.windowNumber),
        @"panelWindowNumber":@(self.panel.windowNumber),@"topLines":[self.line diagnostics]};
    [[NSJSONSerialization dataWithJSONObject:d options:NSJSONWritingPrettyPrinted|NSJSONWritingSortedKeys error:nil] writeToFile:self.diagnosticPath atomically:YES];
}

- (void)toggle:(id)sender { if (self.panel.visible && !self.automatic) [self close:nil]; else [self showManual:nil]; }
- (void)showManual:(id)sender {
    self.automatic=NO; self.editing=NO; self.reason=nil; [self.dismissTimer invalidate];
    self.panel.acceptsKeyboard=YES; [self buildHome]; [self.panel makeKeyAndOrderFront:nil];
    [self event:@"panel.manual" extra:@{}];
}
- (void)close:(id)sender {
    if (self.panel.visible) [self event:@"panel.closed" extra:@{}];
    [self.dismissTimer invalidate]; [self.panel orderOut:nil]; self.automatic=NO; self.editing=NO; self.reason=nil;
}
- (void)prompt:(NSString *)reason {
    if (self.suspended || self.editing || (self.panel.visible && !self.automatic)) return;
    self.reason=reason; self.automatic=YES; self.panel.acceptsKeyboard=NO;
    [self buildHome]; [self scheduleDismiss]; [self event:@"panel.reminder" extra:@{@"reason":reason}];
}
- (void)scheduleDismiss {
    [self.dismissTimer invalidate]; __weak ATApp *weak=self;
    self.dismissTimer=[NSTimer scheduledTimerWithTimeInterval:8 repeats:NO block:^(NSTimer *t) {
        if (!weak.automatic) return;
        if (NSPointInRect(NSEvent.mouseLocation,weak.panel.frame)) [weak scheduleDismiss]; else [weak close:nil];
    }];
}
- (void)dismissIfOutside {
    if (!self.panel.visible || NSPointInRect(NSEvent.mouseLocation,self.panel.frame)) return;
    if (NSPointInRect(NSEvent.mouseLocation,self.status.button.window.frame)) return;
    [self close:nil];
}
- (void)placeContent:(NSView *)view size:(NSSize)size {
    NSScreen *screen=self.status.button.window.screen ?: NSScreen.mainScreen ?: NSScreen.screens.firstObject;
    NSRect visible=screen.visibleFrame;
    NSSize actual=NSMakeSize(size.width,MIN(size.height,visible.size.height-16));
    NSView *content=view;
    if (actual.height<size.height) {
        NSScrollView *scroll=[[NSScrollView alloc] initWithFrame:NSMakeRect(0,0,actual.width,actual.height)];
        scroll.documentView=view; scroll.hasVerticalScroller=YES; scroll.drawsBackground=NO; content=scroll;
    }
    self.panel.contentView=content; [self.panel setContentSize:actual];
    NSRect anchor=[self.status.button.window convertRectToScreen:[self.status.button convertRect:self.status.button.bounds toView:nil]];
    CGFloat x=MIN(NSMaxX(visible)-actual.width-8,MAX(NSMinX(visible)+8,NSMidX(anchor)-actual.width/2));
    CGFloat top=MIN(NSMinY(anchor),NSMaxY(visible))-8;
    [self.panel setFrameOrigin:NSMakePoint(x,MAX(NSMinY(visible)+8,top-actual.height))];
    [self.panel orderFrontRegardless];
}
- (NSString *)reasonTitle {
    return @{@"returned":@"欢迎回来",@"threeHours":@"今天还剩 3 小时",@"oneHour":@"今天还剩 1 小时",@"preparation":@"进入睡前准备时段",@"preview":@"轻提示预览"}[self.reason];
}
- (NSString *)reasonDetail {
    return @{@"returned":@"看看余下的时间，再安排下一件事。",@"threeHours":@"可以为接下来的安排留出余量。",@"oneHour":@"留一点时间，慢慢收尾。",@"preparation":@"留出休息前的准备时间。",@"preview":@"提示会自动收起，不打断正在做的事。"}[self.reason];
}
- (void)buildHome {
    NSInteger rows=(self.day.blocks.count+9)/10;
    CGFloat gridTop=self.reason ? 166 : 132;
    CGFloat gridHeight=MAX(0,rows*26-5);
    CGFloat gridBottom=gridTop+gridHeight;
    CGFloat height=gridBottom+73;
    NSVisualEffectView *material=ATMaterial(NSMakeSize(348,height));
    ATCanvas *v=[[ATCanvas alloc] initWithFrame:material.bounds]; [material addSubview:v];
    ATLabel(v,@"余时",NSMakeRect(20,16,60,22),14,ATAccent(),NSFontWeightMedium);
    if (self.automatic || self.previewDate)
        ATLabel(v,self.automatic ? @"约 8 秒后收起" : @"预览",NSMakeRect(76,19,150,17),10,NSColor.secondaryLabelColor,NSFontWeightRegular);
    NSButton *settings=ATButton(v,@"",NSMakeRect(246,12,26,28),self,@selector(settings:));
    settings.bordered=NO; settings.image=[NSImage imageWithSystemSymbolName:@"slider.horizontal.3" accessibilityDescription:@"设置"]; settings.accessibilityLabel=@"设置";
    NSButton *more=ATButton(v,@"•••",NSMakeRect(276,12,26,28),self,@selector(more:)); more.bordered=NO; more.accessibilityLabel=@"更多";
    NSButton *close=ATButton(v,@"",NSMakeRect(306,12,24,28),self,@selector(close:)); close.bordered=NO;
    close.image=[NSImage imageWithSystemSymbolName:@"xmark" accessibilityDescription:@"收起"]; close.accessibilityLabel=@"收起";
    NSString *title=self.reason ? [self reasonTitle] : (self.day.active ? (self.day.preparing ? @"睡前准备 · 剩余可用时间" : @"今日剩余可用时间") : @"现在是休息时段");
    ATLabel(v,title,NSMakeRect(20,52,244,19),12,NSColor.secondaryLabelColor,NSFontWeightMedium);
    if (self.day.active) {
        NSString *percentage=self.day.percentageLabel;
        NSTextField *share=ATLabel(v,percentage,NSMakeRect(270,52,58,19),11,NSColor.secondaryLabelColor,NSFontWeightRegular);
        share.alignment=NSTextAlignmentRight; share.accessibilityLabel=[NSString stringWithFormat:@"剩余比例 %@",percentage];
    }
    NSTextField *hero=ATLabel(v,@"",NSMakeRect(18,72,312,50),40,NSColor.labelColor,NSFontWeightMedium);
    if (self.day.active) {
        NSString *text=self.day.minutes>=60 ? [NSString stringWithFormat:@"%ld 小时 %02ld 分",self.day.minutes/60,self.day.minutes%60] : [NSString stringWithFormat:@"%ld 分钟",self.day.minutes];
        NSMutableAttributedString *at=[[NSMutableAttributedString alloc] initWithString:text attributes:@{NSFontAttributeName:[NSFont monospacedDigitSystemFontOfSize:40 weight:NSFontWeightMedium],NSForegroundColorAttributeName:NSColor.labelColor}];
        NSRegularExpression *regex=[NSRegularExpression regularExpressionWithPattern:@"[小时分钟]+" options:0 error:nil];
        for (NSTextCheckingResult *match in [regex matchesInString:text options:0 range:NSMakeRange(0,text.length)]) {
            [at addAttributes:@{NSFontAttributeName:[NSFont systemFontOfSize:13],NSForegroundColorAttributeName:NSColor.secondaryLabelColor} range:match.range];
        }
        hero.attributedStringValue=at;
    } else hero.stringValue=@"休息";
    hero.accessibilityLabel=self.day.durationLabel;
    if (self.reason) ATLabel(v,[self reasonDetail],NSMakeRect(20,126,308,30),11,NSColor.secondaryLabelColor,NSFontWeightRegular);
    ATGridView *grid=[[ATGridView alloc] initWithFrame:NSMakeRect(20,gridTop,308,gridHeight)]; grid.day=self.day; [v addSubview:grid];
    NSString *startLabel=self.day.active ? [NSString stringWithFormat:@"%@ 起床",[self clock:self.day.start]] : [NSString stringWithFormat:@"%@ 开始下一段",[self clock:self.day.nextStart]];
    ATLabel(v,startLabel,NSMakeRect(20,gridBottom+8,174,18),11,NSColor.secondaryLabelColor,NSFontWeightRegular);
    NSTextField *end=ATLabel(v,[NSString stringWithFormat:@"%@ 入睡",[self clock:self.day.end]],NSMakeRect(194,gridBottom+8,134,18),11,NSColor.secondaryLabelColor,NSFontWeightRegular); end.alignment=NSTextAlignmentRight;
    NSBox *divider=[[NSBox alloc] initWithFrame:NSMakeRect(20,gridBottom+37,308,1)]; divider.boxType=NSBoxSeparator; [v addSubview:divider];
    ATLabel(v,@"■ 剩余",NSMakeRect(20,gridBottom+48,57,17),10,ATAccent(),NSFontWeightRegular);
    ATLabel(v,@"■ 已过",NSMakeRect(79,gridBottom+48,57,17),10,NSColor.secondaryLabelColor,NSFontWeightRegular);
    NSTextField *unit=ATLabel(v,@"每格 30 分钟",NSMakeRect(204,gridBottom+48,124,17),10,NSColor.secondaryLabelColor,NSFontWeightRegular); unit.alignment=NSTextAlignmentRight;
    [self placeContent:material size:material.frame.size];
}

- (void)more:(NSButton *)button {
    NSMenu *menu=[NSMenu new]; menu.autoenablesItems=NO;
    NSMenuItem *preview=[menu addItemWithTitle:@"预览轻提示" action:@selector(preview:) keyEquivalent:@""]; preview.target=self;
    NSMenuItem *line=[menu addItemWithTitle:[self.preferences[@"topLine"] boolValue] ? @"隐藏顶部进度线" : @"显示顶部进度线" action:@selector(toggleLine:) keyEquivalent:@""]; line.target=self;
    [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *quit=[menu addItemWithTitle:@"退出余时" action:@selector(terminate:) keyEquivalent:@""]; quit.target=NSApp;
    [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0,button.bounds.size.height) inView:button];
}
- (void)toggleLine:(id)sender {
    NSMutableDictionary *p=[self.preferences mutableCopy]; p[@"topLine"]=@(![p[@"topLine"] boolValue]); [self savePreferences:p];
}
- (void)preview:(id)sender {
    [self close:nil]; dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC/5),dispatch_get_main_queue(),^{ [self prompt:@"preview"]; });
}
- (void)savePreferences:(NSDictionary *)p {
    if (!ATPreferencesValid(p)) return;
    self.preferences=[p copy]; [self.defaults setObject:p forKey:@"preferences.v1"];
    self.milestones.primed=NO; self.lastBattery=@""; [self tick]; [self event:@"preferences.saved" extra:p];
}
- (void)check:(NSView *)view key:(NSString *)key title:(NSString *)title y:(CGFloat)y {
    NSButton *b=[NSButton checkboxWithTitle:title target:nil action:nil]; b.frame=NSMakeRect(24,y,330,23);
    b.font=[NSFont systemFontOfSize:13]; b.state=[self.preferences[key] boolValue] ? NSControlStateValueOn : NSControlStateValueOff;
    [view addSubview:b]; self.controls[key]=b;
}
- (void)picker:(NSView *)view key:(NSString *)key title:(NSString *)title y:(CGFloat)y values:(NSArray<NSNumber *> *)values suffix:(NSString *)suffix {
    ATLabel(view,title,NSMakeRect(24,y+4,200,22),12,NSColor.labelColor,NSFontWeightRegular);
    NSPopUpButton *p=[[NSPopUpButton alloc] initWithFrame:NSMakeRect(244,y,112,26) pullsDown:NO];
    p.font=[NSFont systemFontOfSize:12]; p.accessibilityLabel=title;
    for (NSNumber *n in values) { [p addItemWithTitle:[NSString stringWithFormat:@"%@%@",n,suffix]]; p.lastItem.representedObject=n; }
    NSInteger i=[values indexOfObject:self.preferences[key]]; if (i!=NSNotFound) [p selectItemAtIndex:i];
    [view addSubview:p]; self.controls[key]=p;
}
- (void)settings:(id)sender {
    self.editing=YES; self.automatic=NO; self.reason=nil; self.panel.acceptsKeyboard=YES; [self.dismissTimer invalidate]; [self.controls removeAllObjects];
    NSVisualEffectView *material=ATMaterial(NSMakeSize(380,672));
    ATCanvas *v=[[ATCanvas alloc] initWithFrame:material.bounds]; [material addSubview:v];
    ATLabel(v,@"作息与提醒",NSMakeRect(24,23,240,26),15,NSColor.labelColor,NSFontWeightMedium);
    ATButton(v,@"返回",NSMakeRect(294,18,66,30),self,@selector(showManual:));
    ATLabel(v,@"每天的可用时间",NSMakeRect(24,66,300,20),11,NSColor.secondaryLabelColor,NSFontWeightMedium);
    for (NSInteger i=0;i<2;i++) {
        NSString *key=i ? @"sleep" : @"wake"; CGFloat y=93+37*i;
        ATLabel(v,i ? @"入睡" : @"起床",NSMakeRect(24,y+3,150,24),13,NSColor.labelColor,NSFontWeightRegular);
        NSDatePicker *picker=[[NSDatePicker alloc] initWithFrame:NSMakeRect(232,y,124,27)];
        picker.datePickerStyle=NSDatePickerStyleTextFieldAndStepper; picker.datePickerElements=NSDatePickerElementFlagHourMinute;
        picker.dateValue=[self.calendar dateBySettingHour:[self.preferences[key] integerValue]/60 minute:[self.preferences[key] integerValue]%60 second:0 ofDate:NSDate.date options:0];
        picker.accessibilityLabel=i ? @"入睡时间" : @"起床时间"; [v addSubview:picker]; self.controls[key]=picker;
    }
    [self picker:v key:@"preparation" title:@"睡前准备提前" y:167 values:@[@15,@30,@45,@60,@90,@120] suffix:@" 分钟"];
    ATLabel(v,@"常驻显示",NSMakeRect(24,212,300,20),11,NSColor.secondaryLabelColor,NSFontWeightMedium);
    [self check:v key:@"topLine" title:@"屏幕顶部细进度线" y:239];
    [self picker:v key:@"thickness" title:@"线条粗细" y:269 values:@[@1,@2,@3] suffix:@" 点"];
    ATLabel(v,@"回到电脑时",NSMakeRect(24,312,300,20),11,NSColor.secondaryLabelColor,NSFontWeightMedium);
    [self check:v key:@"returnReminder" title:@"展开轻提示" y:338];
    [self picker:v key:@"away" title:@"离开多久后提醒" y:369 values:@[@5,@10,@15,@30,@60] suffix:@" 分钟"];
    [self picker:v key:@"cooldown" title:@"两次返回提示至少间隔" y:402 values:@[@15,@30,@60,@120] suffix:@" 分钟"];
    ATLabel(v,@"少量节点提醒",NSMakeRect(24,446,300,20),11,NSColor.secondaryLabelColor,NSFontWeightMedium);
    [self check:v key:@"threeHours" title:@"剩余 3 小时" y:472];
    [self check:v key:@"oneHour" title:@"剩余 1 小时" y:499];
    [self check:v key:@"preparationReminder" title:@"进入睡前准备" y:526];
    ATLabel(v,@"每个节点每天一次。休息、锁屏及离开期间不弹出；提示自动收起，不抢键盘焦点。",NSMakeRect(24,565,332,38),11,NSColor.secondaryLabelColor,NSFontWeightRegular);
    ATButton(v,@"预览轻提示",NSMakeRect(20,627,120,30),self,@selector(preview:));
    NSButton *save=ATButton(v,@"保存",NSMakeRect(279,627,81,30),self,@selector(saveSettings:)); save.keyEquivalent=@"\r";
    [self placeContent:material size:material.frame.size]; [self.panel makeKeyAndOrderFront:nil];
    [self event:@"panel.settings" extra:@{}];
}
- (void)saveSettings:(id)sender {
    NSMutableDictionary *p=[self.preferences mutableCopy];
    for (NSString *key in self.controls) {
        NSControl *c=self.controls[key];
        if ([c isKindOfClass:NSDatePicker.class]) {
            NSDateComponents *parts=[self.calendar components:NSCalendarUnitHour|NSCalendarUnitMinute fromDate:((NSDatePicker *)c).dateValue]; p[key]=@(parts.hour*60+parts.minute);
        } else if ([c isKindOfClass:NSPopUpButton.class]) p[key]=((NSPopUpButton *)c).selectedItem.representedObject;
        else p[key]=@(((NSButton *)c).state==NSControlStateValueOn);
    }
    if (!ATPreferencesValid(p)) {
        NSAlert *alert=[NSAlert new]; alert.messageText=@"请设置不同的起床与入睡时间"; [alert beginSheetModalForWindow:self.panel completionHandler:nil]; return;
    }
    [self savePreferences:p]; [self showManual:nil];
}
- (void)renderPanel {
    if (!self.panel.visible) [self showManual:nil];
    NSView *v=self.panel.contentView; [v layoutSubtreeIfNeeded];
    NSBitmapImageRep *rep=[v bitmapImageRepForCachingDisplayInRect:v.bounds]; [v cacheDisplayInRect:v.bounds toBitmapImageRep:rep];
    [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:self.renderPath atomically:YES];
    NSImage *assignedImage=self.status.button.image;
    __block NSColor *background;
    [self.status.button.effectiveAppearance performAsCurrentDrawingAppearance:^{ background=[NSColor.windowBackgroundColor colorUsingColorSpace:NSColorSpace.sRGBColorSpace]; }];
    NSImage *statusPreview=[NSImage imageWithSize:assignedImage.size flipped:NO drawingHandler:^BOOL(NSRect rect) {
        [background setFill]; NSRectFill(rect); [assignedImage drawInRect:rect]; return YES;
    }];
    NSBitmapImageRep *battery=[NSBitmapImageRep imageRepWithData:statusPreview.TIFFRepresentation];
    [[battery representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:[self.renderPath stringByAppendingString:@".status.png"] atomically:YES];
}
- (BOOL)applicationShouldHandleReopen:(NSApplication *)app hasVisibleWindows:(BOOL)flag { [self showManual:nil]; return NO; }
@end

int main(int argc,const char *argv[]) {
    @autoreleasepool {
        NSApplication *app=NSApplication.sharedApplication;
        if (argc==3 && strcmp(argv[1],"--make-icon")==0) { ATMakeIcon(@(argv[2])); return 0; }
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];
        ATApp *delegate=[ATApp new]; app.delegate=delegate; [app run];
    } return 0;
}
