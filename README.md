# 随时随地 · 手写水印相机

一个只发 GitHub 的个人/自用 iOS 水印相机原型。当前版本号 `0.1.0`，最低系统 **iOS 27.0**。

- App 显示名：**随时随地**
- 工程/仓库名：`Suishisuidi`（拼音，避免中文工程路径影响 Xcode 和 CI）

## 已实现

- 拍摄：前后摄像头切换、闪光灯开关、双指缩放、构图网格、快门。
- 水印：画面左下角显示时间 + 地点；默认取系统当前时间和 Core Location 反向地理编码结果。
- 手动水印：点「水印」可以手动改时间/地点；保留真实时间和地点作为「恢复」值。
- 手动改过的时间和地点在成功保存照片后会恢复为真实值；取消成片时保留当前手动值，方便重拍。
- 拍照后编辑（同一套照片坐标）：
  - **标记**：手绘符号，识别后自动替换成规整的矢量图形；认不出则保留手绘。
  - **文字**：先在照片上画一个框，再弹出手写大画布；手写自动识别，确认后自动换行、缩字号塞进框里。
  - 撤销 / 重做 / 符号列表帮助。
- 保存到相册：JPEG 通过 ImageIO 重新编码，**不写入 EXIF、GPS、拍摄时间等元数据**；相册权限只申请 add-only。
- 所有功能都在拍摄页/成片页的工具栏里，没有多级设置页面。

## 符号识别

当前支持的手绘符号列表（在成片页右下角的问号按钮里也能看到）：

直线、箭头、矩形、圆/椭圆、三角形、菱形、五边形、六边形、星形、心形、对话框、云朵、对勾、叉号、加号、问号、感叹号、波浪线。

画法约定：

- 一笔能画完的符号（直线、矩形、圆、三角形、星形等）画完一笔后等待约 0.75 秒自动识别。
- 箭头、加号、叉号用两笔画；两笔之间尽量连续，不要停顿超过识别延时。
- 问号、感叹号的点要和主笔画分开画。
- 识别不出或者符号超出当前规则范围时，不会删除你的笔迹，只会保留为手绘。

识别器目前是几何特征 + 模板点云匹配的第一版，阈值在 `ShapeRecognizer.swift` 里，真机测试后大概率需要继续调。

## 手写文字

1. 成片页选「文字」。
2. 在照片上拉一个框。
3. 弹出覆盖在照片上的大块白色手写区，直接用手指写。
4. 停止书写约 0.6 秒会自动识别，也可以点「识别」。
5. 识别结果可以点文本框修改（这里会调系统键盘，只作为修正兜底），然后点「放进文字框」。

手写识别使用 iOS 27 的 `PKStrokeRecognizer`，完全在设备端运行。中文识别不是 100%，所以保留了确认和修正步骤。

## 编译（GitHub Actions）

仓库里已经带好 `.github/workflows/build.yml`：

1. 把整个 `Suishisuidi` 文件夹作为仓库根目录推到 GitHub。
2. 仓库 Settings → Actions 允许 Actions。
3. `main` 分支 push 会触发构建，也可以在 Actions 页面手动 `Run workflow`。
4. 构建使用 GitHub 的 `xcode-27` runner（Xcode 27 / iOS 27 SDK）。
5. 下载产物 `Suishisuidi-unsigned-ipa` 里的 `Suishisuidi-unsigned.ipa`。

产物是**未签名 IPA**。用你现有的 SideStore / AltStore / Sideloadly 用自己的证书签名后安装即可。这个仓库不处理私有证书和 Apple 账号。

上架前需要改的东西：

- `project.yml`：`PRODUCT_BUNDLE_IDENTIFIER` 是 `com.noneedtobesad7.suishisuidi`。
- 在 GitHub 仓库里如果需要自动创建 Release，后续可以再加 tag 触发 workflow；现在只上传 Actions Artifact。

本地 Mac 编译：

```sh
brew install xcodegen
xcodegen generate
open Suishisuidi.xcodeproj
```

然后在 Xcode 里选自己的 Team / Bundle ID 跑真机。最低 Xcode 需要支持 iOS 27 SDK。

## 目录

```text
Sources/
  App/          入口与根界面
  Models/       数据模型和编辑状态
  Camera/       AVFoundation 相机和预览
  Services/     定位、文字排版、图片合成、无 EXIF 保存
  Recognition/  符号识别、符号几何、手写识别
  Views/        相机页、成片页、标注、手写浮层
Resources/Info.plist
project.yml
.github/workflows/build.yml
```

## 已知限制 / 下一步

- 这是 `0.1.0` 原型；还没有在真机上跑过一次完整构建，首次编译可能需要根据报错修少量 Swift API 细节。
- 只支持 iOS 27+（因为手写识别 API）。要兼容旧系统，需要换用 ML Kit Digital Ink Recognition 或其他手写识别方案。
- 目前只能撤销/重做，不能单独选中、移动、缩放已经生成的标记或文字框。
- 没有点按对焦/曝光补偿、定时器、视频、人像、夜景、滤镜、批量加印、相册补加水印。
- 水印固定在左下角，样式固定；不写入 EXIF 是刻意设计，不是遗漏。
- 文字太多时字号会一直缩到能放进框里（过度拥挤时会很小）；后续可以增加「框太小」提示。
- 还没有 App 图标、多语言、许可证文件。
- 「随时随地」是很常用的短语；如果以后要上 App Store 或商业分发，建议再查同名/商标，并考虑加副标题「手写水印相机」来区分。

## 隐私

- 不登录、不上传照片；除了系统反向地理编码请求外没有网络功能。
- 最终保存的 JPEG 不包含 GPS/时间/设备等 EXIF 元数据。
- 照片只保存在设备相册。

## 许可证

尚未指定。公开仓库发布前，请自己选择并添加 LICENSE。
