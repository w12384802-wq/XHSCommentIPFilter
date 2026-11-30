#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import "XHSHeaders.h"
#import "XHSRegionMatcher.h"

/*
 JSON 过滤仅在评论区打开时生效；默认关闭，避免误伤启动配置。
 小红书评论字段：ip_location / ipLocation
 */

static BOOL XHSIFIsEnabled(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:XHSIFDefaultsKeyEnabled];
}

static BOOL XHSIFJSONFilterEnabled(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:XHSIFDefaultsKeyJSONFilter];
}

static BOOL XHSIFShouldApplyJSONFilter(void) {
    return XHSIFIsEnabled() && XHSIFJSONFilterEnabled() && XHSIFCommentPanelIsActive();
}

static BOOL XHSIFDictLooksLikeCommentResponse(NSDictionary *dict) {
    if (![dict isKindOfClass:[NSDictionary class]]) {
        return NO;
    }
    static NSSet *topKeys;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        topKeys = [NSSet setWithArray:@[
            @"comments", @"comment_list", @"commentList", @"hot_comments", @"hotComments",
            @"reply_list", @"reply_comments", @"replyComments", @"sub_comments", @"subComments"
        ]];
    });
    for (NSString *key in topKeys) {
        id value = dict[key];
        if ([value isKindOfClass:[NSArray class]] && [(NSArray *)value count] > 0) {
            return YES;
        }
    }
    id data = dict[@"data"];
    if ([data isKindOfClass:[NSDictionary class]]) {
        return XHSIFDictLooksLikeCommentResponse((NSDictionary *)data);
    }
    return NO;
}

static NSString *XHSIFIPFromCommentDict(NSDictionary *dict) {
    id raw = dict[@"ip_location"] ?: dict[@"ipLocation"] ?: dict[@"ipLocationStr"];
    if (![raw isKindOfClass:[NSString class]]) {
        return nil;
    }
    NSString *ip = [(NSString *)raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return ip.length > 0 ? ip : nil;
}

static BOOL XHSIFDictIsCommentItem(NSDictionary *dict) {
    if (![dict isKindOfClass:[NSDictionary class]]) {
        return NO;
    }
    id cid = dict[@"id"] ?: dict[@"cid"] ?: dict[@"comment_id"] ?: dict[@"commentId"];
    id text = dict[@"text"] ?: dict[@"content"];
    if (!cid && !text) {
        return NO;
    }
    return XHSIFIPFromCommentDict(dict) != nil
        || dict[@"user"] != nil
        || dict[@"user_info"] != nil
        || dict[@"userInfo"] != nil
        || dict[@"like_count"] != nil
        || dict[@"likeCount"] != nil;
}

static NSArray *XHSIFFilterCommentDictArray(NSArray *array, NSInteger *droppedOut) {
    if (droppedOut) {
        *droppedOut = 0;
    }
    if (![array isKindOfClass:[NSArray class]] || array.count == 0 || !XHSIFIsEnabled()) {
        return array;
    }

    NSInteger probe = MIN((NSInteger)array.count, 5);
    NSInteger hits = 0;
    for (NSInteger i = 0; i < probe; i++) {
        if ([array[i] isKindOfClass:[NSDictionary class]] && XHSIFDictIsCommentItem(array[i])) {
            hits++;
        }
    }
    if (hits == 0) {
        return array;
    }

    NSMutableArray *filtered = [NSMutableArray arrayWithCapacity:array.count];
    NSInteger dropped = 0;
    for (id item in array) {
        if (![item isKindOfClass:[NSDictionary class]] || !XHSIFDictIsCommentItem(item)) {
            [filtered addObject:item];
            continue;
        }
        NSDictionary *dict = (NSDictionary *)item;
        NSString *ip = XHSIFIPFromCommentDict(dict);
        if (ip.length == 0) {
            if ([[NSUserDefaults standardUserDefaults] boolForKey:XHSIFDefaultsKeyShowUnknown]) {
                [filtered addObject:item];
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
        [filtered addObject:dict];
    }
    if (droppedOut) {
        *droppedOut = dropped;
    }
    return filtered;
}

static id XHSIFPreservePaginationAndFilterComments(id obj, NSInteger depth) {
    if (!obj || depth > 6) {
        return obj;
    }

    if ([obj isKindOfClass:[NSDictionary class]]) {
        NSDictionary *dict = (NSDictionary *)obj;
        if (depth == 0 && !XHSIFDictLooksLikeCommentResponse(dict)) {
            return dict;
        }

        NSMutableDictionary *mutableDict = nil;
        static NSSet *commentKeys;
        static dispatch_once_t onceToken;
        dispatch_once(&onceToken, ^{
            commentKeys = [NSSet setWithArray:@[
                @"comments", @"comment_list", @"commentList",
                @"reply_list", @"reply_comment", @"reply_comments", @"replyComments",
                @"hot_comments", @"hotComments",
                @"sub_comments", @"subComments"
            ]];
        });

        for (NSString *key in dict) {
            id value = dict[key];
            id replacement = value;

            if ([commentKeys containsObject:key] && [value isKindOfClass:[NSArray class]]) {
                NSInteger dropped = 0;
                NSArray *filtered = XHSIFFilterCommentDictArray((NSArray *)value, &dropped);
                if (filtered != value) {
                    replacement = filtered;
                    if (!mutableDict) {
                        mutableDict = [dict mutableCopy];
                    }
                    mutableDict[key] = replacement;

                    if (dropped > 0) {
                        if (mutableDict[@"has_more"] != nil) {
                            mutableDict[@"has_more"] = @YES;
                        }
                        if (mutableDict[@"hasMore"] != nil) {
                            mutableDict[@"hasMore"] = @YES;
                        }
                    }
                }
            } else if ([value isKindOfClass:[NSDictionary class]] || [value isKindOfClass:[NSArray class]]) {
                replacement = XHSIFPreservePaginationAndFilterComments(value, depth + 1);
                if (replacement != value) {
                    if (!mutableDict) {
                        mutableDict = [dict mutableCopy];
                    }
                    mutableDict[key] = replacement;
                }
            }
        }

        return mutableDict ?: dict;
    }

    if ([obj isKindOfClass:[NSArray class]]) {
        NSArray *array = (NSArray *)obj;
        NSMutableArray *mapped = nil;
        for (NSUInteger i = 0; i < array.count; i++) {
            id item = array[i];
            id replacement = XHSIFPreservePaginationAndFilterComments(item, depth + 1);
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

%hook NSJSONSerialization

+ (id)JSONObjectWithData:(NSData *)data options:(NSJSONReadingOptions)opt error:(NSError **)error {
    id obj = %orig(data, opt, error);
    if (!obj || !XHSIFShouldApplyJSONFilter()) {
        return obj;
    }
    return XHSIFPreservePaginationAndFilterComments(obj, 0);
}

+ (id)JSONObjectWithStream:(NSInputStream *)stream options:(NSJSONReadingOptions)opt error:(NSError **)error {
    id obj = %orig(stream, opt, error);
    if (!obj || !XHSIFShouldApplyJSONFilter()) {
        return obj;
    }
    return XHSIFPreservePaginationAndFilterComments(obj, 0);
}

%end

%ctor {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSString *version = [defaults stringForKey:XHSIFDefaultsKeyPluginVersion];
    if (![version isEqualToString:@"1.0"]) {
        [defaults setBool:NO forKey:XHSIFDefaultsKeyJSONFilter];
        [defaults setBool:NO forKey:XHSIFDefaultsKeyUIFallback];
        [defaults setObject:@"1.0" forKey:XHSIFDefaultsKeyPluginVersion];
        [defaults synchronize];
    }
    NSLog(@"[XHSCommentIPFilter] v1.0 JSON filter=%@ (comment-panel only)",
          XHSIFJSONFilterEnabled() ? @"ON" : @"OFF");
}
