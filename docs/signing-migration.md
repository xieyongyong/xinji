# 发布签名迁移

发布使用原有签名，以便旧版覆盖升级。不要生成新密钥，不要卸载已有应用。

## 本地文件

`android/key.properties` 和 `android/app/keystore/xinji.jks` 已停止版本跟踪，
并加入 `.gitignore`；当前电脑上的原文件仍保留，可继续用于本地构建。
请在可信的位置另存一份原签名备份。

## GitHub Actions

推送此次变更、触发发版之前，仓库 Actions Secrets 必须存在以下四项：

| 名称 | 内容 |
|---|---|
| `KEYSTORE_B64` | 原 JKS 文件内容的 Base64 |
| `KEYSTORE_PASSWORD` | 原 `key.properties` 的 `storePassword` |
| `KEY_ALIAS` | 原 `key.properties` 的 `keyAlias` |
| `KEY_PASSWORD` | 原 `key.properties` 的 `keyPassword` |

如果电脑已安装并登录 GitHub CLI，仓库所有者可在项目目录执行：

```powershell
pwsh -File .\tool\configure-signing-secrets.ps1 -Repository xieyongyong/xinji
```

脚本从当前电脑的原签名读取值，通过标准输入写入仓库 Secrets，
不打印密码、不生成明文凭据文件，也不会修改本地签名。
未安装 GitHub CLI 时，可在 GitHub 仓库的 Settings → Secrets and variables →
Actions 手动填写四项。不要把密码、Base64 或签名文件提交到代码仓库。

CI 在临时目录还原签名，只在编译时注入密码，结束时删除临时签名。
缺失任何一项时停止发版；Release 构建不会回退到 debug 签名。
静态检查中的错误和任何测试失败也会阻止发布。

## 已公开的历史材料

停止跟踪和删除文档中的密码不会从已有 Git 历史、克隆或下载副本中撤回密钥。
本次不重写远端历史，也不更换签名，避免破坏已有安装的升级路径。
需要单独评估历史清理、分发渠道及签名轮换方案。
