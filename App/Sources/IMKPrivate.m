#import "IMKPrivate.h"
#import <os/log.h>
#import <objc/runtime.h>

@protocol YPCandidateFactory <NSObject>
+ (id)candidateWithText:(NSString *)text;
@end

@protocol YPCandidateListFactory <NSObject>
+ (id)candidateListWithCandidates:(NSArray *)candidates;
@end

@protocol YPCandidateListDictionaryFactory <NSObject>
+ (id)listDictionaryWithList:(id)list;
+ (id)listDictionaryWithKeys:(NSArray *)keys array:(NSArray *)lists;
@end

BOOL YPCandidateWindowSupported(void) {
    Class candidate = NSClassFromString(@"IMKCandidate");
    Class list = NSClassFromString(@"IMKCandidateList");
    Class dictionary = NSClassFromString(@"IMKCandidateListDictionary");
    if (![candidate respondsToSelector:@selector(candidateWithText:)] ||
        ![list respondsToSelector:@selector(candidateListWithCandidates:)] ||
        ![dictionary respondsToSelector:@selector(listDictionaryWithList:)] ||
        ![dictionary respondsToSelector:@selector(listDictionaryWithKeys:array:)]) {
        return NO;
    }
    SEL required[] = {
        @selector(setDelegate:), @selector(setCandidateListDictionary:), @selector(setSortingModes:),
        @selector(setSelectedSortingMode:userInitiated:), @selector(setInlineText:), @selector(setWindowLevel:),
        @selector(setFontSize:), @selector(setTitleAttributes:),
        @selector(numberKeyPressed:), @selector(isExpanded), @selector(moveUp:), @selector(moveDown:),
        @selector(moveLeft:), @selector(moveRight:), @selector(pageUp:), @selector(pageDown:),
        @selector(selectNextSortingMethod), @selector(selectPreviousSortingMethod),
    };
    for (size_t i = 0; i < sizeof(required) / sizeof(required[0]); i++) {
        if (![IMKCandidates instancesRespondToSelector:required[i]]) return NO;
    }
    return YES;
}

NSArray *YPMakeCandidates(NSArray<NSString *> *words) {
    Class<YPCandidateFactory> factory = (Class<YPCandidateFactory>)NSClassFromString(@"IMKCandidate");
    NSMutableArray *candidates = [NSMutableArray arrayWithCapacity:words.count];
    for (NSString *word in words) [candidates addObject:[factory candidateWithText:word]];
    return candidates;
}

id YPMakeCandidateListDictionary(NSArray *candidates) {
    Class<YPCandidateListFactory> listClass = (Class<YPCandidateListFactory>)NSClassFromString(@"IMKCandidateList");
    Class<YPCandidateListDictionaryFactory> dictionaryClass =
        (Class<YPCandidateListDictionaryFactory>)NSClassFromString(@"IMKCandidateListDictionary");
    return [dictionaryClass listDictionaryWithList:[listClass candidateListWithCandidates:candidates]];
}

id YPMakeGroupedCandidateListDictionary(NSArray<NSString *> *titles, NSArray<NSArray *> *groups) {
    Class<YPCandidateListFactory> listClass = (Class<YPCandidateListFactory>)NSClassFromString(@"IMKCandidateList");
    Class<YPCandidateListDictionaryFactory> dictionaryClass =
        (Class<YPCandidateListDictionaryFactory>)NSClassFromString(@"IMKCandidateListDictionary");
    NSMutableArray *lists = [NSMutableArray arrayWithCapacity:groups.count];
    for (NSArray *group in groups) [lists addObject:[listClass candidateListWithCandidates:group]];
    return [dictionaryClass listDictionaryWithKeys:titles array:lists];
}

static os_log_t YPLog(void) {
    static os_log_t logger;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        const char *subsystem = NSBundle.mainBundle.bundleIdentifier.UTF8String ?: "app.cedar.inputmethod.Cedar";
        logger = os_log_create(subsystem, "ime");
    });
    return logger;
}

void YPInstallTopAnchoredPanelResize(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Class panel = NSClassFromString(@"IMKUIPanel");
        SEL selector = NSSelectorFromString(@"setWindowFrame:animation:completionHandler:");
        Method method = panel ? class_getInstanceMethod(panel, selector) : NULL;
        if (!method || strcmp(method_getTypeEncoding(method), "v60@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16B48@?52") != 0) {
            os_log_fault(YPLog(), "IMKUIPanel resize hook unavailable");
            return;
        }
        typedef void (*Original)(NSWindow *, SEL, NSRect, BOOL, void (^)(void));
        Original original = (Original)method_getImplementation(method);
        method_setImplementation(method, imp_implementationWithBlock(^(NSWindow *window, NSRect frame, BOOL animate, void (^done)(void)) {
            NSRect old = window.frame;
            NSView *clip = [window respondsToSelector:NSSelectorFromString(@"clipView")] ? [window valueForKey:@"clipView"] : nil;
            BOOL topFixed = fabs(NSMaxY(frame) - NSMaxY(old)) < 0.5 && fabs(NSHeight(frame) - NSHeight(old)) > 0.5;
            if (!animate || !topFixed || ![clip isKindOfClass:NSView.class] || clip.superview.isFlipped) {
                original(window, selector, frame, animate, done);
                return;
            }
            CGFloat tall = MAX(NSHeight(frame), NSHeight(old));
            NSAutoresizingMaskOptions mask = clip.autoresizingMask;
            clip.autoresizingMask = NSViewWidthSizable | NSViewMinYMargin;
            clip.frame = NSMakeRect(0, NSHeight(old) - tall, NSWidth(frame), tall);
            [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
                [window.animator setFrame:frame display:NO];
            } completionHandler:^{
                clip.autoresizingMask = mask;
                clip.frame = NSMakeRect(0, 0, NSWidth(window.frame), NSHeight(window.frame));
                [window invalidateShadow];
                if (done) done();
            }];
        }));
    });
}

BOOL YPCatch(NS_NOESCAPE void (^block)(void)) {
    @try {
        block();
        return YES;
    } @catch (NSException *exception) {
        os_log_error(YPLog(),
                     "IMKCandidates raised %{public}@: %{public}@", exception.name, exception.reason);
        return NO;
    }
}
