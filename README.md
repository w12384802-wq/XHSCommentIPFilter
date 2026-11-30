# XHSCommentIPFilter — 小红书评论区 IP 地区筛选

基于抖音版 [CommentIPFilter](../CommentIPFilter) 同构实现；目标小红书 **9.55**（`com.xingin.discover`）。

## 功能

- 按地区关键词筛选评论区（白名单 / 黑名单）
- 支持未知 IP 属地是否显示
- 评论区 **三击** 打开设置面板
- 打开评论区时显示当前筛选状态 Toast
- 可选 JSON 过滤、UI Label 兜底（默认关闭）

## 地区字段来源

插件从 `XYPHNoteComment` / 评论 JSON 读取：

- ObjC：`ipLocation`、`ipLocationStr`
- JSON：`ip_location`、`ipLocation`

评论容器（9.55）：

- `XYOldNoteModule.NoteCommentContainerViewController`
- `XYNoteModule.NoteCommentListController`
- `XYOldNoteModule.NoteCommentFloatingController`

## 无 Mac 编译（推荐）

1. 把 `XHSCommentIPFilter` 文件夹推到 GitHub 仓库
2. GitHub Actions 自动编译（已配置 `.github/workflows/build.yml`）
3. 在 Actions 页面下载 `XHSCommentIPFilter-dylib` 产物

本地有 Mac 时：

```bash
cd XHSCommentIPFilter
make clean && make
# 产物：dist/XHSCommentIPFilter.dylib
```

详见 [COMPILE.md](COMPILE.md)。

## 注入到你的 IPA（Windows / iPhone）

你的 `小红书_9.55_*.ipa` 已含 `libellekit.dylib` + `XHSNative14.dylib`，按同样方式追加本插件：

### 方式 A：iPhone 轻松签 ESign

1. 将 `XHSCommentIPFilter.dylib` 传到手机
2. ESign 打开小红书 IPA
3. **注入** 新 dylib（与 `XHSNative14.dylib` 等并列）
4. 重签名并安装

### 方式 B：云 Mac + injectipa

```bash
injectipa 小红书.ipa XHSCommentIPFilter.dylib -n discover
```

### 方式 C：Windows Sideloadly

- 选择 IPA + 勾选注入 dylib，用 Apple ID 签名安装

## 使用说明

1. 安装后打开小红书，进入任意笔记评论区
2. **三击** 评论面板空白处，打开「小红书评论IP地区筛选」
3. 填写地区，逗号分隔，例如：`广东,北京,浙江`
4. 点「保存地区」并开启筛选

| 选项 | 说明 |
|------|------|
| 白名单模式（默认） | 只显示包含关键词的地区 |
| 黑名单模式 | 隐藏包含关键词的地区 |
| 显示未知地区 | 无 IP 属地数据时是否保留 |
| JSON 过滤 | 解析评论接口 JSON 时过滤（默认关） |
| UI 兜底 | 按 Label 文本隐藏 Cell（默认关） |

## 技术说明

| 项目 | 内容 |
|------|------|
| Hook 框架 | Logos + libellekit（与你 IPA 内现有插件一致） |
| 参考类 | `XYPHNoteComment`（XHSNative 已验证）、评论容器 Swift 类 |
| 过滤时机 | 评论数组写入时 + 可选 JSON / UI 兜底 |
| 目标版本 | 在小红书 **9.55** IPA 上分析，其他版本类名可能变化 |
| Defaults 前缀 | `XHSIF*`（与抖音 `CIF*` 互不干扰） |

## 风险

- 改包 / Hook 可能触发小红书风控
- 个人签名约 7 天过期需重装
- 仅供学习研究

## 目录结构

```
XHSCommentIPFilter/
├── XHSCommentIPFilter.xm    # 主 Hook（容器三击 / UI 兜底）
├── XHSDataSource.xm         # JSON 过滤
├── XHSRuntimeHooks.xm       # 评论数组 setter 过滤
├── XHSRegionMatcher.m       # 地区匹配
├── XHSSettings.m            # 设置 UI
├── XHSHeaders.h             # 小红书类声明
├── Makefile
├── control
├── XHSCommentIPFilter.plist
└── .github/workflows/build.yml
```
