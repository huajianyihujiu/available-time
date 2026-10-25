#import "TimeCore.h"
#include <math.h>
static NSInteger checks=0;
static void check(BOOL value, NSString *description) {
    checks++; if (!value) { fprintf(stderr,"FAIL: %s\n",description.UTF8String); exit(1); }
}
static NSDate *date(NSString *s) { return [[NSISO8601DateFormatter new] dateFromString:s]; }
static NSDate *at(NSString *clock) { return date([NSString stringWithFormat:@"2026-10-25T%@:00+08:00",clock]); }
static NSCalendar *calendar(NSString *zone) {
    NSCalendar *c=[[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian]; c.timeZone=[NSTimeZone timeZoneWithName:zone]; return c;
}
static ATDay *day(NSString *clock, NSDictionary *p) { return [ATDay at:at(clock) preferences:p calendar:calendar(@"Asia/Shanghai")]; }
static NSString *evaluate(ATMilestones *m, NSString *clock, NSDictionary *p, BOOL present) { return [m evaluate:day(clock,p) preferences:p canPresent:present]; }
static void resourceTests(void) {
    NSDictionary *p=ATDefaultPreferences(); ATDay *d=day(@"17:20",p);
    check(ATPreferencesValid(p),@"defaults valid");
    check(d.duration==54000 && d.remaining==20400,@"15-hour resource and exact remainder");
    check(fabs(d.fraction-340.0/900)<1e-9,@"remaining proportion");
    check([d.compactLabel isEqual:@"5h40m"] && d.blocks.count==30,@"label and 30 half-hour cells");
    check([d.blocks[17][@"fraction"] doubleValue]==0,@"spent cells");
    check(fabs([d.blocks[18][@"fraction"] doubleValue]-1.0/3)<1e-9,@"current cell remainder");
    check([d.blocks[19][@"fraction"] doubleValue]==1,@"future cell remainder");
    for (NSString *clock in @[@"00:00",@"07:59",@"23:00",@"23:59"]) {
        ATDay *r=day(clock,p); check(!r.active && r.remaining==0 && r.fraction==0,@"rest does not count to next bedtime");
        check([r.compactLabel isEqual:@"休息"],@"rest label");
        double total=0; for (NSDictionary *b in r.blocks) total+=[b[@"fraction"] doubleValue]; check(total==0,@"rest cells empty");
    }
    check(day(@"08:00",p).fraction==1,@"wake resets resource");
    ATDay *last=[ATDay at:date(@"2026-10-25T22:59:59+08:00") preferences:p calendar:calendar(@"Asia/Shanghai")];
    check([last.compactLabel isEqual:@"1m"],@"positive seconds round up");
    check(!day(@"22:29",p).preparing && day(@"22:30",p).preparing,@"preparation boundary");
    check([d.percentageLabel isEqual:@"37%"],@"remaining percentage uses the same whole-percent display as the panel");
    check([day(@"08:00",p).percentageLabel isEqual:@"100%"] && !day(@"08:00",p).lowResource,@"full resource percentage");
    check([day(@"15:30",p).percentageLabel isEqual:@"50%"],@"half resource percentage");
    ATDay *above=[ATDay at:date(@"2026-10-25T21:29:59+08:00") preferences:p calendar:calendar(@"Asia/Shanghai")];
    check(!above.lowResource,@"one second above 10 percent stays normal");
    check(day(@"21:30",p).lowResource && [day(@"21:30",p).percentageLabel isEqual:@"10%"],@"exact 10 percent is low resource");
    ATDay *below=[ATDay at:date(@"2026-10-25T21:30:01+08:00") preferences:p calendar:calendar(@"Asia/Shanghai")];
    check(below.lowResource,@"one second below 10 percent stays low resource");
    check([last.percentageLabel isEqual:@"<1%"] && last.lowResource,@"positive final seconds never show zero percent");
    check(!day(@"23:00",p).lowResource && [day(@"23:00",p).percentageLabel isEqual:@"休息"],@"rest is not low active resource");
    check(d.remaining-day(@"20:20",p).remaining==10800,@"elapsed clock time includes absence");
    NSMutableDictionary *night=[p mutableCopy]; night[@"wake"]=@600; night[@"sleep"]=@120;
    ATDay *n=day(@"01:00",night); check(n.duration==57600 && n.remaining==3600,@"cross-midnight schedule");
    check(!day(@"00:23",night).lowResource && day(@"00:24",night).lowResource,@"10 percent follows an overnight 16-hour schedule");
    NSMutableDictionary *shortDay=[p mutableCopy]; shortDay[@"sleep"]=@600;
    check(!day(@"09:47",shortDay).lowResource && day(@"09:48",shortDay).lowResource,@"10 percent scales with a custom waking window");
    check(!day(@"03:00",night).active,@"overnight rest");
    NSMutableDictionary *dst=[p mutableCopy]; dst[@"wake"]=@60; dst[@"sleep"]=@240;
    ATDay *spring=[ATDay at:date(@"2026-03-08T03:00:00-04:00") preferences:dst calendar:calendar(@"America/New_York")];
    check(spring.duration==7200 && spring.remaining==3600,@"spring DST real elapsed duration");
    ATDay *fall=[ATDay at:date(@"2026-11-01T03:00:00-05:00") preferences:dst calendar:calendar(@"America/New_York")];
    check(fall.duration==14400 && fall.remaining==3600,@"fall DST real elapsed duration");
    NSMutableDictionary *partial=[p mutableCopy]; partial[@"sleep"]=@1390;
    check(day(@"23:05",partial).blocks.count==31 && [day(@"23:05",partial).blocks.lastObject[@"fraction"] doubleValue]==0.5,@"partial last cell");
    NSMutableDictionary *bad=[p mutableCopy]; bad[@"sleep"]=bad[@"wake"]; check(!ATPreferencesValid(bad),@"reject identical boundaries");
    bad[@"wake"]=@"invalid"; check(!ATPreferencesValid(bad),@"reject invalid stored types");
}
static void restAndHourTests(void) {
    NSDictionary *p=ATDefaultPreferences();
    check([day(@"08:00",p).hourLabel isEqual:@"15.0H"],@"decimal hours at wake");
    check([day(@"18:30",p).hourLabel isEqual:@"4.5H"],@"decimal hour status format");
    check([day(@"22:54",p).hourLabel isEqual:@"0.1H"],@"one tenth hour boundary");
    check([day(@"22:55",p).hourLabel isEqual:@"<0.1H"],@"positive final minutes do not round to zero hours");
    check([day(@"23:00",p).hourLabel isEqual:@"休息"],@"rest is not available waking time");
    ATDay *bed=day(@"23:00",p);
    check(bed.restDuration==32400 && bed.restRemaining==32400 && bed.restFraction==1,@"rest resets at bedtime for nine hours");
    ATDay *early=day(@"00:00",p);
    check(early.restRemaining==28800 && fabs(early.restFraction-8.0/9)<1e-9,@"rest carries across midnight");
    check(day(@"03:30",p).restFraction==0.5,@"rest midpoint has half remaining");
    ATDay *last=[ATDay at:date(@"2026-10-25T07:59:59+08:00") preferences:p calendar:calendar(@"Asia/Shanghai")];
    check(last.restRemaining==1 && fabs(last.restFraction-1.0/32400)<1e-9,@"last rest second remains positive");
    check(day(@"08:00",p).restRemaining==0 && day(@"08:00",p).restFraction==0,@"wake ends rest and starts active progress");
    NSMutableDictionary *night=[p mutableCopy]; night[@"wake"]=@600; night[@"sleep"]=@120;
    ATDay *n=day(@"03:00",night);
    check(n.restDuration==28800 && n.restRemaining==25200 && n.restFraction==0.875,@"overnight waking schedule has a daytime rest window");
    ATDay *spring=[ATDay at:date(@"2026-03-08T03:30:00-04:00") preferences:p calendar:calendar(@"America/New_York")];
    check(spring.restDuration==28800 && spring.restRemaining==16200,@"spring rest uses real elapsed seconds");
    ATDay *fall=[ATDay at:date(@"2026-11-01T03:30:00-05:00") preferences:p calendar:calendar(@"America/New_York")];
    check(fall.restDuration==36000 && fall.restRemaining==16200,@"fall rest uses real elapsed seconds");
    check([day(@"18:30",p).statusHourLabel isEqual:@"4.5H"] && [day(@"18:30",p).statusPercentageLabel isEqual:@"30%"],@"waking status stays positive");
    check([bed.statusHourLabel isEqual:@"-9.0H"] && [bed.statusPercentageLabel isEqual:@"-100%"],@"rest starts with negative remaining values");
    check([day(@"03:30",p).statusHourLabel isEqual:@"-4.5H"] && [day(@"03:30",p).statusPercentageLabel isEqual:@"-50%"],@"rest midpoint has negative half remainder");
    check([last.statusHourLabel isEqual:@">-0.1H"] && [last.statusPercentageLabel isEqual:@">-1%"],@"tiny negative remainder uses truthful bounds instead of negative zero");
    check([day(@"08:00",p).statusHourLabel isEqual:@"15.0H"] && [day(@"08:00",p).statusPercentageLabel isEqual:@"100%"],@"wake resets signed status to positive values");
    check([n.statusHourLabel isEqual:@"-7.0H"] && [n.statusPercentageLabel isEqual:@"-87%"],@"negative status follows custom overnight rest");
}
static void milestoneTests(void) {
    NSDictionary *p=ATDefaultPreferences(); ATMilestones *m=[[ATMilestones alloc] initWithSaved:nil];
    check(!evaluate(m,@"19:59",p,YES),@"first sample only establishes baseline");
    check([evaluate(m,@"20:00",p,YES) isEqual:@"threeHours"],@"3-hour threshold");
    check(!evaluate(m,@"20:01",p,YES),@"no duplicate threshold");
    check([evaluate(m,@"22:00",p,YES) isEqual:@"oneHour"],@"1-hour threshold");
    check([evaluate(m,@"22:30",p,YES) isEqual:@"preparation"],@"preparation threshold");
    check(!evaluate(m,@"23:00",p,YES),@"no reminder during rest");
    m=[[ATMilestones alloc] initWithSaved:nil]; check(!evaluate(m,@"22:15",p,YES),@"late startup no old thresholds");
    m=[[ATMilestones alloc] initWithSaved:m.saved]; check(!evaluate(m,@"22:16",p,YES),@"restart no replay");
    check([evaluate(m,@"22:30",p,YES) isEqual:@"preparation"],@"new threshold after restart");
    m=[[ATMilestones alloc] initWithSaved:nil]; evaluate(m,@"19:59",p,YES);
    check(!evaluate(m,@"22:10",p,NO),@"away consumes missed milestones silently");
    check(!evaluate(m,@"22:11",p,YES),@"return no backlog");
    check([evaluate(m,@"22:30",p,YES) isEqual:@"preparation"],@"future reminder retained");
    m=[[ATMilestones alloc] initWithSaved:nil]; evaluate(m,@"19:00",p,YES);
    check([evaluate(m,@"22:31",p,YES) isEqual:@"preparation"],@"large clock jump gives one relevant reminder");
    evaluate(m,@"19:00",p,YES); check(!evaluate(m,@"22:31",p,YES),@"backward clock no duplicate");
    NSMutableDictionary *tie=[p mutableCopy]; tie[@"preparation"]=@60;
    m=[[ATMilestones alloc] initWithSaved:nil]; evaluate(m,@"21:59",tie,YES);
    check([evaluate(m,@"22:00",tie,YES) isEqual:@"preparation"],@"overlapping thresholds collapse");
    NSMutableDictionary *off=[p mutableCopy]; off[@"threeHours"]=@NO;
    m=[[ATMilestones alloc] initWithSaved:nil]; evaluate(m,@"19:59",off,YES);
    check(!evaluate(m,@"20:00",off,YES),@"disabled milestone silent");
    check(!evaluate(m,@"20:01",p,YES),@"enabling milestone no stale alert");
}
static void presenceTests(void) {
    NSDictionary *p=ATDefaultPreferences(); ATPresence *r=[ATPresence new];
    check(![r update:at(@"17:00") idle:700 suspended:NO preferences:p],@"idle marks absence");
    check([r update:[at(@"17:00") dateByAddingTimeInterval:2] idle:0 suspended:NO preferences:p],@"return after long idle");
    check(![r update:[at(@"17:00") dateByAddingTimeInterval:4] idle:0 suspended:NO preferences:p],@"one return notification");
    [r suspend:at(@"17:01")]; check(![r update:at(@"17:20") idle:0 suspended:NO preferences:p],@"cooldown suppresses repeat");
    [r suspend:at(@"17:21")]; check([r update:at(@"17:35") idle:0 suspended:NO preferences:p],@"later return allowed");
    r=[ATPresence new]; [r suspend:at(@"17:00")]; check(![r update:at(@"17:05") idle:0 suspended:NO preferences:p],@"short lock no reminder");
    [r suspend:at(@"17:10")]; check(![r update:at(@"17:30") idle:0 suspended:YES preferences:p],@"locked never shows reminder");
    NSMutableDictionary *off=[p mutableCopy]; off[@"returnReminder"]=@NO;
    check(![r update:at(@"17:31") idle:0 suspended:NO preferences:off],@"disabled or rest return suppressed");
    check(![r update:at(@"17:32") idle:0 suspended:NO preferences:p],@"no delayed return after suppression");
    [r suspend:at(@"18:00")]; check(![r update:at(@"18:12") idle:4 suspended:NO preferences:p],@"wait until actual activity");
    check([r update:at(@"18:13") idle:1 suspended:NO preferences:p],@"resume activity then remind");
    ATPresence *restarted=[ATPresence new]; restarted.lastNotice=r.lastNotice; [restarted suspend:at(@"18:14")];
    check(![restarted update:at(@"18:26") idle:0 suspended:NO preferences:p],@"persisted cooldown after restart");
}
int main(void) { @autoreleasepool { resourceTests(); restAndHourTests(); milestoneTests(); presenceTests(); printf("PASS: %ld time-resource, milestone, and return-reminder checks\n",checks); } return 0; }
