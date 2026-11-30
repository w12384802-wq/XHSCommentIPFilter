#import "XHSRegionMatcher.h"
#import "XHSHeaders.h"
#import <objc/runtime.h>

static BOOL XHSIFCommentPanelActive = NO;

BOOL XHSIFCommentPanelIsActive(void) {
    return XHSIFCommentPanelActive;
}

void XHSIFSetCommentPanelActive(BOOL active) {
    XHSIFCommentPanelActive = active;
}

static BOOL XHSIFIsEnabled(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:XHSIFDefaultsKeyEnabled];
}

static NSArray<NSString *> *XHSIFKnownRegions(void) {
    static NSArray *regions;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        regions = @[
            @"北京", @"天津", @"上海", @"重庆",
            @"河北", @"山西", @"辽宁", @"吉林", @"黑龙江",
            @"江苏", @"浙江", @"安徽", @"福建", @"江西", @"山东",
            @"河南", @"湖北", @"湖南", @"广东", @"海南",
            @"四川", @"贵州", @"云南", @"陕西", @"甘肃", @"青海",
            @"台湾", @"内蒙古", @"广西", @"西藏", @"宁夏", @"新疆",
            @"香港", @"澳门",
            @"深圳", @"广州", @"成都", @"杭州", @"武汉", @"西安",
            @"苏州", @"南京", @"长沙", @"郑州", @"青岛", @"大连",
            @"厦门", @"宁波", @"无锡", @"合肥", @"福州", @"东莞",
            @"佛山", @"沈阳", @"哈尔滨", @"长春", @"石家庄", @"太原",
            @"南昌", @"昆明", @"贵阳", @"兰州", @"海口", @"三亚",
            @"海外", @"美国", @"日本", @"韩国", @"英国", @"法国",
            @"德国", @"加拿大", @"澳大利亚", @"新加坡", @"马来西亚",
            @"泰国", @"越南", @"俄罗斯", @"意大利", @"西班牙"
        ];
    });
    return regions;
}

static NSString *XHSIFNormalizeRegionString(NSString *raw) {
    if (![raw isKindOfClass:[NSString class]]) {
        return nil;
    }
    NSString *value = [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (value.length == 0) {
        return nil;
    }

    NSArray<NSString *> *prefixes = @[
        @"IP属地：", @"IP属地:", @"IP 属地：", @"IP 属地:",
        @"ip属地：", @"ip属地:", @"属地：", @"属地:",
    ];
    for (NSString *prefix in prefixes) {
        if ([value hasPrefix:prefix]) {
            value = [[value substringFromIndex:prefix.length]
                stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            break;
        }
    }

    NSRegularExpression *timeRegionRegex =
        [NSRegularExpression regularExpressionWithPattern:
         @"^(?:\\d+\\s*(?:秒|分钟|小时|天|周|月|年)前|刚刚|昨天|前天|今天)\\s*[·•･・‧]\\s*(.+)$"
                                                 options:0
                                                   error:nil];
    NSTextCheckingResult *timeMatch =
        [timeRegionRegex firstMatchInString:value options:0 range:NSMakeRange(0, value.length)];
    if (timeMatch && timeMatch.numberOfRanges >= 2) {
        NSString *tail = [[value substringWithRange:[timeMatch rangeAtIndex:1]]
            stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (tail.length > 0 && tail.length <= 16) {
            return tail;
        }
    }

    for (NSString *sep in @[ @" · ", @"·", @" • ", @"•", @" ･ ", @"･", @" ・ ", @"・" ]) {
        if ([value containsString:sep]) {
            NSArray *parts = [value componentsSeparatedByString:sep];
            if (parts.count >= 2) {
                NSString *last = [[parts lastObject]
                    stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                if (last.length > 0 && last.length <= 16) {
                    value = last;
                }
            }
            break;
        }
    }
    return value.length > 0 ? value : nil;
}

static id XHSIFValueForKeyPathSafe(id object, NSString *keyPath) {
    if (!object || keyPath.length == 0) {
        return nil;
    }
    @try {
        return [object valueForKeyPath:keyPath];
    } @catch (__unused NSException *exception) {
        return nil;
    }
}

static Class XHSIFCommentModelClass(void) {
    static Class cls;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        cls = NSClassFromString(@"XYPHNoteComment");
        if (!cls) {
            cls = NSClassFromString(@"XYPHFeedComment");
        }
    });
    return cls;
}

static BOOL XHSIFObjectLooksLikeComment(id obj) {
    if (!obj) {
        return NO;
    }
    if ([obj isKindOfClass:[NSDictionary class]]) {
        NSDictionary *dict = (NSDictionary *)obj;
        return dict[@"ip_location"] != nil || dict[@"ipLocation"] != nil ||
               dict[@"content"] != nil || dict[@"comment_id"] != nil || dict[@"commentId"] != nil;
    }
    Class commentClass = XHSIFCommentModelClass();
    if (commentClass && [obj isKindOfClass:commentClass]) {
        return YES;
    }
    NSString *cls = NSStringFromClass([obj class]);
    if ([cls rangeOfString:@"Comment" options:NSCaseInsensitiveSearch].location != NSNotFound) {
        return YES;
    }
    if ([obj respondsToSelector:@selector(ipLocation)]) {
        return YES;
    }
    @try {
        id ip = [obj valueForKey:@"ipLocation"];
        if ([ip isKindOfClass:[NSString class]]) {
            return YES;
        }
        ip = [obj valueForKey:@"ip_location"];
        if ([ip isKindOfClass:[NSString class]]) {
            return YES;
        }
    } @catch (__unused NSException *exception) {
    }
    return NO;
}

static NSArray<NSString *> *XHSIFAllowedRegions(void) {
    NSString *raw = [[NSUserDefaults standardUserDefaults] stringForKey:XHSIFDefaultsKeyAllowedRegions];
    if (raw.length == 0) {
        return @[];
    }
    NSCharacterSet *separators = [NSCharacterSet characterSetWithCharactersInString:@",，、|/ "];
    NSMutableArray<NSString *> *result = [NSMutableArray array];
    for (NSString *part in [raw componentsSeparatedByCharactersInSet:separators]) {
        NSString *trimmed = [part stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (trimmed.length > 0) {
            [result addObject:trimmed];
        }
    }
    return result;
}

NSString *XHSIFExtractRegionFromDisplayText(NSString *text) {
    if (![text isKindOfClass:[NSString class]] || text.length == 0) {
        return nil;
    }
    NSString *normalized = XHSIFNormalizeRegionString(text);
    if (normalized.length == 0) {
        return nil;
    }
    for (NSString *region in XHSIFKnownRegions()) {
        if ([normalized isEqualToString:region] || [normalized hasPrefix:region]) {
            return region;
        }
    }
    return nil;
}

NSString *XHSIFExtractRegionFromObject(id model) {
    if (!model) {
        return nil;
    }
    static NSArray<NSString *> *keys;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        keys = @[
            @"ipLocation", @"ip_location", @"ipLocationStr",
            @"ipLabel", @"ip_label", @"ipProvince", @"ip_province",
            @"ipAttribution", @"ipString", @"region"
        ];
    });

    for (NSString *key in keys) {
        id raw = nil;
        SEL sel = NSSelectorFromString(key);
        if ([model respondsToSelector:sel]) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
            raw = [model performSelector:sel];
#pragma clang diagnostic pop
        }
        if (!raw) {
            raw = XHSIFValueForKeyPathSafe(model, key);
        }
        if (![raw isKindOfClass:[NSString class]]) {
            continue;
        }
        NSString *normalized = XHSIFNormalizeRegionString((NSString *)raw);
        if (normalized.length == 0) {
            continue;
        }
        NSString *mapped = XHSIFExtractRegionFromDisplayText(normalized);
        return mapped.length > 0 ? mapped : normalized;
    }
    return nil;
}

BOOL XHSIFRegionMatchesWhitelist(NSString *region) {
    if (!XHSIFIsEnabled()) {
        return YES;
    }
    NSArray<NSString *> *allowed = XHSIFAllowedRegions();
    if (allowed.count == 0) {
        return YES;
    }
    BOOL invert = [[NSUserDefaults standardUserDefaults] boolForKey:XHSIFDefaultsKeyInvertFilter];
    if (region.length == 0) {
        BOOL showUnknown = [[NSUserDefaults standardUserDefaults] boolForKey:XHSIFDefaultsKeyShowUnknown];
        return invert ? !showUnknown : showUnknown;
    }
    BOOL matched = NO;
    for (NSString *allowedRegion in allowed) {
        if ([region containsString:allowedRegion] || [allowedRegion containsString:region]) {
            matched = YES;
            break;
        }
    }
    return invert ? !matched : matched;
}

BOOL XHSIFArrayLooksLikeCommentList(NSArray *input) {
    if (![input isKindOfClass:[NSArray class]] || input.count == 0) {
        return NO;
    }
    NSInteger hit = 0;
    NSInteger checked = 0;
    for (id obj in input) {
        checked++;
        if (XHSIFObjectLooksLikeComment(obj)) {
            hit++;
        }
        if (checked >= 8) {
            break;
        }
    }
    return hit > 0;
}

BOOL XHSIFShouldKeepComment(id comment) {
    if (!XHSIFIsEnabled()) {
        return YES;
    }
    return XHSIFRegionMatchesWhitelist(XHSIFExtractRegionFromObject(comment));
}

NSArray *XHSIFFilterCommentArray(NSArray *input) {
    if (![input isKindOfClass:[NSArray class]] || input.count == 0 || !XHSIFIsEnabled()) {
        return input;
    }
    if (!XHSIFArrayLooksLikeCommentList(input)) {
        return input;
    }

    NSMutableArray *filtered = [NSMutableArray arrayWithCapacity:input.count];
    NSInteger dropped = 0;
    for (id obj in input) {
        if (XHSIFObjectLooksLikeComment(obj)) {
            if (XHSIFShouldKeepComment(obj)) {
                [filtered addObject:obj];
            } else {
                dropped++;
            }
        } else {
            [filtered addObject:obj];
        }
    }
    if (dropped > 0) {
        NSLog(@"[XHSCommentIPFilter] data-filter dropped %ld/%lu", (long)dropped, (unsigned long)input.count);
    }
    return filtered;
}

id XHSIFFilterCommentValueIfNeeded(id value) {
    if ([value isKindOfClass:[NSArray class]]) {
        NSArray *filtered = XHSIFFilterCommentArray((NSArray *)value);
        if ([value isKindOfClass:[NSMutableArray class]]) {
            return [filtered mutableCopy];
        }
        return filtered;
    }
    return value;
}

UIView *XHSIFFindCommentCellAncestor(UIView *view) {
    UIView *v = view;
    while (v) {
        if ([v.superview isKindOfClass:[UICollectionView class]] ||
            [v.superview isKindOfClass:[UITableView class]]) {
            return v;
        }
        v = v.superview;
    }
    return nil;
}
