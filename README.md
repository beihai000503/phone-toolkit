# phone-toolkit

给安卓手机做体检、清理和排雷的几个小工具。全部走 `adb`，不需要在手机上装任何东西。

写这些是因为一台小米 13（HyperOS / Android 17）待机掉电离谱，官方工具又只说「一切正常」，
于是一路拆到 `dumpsys` 那一层，顺手做成了能重复跑的东西。

## 里面有什么

| 脚本 | 干什么 | 依赖 |
|---|---|---|
| `find_phone.py` | 扫局域网，找出开着无线调试 / ADB 的手机 | Python 3 + adb |
| `app-scan.ps1` | 秒出本机全部 App 清单（包名 + 中文名，本地缓存） | PowerShell + adb |
| `hog-hunter.ps1` | 扒息屏耗电排行，标出「杀不掉」的进程 | PowerShell + adb |
| `pengpai-debloat.ps1` | 小米/澎湃系统预装 App 卸载（按名单，root 更稳） | PowerShell + adb + root |

`.cmd` 是双击启动器，跑完会停住等你按键。

## 前置

1. **adb**：装 [platform-tools](https://developer.android.com/tools/releases/platform-tools)，
   把目录加进 PATH，或者放到 `C:\platform-tools`。
2. **手机开调试**：设置 → 关于手机 → 连点版本号进开发者选项 → USB 调试。
   无线调试（Android 11+）也行，第一次要在手机里输一遍配对码。
3. **Windows PowerShell 5.1 或 7+**。

## 用法

### find_phone.py —— 找手机

```bash
python find_phone.py                 # 扫当前网段
python find_phone.py --connect       # 找到 5555 的设备顺手连上
python find_phone.py --no-arp        # 只看 adb，不扫网段
```

做三件事：问 adb 的 mDNS 有没有广播、扫网段 5555 端口、读 ARP 表列设备。真找到的会直接给 `adb connect` 命令。

### app-scan.ps1 —— App 清单

```powershell
.\app-scan.ps1              # 只列第三方
.\app-scan.ps1 -All         # 连系统包一起
.\app-scan.ps1 -FetchNames  # 慢：给没名字的补中文名（会拉 APK 解析）
```

为什么要缓存：Android 15 以后 `dumpsys package` 不再输 `applicationLabel`，
光问系统拿不到应用名，只能把 APK 拉下来用 `aapt2` 解析。所以第一次补完写进
`app-names.json`，之后就是 0.x 秒的事。

### hog-hunter.ps1 —— 息屏耗电猎手

```powershell
.\hog-hunter.ps1                # 快照
.\hog-hunter.ps1 -Sample 60     # 锁屏采样 60 秒，CPU 取平均
.\hog-hunter.ps1 -Kill          # 真杀一次，看它复不复活
```

数据来自 `dumpsys batterystats` 的息屏段、`dumpsys cpuinfo`、`deviceidle whitelist`。
「顽固」不是拍脑袋，是四类证据：

- **常驻**：`persistent=true`，system_server 会把它拉回来
- **白名单**：在 deviceidle 白名单里，省电策略管不到
- **前台服务**：挂着常驻通知，杀了也会被自己的服务拉活
- **唤醒锁**：拿着 partial wake lock，CPU 睡不下去

`-Kill` 会对第三方逐个 `am force-stop`，等 6 秒看 `pidof` 回不回来。

### pengpai-debloat.ps1 —— 预装清理

名单是按小米 13 / 澎湃 4 编的，**换机必须自己核对包名**。脚本里分三档：

- 复活监控：卸过、OTA 后可能爬回来的
- 待卸清单：确认可以走的
- 卡闸名单：`--user 0` 被系统拦，只报告，不动手

有 root 走 `su -c cmd package uninstall --user 0`，没 root 只做检测。

## 注意

- **卸载系统组件有风险**，名单是给特定机型特定版本用的，跑之前先看 `-ScanOnly` 的输出。
- 卸载走的是 `--user 0`，不是真删，`cmd package install-existing --user 0 <包名>` 能弄回来。
- 所有脚本只读 `dumpsys`，除了 `pengpai-debloat.ps1` 的卸载和 `hog-hunter.ps1 -Kill` 的测试，不会动你的手机。

## 许可

MIT
