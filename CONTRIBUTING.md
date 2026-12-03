# 贡献指南 / Contributing

## 中文

欢迎改进 Jingyan。提交问题时，请提供预期行为、实际行为、复现步骤以及系统和应用版本。
截图、日志和示例资源请先移除个人路径、项目内容、账号及凭据；优先使用人工构造的最小示例。

Python CLI 使用 Python 3.9 或更新版本，仅依赖标准库。macOS 应用使用系统框架，没有第三方
Swift 包依赖。编译需要包含 macOS 26 SDK 的 Xcode 26 或更新版本的工具链；这是编译要求，
应用的最低运行系统仍为 macOS 13。macOS 26 使用 Liquid Glass，较早系统使用兼容材质。

在仓库根目录执行离线检查：

```bash
bash tools/check.sh
```

构建并验证双架构应用和 DMG：

```bash
bash installer/macos/scripts/build-dmg.sh
bash installer/macos/Tests/Packaging/test_app_bundle.sh
shasum -a 256 dist/Jingyan-0.2.0-macOS-universal.dmg
```

构建需要本机 Python 3.9+，用于校验和解包 App 自带的两套 Python 3.12。首次构建默认从
[固定清单](installer/macos/scripts/python-runtime.json) 下载到
`.build/macos-installer/python-archives/`，每次使用都检查大小和 SHA-256。
可按清单中的文件名预填这三个归档，并设置 `JINGYAN_PYTHON_OFFLINE=1` 禁止运行时归档下载。
App 启动不下载 Python，也不依赖系统 Python。许可证和来源见
[第三方声明](installer/macos/THIRD_PARTY_NOTICES.md)。

构建固定使用本地临时签名，不执行公证或上传，也不读取 `SIGNING_IDENTITY`。
请勿提交证书、私钥、签名配置、个人经验库、生成产物或调试缓存。

提交改动时说明解决的问题和验证结果。文件导入、安装、替换和删除逻辑的改动应覆盖冲突、
失败后的状态以及原有内容保护。界面改动应检查中英文、最小窗口尺寸和键盘操作。
测试必须使用临时目录，不应依赖维护者的个人经验或其他本地项目。

代码、文档和图标位于同一个 MIT 许可仓库中；提交内容应有权按仓库许可证分发。
应用和部署后的 Jingyan Skill 都应保留 `LICENSE`。安全问题请先阅读 [SECURITY.md](SECURITY.md)。

## English

Contributions are welcome. For bug reports, include expected and actual behavior, reproduction steps,
and the OS and app versions. Remove personal paths, project content, accounts, and credentials from
screenshots, logs, and sample packages. Prefer a minimal synthetic example.

The CLI requires Python 3.9 or later and uses only the standard library. The macOS app uses system
frameworks without third-party Swift packages. Building requires an Xcode 26 or later toolchain with
the macOS 26 SDK; the app still runs on macOS 13 or later. macOS 26 uses Liquid Glass, while earlier
systems use fallback materials.

Run the offline checks from the repository root:

```bash
bash tools/check.sh
```

Build and verify the universal app and DMG:

```bash
bash installer/macos/scripts/build-dmg.sh
bash installer/macos/Tests/Packaging/test_app_bundle.sh
shasum -a 256 dist/Jingyan-0.2.0-macOS-universal.dmg
```

Builds also need Python 3.9+ to verify and unpack the app's two private Python 3.12 runtimes. The
first build downloads the [pinned archives](installer/macos/scripts/python-runtime.json) to
`.build/macos-installer/python-archives/`; size and SHA-256 are checked on every use. For offline
runtime preparation, prefill that cache using the three exact filenames and build with
`JINGYAN_PYTHON_OFFLINE=1`. The app does not download Python at launch or need system Python.
See [third-party notices](installer/macos/THIRD_PARTY_NOTICES.md) for provenance and licensing.

The build always uses local ad-hoc signing, ignores `SIGNING_IDENTITY`, and does not notarize or
upload anything. Do not commit certificates, private keys,
signing configuration, personal libraries, generated artifacts, or debug caches.

Describe the problem addressed and the verification performed. Changes to import, installation,
replacement, or deletion should cover conflicts, failure state, and preservation of existing data.
Check UI changes in both languages, at the minimum window size, and with keyboard navigation.
Tests must use temporary directories and must not depend on a maintainer's library or other projects.

Code, documentation, and icons are part of this MIT-licensed repository. Contributed material must be
redistributable under its license. Keep `LICENSE` in both the app and deployed Jingyan Skill copies.
Read [SECURITY.md](SECURITY.md) before reporting a security issue.
