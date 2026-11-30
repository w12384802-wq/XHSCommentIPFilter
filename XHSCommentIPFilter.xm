#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "XHSHeaders.h"
#import "XHSRegionMatcher.h"
#import "XHSSettings.h"

@interface YYLabel : UIView
@property (nonatomic, copy) NSString *text;
@property (nonatomic, strong) NSAttributedString *attributedText;
@end

static const void *kXHSIFHiddenFlag = &kXHSIFHiddenFlag;

static BOOL XHSIFUIFallbackEnabled(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:XHSIFDefaultsKeyUIFallback];
}

static void XHSIFResetFilterState(UIView *view) {
    if (!view) {
        return;
    }
    objc_setAssociatedObject(view, kXHSIFHiddenFlag, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    view.hidden = NO;
    view.alpha = 1.0;
}

static BOOL XHSIFApplyUIFilter(UIView *labelView, NSString *text) {
    if (!XHSIFUIFallbackEnabled()) {
        return NO;
    }
    if (![[NSUserDefaults standardUserDefaults] boolForKey:XHSIFDefaultsKeyEnabled]) {
        return NO;
    }
    if (text.length == 0) {
        return NO;
    }
    if ([text rangeOfString:@"展开"].location != NSNotFound &&
        [text rangeOfString:@"回复"].location != NSNotFound) {
        return NO;
    }

    BOOL inCommentTree = NO;
    for (UIView *v = labelView; v; v = v.superview) {
        NSString *clsName = NSStringFromClass(v.class);
        if ([clsName rangeOfString:@"Comment" options:NSCaseInsensitiveSearch].location != NSNotFound) {
            inCommentTree = YES;
            break;
        }
    }
    if (!inCommentTree) {
        return NO;
    }

    NSString *region = XHSIFExtractRegionFromDisplayText(text);
    if (region.length == 0) {
        return NO;
    }

    UIView *cell = XHSIFFindCommentCellAncestor(labelView) ?: labelView.superview;
    if (!cell) {
        return NO;
    }

    if (XHSIFRegionMatchesWhitelist(region)) {
        XHSIFResetFilterState(cell);
        return NO;
    }

    objc_setAssociatedObject(cell, kXHSIFHiddenFlag, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    cell.hidden = YES;
    cell.alpha = 0.0;
    return YES;
}

static void XHSIFAttachTripleTap(UIViewController *vc) {
    if (!vc.view) {
        return;
    }
    for (UIGestureRecognizer *g in vc.view.gestureRecognizers) {
        if ([g isKindOfClass:[UITapGestureRecognizer class]] &&
            [(UITapGestureRecognizer *)g numberOfTapsRequired] == 3) {
            return;
        }
    }
    UITapGestureRecognizer *tripleTap =
        [[UITapGestureRecognizer alloc] initWithTarget:vc action:@selector(xhsif_handleTripleTap:)];
    tripleTap.numberOfTapsRequired = 3;
    [vc.view addGestureRecognizer:tripleTap];
}

#pragma mark - 可选 UI 兜底（默认关闭，避免空白占位）

%hook UILabel
- (void)setText:(NSString *)text {
    %orig;
    XHSIFApplyUIFilter(self, text);
}
%end

%group XHSIFYYLabelGroup
%hook YYLabel
- (void)setText:(NSString *)text {
    %orig;
    XHSIFApplyUIFilter(self, text);
}
- (void)setAttributedText:(NSAttributedString *)attributedText {
    %orig;
    XHSIFApplyUIFilter(self, attributedText.string);
}
%end
%end

%hook UICollectionViewCell
- (void)prepareForReuse {
    XHSIFResetFilterState(self);
    XHSIFResetFilterState(self.contentView);
    %orig;
}
%end

%hook UITableViewCell
- (void)prepareForReuse {
    XHSIFResetFilterState(self);
    XHSIFResetFilterState(self.contentView);
    %orig;
}
%end

#pragma mark - 评论容器：面板状态 + 三击设置
// 9.55 实际类名（Swift）：
//   XYOldNoteModule.NoteCommentContainerViewController
//   XYNoteModule.NoteCommentListController
//   XYOldNoteModule.NoteCommentFloatingController

%group XHSIFCommentContainerGroup
%hook XHSIF_NoteCommentContainer
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    XHSIFSetCommentPanelActive(YES);
    [XHSSettings showFilterSummaryToast];
}
- (void)viewDidDisappear:(BOOL)animated {
    XHSIFSetCommentPanelActive(NO);
    %orig;
}
- (void)viewDidLoad {
    %orig;
    XHSIFAttachTripleTap((UIViewController *)self);
}
%new
- (void)xhsif_handleTripleTap:(UITapGestureRecognizer *)gesture {
    if (gesture.state == UIGestureRecognizerStateEnded) {
        [XHSSettings presentSettingsFromViewController:(UIViewController *)self];
    }
}
%end
%end

%group XHSIFCommentListGroup
%hook XHSIF_NoteCommentList
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    XHSIFSetCommentPanelActive(YES);
    [XHSSettings showFilterSummaryToast];
}
- (void)viewDidDisappear:(BOOL)animated {
    XHSIFSetCommentPanelActive(NO);
    %orig;
}
- (void)viewDidLoad {
    %orig;
    XHSIFAttachTripleTap((UIViewController *)self);
}
%new
- (void)xhsif_handleTripleTap:(UITapGestureRecognizer *)gesture {
    if (gesture.state == UIGestureRecognizerStateEnded) {
        [XHSSettings presentSettingsFromViewController:(UIViewController *)self];
    }
}
%end
%end

%group XHSIFCommentFloatingGroup
%hook XHSIF_NoteCommentFloating
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    XHSIFSetCommentPanelActive(YES);
    [XHSSettings showFilterSummaryToast];
}
- (void)viewDidDisappear:(BOOL)animated {
    XHSIFSetCommentPanelActive(NO);
    %orig;
}
- (void)viewDidLoad {
    %orig;
    XHSIFAttachTripleTap((UIViewController *)self);
}
%new
- (void)xhsif_handleTripleTap:(UITapGestureRecognizer *)gesture {
    if (gesture.state == UIGestureRecognizerStateEnded) {
        [XHSSettings presentSettingsFromViewController:(UIViewController *)self];
    }
}
%end
%end

static Class XHSIFResolveClass(NSArray<NSString *> *names) {
    for (NSString *name in names) {
        Class cls = objc_getClass(name.UTF8String);
        if (cls) {
            return cls;
        }
    }
    return Nil;
}

%ctor {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if (![defaults objectForKey:XHSIFDefaultsKeyShowUnknown]) {
        [defaults setBool:YES forKey:XHSIFDefaultsKeyShowUnknown];
    }
    if (![defaults objectForKey:XHSIFDefaultsKeyInvertFilter]) {
        [defaults setBool:NO forKey:XHSIFDefaultsKeyInvertFilter];
    }
    if (![defaults objectForKey:XHSIFDefaultsKeyAllowedRegions]) {
        [defaults setObject:@"陕西" forKey:XHSIFDefaultsKeyAllowedRegions];
    }
    if (![defaults objectForKey:XHSIFDefaultsKeyEnabled]) {
        [defaults setBool:YES forKey:XHSIFDefaultsKeyEnabled];
    }
    if (![defaults objectForKey:XHSIFDefaultsKeyUIFallback]) {
        [defaults setBool:NO forKey:XHSIFDefaultsKeyUIFallback];
    }
    if (![defaults objectForKey:XHSIFDefaultsKeyJSONFilter]) {
        [defaults setBool:NO forKey:XHSIFDefaultsKeyJSONFilter];
    }
    [defaults synchronize];

    Class yyLabel = objc_getClass("YYLabel");
    if (yyLabel) {
        %init(XHSIFYYLabelGroup);
    }

    Class containerCls = XHSIFResolveClass(@[
        @"_TtC15XYOldNoteModule34NoteCommentContainerViewController",
        @"XYOldNoteModule.NoteCommentContainerViewController",
        @"NoteCommentContainerViewController"
    ]);
    if (containerCls) {
        %init(XHSIFCommentContainerGroup, XHSIF_NoteCommentContainer = containerCls);
        NSLog(@"[XHSCommentIPFilter] hooked container %@", NSStringFromClass(containerCls));
    }

    Class listCls = XHSIFResolveClass(@[
        @"_TtC12XYNoteModule25NoteCommentListController",
        @"XYNoteModule.NoteCommentListController",
        @"NoteCommentListController"
    ]);
    if (listCls) {
        %init(XHSIFCommentListGroup, XHSIF_NoteCommentList = listCls);
        NSLog(@"[XHSCommentIPFilter] hooked list %@", NSStringFromClass(listCls));
    }

    Class floatingCls = XHSIFResolveClass(@[
        @"_TtC15XYOldNoteModule29NoteCommentFloatingController",
        @"XYOldNoteModule.NoteCommentFloatingController",
        @"NoteCommentFloatingController"
    ]);
    if (floatingCls) {
        %init(XHSIFCommentFloatingGroup, XHSIF_NoteCommentFloating = floatingCls);
        NSLog(@"[XHSCommentIPFilter] hooked floating %@", NSStringFromClass(floatingCls));
    }

    %init;
    NSLog(@"[XHSCommentIPFilter] v1.0 safe hooks, UI fallback=%@, JSON=%@",
          XHSIFUIFallbackEnabled() ? @"ON" : @"OFF",
          [defaults boolForKey:XHSIFDefaultsKeyJSONFilter] ? @"ON" : @"OFF");
}
