#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

// 小红书 9.55 评论相关类声明（基于 IPA 静态分析 + XHSNative）

@interface XYPHNoteComment : NSObject
@property (nonatomic, copy) NSString *ipLocation;
@property (nonatomic, copy) NSString *content;
@end

@interface XYPHFeedComment : NSObject
@property (nonatomic, copy) NSString *ipLocation;
@end

// 9.55 运行时多为 Swift 名，例如：
//   _TtC15XYOldNoteModule34NoteCommentContainerViewController
//   _TtC12XYNoteModule25NoteCommentListController
//   _TtC15XYOldNoteModule29NoteCommentFloatingController
// Logos 侧通过 %init 映射，这里仅作文档声明。
@interface NoteCommentContainerViewController : UIViewController
@end

@interface NoteCommentListController : UIViewController
@end

@interface NoteCommentFloatingController : UIViewController
@end

@interface XYICommentCardCell : UICollectionViewCell
@end

// NSUserDefaults Keys（XHSIF 前缀，避免与抖音 CIF 冲突）
#define XHSIFDefaultsKeyEnabled        @"XHSIFEnabled"
#define XHSIFDefaultsKeyAllowedRegions @"XHSIFAllowedRegions"
#define XHSIFDefaultsKeyShowUnknown    @"XHSIFShowUnknown"
#define XHSIFDefaultsKeyInvertFilter   @"XHSIFInvertFilter"
#define XHSIFDefaultsKeyUIFallback     @"XHSIFUIFallback"
#define XHSIFDefaultsKeyJSONFilter     @"XHSIFJSONFilter"
#define XHSIFDefaultsKeyPluginVersion  @"XHSIFPluginVersion"

#ifdef __cplusplus
extern "C" {
#endif
void XHSIFOnFilterEnabledChanged(void);
#ifdef __cplusplus
}
#endif
