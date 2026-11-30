#import "XHSSettings.h"
#import "XHSHeaders.h"

@implementation XHSSettings

+ (void)showFilterSummaryToast {
    if (![[NSUserDefaults standardUserDefaults] boolForKey:XHSIFDefaultsKeyEnabled]) {
        return;
    }

    NSString *regions = [[NSUserDefaults standardUserDefaults] stringForKey:XHSIFDefaultsKeyAllowedRegions] ?: @"";
    NSString *mode = [[NSUserDefaults standardUserDefaults] boolForKey:XHSIFDefaultsKeyInvertFilter] ? @"排除" : @"仅显示";
    NSString *message = regions.length > 0
        ? [NSString stringWithFormat:@"评论IP筛选：%@ %@（数据源过滤，可下滑加载更多）", mode, regions]
        : @"评论IP筛选已开启，请填写地区";

    dispatch_async(dispatch_get_main_queue(), ^{
        UIWindow *window = UIApplication.sharedApplication.keyWindow;
        if (!window) {
            for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
                if ([scene isKindOfClass:[UIWindowScene class]]) {
                    UIWindowScene *ws = (UIWindowScene *)scene;
                    for (UIWindow *w in ws.windows) {
                        if (w.isKeyWindow) {
                            window = w;
                            break;
                        }
                    }
                }
            }
        }
        if (!window) {
            return;
        }

        UILabel *label = [[UILabel alloc] init];
        label.text = message;
        label.textColor = UIColor.whiteColor;
        label.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.75];
        label.font = [UIFont systemFontOfSize:13];
        label.textAlignment = NSTextAlignmentCenter;
        label.numberOfLines = 0;
        label.layer.cornerRadius = 8;
        label.clipsToBounds = YES;

        CGFloat maxWidth = window.bounds.size.width - 40;
        CGSize size = [label sizeThatFits:CGSizeMake(maxWidth, CGFLOAT_MAX)];
        label.frame = CGRectMake(20, window.safeAreaInsets.top + 8, maxWidth, size.height + 16);
        [window addSubview:label];

        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [label removeFromSuperview];
        });
    });
}

+ (void)presentSettingsFromViewController:(UIViewController *)viewController {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    BOOL enabled = [defaults boolForKey:XHSIFDefaultsKeyEnabled];
    BOOL showUnknown = [defaults boolForKey:XHSIFDefaultsKeyShowUnknown];
    BOOL invert = [defaults boolForKey:XHSIFDefaultsKeyInvertFilter];
    BOOL jsonFilter = [defaults boolForKey:XHSIFDefaultsKeyJSONFilter];
    BOOL uiFallback = [defaults boolForKey:XHSIFDefaultsKeyUIFallback];
    NSString *regions = [defaults stringForKey:XHSIFDefaultsKeyAllowedRegions] ?: @"";

    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"小红书评论IP地区筛选"
                                                                   message:@"填写地区关键词，逗号分隔。如：广东,北京,上海\n三击评论区空白处可再次打开"
                                                            preferredStyle:UIAlertControllerStyleAlert];

    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.placeholder = @"地区白名单";
        textField.text = regions;
    }];

    [alert addAction:[UIAlertAction actionWithTitle:(enabled ? @"关闭筛选" : @"开启筛选")
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        [defaults setBool:!enabled forKey:XHSIFDefaultsKeyEnabled];
        [defaults synchronize];
    }]];

    [alert addAction:[UIAlertAction actionWithTitle:(showUnknown ? @"隐藏未知地区" : @"显示未知地区")
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        [defaults setBool:!showUnknown forKey:XHSIFDefaultsKeyShowUnknown];
        [defaults synchronize];
    }]];

    [alert addAction:[UIAlertAction actionWithTitle:(invert ? @"切换为白名单模式" : @"切换为黑名单模式")
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        [defaults setBool:!invert forKey:XHSIFDefaultsKeyInvertFilter];
        [defaults synchronize];
    }]];

    [alert addAction:[UIAlertAction actionWithTitle:(jsonFilter ? @"关闭 JSON 过滤" : @"开启 JSON 过滤")
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        [defaults setBool:!jsonFilter forKey:XHSIFDefaultsKeyJSONFilter];
        [defaults synchronize];
    }]];

    [alert addAction:[UIAlertAction actionWithTitle:(uiFallback ? @"关闭 UI 兜底" : @"开启 UI 兜底")
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        [defaults setBool:!uiFallback forKey:XHSIFDefaultsKeyUIFallback];
        [defaults synchronize];
    }]];

    [alert addAction:[UIAlertAction actionWithTitle:@"保存地区"
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        NSString *text = alert.textFields.firstObject.text ?: @"";
        [defaults setObject:text forKey:XHSIFDefaultsKeyAllowedRegions];
        [defaults setBool:YES forKey:XHSIFDefaultsKeyEnabled];
        [defaults synchronize];
        [XHSSettings showFilterSummaryToast];
    }]];

    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];

    [viewController presentViewController:alert animated:YES completion:nil];
}

@end
