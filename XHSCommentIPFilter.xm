#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <substrate.h>
#import "XHSHeaders.h"
#import "XHSRegionMatcher.h"
#import "XHSSettings.h"

/*
 v1.2 防闪退要点：
 1) 不 hook Swift 容器 / 全局 UILabel / JSON / 全类表
 2) 进帖会给 XYPHNoteComment 写 subComments；若此时无脑过滤会把详情页数据弄坏 → 闪退
 3) 因此：只有界面上已出现评论面板时才过滤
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
static NSMutableDictionary<NSString *, NSValue *> *XHSIFOrigMap;

static BOOL XHSIFViewTreeHasCommentPanel(UIView *view, NSInteger depth) {
    if (!view || depth > 8) {
        return NO;
    }
    NSString *name = NSStringFromClass(view.class);
    if ([name rangeOfString:@"Comment" options:NSCaseInsensitiveSearch].location != NSNotFound) {
        if ([name rangeOfString:@"Floating" options:NSCaseInsensitiveSearch].location != NSNotFound ||
            [name rangeOfString:@"Container" options:NSCaseInsensitiveSearch].location != NSNotFound ||
            [name rangeOfString:@"List" options:NSCaseInsensitiveSearch].location != NSNotFound ||
            [name rangeOfString:@"Half" options:NSCaseInsensitiveSearch].location != NSNotFound ||
            [name rangeOfString:@"Sheet" options:NSCaseInsensitiveSearch].location != NSNotFound ||
            [name rangeOfString:@"Panel" options:NSCaseInsensitiveSearch].location != NSNotFound) {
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
    NSArray<UIWindow *> *windows = nil;
    if (@available(iOS 13.0, *)) {
        NSMutableArray *arr = [NSMutableArray array];
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if (![scene isKindOfClass:[UIWindowScene class]]) {
                continue;
            }
            [arr addObjectsFromArray:((UIWindowScene *)scene).windows];
        }
        windows = arr;
    } else {
        windows = UIApplication.sharedApplication.windows;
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

static BOOL XHSIFMethodIsOwnIdSetter(Class cls, SEL sel) {
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) {
        return NO;
    }
    unsigned int count = 0;
    Method *list = class_copyMethodList(cls, &count);
    BOOL owns = NO;
    for (unsigned int i = 0; i < count; i++) {
        if (method_getName(list[i]) == sel) {
            owns = YES;
            break;
        }
    }
    free(list);
    if (!owns) {
        return NO;
    }
    const char *type = method_getTypeEncoding(m);
    // void return + at least one object arg
    return type && type[0] == 'v' && strchr(type, '@') != NULL;
}

static void XHSIFHook_setCommentArray(id self, SEL _cmd, id array) {
    IMP orig = XHSIFOrigFor([self class], _cmd);
    if (!orig) {
        for (Class c = [self class]; c; c = class_getSuperclass(c)) {
            orig = XHSIFOrigFor(c, _cmd);
            if (orig) {
                break;
            }
        }
    }
    void (*call)(id, SEL, id) = (void (*)(id, SEL, id))orig;
    if (!call) {
        return;
    }

    BOOL enabled = [[NSUserDefaults standardUserDefaults] boolForKey:XHSIFDefaultsKeyEnabled];
    // 关键：进帖详情也会写评论数组；没有评论面板时绝不过滤
    if (!enabled || !XHSIFCommentUIVisible()) {
        call(self, _cmd, array);
        return;
    }

    id filtered = XHSIFFilterCommentValueIfNeeded(array);
    call(self, _cmd, filtered);
}

static void XHSIFTryHookSetter(Class cls, const char *selName) {
    SEL sel = sel_registerName(selName);
    if (!XHSIFMethodIsOwnIdSetter(cls, sel)) {
        return;
    }
    IMP orig = NULL;
    MSHookMessageEx(cls, sel, (IMP)XHSIFHook_setCommentArray, &orig);
    XHSIFStoreOrig(cls, sel, orig);
    NSLog(@"[XHSCommentIPFilter] hooked %s on %@", selName, NSStringFromClass(cls));
}

static void XHSIFInstallSafeHooks(void) {
    static BOOL once = NO;
    if (once) {
        return;
    }
    once = YES;

    @try {
        XHSIFAttachWindowGesture();

        Class noteComment = objc_getClass("XYPHNoteComment");
        if (noteComment) {
            const char *sels[] = {
                "setSubComments:",
                "setComments:",
                "setCommentList:",
                "setReplyComments:",
                NULL
            };
            for (int i = 0; sels[i]; i++) {
                XHSIFTryHookSetter(noteComment, sels[i]);
            }
        } else {
            NSLog(@"[XHSCommentIPFilter] XYPHNoteComment missing");
        }

        Class feedComment = objc_getClass("XYPHFeedComment");
        if (feedComment) {
            XHSIFTryHookSetter(feedComment, "setSubComments:");
            XHSIFTryHookSetter(feedComment, "setComments:");
        }

        NSLog(@"[XHSCommentIPFilter] v1.2 safe hooks ready");
    } @catch (NSException *e) {
        NSLog(@"[XHSCommentIPFilter] safe hook failed: %@", e);
    }
}

%ctor {
    @try {
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        NSString *version = [defaults stringForKey:XHSIFDefaultsKeyPluginVersion];
        if (![version isEqualToString:@"1.2"]) {
            [defaults setBool:NO forKey:XHSIFDefaultsKeyJSONFilter];
            [defaults setBool:NO forKey:XHSIFDefaultsKeyUIFallback];
            // 升级时强制关闭筛选，避免旧默认「开启」在进帖时误过滤闪退
            [defaults setBool:NO forKey:XHSIFDefaultsKeyEnabled];
            [defaults setObject:@"1.2" forKey:XHSIFDefaultsKeyPluginVersion];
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
        [defaults setBool:NO forKey:XHSIFDefaultsKeyUIFallback];
        [defaults setBool:NO forKey:XHSIFDefaultsKeyJSONFilter];
        [defaults synchronize];

        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            XHSIFInstallSafeHooks();
        });
        NSLog(@"[XHSCommentIPFilter] v1.2 loaded (filter default OFF)");
    } @catch (NSException *e) {
        NSLog(@"[XHSCommentIPFilter] ctor failed: %@", e);
    }
}
