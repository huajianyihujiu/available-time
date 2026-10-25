#import "TimeCore.h"
#include <math.h>

NSDictionary *ATDefaultPreferences(void) {
    return @{ @"wake": @480, @"sleep": @1380, @"preparation": @30,
              @"topLine": @YES, @"thickness": @2, @"returnReminder": @YES,
              @"away": @10, @"cooldown": @30, @"threeHours": @YES,
              @"oneHour": @YES, @"preparationReminder": @YES };
}
BOOL ATPreferencesValid(NSDictionary *p) {
    for (NSString *key in ATDefaultPreferences()) if (![p[key] isKindOfClass:NSNumber.class]) return NO;
    NSInteger wake=[p[@"wake"] integerValue], sleep=[p[@"sleep"] integerValue];
    return wake>=0 && wake<1440 && sleep>=0 && sleep<1440 && wake!=sleep
        && [p[@"preparation"] integerValue]>=5 && [p[@"preparation"] integerValue]<=120
        && [p[@"away"] integerValue]>=1 && [p[@"away"] integerValue]<=120
        && [p[@"cooldown"] integerValue]>=10 && [p[@"cooldown"] integerValue]<=120
        && isfinite([p[@"thickness"] doubleValue]) && [p[@"thickness"] doubleValue]>=0.5 && [p[@"thickness"] doubleValue]<=6;
}
NSString *ATClock(NSDate *date, NSCalendar *calendar) {
    NSDateFormatter *f=[NSDateFormatter new]; f.dateFormat=@"HH:mm"; f.timeZone=calendar.timeZone; return [f stringFromDate:date];
}
static NSDate *WallTime(NSInteger minutes, NSDate *day, NSCalendar *c) {
    return [c dateBySettingHour:minutes/60 minute:minutes%60 second:0 ofDate:day options:0] ?: day;
}
@implementation ATDay
+ (instancetype)at:(NSDate *)now preferences:(NSDictionary *)p calendar:(NSCalendar *)c {
    NSInteger wake=[p[@"wake"] integerValue], sleep=[p[@"sleep"] integerValue];
    NSDate *today=[c startOfDayForDate:now];
    NSDate *todayWake=WallTime(wake,today,c);
    NSDate *day=[now compare:todayWake]==NSOrderedAscending ? [c dateByAddingUnit:NSCalendarUnitDay value:-1 toDate:today options:0] : today;
    NSDate *following=[c dateByAddingUnit:NSCalendarUnitDay value:1 toDate:day options:0];
    ATDay *d=[self new]; d.now=now; d.start=WallTime(wake,day,c);
    d.end=WallTime(sleep,sleep<=wake ? following : day,c);
    d.nextStart=WallTime(wake,following,c); d.preparationMinutes=[p[@"preparation"] integerValue];
    return d;
}
- (NSTimeInterval)duration { return [self.end timeIntervalSinceDate:self.start]; }
- (BOOL)active { return [self.now compare:self.start]!=NSOrderedAscending && [self.now compare:self.end]==NSOrderedAscending; }
- (NSTimeInterval)remaining { return self.active ? [self.end timeIntervalSinceDate:self.now] : 0; }
- (double)fraction { return fmin(1,fmax(0,self.remaining/fmax(1,self.duration))); }
- (NSTimeInterval)restDuration { return fmax(0,[self.nextStart timeIntervalSinceDate:self.end]); }
- (NSTimeInterval)restRemaining { return self.active ? 0 : fmax(0,[self.nextStart timeIntervalSinceDate:self.now]); }
- (double)restFraction { return fmin(1,fmax(0,self.restRemaining/fmax(1,self.restDuration))); }
- (NSString *)hourLabel {
    if (!self.active) return @"休息";
    return self.remaining<360 ? @"<0.1H" : [NSString stringWithFormat:@"%.1fH",self.remaining/3600];
}
- (NSString *)percentageLabel {
    if (!self.active) return @"休息";
    return self.fraction<0.01 ? @"<1%" : [NSString stringWithFormat:@"%.0f%%",floor(self.fraction*100)];
}
- (NSString *)statusHourLabel {
    if (self.active) return self.hourLabel;
    return self.restRemaining<360 ? @">-0.1H" : [NSString stringWithFormat:@"-%.1fH",self.restRemaining/3600];
}
- (NSString *)statusPercentageLabel {
    if (self.active) return self.percentageLabel;
    return self.restFraction<0.01 ? @">-1%" : [NSString stringWithFormat:@"-%.0f%%",floor(self.restFraction*100)];
}
- (BOOL)lowResource { return self.active && self.remaining<=self.duration*0.1; }
- (BOOL)preparing { return self.active && self.remaining<=self.preparationMinutes*60; }
- (NSInteger)minutes { return (NSInteger)ceil(self.remaining/60); }
- (NSString *)windowID { return [NSString stringWithFormat:@"%.0f-%.0f",self.start.timeIntervalSince1970,self.end.timeIntervalSince1970]; }
- (NSString *)compactLabel {
    if (!self.active) return @"休息";
    return self.minutes>=60 ? [NSString stringWithFormat:@"%ldh%02ldm",self.minutes/60,self.minutes%60] : [NSString stringWithFormat:@"%ldm",self.minutes];
}
- (NSString *)durationLabel {
    if (!self.active) return @"休息时段";
    if (self.minutes<60) return [NSString stringWithFormat:@"%ld 分钟",self.minutes];
    return [NSString stringWithFormat:@"%ld 小时 %ld 分钟",self.minutes/60,self.minutes%60];
}
- (NSArray<NSDictionary *> *)blocks {
    NSMutableArray *blocks=[NSMutableArray new]; NSDate *cursor=self.start;
    while ([cursor compare:self.end]==NSOrderedAscending) {
        NSDate *end=[[cursor dateByAddingTimeInterval:1800] earlierDate:self.end];
        double left=self.active ? fmax(0,[end timeIntervalSinceDate:[cursor laterDate:self.now]]) : 0;
        [blocks addObject:@{@"start":cursor,@"end":end,@"fraction":@(fmin(1,left/[end timeIntervalSinceDate:cursor]))}];
        cursor=end;
    }
    return blocks;
}
@end

@implementation ATMilestones
- (instancetype)initWithSaved:(NSDictionary *)saved {
    if ((self=[super init])) {
        _windowID=[saved[@"windowID"] isKindOfClass:NSString.class] ? saved[@"windowID"] : @"";
        _consumed=[NSMutableSet setWithArray:[saved[@"consumed"] isKindOfClass:NSArray.class] ? saved[@"consumed"] : @[]];
    } return self;
}
- (NSDictionary *)saved { return @{@"windowID":self.windowID,@"consumed":self.consumed.allObjects}; }
- (NSString *)evaluate:(ATDay *)day preferences:(NSDictionary *)p canPresent:(BOOL)eligible {
    if (![self.windowID isEqual:day.windowID]) { self.windowID=day.windowID; [self.consumed removeAllObjects]; self.primed=NO; }
    NSArray *thresholds=@[@[@"threeHours",@180,p[@"threeHours"]],@[@"oneHour",@60,p[@"oneHour"]],@[@"preparation",p[@"preparation"],p[@"preparationReminder"]]];
    NSString *candidate=nil; NSInteger nearest=NSIntegerMax;
    for (NSArray *t in thresholds) {
        NSInteger minutes=[t[1] integerValue]; NSString *key=[NSString stringWithFormat:@"%@-%ld",t[0],minutes];
        if ([self.consumed containsObject:key] || day.remaining>minutes*60) continue;
        [self.consumed addObject:key];
        if ([t[2] boolValue] && minutes*60<day.duration && minutes<=nearest) { candidate=t[0]; nearest=minutes; }
    }
    BOOL wasPrimed=self.primed; self.primed=YES;
    return wasPrimed && eligible && day.active ? candidate : nil;
}
@end

@implementation ATPresence
- (void)suspend:(NSDate *)now { self.awaySince=self.awaySince ? [self.awaySince earlierDate:now] : now; }
- (BOOL)update:(NSDate *)now idle:(double)idle suspended:(BOOL)suspended preferences:(NSDictionary *)p {
    idle=isfinite(idle) ? fmax(0,idle) : 0;
    if (suspended) { [self suspend:now]; return NO; }
    if (idle>=[p[@"away"] integerValue]*60) { [self suspend:[now dateByAddingTimeInterval:-idle]]; return NO; }
    if (idle>=3 || !self.awaySince) return NO;
    double elapsed=[now timeIntervalSinceDate:self.awaySince]; self.awaySince=nil;
    if (![p[@"returnReminder"] boolValue] || elapsed<[p[@"away"] integerValue]*60 || (self.lastNotice && [now timeIntervalSinceDate:self.lastNotice]<[p[@"cooldown"] integerValue]*60)) return NO;
    self.lastNotice=now; return YES;
}
@end
