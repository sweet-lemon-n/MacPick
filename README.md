# MacPick

**一个为 macOS 重新实现的轻量压缩包工具。**  
浏览压缩包像浏览文件夹；发给 Windows 同事时不会带着 `.DS_Store` 出门，中文文件名也不会乱码；在访达里按空格预览时，可以直接把里面的文件拖出来。

> 你提到的 GitHub 项目实际叫 **MacPacker**：[MacPacker/MacPacker](https://github.com/MacPacker/MacPacker)（原 `sarensw/MacPacker`，GPL-3.0）。  
> MacPick 是独立重写的轻量版本，不包含 MacPacker 源码。原版应用本体约 **33 MB**，MacPick 约 **5.0 MB**（zip 约 **1.9 MB**，DMG 约 **2.4 MB**）。

![MacPick icon](Resources/AppIcon-1024.png)

> 仓库：[sweet-lemon-n/MacPick](https://github.com/sweet-lemon-n/MacPick)（源码、Issue、构建说明）。

**首页：内容居中、单一主操作、拖放区更大**

![MacPick 首页](docs/MacPick-home.png)

**归档页：不先解压，直接浏览、选择和拖出**

![MacPick 主窗口](docs/MacPick-main.png)

**Finder 空格预览，文件可直接拖出**

![MacPick Quick Look](docs/QuickLook.png)

## 已实现

### 核心归档功能
- 打开、浏览、搜索压缩包，不需要先解压。
- 支持 **ZIP / 7z / RAR / RAR5 / TAR / TAR.GZ / TGZ / TAR.BZ2 / TAR.XZ / GZ / BZ2 / XZ / ZST / LZMA / LZ4 / CAB / ISO / DMG / XAR / CPIO / RPM / DEB / JAR / APK / CBZ / CBR / LHA** 等常见格式。读取和写入由内置 7-Zip 25.01 与 macOS 自带 libarchive 完成。
- 创建 **ZIP** 和 **7z**，可选压缩级别、ZIP 密码、7z 密码。
- 解压全部、解压所选项目；单个文件双击可临时解出并打开。
- 归档内文件/文件夹可直接拖到桌面或访达；拖哪个就只导出哪个。

### 发给 Windows 的细节
- **默认排除 Mac 专属垃圾**：`.DS_Store`、`._*` AppleDouble 文件、`__MACOSX`、`.Spotlight-V100`、`.Trashes`、`.fseventsd`、`Icon\r` 等。
- **ZIP 中文名默认使用真正的 CP936（GBK）原始字节**，不设置 ZIP 的 UTF-8 标志位；中文 Windows 资源管理器可直接正确显示。
- 同时写入标准 `0x7075` Unicode Path 扩展；macOS 的归档实用工具、7-Zip 和 MacPick 自己也能显示中文，且不会产生重名目录。
- 若文件名包含 GBK 无法表示的字符（emoji、部分日文假名等），自动切换到 **UTF-8 + 标准 UTF-8 标志位**，并在完成提示里说明。
- 读取旧 ZIP 时自动识别 CP936 / UTF-8 / Big5 / Shift-JIS 等文件名编码；如果识别不对，可以点标题栏的编码徽章手动切换。
- 打包时不写入 macOS 扩展属性中的资源分叉；文本、图片、普通文件不会带上 `._` 伴生文件。

### 空格预览
- 包含真正的 macOS **Quick Look 预览扩展**。安装到“应用程序”并打开一次后，在访达里选中压缩包按空格即可看到文件列表。
- 预览里直接把文件拖到桌面/访达，真正按需解出。原版 MacPacker 的 Quick Look 预览出于 App Store 沙盒限制不支持拖出；MacPick 通过本地临时 Mach 服务例外实现了这个需求。
- Quick Look 预览按 **全部文件平铺** 展示，嵌套路径一目了然，不必逐层点开；显示文件大小、修改时间、归档编码。
- **在 MacPick 主窗口里选中任意文件按空格**，也会用系统 Quick Look 直接预览该文件（PDF、图片、文本等），不用先解压到桌面。
- 选中行使用系统强调色绘制；窗口失焦时退回系统灰底深色文字，不会出现灰底白字看不清的情况。

### 手动检查更新
- **不会在后台自动检查**。要更新时到 **设置 › 关于** 点“检查更新”，或菜单 **MacPick › 检查更新…**。
- 更新源是 GitHub Releases 的 `latest.json`：`https://github.com/sweet-lemon-n/MacPick/releases/latest/download/latest.json`。
- 发现新版本后会先弹窗确认；点“下载并安装”才继续：下载 zip → 校验 SHA-256 和 Ed25519 签名 → 解压替换 `MacPick.app` → 重新注册 Quick Look 扩展并重启访达 → 自动重开新版。公钥内置在 App 里，签名私钥不进仓库；任何一步失败都会停止并提示改用手动下载。
- App 不在可写位置（例如还直接从 DMG 运行）或没有写入权限时，会提示到发布页手动下载。

### 体积
- 不嵌入 30 MB 的归档引擎，使用系统内置的 libarchive 做预览、用 2.5 MB 的精简版 7zz 做完整读写。
- 当前构建：**5.0 MB** app，**1.9 MB** zip，**2.4 MB** DMG；只包含 Apple Silicon（arm64）版本。

## 安装

### 安装（本机）
```bash
# 已安装版本（推荐；Finder 的预览扩展需要位于“应用程序”）
open /Applications/MacPick.app

# 或重新构建并安装
./scripts/build.sh
./scripts/install.sh
```

### 另一台 Mac
- 需要 Apple Silicon（arm64）+ macOS 14 或更高。
- 在本机构建后，把 `dist/MacPick.app` 拷到另一台 Mac 的“应用程序”文件夹；或运行 `./scripts/build.sh` 后分发 `dist/MacPick-1.0.6.zip`。
- 首次启动若提示无法验证：右键 MacPick → **打开**。

### 从 1.0.0 / 1.0.1 升级
1.0.0 / 1.0.1 里没有更新检查的代码，所以只能手动升级一次：

1. 到 [Releases](https://github.com/sweet-lemon-n/MacPick/releases/latest) 下载 `MacPick-1.0.6.zip`，解压后把 `MacPick.app` 拖进“应用程序”并替换旧版。
2. 打开 MacPick → 设置 → 关于，确认版本已经是 1.0.6。
3. 设置 → 快速查看 → 修复快速查看（重新注册扩展并重启访达）。
4. 以后要升级：设置 → 关于 → 检查更新；有新版弹窗后再点“下载并安装”。

或者用终端一条命令替换 `/Applications` 里的旧版：

```bash
cd /tmp && curl -L -o MacPick-1.0.6.zip https://github.com/sweet-lemon-n/MacPick/releases/download/v1.0.6/MacPick-1.0.6.zip \
  && rm -rf MacPick-new && ditto -x -k MacPick-1.0.6.zip MacPick-new \
  && rm -rf /Applications/MacPick.app && cp -R MacPick-new/MacPick.app /Applications/ \
  && xattr -dr com.apple.quarantine /Applications/MacPick.app \
  && open /Applications/MacPick.app
```

### 访达里提示“找不到此内容的有效扩展”
微信、企业微信等 App 收到的压缩包位于它们自己的沙盒容器里；另外，MacPick 更新或重新签名后，访达可能还缓存着旧的快速查看扩展。两种情况下都可能出现：

> 找不到此内容的有效扩展。

先试这一步：

1. 打开 MacPick → **设置** → **快速查看** → **修复快速查看**。它会重新注册预览扩展、刷新 Quick Look 并重启访达。
2. 回到访达，重新选中压缩包按空格。

也可以在终端运行：

```bash
./scripts/repair-quicklook.sh
```

仍然不行时：

1. 确认 MacPick 在 **/Applications**，并且打开过一次。
2. 到 **系统设置 › 通用 › 登录项与扩展 › 快速查看**，确认 MacPick 的扩展已启用。
3. 把压缩包从微信/企业微信的窗口里拖到桌面；文件离开 App 容器后，空格预览通常就会恢复。直接用 MacPick 打开也可以，选中文件按空格即可预览内容。

### 设为默认压缩软件
1. 打开 MacPick → **设置** → **默认应用** → **设为默认**。
2. 系统询问是否用 MacPick 打开所有 ZIP 归档时，选择 **使用 MacPick**。
3. 7z / RAR / TAR：在 Finder 中右键任一文件 → **显示简介** → **打开方式** → 选择 MacPick → **全部更改**。

### 发版（自动更新）
在拥有签名私钥的机器上运行：

```bash
./scripts/release.sh 1.0.6 "本次更新说明"
```

脚本会：改两个 Info.plist 的版本号 → 构建 → 计算 zip 的 SHA-256 → 用 Ed25519 私钥签名 → 生成 `dist/latest.json` → 提交并打 `v1.0.6` tag → 推送 → `gh release create` 上传 zip 和 `latest.json` 并设为 Latest。

首次配置签名密钥（只做一次）：

```bash
swift scripts/update-signing.swift generate
# private_base64 → ~/.config/macpick/update-ed25519.key（chmod 600）
# public_base64  → Sources/MacPick/UpdateChecker.swift 的 publicKeyBase64
```

更新源要求仓库是 **public**（客户端不带 GitHub token）。

首次启动如果被 Gatekeeper 拦住，右键 App → **打开**。  
应用是本地 ad-hoc 签名，没有经过 Apple 公证；这是因为 Quick Look 拖拽需要的沙盒例外无法通过 Mac App Store 审核。

### 从源码构建
要求：
- macOS 14 或更高版本
- Xcode Command Line Tools（`xcode-select --install`），**不需要完整 Xcode**
- Apple Silicon Mac（当前构建为 arm64）

```bash
./scripts/build.sh       # 构建、签名、生成 dist/MacPick.app 和 zip
./scripts/test.sh        # 运行 46 项自测
./scripts/install.sh     # 安装到 /Applications、注册 Quick Look 并重启访达
```

构建脚本会把 `tools/7zz-arm64` 放进主 app，把 `libarchive` 作为系统库链接进 Quick Look 扩展，应用本体不会引入 SwiftPM 运行时或额外的第三方框架。

## 使用

1. 打开 MacPick，拖入一个压缩包，或按 `⌘O`。
2. 若压缩包只有一个顶层文件夹，会自动进入该文件夹。
3. 双击文件夹进入；双击文件临时解出并打开。
4. 选中文件后直接拖到桌面/访达；也可用工具栏“解压全部”。
5. 点“压缩文件 / ⇧⌘N”，选择文件和文件夹；默认已开启：
   - 排除 Mac 专属文件
   - Windows 中文（GBK）ZIP 文件名
6. 保存后会把压缩包重新在 MacPick 中打开，并显示编码和排除结果。

在访达里选中压缩包按空格，即可打开 MacPick Quick Look 预览；文件列表可直接拖出。
在主窗口里选中文件按空格，会用系统 Quick Look 预览该文件。

## 验证记录

`./scripts/test.sh` 当前通过 **46 项**检查，包括：

- 旧版 GBK ZIP（无 Unicode 扩展）能识别并解压中文；
- MacPick 生成的 GBK ZIP 原始文件名是 CP936 字节、没有 UTF-8 标志，并带 `0x7075` 提示；
- MacPick 生成的 UTF-8 ZIP 带标准 UTF-8 标志；
- emoji 文件名自动回退 UTF-8；
- `.DS_Store`、`._*`、`__MACOSX` 被排除；
- 7z、tar.gz、ZIP 密码、ZIP 解压回读；
- Quick Look 使用的 libarchive 引擎能读取上述 ZIP/7z/tar.gz；
- 用一个实际 Finder 空格预览窗口验证了拖拽到 Finder 目录的行为，文件成功落盘。

`Samples/测试文档.zip` 是一个由 MacPick 的真实 UI 生成的示例：
```text
ZIP name : 测试文档.txt
raw bytes: b2e2cad4cec4b5b52e747874
CP936    : 测试文档.txt
UTF-8 flag: false
```
`b2e2...` 正是“测试文档”四个汉字的 GBK 编码，因此中文 Windows 资源管理器会按系统代码页正确显示。

## 限制与取舍

- 只提供 arm64 构建。需要 Intel 版时，把 `tools/7zz` 的 x86_64 切片也打进 app，并用 `x86_64` 重新构建 Swift 目标。
- Quick Look 预览不弹密码框；加密压缩包请用 MacPick 主应用打开。
- 访达的快速查看扩展由系统管理；更新 App 后如果预览没有变化，运行 `./scripts/repair-quicklook.sh` 或设置里的“修复快速查看”。
- RAR 只读，不能创建 RAR；ZIP/7z 可创建。
- 没有做 Finder 右键菜单扩展（Services/Finder Sync）；当前重点是主窗口和空格预览。
- Quick Look 平铺显示全部文件，适合“快速找并拖出”，不做树形逐层浏览；主窗口是逐层浏览。
- ZIP 自定义写入对大于 4 GB 的包会回退到 7-Zip 并改用 UTF-8 文件名；密码 ZIP 也会使用 UTF-8 文件名标志。
- 归档内应用包、符号链接、权限位会尽量保留；但不会保留 Finder 标签、自定义图标等扩展属性。
- 应用使用 `ad-hoc` 签名；如果你重新签名或修改了 `.appex` 内的文件，必须在“系统设置 › 通用 › 登录项与扩展 › 快速查看”里重新启用，拖拽所需的沙盒例外也可能随签名失效。

## 项目结构

```text
Sources/
  CLibArchive/       libarchive 读取桥 + zlib 流式 DEFLATE + 自实现 ZIP 写入器支持
  MacPickCore/       归档读取、解压、压缩、GBK/UTF-8 编码、Quick Look 引擎
  MacPick/           SwiftUI/AppKit 主应用（含主窗口空格预览与快速查看修复）
  MacPickPreview/    Quick Look 预览扩展（AppKit）
Packaging/           Info.plist 与 Quick Look entitlements
scripts/             构建、测试、安装、图标生成
Samples/             演示压缩包与测试源文件
dist/                构建产物
```

## 致谢 / 许可

- 灵感来源：[MacPacker](https://github.com/MacPacker/MacPacker)，GPL-3.0；本仓库未复制其源代码。
- 压缩/解压引擎：[7-Zip 25.01](https://www.7-zip.org)，LGPL；unRAR 代码另受 unRAR restriction 约束。许可证随 app 分发。
- Quick Look 预览使用 macOS 系统 `libarchive`（BSD）。
- MacPick 自身代码：MIT，见 [LICENSE](LICENSE)。
- 第三方说明：见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。

---

**MacPick 的核心目标：不牺牲格式兼容性，把“打开、看一眼、只拿需要的文件、发给 Windows”这几件事做短。**
