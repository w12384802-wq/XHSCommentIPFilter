#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <substrate.h>
#import "XHSHeaders.h"
#import "XHSRegionMatcher.h"

/*
 仅 Hook 类名含 Comment 的目标，且延后到 App 启动后再安装。
 不再 Hook 全局 NSMutableArray，避免启动闪退。
 */

static NSMutableDictionary<NSString *, NSValue *> *XHSIFOrigIMPMap;
static BOOL XHSIFRuntimeHooksReady = NO;

static BOOL XHSIFIsEnabled(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:XHSIFDefaultsKeyEnabled];
}

static BOOL XHSIFClassNameLooksLikeComment(Class cls) {
    NSString *name = NSStringFromClass(cls);
    if (name.length == 0) {
        return NO;
    }
    if ([name hasPrefix:@"NS"] || [name hasPrefix:@"UI"] || [name hasPrefix:@"__"]) {
        return NO;
    }
    return [name rangeOfString:@"Comment" options:NSCaseInsensitiveSearch].location != NSNotFound;
}

static void XHSIFStoreOrig(Class cls, SEL sel, IMP imp) {
    if (!imp || !cls) {
        return;
    }
    NSString *key = [NSString stringWithFormat:@"%@-%@", NSStringFromClass(cls), NSStringFromSelector(sel)];
    if (!XHSIFOrigIMPMap[key]) {
        XHSIFOrigIMPMap[key] = [NSValue valueWithPointer:(void *)imp];
    }
}

static IMP XHSIFGetOrig(Class cls, SEL sel) {
    NSString *key = [NSString stringWithFormat:@"%@-%@", NSStringFromClass(cls), NSStringFromSelector(sel)];
    return (IMP)[XHSIFOrigIMPMap[key] pointerValue];
}

static void XHSIFCallOrig(id self, SEL _cmd, id arg) {
    // 子类可能继承父类被 hook 的方法，沿继承链找原始 IMP
    IMP orig = NULL;
    for (Class cls = [self class]; cls; cls = class_getSuperclass(cls)) {
        orig = XHSIFGetOrig(cls, _cmd);
        if (orig) {
            break;
        }
    }
    if (orig) {
        ((void (*)(id, SEL, id))orig)(self, _cmd, arg);
    }
}

static void XHSIFHook_setComments(id self, SEL _cmd, id array) {
    if (!XHSIFIsEnabled() || !XHSIFCommentPanelIsActive()) {
        XHSIFCallOrig(self, _cmd, array);
        return;
    }
    id filtered = XHSIFFilterCommentValueIfNeeded(array);
    XHSIFCallOrig(self, _cmd, filtered);
}

static void XHSIFHookSelectorOnCommentClasses(const char *selName, IMP newImp) {
    SEL sel = sel_registerName(selName);
    unsigned int count = 0;
    Class *classes = objc_copyClassList(&count);
    NSInteger hooked = 0;
    for (unsigned int i = 0; i < count; i++) {
        Class cls = classes[i];
        if (!XHSIFClassNameLooksLikeComment(cls)) {
            continue;
        }
        if (!class_respondsToSelector(cls, sel)) {
            continue;
        }
        IMP orig = NULL;
        MSHookMessageEx(cls, sel, newImp, &orig);
        XHSIFStoreOrig(cls, sel, orig);
        hooked++;
    }
    free(classes);
    if (hooked > 0) {
        NSLog(@"[XHSCommentIPFilter] hooked %@ on %ld Comment classes", selName, (long)hooked);
    }
}

static void XHSIFInstallRuntimeHooks(void) {
    if (XHSIFRuntimeHooksReady) {
        return;
    }
    XHSIFRuntimeHooksReady = YES;
    XHSIFOrigIMPMap = [NSMutableDictionary dictionary];

    const char *commentArraySelectors[] = {
        "setComments:",
        "setCommentsArray:",
        "setCommentsModelArray:",
        "setCommentListModelArray:",
        "setCommentModelArray:",
        "setCommentModels:",
        "setCommentModelsList:",
        "setReplyComments:",
        "setSubComments:",
        "setSubCommentList:",
        "setCommentList:",
        NULL
    };
    for (int i = 0; commentArraySelectors[i]; i++) {
        XHSIFHookSelectorOnCommentClasses(commentArraySelectors[i], (IMP)XHSIFHook_setComments);
    }
    NSLog(@"[XHSCommentIPFilter] safe runtime hooks installed");
}

static void XHSIFScheduleRuntimeHooks(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        @try {
            XHSIFInstallRuntimeHooks();
        } @catch (NSException *exception) {
            NSLog(@"[XHSCommentIPFilter] runtime hook install failed: %@", exception);
        }
    });
}

%ctor {
    XHSIFScheduleRuntimeHooks();
}
