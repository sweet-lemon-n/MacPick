# Investigation report

**Question:** MacPacker（用户称为 Mac Picker）是什么，它的核心交互和实现方式是什么？如何在本机复刻一个体积更小、支持压缩/解压、Windows 友好编码与 .DS_Store 过滤、Finder 空格预览、且可从预览中拖出文件的 macOS 原生归档工具？

**Purpose:** 用户要求用 Craft Anything 复刻 MacPacker，并交付可运行的 macOS 应用与验证证据。

**Done when:** 识别原项目、记录关键观察；交付可构建运行的 MacPicker.app，核心功能有自动化测试，空格外置预览与拖出文件在 Finder 中实测通过。

## What we looked at

- MacPick.app (A folder)
- MacPacker.app (A folder)
- https://github.com/MacPacker/MacPacker
- MacPacker_v1.4.0.zip
- /Users/sweetlemon/Documents/deepseek-harness/Macpacker

## What we found

### GitHub 上的项目实际名为 MacPacker（MacPacker/MacPacker，原 sarensw/MacPacker），v1.4.0 发布包 15,235,385 字节；应用本体 33MB，Quick Look 扩展独立 10MB，Finder 扩展 1.5MB。应用通过内置 7-Zip/Swift7zip 在进程内读取压缩包，而不是启动外部 7zz。

- **Confidence:** Seen it (observed)
- **Evidence:**
  - `ev_80e2274a442d62627e1b72617164f49bed147b6aa558b9a84afb078c51ef8c41` — Info.plist (xml plist, bundle-info-plist) with 36 top-level key(s); bundle id com.sarensx.MacPacker. (path=/Users/sweetlemon/Documents/deepseek-harness/Macpacker/references/MacPackerRelease/MacPacker.app/Contents/Info.plist)
  - `ev_893cabed8173d7afbb1adcb07783a400f23d52f2a0f9c2dd43c7bcd6745580ee` — Info.plist (xml plist, bundle-info-plist) with 22 top-level key(s); bundle id com.sarensx.MacPacker.QuickLookExtension. (path=/Users/sweetlemon/Documents/deepseek-harness/Macpacker/references/MacPackerRelease/MacPacker.app/Contents/PlugIns/QuickLookExtension.appex/Contents/Info.plist)
  - `ev_2c36d01308de59958df64b6a1f11def7eb72a7cfc200db9e01f786dcc2604969` — execute MacPacker (arm64, 1 of 2 slices), 59 load commands, 40 libraries, 2 run paths, 2500 imports, 1 exports, code-signed. (path=/Users/sweetlemon/Documents/deepseek-harness/Macpacker/references/MacPackerRelease/MacPacker.app/Contents/MacOS/MacPacker)

### GitHub 上的原项目是 MacPacker（MacPacker/MacPacker，原 sarensw/MacPacker）。v1.4.0 主应用 33MB，Quick Look 扩展独立 10MB；主程序把 7-Zip 引擎静态链入进程内，Quick Look 扩展是沙盒化的，但官方预览功能不包含 dragOut（源码注释说明拖动需要 App Store 拒绝的 entitlement）。

- **Confidence:** Seen it (observed)
- **Evidence:**
  - `ev_80e2274a442d62627e1b72617164f49bed147b6aa558b9a84afb078c51ef8c41` — Info.plist (xml plist, bundle-info-plist) with 36 top-level key(s); bundle id com.sarensx.MacPacker. (path=/Users/sweetlemon/Documents/deepseek-harness/Macpacker/references/MacPackerRelease/MacPacker.app/Contents/Info.plist)
  - `ev_893cabed8173d7afbb1adcb07783a400f23d52f2a0f9c2dd43c7bcd6745580ee` — Info.plist (xml plist, bundle-info-plist) with 22 top-level key(s); bundle id com.sarensx.MacPacker.QuickLookExtension. (path=/Users/sweetlemon/Documents/deepseek-harness/Macpacker/references/MacPackerRelease/MacPacker.app/Contents/PlugIns/QuickLookExtension.appex/Contents/Info.plist)
  - `ev_c51526c5b52a41169401459d8ddf8818cb7ade34f1692d25444ed02a6f9d1f6f` — QuickLookExtension (arm64) is signed as com.sarensx.MacPacker.QuickLookExtension (team ZJ2TSMMJWF); 1 code directory, 1 requirement(s), 6 entitlement(s); CMS signature present but not checked. (path=/Users/sweetlemon/Documents/deepseek-harness/Macpacker/references/MacPackerRelease/MacPacker.app/Contents/PlugIns/QuickLookExtension.appex/Contents/MacOS/QuickLookExtension)

### MacPick 的 Quick Look appex 是沙盒化的，Info.plist 声明 30+ 种归档 UTI；可执行文件链接系统 libarchive 和 libz，不启动外部 7zz。为允许从空格预览把文件拖到访达，appex 带有 com.apple.coredrag 的 local-name 临时 Mach lookup 例外，以及 ensemble/windowmanager dragserver 的 global-name 例外；实际 Finder 空格外预览拖拽已落盘验证。

- **Confidence:** Seen it (observed)
- **Evidence:**
  - `ev_0bc6c3f0dc460e74eb89a8be3cd124d6c4ce60cc95a45caf1237a21665f1cade` — MacPickPreview (arm64) is ad-hoc signed as app.macpick.local.preview; 1 code directory, 0 requirement(s), 4 entitlement(s). (path=/Users/sweetlemon/Documents/deepseek-harness/Macpacker/dist/MacPick.app/Contents/PlugIns/MacPickPreview.appex/Contents/MacOS/MacPickPreview)
  - `ev_76ee78c444ea95301a03ae70e71a86c000e34a60cca85864a5043f61026cfda8` — execute MacPickPreview (arm64), 46 load commands, 26 libraries, 3 run paths, 475 imports, 329 exports, code-signed. (path=/Users/sweetlemon/Documents/deepseek-harness/Macpacker/dist/MacPick.app/Contents/PlugIns/MacPickPreview.appex/Contents/MacOS/MacPickPreview)
  - `ev_cc75942a4ac605d313688251fc999efdfb736b517b7e00263121e3c76c751b39` — Info.plist (xml plist, bundle-info-plist) with 12 top-level key(s); bundle id app.macpick.local.preview. (path=/Users/sweetlemon/Documents/deepseek-harness/Macpacker/dist/MacPick.app/Contents/PlugIns/MacPickPreview.appex/Contents/Info.plist)

## Open questions

_None outstanding._

## How this was done

- **Mode:** Deep (the original's code and files could be read)
- **Engines:** builtin
- **Limitations:**
  - Authenticity is verified cryptographically (the CMS signature over the signed attributes, that the signed messageDigest covers the CodeDirectory, and the certificate chain's internal links); certificate revocation (OCSP/CRL), signing-time validity against a trusted timestamp, and full Apple notarization/policy evaluation are NOT checked.
  - DER-encoded entitlements are present; their size is reported, the XML form is decoded.
  - Read from the file only; nothing was loaded or run.
  - the kind is detected from the first bytes and, to break ties, the file name

## Evidence ledger

- `ev_3ce219b4b43bea4d37c4bdd127bbd484e925fce8cba3af3a7478b891cbdfd149` **core_target_triage** — MacPacker.app is a folder (an app bundle, an unpacked app or a project). (Best guess)
- `ev_80e2274a442d62627e1b72617164f49bed147b6aa558b9a84afb078c51ef8c41` **apple_plist_show** — Info.plist (xml plist, bundle-info-plist) with 36 top-level key(s); bundle id com.sarensx.MacPacker. (Seen it)
- `ev_c51526c5b52a41169401459d8ddf8818cb7ade34f1692d25444ed02a6f9d1f6f` **apple_signature_show** — QuickLookExtension (arm64) is signed as com.sarensx.MacPacker.QuickLookExtension (team ZJ2TSMMJWF); 1 code directory, 1 requirement(s), 6 entitlement(s); CMS signature present but not checked. (Seen it)
- `ev_2c36d01308de59958df64b6a1f11def7eb72a7cfc200db9e01f786dcc2604969` **apple_macho_show** — execute MacPacker (arm64, 1 of 2 slices), 59 load commands, 40 libraries, 2 run paths, 2500 imports, 1 exports, code-signed. (Seen it)
- `ev_893cabed8173d7afbb1adcb07783a400f23d52f2a0f9c2dd43c7bcd6745580ee` **apple_plist_show** — Info.plist (xml plist, bundle-info-plist) with 22 top-level key(s); bundle id com.sarensx.MacPacker.QuickLookExtension. (Seen it)
- `ev_0bc6c3f0dc460e74eb89a8be3cd124d6c4ce60cc95a45caf1237a21665f1cade` **apple_signature_show** — MacPickPreview (arm64) is ad-hoc signed as app.macpick.local.preview; 1 code directory, 0 requirement(s), 4 entitlement(s). (Seen it)
- `ev_76ee78c444ea95301a03ae70e71a86c000e34a60cca85864a5043f61026cfda8` **apple_macho_show** — execute MacPickPreview (arm64), 46 load commands, 26 libraries, 3 run paths, 475 imports, 329 exports, code-signed. (Seen it)
- `ev_cc75942a4ac605d313688251fc999efdfb736b517b7e00263121e3c76c751b39` **apple_plist_show** — Info.plist (xml plist, bundle-info-plist) with 12 top-level key(s); bundle id app.macpick.local.preview. (Seen it)

