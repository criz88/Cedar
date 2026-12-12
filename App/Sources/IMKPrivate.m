#import "IMKPrivate.h"
#import <os/log.h>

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

BOOL YPCatch(NS_NOESCAPE void (^block)(void)) {
    @try {
        block();
        return YES;
    } @catch (NSException *exception) {
        os_log_error(os_log_create("app.yuanpin.inputmethod.Yuanpin", "ime"),
                     "IMKCandidates raised %{public}@: %{public}@", exception.name, exception.reason);
        return NO;
    }
}
