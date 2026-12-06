# 用 GitHub 云端打包 APK（不用装任何开发环境）

> 结论：可以，而且对你这种情况比本地打包省事得多。
> 编译在 GitHub 的服务器上跑，你电脑只需要一个浏览器 + git。
> 编译完 APK 会自动挂到一个固定下载链接上，手机点开就能装。

当前最新版是 **2.7.11**：[查看 Release 和 APK](https://github.com/xieyongyong/xinji/releases/tag/v2.7.11)。

---

## 一、为什么云构建更划算

| 项目 | 本地打包 | GitHub 云构建（本方案） |
|---|---|---|
| 装环境 | JDK 17 + Flutter SDK + Android Studio + SDK 命令行工具，约 10GB，1.5～2 小时，还要处理各种版本冲突 | **0 分钟，什么都不用装** |
| 下载依赖 | 国内拉 Gradle / Maven / ML Kit 经常卡住或超时 | GitHub 服务器在国外，直连 Google 仓库，通常 1～2 分钟拉完 |
| 每次打包 | 敲半小时命令 | **网页点一下按钮，等 8～12 分钟** |
| 出包位置 | 本地 `build/` 目录，还要手动传手机 | **固定网址，手机浏览器直接下** |
| 改代码后重新打包 | 重来一遍 | commit + push，自动开始编译 |
| 费用 | 免费 | 私有仓库每月 2000 分钟免费额度，每次约 10 分钟 → **约 200 次/月，用不完** |
| 换电脑 | 要重新装一遍环境 | 不需要，任何设备打开网页都能点 |

唯一的复杂点在第 1 步（把代码传上 GitHub），之后就一劳永逸了。

---

## 二、三条铁律（先看，能救命）

**1. 发布签名必须通过 Actions Secrets 配置**

公开或私有仓库均不应提交签名私钥和密码。当前仓库已按 [发布签名迁移](docs/signing-migration.md)
配置原有签名的 Actions Secrets；有仓库写权限的账号即可从任何电脑触发云端打包。
不要在 Actions 日志、聊天或代码仓库中发送或存放私钥、密码。

**2. 以后更新版本，绝对不要先卸载旧版**

新 APK **直接覆盖安装**，数据全在。一旦卸载，App 内部的数据库和原图全没了（本地存储的必然结果）。
这也是为什么签名文件必须固定：签名一换，Android 就拒绝覆盖安装，逼你卸载 → 数据丢光。

**3. 保留工程配置，保护原签名**

`android/app/build.gradle.kts`、`android/app/src/main/AndroidManifest.xml` 和
`android/app/src/main/kotlin/.../MainActivity.kt` 是项目配置，应保留在仓库中。
原签名 `android/app/keystore/xinji.jks` 与 `android/key.properties` 仅保存在可信的本机备份中，
已从 Git 跟踪中移除，不要提交或删除唯一备份。GitHub Actions 从仓库 Secrets 取回同一签名，
所以其他电脑只需有仓库写入权限即可触发云端打包，不必复制签名文件。

---

## 三、操作步骤

### 第 0 步：建一个空仓库

1. 打开 https://github.com/new
2. **Repository name** 填 `xinji`
3. 按需选择公开或私有仓库；应用内更新要求仓库可匿名访问
4. 不要勾「Add a README file」「Add .gitignore」「Choose a license」，保持空仓库
5. 点 **Create repository**

建完页面会显示一串命令，先放着，下面用。

### 第 1 步：把代码推上去

代码我已经在本地初始化好 git 并提交过了，你只需要两条命令（在 `xinji` 目录里执行）：

```bash
cd "C:/Users/yongyong.xie001/WorkBuddy/2026-11-14-17-11-53/xinji"

git remote add origin https://github.com/你的用户名/xinji.git
git branch -M main
git push -u origin main
```

> 执行 push 时会弹出一个浏览器窗口让你登录 GitHub 并授权，点同意就行，不用另外配 SSH 或 token。

如果刚才那两条不行（比如仓库名不叫 xinji），换成建仓库页面显示的那串地址即可。

### 第 2 步：点一下按钮开始编译

1. 打开 `https://github.com/你的用户名/xinji/actions`
2. 左边点 **打包 APK**
3. 右边点 **Run workflow** → 再点绿色的 **Run workflow**
4. 刷新页面，会出现一条正在跑的记录，点进去能看到每一步的实时日志

正常情况：**8～12 分钟** 跑完（第一次稍慢，因为要下载 Flutter SDK，约 10～15 分钟）。

最后一步名字叫「发布到 Release」，它不报错就说明 APK 已经生成并挂好了。

### 第 3 步：手机下载安装

编译完成后，手机浏览器直接打开这个链接（**不用登录 GitHub**）：

```
https://github.com/你的用户名/xinji/releases/latest/download/xinji.apk
```

这个链接**永远不会变**，下次打包完它自动指向新版本，建议直接存成手机书签。

点下载 → 打开文件 → 系统提示「出于安全考虑，禁止安装未知来源应用」→ 选择「**设置**」→ 允许该浏览器安装 → 返回继续安装。

装完桌面出现「薪迹」图标。

> 首次可设置指纹、PIN 和恢复答案。恢复答案不会在找回页面显示，只存加盐哈希，请妥善牢记。

---

## 四、以后改了代码怎么更新

```bash
git add -A
git commit -m "改了什么"
git push
```

推上去就会**自动**开始编译（workflow 里配了 push 触发）。
等十分钟，手机上点同一个书签链接下新版，**直接覆盖安装**（不要卸载），数据全在。

如果只是改文案不想等自动编译，也可以去 Actions 里手动点 Run workflow。

---

## 五、编译失败了怎么办

Actions 里点进失败的那条记录，找到**打红叉的那一步**，把日志复制给我。
常见几种我会提前说明：

| 日志里出现 | 原因 | 处理 |
|---|---|---|
| `Could not resolve com.google.mlkit:...` | ML Kit 依赖下载失败（少见，GitHub 网络通常没问题） | 重跑一次 |
| `requires compileSdk 35` / `Inconsistent JVM-target` | 某个依赖包升级后要求更高 SDK | 把日志给我，改两行 `build.gradle.kts` |
| `A problem occurred starting process 'command '.../sdkmanager''` | 缺 SDK platform | 一般 Flutter 会自动装，重跑即可 |
| `Execution failed for task ':app:processReleaseResources'` | 资源/图标问题 | 把日志给我 |
| `flutter pub get` 阶段失败（版本冲突） | 依赖版本要求冲突 | 把日志给我，我调 pubspec 的版本约束 |

静态检查中的错误和任何测试失败都会中断打包，防止带问题的版本自动发布。普通 lint 建议和 warning 仍会显示在日志中。

---

## 六、配置发布签名 Secrets

构建工作流已接入 Secrets。请按 [发布签名迁移指南](docs/signing-migration.md)
配置原有签名的四项凭据；也可使用指南中的 PowerShell 脚本自动配置。

不要生成新的签名替换已有签名，否则旧版无法覆盖升级。仓库停止跟踪签名材料，
不会自动撤回 Git 历史中已经公开的内容。

---

## 七、这套配置到底是什么（想改的时候看）

| 文件 | 作用 |
|---|---|
| `.github/workflows/build-apk.yml` | 编译流水线：拉代码 → 装 JDK 17 → 装 Flutter 3.29.3 → 补 Android 骨架 → 拉依赖 → 编译 → 上传 → 发 Release |
| `android/app/build.gradle.kts` | minSdk 29、包名 `com.xinji.payslip`、签名配置、关闭混淆 |
| `android/app/src/main/AndroidManifest.xml` | 应用名「薪迹」、生物识别权限、**故意不声明网络权限** |
| `android/app/src/main/kotlin/com/xinji/payslip/MainActivity.kt` | 继承 `FlutterFragmentActivity`，指纹解锁不崩的前提 |
| `android/key.properties` | 仅本地保留的签名密码与别名，不提交 |
| `android/app/keystore/xinji.jks` | 仅本地保留的原签名文件，不提交 |

两个容易踩的坑，配置里都已经处理好了，列出来免得你以后「优化」时踩回去：

1. **`MainActivity` 必须是 `FlutterFragmentActivity`**，写成默认的 `FlutterActivity` 会在调指纹时直接崩。
2. **Flutter 版本必须写死**（现在是 3.29.3）。Flutter 每个版本生成的 Android 模板（AGP/Gradle/Kotlin 版本）都不同，跟仓库里的 `build.gradle.kts` 对不上就会编译失败。想升级 Flutter，要连 `build.gradle.kts` 一起验。
