# 安全说明 / Security

## 中文

当前项目尚未声明稳定版本的安全维护周期。使用前请检查当前源码及所用构建的发布说明。

Jingyan 应用直接操作本机文件，没有账号、遥测或云同步功能。导入或安装 Skill 并不代表其中的
脚本可信；在让 Agent 使用它之前，请检查清单、脚本及附件。不要在经验包中保存密钥和个人资料。

如果发现可利用的漏洞，请优先使用仓库平台提供的私密漏洞报告入口。该入口需要维护者在发布
仓库时启用；本项目目前没有公布单独的安全联系邮箱。若没有私密入口，请仅提交不含利用细节的
联系请求，待维护者提供私密渠道后再发送复现步骤。不要在公开 issue 中提交凭据或真实用户数据。

报告可包含受影响版本、系统版本、最小复现、预期与实际结果及影响范围。请使用临时目录和测试
数据复现，避免触及他人的文件。修复后的版本和已知限制应在对应发布说明中列出。

## English

The project has not yet declared a security support period for stable releases. Review the current
source and the release notes for the build you use.

The Jingyan app operates on local files and has no accounts, telemetry, or cloud sync. Importing or
installing a Skill does not establish trust in its scripts. Review manifests, scripts, and attachments
before asking an agent to use them. Keep credentials and personal information out of resource packages.

Use the repository host's private vulnerability reporting feature when available. The maintainer must
enable it when publishing the repository; the project does not currently list a separate security
email address. If no private channel is available, send only a contact request without exploitation
details and wait for a private channel before sending a reproduction. Do not post credentials or real
user data in public issues.

Reports may include affected versions, OS version, a minimal reproduction, expected and observed
behavior, and impact. Reproduce issues using temporary directories and synthetic data, without
touching other people's files. Fixes and known limitations should appear in the relevant release notes.
