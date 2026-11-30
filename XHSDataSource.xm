// v1.2: 默认不安装 NSJSONSerialization hook，避免进帖/启动闪退
%ctor {
    NSLog(@"[XHSCommentIPFilter] JSON hooks disabled in v1.2");
}
