#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <substrate.h>
#import "XHSHeaders.h"
#import "XHSRegionMatcher.h"
#import "XHSSettings.h"

/*
 v1.3：设置能开但无筛选效果 → 数据入口不在旧 setter。
 方案：
 1) 运行时 hook setCommentArr: / setSubComments: 等（不要求方法“本类实现”）
 2) 开启筛选后延迟安装 JSON 过滤（仅评论面板可见时生效）
 3) XYICommentCardCell layoutSubviews 兜底按 ipLocation 隐藏
 */

@interface XHSIFGestureTarget : NSObject
- (void)handleTripleTap:(UITapGestureRecognizer *)gesture;
@end

@implementation XHSIFGestureTarget
- (void)handleTripleTap:(UITapGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateEnded) {
        return;
    }
    UIWindow *window = gesture.view.window ?: UIApplication.sharedApplication.keyWindow;
    UIViewController *root = window.rootViewController;
    while (root.presentedViewController) {
        root = root.presentedViewController;
    }
    UIViewController *top = root;
    if ([root isKindOfClass:[UINavigationController class]]) {
        top = [(UINavigationController *)root topViewController];
    } else if ([root isKindOfClass:[UITabBarController class]]) {
        top = [(UITabBarController *)root selectedViewController];
        if ([top isKindOfClass:[UINavigationController class]]) {
            top = [(UINavigationController *)top topViewController];
        }
    }
    if (top) {
        XHSIFSetCommentPanelActive(YES);
        [XHSSettings presentSettingsFromViewController:top];
    }
}
@end

static XHSIFGestureTarget *XHSIFSharedGestureTarget;
static BOOL XHSIFWindowGestureReady = NO;
static BOOL XHSIFJSONHookReady = NO;
static BOOL XHSIFCellHookReady = NO;
static NSMutableDictionary<NSString *, NSValue *> *XHSIFOrigMap;

static BOOL XHSIFEnabled(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:XHSIFDefaultsKeyEnabled];
}

static BOOL XHSIFViewTreeHasCommentPanel(UIView *view, NSInteger depth) {
    if (!view || depth > 10) {
        return NO;
    }
    NSString *name = NSStringFromClass(view.class);
    if ([name rangeOfString:@"Comment" options:NSCaseInsensitiveSearch].location != NSNotFound) {
        if ([name rangeOfString:@"Floating" options:NSCaseInsensitiveSearch].location != NSNotFound ||
            [name rangeOfString:@"Container" options:NSCaseInsensitiveSearch].location != NSNotFound ||
            [name rangeOfString:@"List" options:NSCaseInsensitiveSearch].location != NSNotFound ||
            [name rangeOfString:@"Half" options:NSCaseInsensitiveSearch].location != NSNotFound ||
            [name rangeOfString:@"Sheet" options:NSCaseInsensitiveSearch].location != NSNotFound ||
            [name rangeOfString:@"Panel" options:NSCaseInsensitiveSearch].location != NSNotFound ||
            [name rangeOfString:@"Card" options:NSCaseInsensitiveSearch].location != NSNotFound ||
            [name rangeOfString:@"Section" options:NSCaseInsensitiveSearch].location != NSNotFound) {
            return YES;
        }
    }
    for (UIView *sub in view.subviews) {
        if (XHSIFViewTreeHasCommentPanel(sub, depth + 1)) {
            return YES;
        }
    }
    return NO;
}

static BOOL XHSIFCommentUIVisible(void) {
    if (XHSIFCommentPanelIsActive()) {
        return YES;
    }
    NSMutableArray<UIWindow *> *windows = [NSMutableArray array];
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if ([scene isKindOfClass:[UIWindowScene class]]) {
            [windows addObjectsFromArray:((UIWindowScene *)scene).windows];
        }
    }
    if (windows.count == 0) {
        UIWindow *key = UIApplication.sharedApplication.keyWindow;
        if (key) {
            [windows addObject:key];
        }
    }
    for (UIWindow *w in windows) {
        if (XHSIFViewTreeHasCommentPanel(w, 0)) {
            return YES;
        }
    }
    return NO;
}

static void XHSIFAttachWindowGesture(void) {
    if (XHSIFWindowGestureReady) {
        return;
    }
    UIWindow *window = UIApplication.sharedApplication.keyWindow;
    if (!window) {
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if (![scene isKindOfClass:[UIWindowScene class]]) {
                continue;
            }
            for (UIWindow *w in ((UIWindowScene *)scene).windows) {
                if (w.isKeyWindow) {
                    window = w;
                    break;
                }
            }
        }
    }
    if (!window) {
        return;
    }
    for (UIGestureRecognizer *g in window.gestureRecognizers) {
        if ([g isKindOfClass:[UITapGestureRecognizer class]] &&
            [(UITapGestureRecognizer *)g numberOfTapsRequired] == 3) {
            XHSIFWindowGestureReady = YES;
            return;
        }
    }
    if (!XHSIFSharedGestureTarget) {
        XHSIFSharedGestureTarget = [XHSIFGestureTarget new];
    }
    UITapGestureRecognizer *tap =
        [[UITapGestureRecognizer alloc] initWithTarget:XHSIFSharedGestureTarget
                                                action:@selector(handleTripleTap:)];
    tap.numberOfTapsRequired = 3;
    tap.cancelsTouchesInView = NO;
    [window addGestureRecognizer:tap];
    XHSIFWindowGestureReady = YES;
    NSLog(@"[XHSCommentIPFilter] window triple-tap ready");
}

#pragma mark - Array setter hooks

static IMP XHSIFOrigFor(Class cls, SEL sel) {
    NSString *key = [NSString stringWithFormat:@"%@-%@", NSStringFromClass(cls), NSStringFromSelector(sel)];
    return (IMP)[XHSIFOrigMap[key] pointerValue];
}

static void XHSIFStoreOrig(Class cls, SEL sel, IMP imp) {
    if (!XHSIFOrigMap) {
        XHSIFOrigMap = [NSMutableDictionary dictionary];
    }
    NSString *key = [NSString stringWithFormat:@"%@-%@", NSStringFromClass(cls), NSStringFromSelector(sel)];
    if (imp && !XHSIFOrigMap[key]) {
        XHSIFOrigMap[key] = [NSValue valueWithPointer:(void *)imp];
    }
}

static BOOL XHSIFClassInteresting(Class cls) {
    NSString *name = NSStringFromClass(cls);
    if (name.length == 0) {
        return NO;
    }
    if ([name hasPrefix:@"NS"] || [name hasPrefix:@"UI"] || [name hasPrefix:@"__"]) {
        return NO;
    }
    return [name rangeOfString:@"Comment" options:NSCaseInsensitiveSearch].location != NSNotFound;
}

static BOOL XHSIFSelLooksLikeObjectSetter(Class cls, SEL sel) {
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) {
        return NO;
    }
    const char *type = method_getTypeEncoding(m);
    if (!type || type[0] != 'v') {
        return NO;
    }
    // 至少包含一个对象参数
    return strchr(type, '@') != NULL;
}

static void XHSIFHook_setCommentArray(id self, SEL _cmd, id array) {
    IMP orig = NULL;
    for (Class c = [self class]; c; c = class_getSuperclass(c)) {
        orig = XHSIFOrigFor(c, _cmd);
        if (orig) {
            break;
        }
    }
    void (*call)(id, SEL, id) = (void (*)(id, SEL, id))orig;
    if (!call) {
        return;
    }
    if (!XHSIFEnabled() || !XHSIFCommentUIVisible()) {
        call(self, _cmd, array);
        return;
    }
    id filtered = XHSIFFilterCommentValueIfNeeded(array);
    call(self, _cmd, filtered);
}

static void XHSIFTryHookSetterOnClass(Class cls, const char *selName) {
    SEL sel = sel_registerName(selName);
    if (!class_respondsToSelector(cls, sel)) {
        return;
    }
    if (!XHSIFSelLooksLikeObjectSetter(cls, sel)) {
        return;
    }
    NSString *key = [NSString stringWithFormat:@"%@-%@", NSStringFromClass(cls), NSStringFromSelector(sel)];
    if (XHSIFOrigMap[key]) {
        return;
    }
    IMP orig = NULL;
    MSHookMessageEx(cls, sel, (IMP)XHSIFHook_setCommentArray, &orig);
    XHSIFStoreOrig(cls, sel, orig);
    NSLog(@"[XHSCommentIPFilter] hooked %s @ %@", selName, NSStringFromClass(cls));
}

static void XHSIFInstallArrayHooks(void) {
    const char *sels[] = {
        "setCommentArr:",
        "setSubComments:",
        "setComments:",
        "setCommentList:",
        "setReplyComments:",
        "setCommentDatasource:",
        "setCommentModels:",
        "setCommentsArray:",
        NULL
    };

    // 优先已知类
    NSArray *priority = @[
        @"XYPHNoteComment",
        @"XYPHFeedComment",
        @"NoteCommentDataSouce",
        @"NoteCommentResponseModel",
        @"XYICommentSectionListController",
        @"_TtC11XYNoteBasic11CommentItem",
        @"_TtC11XYNoteBasic14CommentService",
        @"XYNoteBasic.CommentItem",
        @"XYNoteBasic.CommentService",
    ];
    for (NSString *name in priority) {
        Class cls = objc_getClass(name.UTF8String);
        if (!cls) {
            continue;
        }
        for (int i = 0; sels[i]; i++) {
            XHSIFTryHookSetterOnClass(cls, sels[i]);
        }
    }

    // 再扫一遍含 Comment 的类（仅上述 selector）
    unsigned int count = 0;
    Class *classes = objc_copyClassList(&count);
    for (unsigned int i = 0; i < count; i++) {
        Class cls = classes[i];
        if (!XHSIFClassInteresting(cls)) {
            continue;
        }
        for (int j = 0; sels[j]; j++) {
            XHSIFTryHookSetterOnClass(cls, sels[j]);
        }
    }
    free(classes);
    NSLog(@"[XHSCommentIPFilter] array hooks installed, map=%lu", (unsigned long)XHSIFOrigMap.count);
}

#pragma mark - JSON filter（开启筛选后才装）

static BOOL XHSIFDictLooksLikeCommentResponse(NSDictionary *dict) {
    if (![dict isKindOfClass:[NSDictionary class]]) {
        return NO;
    }
    for (NSString *key in @[ @"comments", @"comment_list", @"commentList", @"sub_comments", @"subComments", @"reply_comments" ]) {
        id value = dict[key];
        if ([value isKindOfClass:[NSArray class]] && [(NSArray *)value count] > 0) {
            return YES;
        }
    }
    id data = dict[@"data"];
    if ([data isKindOfClass:[NSDictionary class]]) {
        return XHSIFDictLooksLikeCommentResponse(data);
    }
    return NO;
}

static NSString *XHSIFIPFromDict(NSDictionary *dict) {
    id raw = dict[@"ip_location"] ?: dict[@"ipLocation"] ?: dict[@"ipLocationStr"];
    if (![raw isKindOfClass:[NSString class]]) {
        return nil;
    }
    NSString *ip = [(NSString *)raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return ip.length ? ip : nil;
}

static BOOL XHSIFDictIsCommentItem(NSDictionary *dict) {
    if (![dict isKindOfClass:[NSDictionary class]]) {
        return NO;
    }
    id cid = dict[@"id"] ?: dict[@"cid"] ?: dict[@"comment_id"] ?: dict[@"commentId"];
    id text = dict[@"content"] ?: dict[@"text"];
    if (!cid && !text) {
        return NO;
    }
    return XHSIFIPFromDict(dict) != nil || dict[@"user"] || dict[@"user_info"] || dict[@"userInfo"] || dict[@"like_count"] || dict[@"likeCount"];
}

static NSArray *XHSIFFilterDictComments(NSArray *array) {
    if (![array isKindOfClass:[NSArray class]] || array.count == 0) {
        return array;
    }
    NSInteger hits = 0;
    NSInteger probe = MIN((NSInteger)array.count, 5);
    for (NSInteger i = 0; i < probe; i++) {
        if ([array[i] isKindOfClass:[NSDictionary class]] && XHSIFDictIsCommentItem(array[i])) {
            hits++;
        }
    }
    if (hits == 0) {
        return array;
    }
    NSMutableArray *out = [NSMutableArray arrayWithCapacity:array.count];
    NSInteger dropped = 0;
    for (id item in array) {
        if (![item isKindOfClass:[NSDictionary class]] || !XHSIFDictIsCommentItem(item)) {
            [out addObject:item];
            continue;
        }
        NSDictionary *dict = item;
        NSString *ip = XHSIFIPFromDict(dict);
        if (ip.length == 0) {
            if ([[NSUserDefaults standardUserDefaults] boolForKey:XHSIFDefaultsKeyShowUnknown]) {
                [out addObject:item];
            } else {
                dropped++;
            }
            continue;
        }
        NSString *region = XHSIFExtractRegionFromDisplayText(ip) ?: ip;
        if (!XHSIFRegionMatchesWhitelist(region)) {
            dropped++;
            continue;
        }
        [out addObject:dict];
    }
    if (dropped > 0) {
        NSLog(@"[XHSCommentIPFilter] JSON dropped %ld/%lu", (long)dropped, (unsigned long)array.count);
    }
    return out;
}

static id XHSIFFilterJSONObject(id obj, NSInteger depth) {
    if (!obj || depth > 6) {
        return obj;
    }
    if ([obj isKindOfClass:[NSDictionary class]]) {
        NSDictionary *dict = obj;
        if (depth == 0 && !XHSIFDictLooksLikeCommentResponse(dict)) {
            return dict;
        }
        NSMutableDictionary *mutableDict = nil;
        NSArray *keys = @[ @"comments", @"comment_list", @"commentList", @"sub_comments", @"subComments", @"reply_comments", @"replyComments", @"hot_comments", @"hotComments" ];
        for (NSString *key in dict) {
            id value = dict[key];
            id replacement = value;
            if ([keys containsObject:key] && [value isKindOfClass:[NSArray class]]) {
                replacement = XHSIFFilterDictComments(value);
            } else if ([value isKindOfClass:[NSDictionary class]] || [value isKindOfClass:[NSArray class]]) {
                replacement = XHSIFFilterJSONObject(value, depth + 1);
            }
            if (replacement != value) {
                if (!mutableDict) {
                    mutableDict = [dict mutableCopy];
                }
                mutableDict[key] = replacement;
            }
        }
        return mutableDict ?: dict;
    }
    if ([obj isKindOfClass:[NSArray class]]) {
        NSArray *array = obj;
        NSMutableArray *mapped = nil;
        for (NSUInteger i = 0; i < array.count; i++) {
            id item = array[i];
            id replacement = XHSIFFilterJSONObject(item, depth + 1);
            if (replacement != item) {
                if (!mapped) {
                    mapped = [array mutableCopy];
                }
                mapped[i] = replacement ?: [NSNull null];
            }
        }
        return mapped ?: array;
    }
    return obj;
}

%group XHSIFJSONGroup
%hook NSJSONSerialization
+ (id)JSONObjectWithData:(NSData *)data options:(NSJSONReadingOptions)opt error:(NSError **)error {
    id obj = %orig(data, opt, error);
    if (!obj || !XHSIFEnabled() || !XHSIFCommentUIVisible()) {
        return obj;
    }
    return XHSIFFilterJSONObject(obj, 0);
}
+ (id)JSONObjectWithStream:(NSInputStream *)stream options:(NSJSONReadingOptions)opt error:(NSError **)error {
    id obj = %orig(stream, opt, error);
    if (!obj || !XHSIFEnabled() || !XHSIFCommentUIVisible()) {
        return obj;
    }
    return XHSIFFilterJSONObject(obj, 0);
}
%end
%end

static void XHSIFInstallJSONHookIfNeeded(void) {
    if (XHSIFJSONHookReady || !XHSIFEnabled()) {
        return;
    }
    XHSIFJSONHookReady = YES;
    @try {
        %init(XHSIFJSONGroup);
        [[NSUserDefaults standardUserDefaults] setBool:YES forKey:XHSIFDefaultsKeyJSONFilter];
        NSLog(@"[XHSCommentIPFilter] JSON hook installed");
    } @catch (NSException *e) {
        NSLog(@"[XHSCommentIPFilter] JSON hook failed: %@", e);
    }
}

#pragma mark - Cell UI 兜底

static id XHSIFCellCommentModel(UIView *cell) {
    for (NSString *key in @[ @"comment", @"commentModel", @"model", @"item", @"viewModel", @"data", @"noteComment" ]) {
        id val = nil;
        @try {
            val = [cell valueForKey:key];
        } @catch (__unused NSException *e) {
        }
        if (val && XHSIFExtractRegionFromObject(val)) {
            return val;
        }
        if (val) {
            // 即使暂时没解析到地区，也返回供后续 label 扫描
            NSString *cls = NSStringFromClass([val class]);
            if ([cls rangeOfString:@"Comment" options:NSCaseInsensitiveSearch].location != NSNotFound) {
                return val;
            }
        }
    }
    return nil;
}

static NSString *XHSIFRegionFromCellLabels(UIView *view, NSInteger depth) {
    if (!view || depth > 6) {
        return nil;
    }
    if ([view isKindOfClass:[UILabel class]]) {
        NSString *text = [(UILabel *)view text];
        NSString *region = XHSIFExtractRegionFromDisplayText(text);
        if (region.length) {
            return region;
        }
        // 纯地区短文本
        if (text.length > 0 && text.length <= 10) {
            for (NSString *r in @[ @"北京", @"上海", @"广东", @"浙江", @"江苏", @"四川", @"湖北", @"湖南", @"河南", @"河北", @"山东", @"福建", @"安徽", @"陕西", @"山西", @"辽宁", @"吉林", @"黑龙江", @"江西", @"重庆", @"天津", @"云南", @"贵州", @"广西", @"甘肃", @"海南", @"宁夏", @"青海", @"西藏", @"新疆", @"内蒙古", @"香港", @"澳门", @"台湾", @"海外" ]) {
                if ([text containsString:r]) {
                    return r;
                }
            }
        }
    }
    NSString *cls = NSStringFromClass(view.class);
    if ([cls rangeOfString:@"ipLocation" options:NSCaseInsensitiveSearch].location != NSNotFound ||
        [cls rangeOfString:@"IPLocation" options:NSCaseInsensitiveSearch].location != NSNotFound) {
        if ([view respondsToSelector:@selector(text)]) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
            id t = [view performSelector:@selector(text)];
#pragma clang diagnostic pop
            if ([t isKindOfClass:[NSString class]]) {
                NSString *region = XHSIFExtractRegionFromDisplayText(t) ?: t;
                if ([(NSString *)region length] > 0 && [(NSString *)region length] <= 16) {
                    return region;
                }
            }
        }
    }
    for (UIView *sub in view.subviews) {
        NSString *r = XHSIFRegionFromCellLabels(sub, depth + 1);
        if (r.length) {
            return r;
        }
    }
    return nil;
}

%group XHSIFCommentCellGroup
%hook XYICommentCardCell
- (void)layoutSubviews {
    %orig;
    if (!XHSIFEnabled()) {
        self.hidden = NO;
        self.alpha = 1;
        return;
    }
    id model = XHSIFCellCommentModel((UIView *)self);
    NSString *region = XHSIFExtractRegionFromObject(model);
    if (region.length == 0) {
        region = XHSIFRegionFromCellLabels((UIView *)self, 0);
    }
    if (XHSIFRegionMatchesWhitelist(region)) {
        self.hidden = NO;
        self.alpha = 1;
    } else {
        self.hidden = YES;
        self.alpha = 0;
    }
}
%end
%end

static void XHSIFInstallCellHookIfNeeded(void) {
    if (XHSIFCellHookReady) {
        return;
    }
    Class cell = objc_getClass("XYICommentCardCell");
    if (!cell) {
        NSLog(@"[XHSCommentIPFilter] XYICommentCardCell missing");
        return;
    }
    XHSIFCellHookReady = YES;
    @try {
        %init(XHSIFCommentCellGroup);
        NSLog(@"[XHSCommentIPFilter] cell UI hook installed");
    } @catch (NSException *e) {
        NSLog(@"[XHSCommentIPFilter] cell hook failed: %@", e);
    }
}

#pragma mark - Boot

static void XHSIFInstallAll(void) {
    static BOOL once = NO;
    if (once) {
        return;
    }
    once = YES;
    @try {
        XHSIFAttachWindowGesture();
        XHSIFInstallArrayHooks();
        if (XHSIFEnabled()) {
            XHSIFInstallJSONHookIfNeeded();
            XHSIFInstallCellHookIfNeeded();
        }
        NSLog(@"[XHSCommentIPFilter] v1.3 ready enabled=%@", XHSIFEnabled() ? @"YES" : @"NO");
    } @catch (NSException *e) {
        NSLog(@"[XHSCommentIPFilter] install failed: %@", e);
    }
}

// 供设置页开启筛选后补装 JSON/Cell
void XHSIFOnFilterEnabledChanged(void) {
    if (!XHSIFEnabled()) {
        return;
    }
    XHSIFSetCommentPanelActive(YES);
    XHSIFInstallJSONHookIfNeeded();
    XHSIFInstallCellHookIfNeeded();
    [XHSSettings showFilterSummaryToast];
}

%ctor {
    @try {
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        NSString *version = [defaults stringForKey:XHSIFDefaultsKeyPluginVersion];
        if (![version isEqualToString:@"1.3"]) {
            [defaults setBool:NO forKey:XHSIFDefaultsKeyUIFallback];
            [defaults setObject:@"1.3" forKey:XHSIFDefaultsKeyPluginVersion];
        }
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
            [defaults setBool:NO forKey:XHSIFDefaultsKeyEnabled];
        }
        [defaults synchronize];

        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            XHSIFInstallAll();
        });
        NSLog(@"[XHSCommentIPFilter] v1.3 loaded");
    } @catch (NSException *e) {
        NSLog(@"[XHSCommentIPFilter] ctor failed: %@", e);
    }
}
