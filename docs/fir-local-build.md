# fir.im Local Build

本项目可以用一条命令在本机 Mac 上构建 iOS 包、导出 IPA、上传 fir.im，并生成二维码。

## 首次配置

复制本地配置文件：

```bash
cp admin/scripts/build-upload-firim.env.example admin/scripts/build-upload-firim.local.env
```

编辑 `admin/scripts/build-upload-firim.local.env`，填入 `FIR_TOKEN`。这个文件已被 `.gitignore` 忽略，不要提交 token。放在仓库根目录的 `.env.fir.local` 也会被读取，同样已被忽略。

Xcode 需要登录拥有该团队的 Apple ID，否则自动签名无法处理描述文件，归档会以 `No Accounts` 失败。

安装或放置 `go-fir-cli`：

```bash
# 推荐放到 PATH
chmod +x go-fir-cli
mv go-fir-cli /usr/local/bin/go-fir-cli
```

如果不放到 PATH，也可以放在 `build/tools/.../go-fir-cli`，脚本会自动查找。

## 日常发包

```bash
admin/scripts/build-upload-firim.sh --changelog "本次更新说明"
```

脚本会自动使用 `MapPlanPro.xcworkspace`，构建 `Release`，导出 `release-testing` 类型的 IPA，然后上传 fir.im。`release-testing` 就是原来的 `ad-hoc`，Xcode 27 已把旧名标记为弃用，传 `ad-hoc` 会被自动映射。

## 常用参数

```bash
# 只构建 IPA，不上传
admin/scripts/build-upload-firim.sh --skip-upload

# 指定更新说明
admin/scripts/build-upload-firim.sh --changelog "修复摄像头导入"

# 指定导出方式：release-testing（默认）、debugging、enterprise、app-store-connect
admin/scripts/build-upload-firim.sh --method app-store-connect

# 上传后自动打开二维码图片
admin/scripts/build-upload-firim.sh --open-qr

# 指定 go-fir-cli 路径
admin/scripts/build-upload-firim.sh --fir-cli ./build/tools/go-fir-cli-v0.0.12/go-fir-cli

# 构建前先 pod install
RUN_POD_INSTALL=1 admin/scripts/build-upload-firim.sh
```

## 输出位置

每次运行会创建一个时间戳目录：

```bash
build/fir/YYYYMMDD-HHMMSS/
```

常用产物：

- `export/MapPlanPro.ipa`
- `qr.png`
- `fir-upload-info.json`
- `logs/archive.log`
- `logs/export.log`
- `logs/fir-upload.log`
- `logs/pod-install.log`（仅在 `RUN_POD_INSTALL=1` 时产生）

## 排错

- 任一步失败时，脚本会打印失败的行号和日志目录。
- 工作区有未提交改动时，默认更新说明里的提交号会带 `-dirty` 后缀，例如 `Local build 20260916-095815 (ee47f6d-dirty)`。
- `Pods/Manifest.lock` 与 `Podfile.lock` 不一致时，脚本会在归档前提示先执行 `pod install`。
- 上传器没有给出安装地址时，脚本以非 0 退出，不再打印成功。

## 已验证记录

2026-09-16 本机验证通过：archive、export、go-fir-cli 上传、二维码生成均成功。
