#import "TimeCore.h"
#include <math.h>

NSUserDefaults *ATPreferencesStore(BOOL preview) {
    return preview ? [[NSUserDefaults alloc] initWithSuiteName:@"com.lishangrong.availabletime.preview"]
                   : NSUserDefaults.standardUserDefaults;
}

NSDictionary *ATDefaultPreferences(void) {
    return @{ @"wake": @480, @"sleep": @1380, @"preparation": @30,
              @"topLine": @YES, @"thickness": @2, @"returnReminder": @YES,
              @"away": @10, @"cooldown": @30, @"threeHours": @YES,
              @"oneHour": @YES, @"preparationReminder": @YES };
}
static BOOL ATNumberInRange(id value, double min, double max, BOOL whole) {
    if (![value isKindOfClass:NSNumber.class] ||
        CFGetTypeID((__bridge CFTypeRef)value)==CFBooleanGetTypeID()) return NO;
    double n=[value doubleValue];
    if (!isfinite(n) || n<min || n>max || (whole && trunc(n)!=n)) return NO;
    if (![value isKindOfClass:NSDecimalNumber.class]) return YES;
    NSDecimal exact=[value decimalValue], lower=@(min).decimalValue, upper=@(max).decimalValue;
    if (NSDecimalCompare(&exact,&lower)==NSOrderedAscending ||
        NSDecimalCompare(&exact,&upper)==NSOrderedDescending) return NO;
    if (!whole) return YES;
    NSDecimal integer=@((NSInteger)n).decimalValue;
    return NSDecimalCompare(&exact,&integer)==NSOrderedSame;
}

BOOL ATPreferencesValid(id value) {
    if (![value isKindOfClass:NSDictionary.class]) return NO;
    NSDictionary *p=value;
    for (NSString *key in @[@"topLine",@"returnReminder",@"threeHours",@"oneHour",@"preparationReminder"]) {
        NSNumber *flag=p[key];
        if (![flag isKindOfClass:NSNumber.class]) return NO;
        if (CFGetTypeID((__bridge CFTypeRef)flag)!=CFBooleanGetTypeID() && !ATNumberInRange(flag,0,1,YES)) return NO;
    }
    return ATNumberInRange(p[@"wake"],0,1439,YES)
        && ATNumberInRange(p[@"sleep"],0,1439,YES)
        && ![p[@"wake"] isEqualToNumber:p[@"sleep"]]
        && ATNumberInRange(p[@"preparation"],5,120,YES)
        && ATNumberInRange(p[@"away"],1,120,YES)
        && ATNumberInRange(p[@"cooldown"],10,120,YES)
        && ATNumberInRange(p[@"thickness"],0.5,6,NO);
}
NSString *ATClock(NSDate *date, NSCalendar *calendar) {
    NSDateFormatter *f=[NSDateFormatter new]; f.locale=[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"]; f.dateFormat=@"HH:mm"; f.timeZone=calendar.timeZone; return [f stringFromDate:date];
}
static NSDate *WallTime(NSInteger minutes, NSDate *day, NSCalendar *c) {
    return [c dateBySettingHour:minutes/60 minute:minutes%60 second:0 ofDate:day options:0] ?: day;
}
static NSString *ATDecimalHours(NSTimeInterval seconds) {
    NSInteger tenths=(NSInteger)round(seconds/360.0);
    return [NSString stringWithFormat:@"%ld.%ld",tenths/10,tenths%10];
}
static NSString *ATMinutesLabel(NSTimeInterval seconds) {
    // Keep a partial last minute visible without rounding a sub-hour interval up to 60.
    NSInteger minutes=MIN(59,(NSInteger)ceil(seconds/60.0));
    return [NSString stringWithFormat:@"%ld 分钟",minutes];
}
@implementation ATDay {
    NSCalendar *_calendar;
}
+ (instancetype)at:(NSDate *)now preferences:(NSDictionary *)p calendar:(NSCalendar *)c {
    NSInteger wake=[p[@"wake"] integerValue], sleep=[p[@"sleep"] integerValue];
    NSDate *today=[c startOfDayForDate:now];
    NSDate *todayWake=WallTime(wake,today,c);
    NSDate *day=[now compare:todayWake]==NSOrderedAscending ? [c dateByAddingUnit:NSCalendarUnitDay value:-1 toDate:today options:0] : today;
    NSDate *following=[c dateByAddingUnit:NSCalendarUnitDay value:1 toDate:day options:0];
    ATDay *d=[self new]; d->_calendar=c; d.now=now; d.start=WallTime(wake,day,c);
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
- (BOOL)persistentClock { return self.restRemaining>0 && [self.now timeIntervalSinceDate:self.end]>=3600; }
- (NSString *)clockLabel {
    NSDateComponents *time=[_calendar components:NSCalendarUnitHour|NSCalendarUnitMinute|NSCalendarUnitSecond fromDate:self.now];
    return [NSString stringWithFormat:@"%02ld:%02ld:%02ld",time.hour,time.minute,time.second];
}
- (NSString *)reminderTime {
    if (!self.active) return self.clockLabel;
    if (!self.preparing) return self.durationLabel;
    NSInteger seconds=(NSInteger)ceil(self.remaining);
    return [NSString stringWithFormat:@"%02ld:%02ld:%02ld",seconds/3600,seconds/60%60,seconds%60];
}
- (NSString *)hourLabel {
    if (!self.active) return @"休息";
    return self.remaining<3600 ? ATMinutesLabel(self.remaining) : [ATDecimalHours(self.remaining) stringByAppendingString:@"H"];
}
- (NSString *)percentageLabel {
    if (!self.active) return @"休息";
    return self.fraction<0.01 ? @"<1%" : [NSString stringWithFormat:@"%.0f%%",floor(self.fraction*100)];
}
- (NSString *)statusHourLabel {
    if (self.active) return self.hourLabel;
    return self.restRemaining<3600 ? ATMinutesLabel(self.restRemaining) : [NSString stringWithFormat:@"%.1fH",self.restRemaining/3600];
}
- (NSString *)statusPercentageLabel {
    if (self.active) return self.percentageLabel;
    return self.restFraction<0.01 ? @"<1%" : [NSString stringWithFormat:@"%.0f%%",floor(self.restFraction*100)];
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
    if (self.remaining<3600) return ATMinutesLabel(self.remaining);
    if (!self.preparing) return [ATDecimalHours(self.remaining) stringByAppendingString:@" 小时"];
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
- (NSString *)evaluate:(ATDay *)day preferences:(NSDictionary *)p canPresent:(BOOL)eligible
      lastReturnNotice:(NSDate *)notice {
    if (![self.windowID isEqual:day.windowID]) { self.windowID=day.windowID; [self.consumed removeAllObjects]; self.primed=NO; }
    NSArray *thresholds=@[@[@"threeHours",@180,p[@"threeHours"]],@[@"oneHour",@60,p[@"oneHour"]],@[@"preparation",p[@"preparation"],p[@"preparationReminder"]]];
    NSString *candidate=nil; NSInteger nearest=NSIntegerMax;
    for (NSArray *t in thresholds) {
        NSInteger minutes=[t[1] integerValue]; NSString *key=[NSString stringWithFormat:@"%@-%ld",t[0],minutes];
        if ([self.consumed containsObject:key] || day.remaining>minutes*60) continue;
        [self.consumed addObject:key];
        if ([t[2] boolValue] && minutes*60<day.duration && minutes<=nearest) { candidate=t[0]; nearest=minutes; }
    }
    BOOL canNotify=self.primed && eligible;
    self.primed=YES;
    _eyeBreakDue=NO;
    if (day.active) {
        // Anchor to wake, including schedules that cross midnight. Missed hours never queue.
        NSInteger minutes=(NSInteger)floor([day.now timeIntervalSinceDate:day.start]/60);
        if (minutes>=60 && minutes%60==0) {
            NSString *key=[NSString stringWithFormat:@"eyeBreak-%ld",minutes/60];
            if (![self.consumed containsObject:key]) {
                [self.consumed addObject:key];
                // Consume the hour even when a recent return replaces the eye break.
                NSTimeInterval age=notice ? [day.now timeIntervalSinceDate:notice] : INFINITY;
                _eyeBreakDue=canNotify && (age<0 || age>30*60);
                if (_eyeBreakDue && !candidate) candidate=@"eyeBreak";
            }
        }
    } else {
        // Only the first half hour is a one-shot reminder. The clock is driven by the current time.
        NSTimeInterval elapsed=[day.now timeIntervalSinceDate:day.end];
        if (elapsed<1800 || elapsed>=1860) return nil;
        NSString *key=@"afterBedtime-30";
        if ([self.consumed containsObject:key]) return nil;
        [self.consumed addObject:key];
        candidate=@"afterBedtime";
    }
    return canNotify ? candidate : nil;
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
    return YES;
}
@end
