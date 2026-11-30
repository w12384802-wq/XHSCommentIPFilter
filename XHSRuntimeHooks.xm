// v1.2: 已禁用全类表 runtime hook，逻辑合并到 XHSCommentIPFilter.xm
%ctor {
    NSLog(@"[XHSCommentIPFilter] runtime mass-hooks disabled in v1.2");
}
