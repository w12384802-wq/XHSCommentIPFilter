#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <substrate.h>
#import "XHSHeaders.h"
#import "XHSRegionMatcher.h"

/*
 延后安装；只 hook 签名为 void(*)(id,SEL,id) 的 Comment 相关 setter，
 避免把错误签名方法换成统一 IMP 导致启动/首页闪退。
 */

static NSMutableDictionary<NSString *, NSValue *> *XHSIFOrigIMPMap;
static BOOL XHSIFRuntimeHooksReady = NO;

static BOOL XHSIFIsEnabled(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:XHSIFDefaultsKeyEnabled];
}

static BOOL XHSIFClassNameLooksLikeNoteComment(Class cls) {
    NSString *name = NSStringFromClass(cls);
    if (name.length == 0) {
        return NO;
    }
    if ([name hasPrefix:@"NS"] || [name hasPrefix:@"UI"] || [name hasPrefix:@"__"]) {
        return NO;
    }
    // 收窄范围，避免 hook 直播/商城等无关 Comment 类
    BOOL hasComment = [name rangeOfString:@"Comment" options:NSCaseInsensitiveSearch].location != NSNotFound;
    if (!hasComment) {
        return NO;
    }
    BOOL looksNote =
        [name rangeOfString:@"Note" options:NSCaseInsensitiveSearch].location != NSNotFound ||
        [name rangeOfString:@"XYPH" options:NSCaseInsensitiveSearch].location != NSNotFound ||
        [name rangeOfString:@"XYNote" options:NSCaseInsensitiveSearch].location != NSNotFound ||
        [name rangeOfString:@"FeedComment" options:NSCaseInsensitiveSearch].location != NSNotFound;
    return looksNote;
}

static BOOL XHSIFSelectorLooksLikeIdSetter(Class cls, SEL sel) {
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) {
        return NO;
    }
    const char *type = method_getTypeEncoding(m);
    if (!type) {
        return NO;
    }
    // 期望：v@:@@ 或带对齐数字的 v16@0:8@16 等，至少是 void + object + SEL + object
    if (type[0] != 'v') {
        return NO;
    }
    return strstr(type, "@") != NULL;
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
        if (!XHSIFClassNameLooksLikeNoteComment(cls)) {
            continue;
        }
        if (!class_respondsToSelector(cls, sel)) {
            continue;
        }
        if (!XHSIFSelectorLooksLikeIdSetter(cls, sel)) {
            continue;
        }
        Method m = class_getInstanceMethod(cls, sel);
        if (!m || class_getInstanceMethod(class_getSuperclass(cls), sel) == m) {
            // 只 hook 本类真正实现的方法，避免重复 hook 继承来的 IMP
            if (!class_getInstanceMethod(cls, sel)) {
                continue;
            }
            unsigned int mc = 0;
            Method *methods = class_copyMethodList(cls, &mc);
            BOOL owns = NO;
            for (unsigned int j = 0; j < mc; j++) {
                if (method_getName(methods[j]) == sel) {
                    owns = YES;
                    break;
                }
            }
            free(methods);
            if (!owns) {
                continue;
            }
        }
        IMP orig = NULL;
        MSHookMessageEx(cls, sel, newImp, &orig);
        XHSIFStoreOrig(cls, sel, orig);
        hooked++;
    }
    free(classes);
    if (hooked > 0) {
        NSLog(@"[XHSCommentIPFilter] hooked %@ on %ld NoteComment classes", selName, (long)hooked);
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
        "setCommentModels:",
        "setReplyComments:",
        "setSubComments:",
        "setCommentList:",
        NULL
    };
    for (int i = 0; commentArraySelectors[i]; i++) {
        XHSIFHookSelectorOnCommentClasses(commentArraySelectors[i], (IMP)XHSIFHook_setComments);
    }
    NSLog(@"[XHSCommentIPFilter] v1.1 safe runtime hooks installed");
}

%ctor {
    // 延后更久，等首页稳定后再扫类表
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        @try {
            XHSIFInstallRuntimeHooks();
        } @catch (NSException *exception) {
            NSLog(@"[XHSCommentIPFilter] runtime hook install failed: %@", exception);
        }
    });
}
