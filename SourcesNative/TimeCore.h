#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
NSUserDefaults *ATPreferencesStore(BOOL preview);
NSDictionary *ATDefaultPreferences(void);
BOOL ATPreferencesValid(id _Nullable value);
NSString *ATClock(NSDate *date, NSCalendar *calendar);

@interface ATDay : NSObject
@property NSDate *start;
@property NSDate *end;
@property NSDate *nextStart;
@property NSDate *now;
@property NSInteger preparationMinutes;
@property(readonly) NSTimeInterval duration;
@property(readonly) NSTimeInterval remaining;
@property(readonly) double fraction;
@property(readonly) NSTimeInterval restDuration;
@property(readonly) NSTimeInterval restRemaining;
@property(readonly) double restFraction;
@property(readonly) BOOL persistentClock;
@property(readonly) NSString *clockLabel;
@property(readonly) NSString *reminderTime;
@property(readonly) NSString *hourLabel;
@property(readonly) NSString *statusHourLabel;
@property(readonly) NSString *statusPercentageLabel;
@property(readonly) NSString *percentageLabel;
@property(readonly) BOOL lowResource;
@property(readonly) BOOL active;
@property(readonly) BOOL preparing;
@property(readonly) NSInteger minutes;
@property(readonly) NSString *windowID;
@property(readonly) NSString *compactLabel;
@property(readonly) NSString *durationLabel;
@property(readonly) NSArray<NSDictionary *> *blocks;
+ (instancetype)at:(NSDate *)now preferences:(NSDictionary *)p calendar:(NSCalendar *)calendar;
@end

@interface ATMilestones : NSObject
@property NSString *windowID;
@property NSMutableSet<NSString *> *consumed;
@property BOOL primed;
@property(readonly) BOOL eyeBreakDue;
- (instancetype)initWithSaved:(nullable NSDictionary *)saved;
- (NSDictionary *)saved;
- (nullable NSString *)evaluate:(ATDay *)day preferences:(NSDictionary *)p canPresent:(BOOL)eligible
              lastReturnNotice:(nullable NSDate *)notice;
@end

@interface ATPresence : NSObject
@property(nullable) NSDate *awaySince;
// Set by the presenter only after the return reminder becomes visible.
@property(nullable) NSDate *lastNotice;
- (void)suspend:(NSDate *)now;
- (BOOL)update:(NSDate *)now idle:(double)idle suspended:(BOOL)suspended preferences:(NSDictionary *)p;
@end
NS_ASSUME_NONNULL_END
