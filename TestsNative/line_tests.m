#import "TimeUI.h"
#import <QuartzCore/QuartzCore.h>
#include <math.h>
static NSInteger checks=0;
static void check(BOOL ok, NSString *label) { checks++; if (!ok) { fprintf(stderr,"FAIL: %s\n",label.UTF8String); exit(1); } }
static BOOL empty(NSArray *groups) { for (NSArray *a in groups) if (a.count) return NO; return YES; }
int main(int argc, const char *argv[]) { @autoreleasepool {
    NSString *output=argc>1 ? @(argv[1]) : @".build/native/line-transition-samples.json";
    NSApplication *app=NSApplication.sharedApplication; [app setActivationPolicy:NSApplicationActivationPolicyAccessory];
    NSCalendar *cal=[[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian]; cal.timeZone=[NSTimeZone timeZoneWithName:@"Asia/Shanghai"];
    NSDictionary *prefs=ATDefaultPreferences(); ATLineController *line=[ATLineController new]; NSMutableArray *samples=[NSMutableArray new];
    NSArray *cases=@[@[@"15:30",@NO,@0.5],@[@"23:00",@YES,@1],@[@"03:30",@YES,@0.5],@[@"08:00",@NO,@0],@[@"21:30",@NO,@0.9],@[@"23:00",@YES,@1],@[@"15:30",@NO,@0.5]];
    ATDay *current=nil;
    for (NSArray *sample in cases) {
        NSDate *date=[[NSISO8601DateFormatter new] dateFromString:[NSString stringWithFormat:@"2026-10-25T%@:00+08:00",sample[0]]];
        current=[ATDay at:date preferences:prefs calendar:cal]; [line update:current preferences:prefs suspended:NO]; [CATransaction flush];
        NSArray *states=[line diagnostics]; check(states.count>0,@"actual display available");
        for (NSDictionary *d in states) {
            BOOL rest=[sample[1] boolValue]; double fraction=[sample[2] doubleValue];
            NSRect frame=NSRectFromString(d[@"progressFrame"]), screen=NSRectFromString(d[@"frame"]);
            check([d[@"resting"] boolValue]==rest && [d[@"visible"] boolValue],@"mode switches on the same controller");
            check(fabs([d[@"progressFraction"] doubleValue]-fraction)<0.001,@"correct period fraction");
            check(rest ? fabs(NSMaxX(frame)-screen.size.width)<0.01 : frame.origin.x==0,@"correct growth or consumption anchor");
            check([d[@"red"] boolValue]==(rest || current.lowResource),@"period palette transitions");
            if (rest) {
                check([d[@"waterAnimations"] count]==0 && empty(d[@"flowAnimations"]) && empty(d[@"ribbonAnimations"]),@"water stops in rest mode");
                if (![d[@"reduceMotion"] boolValue]) check(!empty(d[@"sparkAnimations"]),@"rest starts sparks");
            } else {
                check(empty(d[@"sparkAnimations"]),@"sparks stop in waking mode");
                if (fraction>0 && ![d[@"reduceMotion"] boolValue]) check([d[@"waterAnimations"] count]>0,@"waking mode restores water");
            }
        }
        [samples addObject:@{@"clock":sample[0],@"lines":states}];
    }
    [line update:current preferences:prefs suspended:YES];
    [[NSJSONSerialization dataWithJSONObject:[line diagnostics] options:NSJSONWritingPrettyPrinted error:nil] writeToFile:[output stringByAppendingString:@".hidden.json"] atomically:YES];
    for (NSDictionary *d in [line diagnostics]) check(![d[@"visible"] boolValue] && empty(d[@"sparkAnimations"]) && empty(d[@"flowAnimations"]) && [d[@"waterAnimations"] count]==0,@"suspension clears all effects");
    [line update:current preferences:prefs suspended:NO];
    for (NSDictionary *d in [line diagnostics]) check([d[@"visible"] boolValue],@"resume restores line");
    [line hide];
    [[NSJSONSerialization dataWithJSONObject:samples options:NSJSONWritingPrettyPrinted error:nil] writeToFile:output atomically:YES];
    printf("PASS: %ld real line-controller transition checks\n",(long)checks);
} return 0; }
