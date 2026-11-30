# 无 Mac 编译 dylib（约 3 分钟）

你的电脑没有 git，可以用 **GitHub 网页上传** 触发自动编译。

## 步骤

1. 打开 https://github.com/new 新建仓库，名字如 `XHSCommentIPFilter`，选 **Public**
2. 勾选 **Add a README file**，创建仓库
3. 点 **Add file → Upload files**
4. 把本文件夹 `XHSCommentIPFilter` 里的**所有文件**拖进去上传（含 `.github` 文件夹）
5. 提交后点 **Actions** 标签，等 `Build XHSCommentIPFilter` 跑完（约 2–5 分钟）
6. 进入该 workflow → **Artifacts** → 下载 `XHSCommentIPFilter-dylib`
7. 解压得到 `XHSCommentIPFilter.dylib`

## 默认配置

- **已开启筛选**
- **白名单：陕西**（只显示 IP 属地为陕西的评论）
- 未知地区默认显示
- UI 兜底 / JSON 过滤默认关闭（可在设置里打开）

## 注入安装

用轻松签 ESign 打开你的小红书 IPA（`com.xingin.discover`），注入 `XHSCommentIPFilter.dylib`（与已有 `XHSNative14.dylib` / `libellekit.dylib` 并列），重签安装。
