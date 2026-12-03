# 安全说明 / Security

## 中文

当前项目尚未声明稳定版本的安全维护周期。使用前请检查当前源码及所用构建的发布说明。

Jingyan 应用直接操作本机文件，没有自有账号服务或遥测。可选的 Git 同步复用经验库的
`origin` 和本机 Git 认证；上传会发送待推送提交及其历史，不只是当前选中的经验。
请先检查目标仓库、提交内容及历史，再确认上传或启用自动上传。断开连接不会删除已经上传的数据。
应用更新检查会访问 GitHub，下载需要单独确认；当前 DMG 使用 ad-hoc 签名，未公证。

浏览、导入或安装 Skill 并不代表其中的脚本可信；在让 Agent 使用它之前，请检查清单、脚本及附件。
不要在经验包中保存密钥和个人资料。应用仅在本机缓存浏览的仓库，按需导入不等于部署给 Agent。

如果发现可利用的漏洞，请优先使用仓库平台提供的私密漏洞报告入口。该入口需要维护者在发布
仓库时启用；本项目目前没有公布单独的安全联系邮箱。若没有私密入口，请仅提交不含利用细节的
联系请求，待维护者提供私密渠道后再发送复现步骤。不要在公开 issue 中提交凭据或真实用户数据。

报告可包含受影响版本、系统版本、最小复现、预期与实际结果及影响范围。请使用临时目录和测试
数据复现，避免触及他人的文件。修复后的版本和已知限制应在对应发布说明中列出。

## English

The project has not yet declared a security support period for stable releases. Review the current
source and the release notes for the build you use.

The Jingyan app operates on local files and has no hosted account service or telemetry. Optional Git
sync reuses the library's `origin` and local Git authentication. A push uploads pending commits and
their history, not only the currently selected package. Review the destination, content, and history
before confirming a push or enabling automatic uploads. Disconnecting does not delete uploaded data.
App update checks contact GitHub; downloads require separate confirmation. Current DMGs are ad-hoc
signed and not notarized.

Browsing, importing, or installing a Skill does not establish trust in its scripts. Review manifests,
scripts, and attachments before asking an agent to use them. Keep credentials and personal information
out of resource packages. Browsed repositories are cached locally; importing does not deploy to agents.

Use the repository host's private vulnerability reporting feature when available. The maintainer must
enable it when publishing the repository; the project does not currently list a separate security
email address. If no private channel is available, send only a contact request without exploitation
details and wait for a private channel before sending a reproduction. Do not post credentials or real
user data in public issues.

Reports may include affected versions, OS version, a minimal reproduction, expected and observed
behavior, and impact. Reproduce issues using temporary directories and synthetic data, without
touching other people's files. Fixes and known limitations should appear in the relevant release notes.
