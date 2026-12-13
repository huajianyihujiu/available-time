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
static NSString *evaluate(ATMilestones *m, NSString *clock, NSDictionary *p, BOOL present) { return [m evaluate:day(clock,p) preferences:p canPresent:present lastReturnNotice:nil]; }
static void preferenceTests(void) {
    check(ATPreferencesStore(NO)==NSUserDefaults.standardUserDefaults,@"production uses standard preferences");
    NSUserDefaults *preview=ATPreferencesStore(YES);
    check(preview && preview!=NSUserDefaults.standardUserDefaults,@"preview isolated from production store");
    NSDictionary *defaults=ATDefaultPreferences();
    for (id invalid in @[@{},NSNull.null,@"bad",@[],@42]) {
        check(!ATPreferencesValid(invalid),@"reject missing or malformed settings");
    }
    for (NSString *key in defaults) {
        NSMutableDictionary *bad=[defaults mutableCopy];
        [bad removeObjectForKey:key];
        check(!ATPreferencesValid(bad),key);
        for (id value in @[@"1",NSNull.null,@(NAN),@(INFINITY),@(-INFINITY)]) {
            bad[key]=value;
            check(!ATPreferencesValid(bad),key);
        }
    }
    for (NSString *key in @[@"wake",@"sleep",@"away",@"cooldown",@"preparation",@"thickness"]) {
        NSMutableDictionary *p=[defaults mutableCopy];
        for (NSNumber *v in @[@YES,@NO]) {
            p[key]=v;
            check(!ATPreferencesValid(p),@"Boolean is not a duration or thickness");
        }
        p[key]=@([defaults[key] doubleValue]+0.25);
        check(ATPreferencesValid(p)==[key isEqual:@"thickness"],@"only thickness accepts fractions");
    }
    for (NSString *key in @[@"topLine",@"returnReminder",@"threeHours",@"oneHour",@"preparationReminder"]) {
        NSMutableDictionary *p=[defaults mutableCopy];
        for (NSNumber *v in @[@YES,@NO,@0,@1,@1.0,@0.0,@2,@(-1),@0.5]) {
            p[key]=v;
            check(ATPreferencesValid(p)==(v.doubleValue==0 || v.doubleValue==1),key);
        }
    }
    for (NSString *key in @[@"wake",@"topLine",@"thickness"]) {
        NSMutableDictionary *p=[defaults mutableCopy];
        NSString *number=[key isEqual:@"thickness"] ? @"6.0000000000000000001" : @"1.0000000000000000001";
        p[key]=[NSDecimalNumber decimalNumberWithString:number];
        check(!ATPreferencesValid(p),@"no rounding through double at a decimal boundary");
        p[key]=[NSDecimalNumber decimalNumberWithString:@"1.000"];
        check(ATPreferencesValid(p),@"allow an exact decimal one");
    }
    for (NSInteger i=0;i<1440;i++) {
        NSMutableDictionary *p=[defaults mutableCopy];
        p[@"wake"]=@(i); p[@"sleep"]=@((i+155)%1440); p[@"future.key"]=@[@"x"];
        p[@"away"]=@(1.0+i%120); p[@"cooldown"]=@(10.0+i%111);
        p[@"preparation"]=@(5.0+i%116); p[@"thickness"]=@(0.5+(i%23)*0.25);
        NSDictionary *snapshot=[p copy];
        check(ATPreferencesValid(p) && [snapshot isEqual:p],@"valid old settings unchanged");
        p[@"wake"]=@(i+0.125);
        check(!ATPreferencesValid(p),@"fractional waking minute");
    }
}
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
    check([day(@"08:00",p).reminderTime isEqual:@"15.0 小时"],@"whole hours retain the zero");
    check([day(@"17:20",p).reminderTime isEqual:@"5.7 小时"],@"5 hours 40 minutes rounds to 5.7");
    ATDay *shortDay=day(@"22:15",p);
    check([shortDay.reminderTime isEqual:@"45 分钟"],
          [NSString stringWithFormat:@"expected 45 分钟, got %@",shortDay.reminderTime]);
    check([shortDay.durationLabel isEqual:@"45 分钟"] && [shortDay.statusHourLabel isEqual:@"45 分钟"],@"panel and battery use minutes");
    ATDay *hour=day(@"22:00",p);
    check([hour.reminderTime isEqual:@"1.0 小时"] && [hour.statusHourLabel isEqual:@"1.0H"],@"exactly an hour stays in hours");
    hour.now=[hour.now dateByAddingTimeInterval:0.1];
    check([hour.reminderTime isEqual:@"59 分钟"] && [hour.statusHourLabel isEqual:@"59 分钟"],@"below one hour changes units before rounding");
    ATDay *edge=day(@"18:57",p);
    check([edge.durationLabel isEqual:@"4.1 小时"],@"round exact 4.05 hours up");
    edge.now=[edge.now dateByAddingTimeInterval:1];
    check([edge.reminderTime isEqual:@"4.0 小时"] && [edge.hourLabel isEqual:@"4.0H"],@"round the actual seconds without rounding to minutes first");
    check([day(@"22:29",p).reminderTime isEqual:@"31 分钟"],@"minute display until preparation");
    check([day(@"22:30",p).reminderTime isEqual:@"00:30:00"],@"preparation retains a live countdown");
    check([day(@"23:30",p).reminderTime isEqual:@"23:30:00"],@"night reminders still show the clock");
    check([day(@"18:30",p).hourLabel isEqual:@"4.5H"],@"decimal hour status format");
    check([day(@"22:54",p).hourLabel isEqual:@"6 分钟"],@"six minutes remain");
    check([day(@"22:55",p).hourLabel isEqual:@"5 分钟"],@"battery still counts minutes during preparation");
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
    check([bed.statusHourLabel isEqual:@"9.0H"] && [bed.statusPercentageLabel isEqual:@"100%"],@"rest starts with positive remaining rest values");
    check([day(@"03:30",p).statusHourLabel isEqual:@"4.5H"] && [day(@"03:30",p).statusPercentageLabel isEqual:@"50%"],@"rest midpoint has positive half remainder");
    check([last.statusHourLabel isEqual:@"1 分钟"] && [last.statusPercentageLabel isEqual:@"<1%"],@"tiny rest remainder stays positive until waking");
    check([day(@"07:00",p).statusHourLabel isEqual:@"1.0H"] && [day(@"07:01",p).statusHourLabel isEqual:@"59 分钟"],@"rest battery switches at the same threshold");
    check([day(@"08:00",p).statusHourLabel isEqual:@"15.0H"] && [day(@"08:00",p).statusPercentageLabel isEqual:@"100%"],@"wake resets status to the waking resource");
    check([n.statusHourLabel isEqual:@"7.0H"] && [n.statusPercentageLabel isEqual:@"87%"],@"positive rest status follows custom overnight rest");
}
static void eyeBreakTests(void) {
    NSDictionary *p=ATDefaultPreferences();
    ATMilestones *m=[[ATMilestones alloc] initWithSaved:nil];
    evaluate(m,@"08:59",p,YES);
    NSString *reason=evaluate(m,@"09:00",p,YES);
    check([reason isEqual:@"eyeBreak"],[NSString stringWithFormat:@"09:00 expected eyeBreak, got %@",reason]);
    check(m.eyeBreakDue,@"first completed hour");
    check(!evaluate(m,@"09:00",p,YES) && !m.eyeBreakDue,@"no duplicate within the same hour");
    for (NSInteger h=10;h<=22;h++) {
        NSString *hour=[NSString stringWithFormat:@"%02ld:00",h];
        NSString *primary=h==20 ? @"threeHours" : h==22 ? @"oneHour" : @"eyeBreak";
        check([evaluate(m,hour,p,YES) isEqual:primary] && m.eyeBreakDue,@"hourly reminder merges with other milestones");
        check(!evaluate(m,hour,p,YES) && !m.eyeBreakDue,@"one reminder per hour");
    }
    check(!evaluate(m,@"23:00",p,YES) && !m.eyeBreakDue,@"no eye break at bedtime");
    check(!evaluate(m,@"02:00",p,YES) && !m.eyeBreakDue,@"no eye break during rest");
    m=[[ATMilestones alloc] initWithSaved:nil];
    check(!evaluate(m,@"08:00",p,YES) && !evaluate(m,@"08:00",p,YES),@"no immediate wake reminder");
    check(!evaluate(m,@"09:00",p,NO) && !evaluate(m,@"09:00",p,YES),@"away consumes scheduled break");
    check(!evaluate(m,@"11:21",p,YES),@"no backlog between hours");
    check([evaluate(m,@"12:00",p,YES) isEqual:@"eyeBreak"],@"next full hour still fires");
    m=[[ATMilestones alloc] initWithSaved:m.saved];
    evaluate(m,@"11:59",p,YES);
    check(!evaluate(m,@"12:00",p,YES),@"break deduplication survives restart and rollback");
    m=[[ATMilestones alloc] initWithSaved:nil];
    check(!evaluate(m,@"10:00",p,YES) && !evaluate(m,@"10:00",p,YES),@"no replay on late start");
    NSMutableDictionary *shift=[p mutableCopy]; shift[@"wake"]=@1397; shift[@"sleep"]=@497;
    m=[[ATMilestones alloc] initWithSaved:nil]; evaluate(m,@"00:01",shift,YES);
    check(!evaluate(m,@"00:16",shift,YES) && [evaluate(m,@"00:17",shift,YES) isEqual:@"eyeBreak"],@"23:17 wake schedules first break at 00:17");
    check([day(@"22:30",p).reminderTime isEqual:@"00:30:00"],@"countdown starts at preparation");
    ATDay *last=[ATDay at:date(@"2026-10-25T22:59:59+08:00") preferences:p calendar:calendar(@"Asia/Shanghai")];
    last.now=[last.now dateByAddingTimeInterval:0.85];
    check([last.reminderTime isEqual:@"00:00:01"],@"positive final fraction rounds to one second");
    shift[@"preparation"]=@120;
    check([day(@"06:17",shift).reminderTime isEqual:@"02:00:00"],@"long preparation keeps the hours");
}
static void eyeBreakAfterReturnTests(void) {
    NSMutableDictionary *p=[ATDefaultPreferences() mutableCopy];
    p[@"cooldown"]=@10;
    ATMilestones *m=[[ATMilestones alloc] initWithSaved:nil];
    evaluate(m,@"08:59",p,YES);
    NSDate *notice=at(@"08:35");
    NSString *reason=[m evaluate:day(@"09:00",p) preferences:p canPresent:YES lastReturnNotice:notice];
    check(!reason && !m.eyeBreakDue,[NSString stringWithFormat:@"09:00 expected no reminder after 08:35 return, got %@",reason]);
    check(!evaluate(m,@"09:00",p,YES),@"skipped hour stays consumed even if the return record changes");
    m=[[ATMilestones alloc] initWithSaved:m.saved];
    evaluate(m,@"08:59",p,YES);
    check(!evaluate(m,@"09:00",p,YES),@"skipped hour stays consumed after restart");
    check([[m evaluate:day(@"10:00",p) preferences:p canPresent:YES lastReturnNotice:notice] isEqual:@"eyeBreak"],@"next hour still fires");
    p[@"cooldown"]=@120;
    for (NSNumber *age in @[@0,@1799,@1800,@1801,@(-1)]) {
        m=[[ATMilestones alloc] initWithSaved:nil];
        evaluate(m,@"08:59",p,YES);
        notice=[at(@"09:00") dateByAddingTimeInterval:-age.doubleValue];
        reason=[m evaluate:day(@"09:00",p) preferences:p canPresent:YES lastReturnNotice:notice];
        BOOL expected=age.integerValue==1801 || age.integerValue<0;
        check(m.eyeBreakDue==expected && (expected ? [reason isEqual:@"eyeBreak"] : !reason),
              [NSString stringWithFormat:@"eye break at return age %@ seconds, got %@",age,reason]);
    }
    p[@"preparation"]=@60;
    m=[[ATMilestones alloc] initWithSaved:nil];
    evaluate(m,@"19:59",p,YES);
    check([[m evaluate:day(@"20:00",p) preferences:p canPresent:YES lastReturnNotice:at(@"19:40")] isEqual:@"threeHours"] && !m.eyeBreakDue,
          @"a recent return removes only the eye break from a time reminder");
    check([[m evaluate:day(@"22:00",p) preferences:p canPresent:YES lastReturnNotice:at(@"21:59")] isEqual:@"preparation"] && !m.eyeBreakDue,
          @"a recent return preserves preparation without the eye break");
}
static void milestoneTests(void) {
    NSDictionary *p=ATDefaultPreferences(); ATMilestones *m=[[ATMilestones alloc] initWithSaved:nil];
    check(!evaluate(m,@"19:59",p,YES),@"first sample only establishes baseline");
    check([evaluate(m,@"20:00",p,YES) isEqual:@"threeHours"],@"3-hour threshold");
    check(!evaluate(m,@"20:01",p,YES),@"no duplicate threshold");
    check([evaluate(m,@"22:00",p,YES) isEqual:@"oneHour"],@"1-hour threshold");
    check([evaluate(m,@"22:30",p,YES) isEqual:@"preparation"],@"preparation threshold");
    check(!evaluate(m,@"23:00",p,YES),@"bedtime itself is not the first half-hour");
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
    check([evaluate(m,@"22:00",tie,YES) isEqual:@"preparation"] && m.eyeBreakDue,@"preparation, one hour and eye break share one reminder");
    NSMutableDictionary *off=[p mutableCopy]; off[@"threeHours"]=@NO;
    m=[[ATMilestones alloc] initWithSaved:nil]; evaluate(m,@"19:59",off,YES);
    check([evaluate(m,@"20:00",off,YES) isEqual:@"eyeBreak"],@"disabled three-hour milestone leaves only the hourly eye break");
    check(!evaluate(m,@"20:01",p,YES),@"enabling milestone no stale alert");
}
static void bedtimeTests(void) {
    NSDictionary *p=ATDefaultPreferences();
    ATMilestones *m=[[ATMilestones alloc] initWithSaved:nil];
    evaluate(m,@"22:59",p,YES);
    NSDate *bed=at(@"23:00");
    NSCalendar *local=calendar(@"Asia/Shanghai");
    for (NSInteger i=0;i<=18;i++) {
        NSDate *boundary=[bed dateByAddingTimeInterval:i*1800];
        ATDay *before=[ATDay at:[boundary dateByAddingTimeInterval:-1] preferences:p calendar:local];
        check(![m evaluate:before preferences:p canPresent:YES lastReturnNotice:nil],@"never fire before a half-hour boundary");
        check(before.persistentClock==(i>2),@"clock remains from one hour after bedtime right up to wake");
        ATDay *tick=[ATDay at:[boundary dateByAddingTimeInterval:1.8] preferences:p calendar:local];
        NSString *reason=[m evaluate:tick preferences:p canPresent:YES lastReturnNotice:nil];
        check(i==1 ? [reason isEqual:@"afterBedtime"] : !reason,@"only the first half hour emits a transient prompt");
        check(tick.persistentClock==(i>=2 && i<18),@"clock follows the entire interval across midnight");
        check(![m evaluate:tick preferences:p canPresent:YES lastReturnNotice:nil],@"no duplicate transient prompts");
    }
    m=[[ATMilestones alloc] initWithSaved:nil];
    check(!evaluate(m,@"23:30",p,YES) && !evaluate(m,@"23:30",p,YES),@"no replay on late start");
    m=[[ATMilestones alloc] initWithSaved:nil];
    evaluate(m,@"23:26",p,YES);
    check(!evaluate(m,@"23:30",p,NO) && !evaluate(m,@"23:30",p,YES),@"skipped slot stays silent after unlocking");
    m=[[ATMilestones alloc] initWithSaved:m.saved];
    evaluate(m,@"23:29",p,YES);
    check(!evaluate(m,@"23:30",p,YES),@"restart and clock rollback respect the saved half-hour ledger");
    check(!evaluate(m,@"00:00",p,NO) && day(@"00:00",p).persistentClock,@"one hour starts a clock independent of prompt eligibility");
    check(!evaluate(m,@"02:11",p,YES) && day(@"02:11",p).persistentClock,@"return between slots shows a live clock without backlog");
    m=[[ATMilestones alloc] initWithSaved:m.saved];
    check(!evaluate(m,@"02:30",p,YES) && day(@"02:30",p).persistentClock,@"restart during the night requires no new milestone");
    check(![m.consumed containsObject:@"afterBedtime-60"],@"continuous display does not write repeated slots");
    NSMutableDictionary *custom=[p mutableCopy];
    custom[@"sleep"]=@77;
    m=[[ATMilestones alloc] initWithSaved:nil];
    evaluate(m,@"01:16",custom,YES);
    check(!evaluate(m,@"01:30",custom,YES),@"schedule is not tied to wall-clock half hours");
    check([evaluate(m,@"01:47",custom,YES) isEqual:@"afterBedtime"],@"first prompt is relative to custom bedtime");
    check(!day(@"02:16",custom).persistentClock && day(@"02:17",custom).persistentClock,@"one hour is anchored to custom bedtime");
    check(!evaluate(m,@"02:17",custom,YES),@"no transient prompt on entering persistent mode");
    custom[@"wake"]=@137;
    check(!day(@"02:17",custom).persistentClock,@"wake wins at exactly one hour of rest");
    custom[@"wake"]=@107;
    m=[[ATMilestones alloc] initWithSaved:nil];
    evaluate(m,@"01:46",custom,YES);
    check(!evaluate(m,@"01:47",custom,YES),@"wake wins when rest lasts exactly thirty minutes");
    NSCalendar *ny=calendar(@"America/New_York");
    m=[[ATMilestones alloc] initWithSaved:nil];
    [m evaluate:[ATDay at:date(@"2026-11-01T01:29:59-04:00") preferences:p calendar:ny] preferences:p canPresent:YES lastReturnNotice:nil];
    for (NSString *stamp in @[@"2026-11-01T01:30:01-04:00",@"2026-11-01T01:00:01-05:00",@"2026-11-01T01:30:01-05:00"]) {
        ATDay *tick=[ATDay at:date(stamp) preferences:p calendar:ny];
        check([tick.clockLabel isEqual:[stamp substringWithRange:NSMakeRange(11,8)]],@"clock uses the schedule time zone");
        check(tick.persistentClock && ![m evaluate:tick preferences:p canPresent:YES lastReturnNotice:nil],@"fall-back keeps the clock visible with no extra prompts");
    }
}
static void presenceTests(void) {
    NSDictionary *p=ATDefaultPreferences(); ATPresence *r=[ATPresence new];
    check(![r update:at(@"17:00") idle:700 suspended:NO preferences:p],@"idle marks absence");
    check([r update:[at(@"17:00") dateByAddingTimeInterval:2] idle:0 suspended:NO preferences:p],@"return after long idle");
    check(!r.lastNotice,@"detecting a return alone does not record a visible reminder");
    r.lastNotice=[at(@"17:00") dateByAddingTimeInterval:2];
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
    r.lastNotice=at(@"18:13");
    ATPresence *restarted=[ATPresence new]; restarted.lastNotice=r.lastNotice; [restarted suspend:at(@"18:14")];
    check(![restarted update:at(@"18:26") idle:0 suspended:NO preferences:p],@"persisted cooldown after restart");
}
int main(void) { @autoreleasepool { preferenceTests(); resourceTests(); restAndHourTests(); eyeBreakTests(); eyeBreakAfterReturnTests(); milestoneTests(); bedtimeTests(); presenceTests(); printf("PASS: %ld time-resource, milestone, and return-reminder checks\n",checks); } return 0; }
