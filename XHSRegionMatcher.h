#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif

NSString * _Nullable XHSIFExtractRegionFromObject(id model);
NSString * _Nullable XHSIFExtractRegionFromDisplayText(NSString *text);
BOOL XHSIFShouldKeepComment(id comment);
BOOL XHSIFRegionMatchesWhitelist(NSString * _Nullable region);
NSArray *XHSIFFilterCommentArray(NSArray *input);
BOOL XHSIFArrayLooksLikeCommentList(NSArray *input);
id XHSIFFilterCommentValueIfNeeded(id value);

BOOL XHSIFCommentPanelIsActive(void);
void XHSIFSetCommentPanelActive(BOOL active);

UIView * _Nullable XHSIFFindCommentCellAncestor(UIView *view);

#ifdef __cplusplus
}
#endif
