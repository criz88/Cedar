// Private InputMethodKit API used by the system Chinese input methods.
//
// The built-in Pinyin draws its candidate window with the public IMKCandidates class
// (CIMCandidateController : IMKCandidates in CoreChineseEngine), driven through the private
// delegate protocol and candidate-list types declared here. Yuanpin uses the same path so the
// window, its expansion animation and its keyboard behaviour are the system's own.
//
// Everything here is looked up at runtime: `YPCandidateWindowSupported()` must be checked first,
// and calls go through `YPCatch` so an exception inside IMK can never take the IME down.
// See AGENTS.md ("System candidate window") for how these were found and how to re-verify them.

#import <Cocoa/Cocoa.h>
#import <InputMethodKit/InputMethodKit.h>

NS_ASSUME_NONNULL_BEGIN

/// -[IMKCandidates setDelegate:] receiver. Implemented by IMKCandidateBasedInputController in IMK.
@protocol YPCandidatesDelegate <NSObject>
- (void)didFinishInteracting:(id)sender;
- (void)candidateSelected:(id)candidate candidateController:(id)controller;
- (void)candidateSelectionChanged:(id)candidate candidateController:(id)controller;
- (void)didHideCandidates:(id)controller;
- (void)didSelectSortingMode:(NSString *)mode candidateController:(id)controller;
- (void)didShowCandidates:(id)controller;
- (void)didUpdateCandidates:(id)controller;
- (NSUInteger)firstVisibleLineForCandidateController:(id)controller;
- (nullable id)selectedCandidateForProposedCandidate:(nullable id)candidate candidateController:(id)controller;
@optional
/// Top-left of the window for a proposed size; only consulted when the delegate responds to it.
- (NSPoint)windowPositionForController:(id)controller proposedSize:(NSSize)size;
@end

@interface IMKCandidates (YuanpinPrivate)
- (void)setDelegate:(nullable id<YPCandidatesDelegate>)delegate;
- (void)setCandidateListDictionary:(id)dictionary;
- (void)setSortingModes:(NSArray<NSString *> *)modes;
- (void)setSelectedSortingMode:(NSString *)mode userInitiated:(BOOL)userInitiated;
- (void)setInlineText:(nullable NSAttributedString *)text;
- (void)setFontSize:(double)size;
- (void)setTitleAttributes:(nullable NSDictionary<NSAttributedStringKey, id> *)attributes;
- (void)setWindowLevel:(unsigned long long)level;
- (void)setAppearance:(nullable NSAppearance *)appearance;
- (BOOL)numberKeyPressed:(NSUInteger)number;
- (BOOL)isExpanded;
- (void)moveUp:(nullable id)sender;
- (void)moveDown:(nullable id)sender;
- (void)moveLeft:(nullable id)sender;
- (void)moveRight:(nullable id)sender;
- (void)pageUp:(nullable id)sender;
- (void)pageDown:(nullable id)sender;
- (void)selectNextSortingMethod;
- (void)selectPreviousSortingMethod;
@end

/// Whether every private class and selector the candidate window relies on exists on this macOS.
BOOL YPCandidateWindowSupported(void);

/// IMKCandidate objects for `words`, in order. Delegate callbacks hand these exact objects back.
NSArray *YPMakeCandidates(NSArray<NSString *> *words);

/// An IMKCandidateListDictionary holding `candidates` as a single list, as CIMPinyinEngine builds it.
id YPMakeCandidateListDictionary(NSArray *candidates);

/// An IMKCandidateListDictionary with one titled list per group (the 部首 / 笔画 layouts).
id YPMakeGroupedCandidateListDictionary(NSArray<NSString *> *titles, NSArray<NSArray *> *groups);

/// Runs `block`, turning an Objective-C exception into a logged `NO` instead of a crash.
BOOL YPCatch(NS_NOESCAPE void (^block)(void));

NS_ASSUME_NONNULL_END
