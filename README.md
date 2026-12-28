# HIWONDER · Windows 一键环境配置工具

独立于单门课程的通用一键环境配置脚本，支持自动检测已有 Python / 虚拟环境 / 包版本，避免重复安装。

## 一行命令启动

```powershell
# 国内（Gitee）
irm https://gitee.com/hiwonder_official/hiwonder-install/raw/master/install.ps1 | iex

# 海外（GitHub）
irm https://raw.githubusercontent.com/Hiwonder/hiwonder-install/main/install.ps1 | iex
```

本地测试可直接双击 `install.bat`。

## 重复检测与版本校验机制

- **Python 版本检测**：安装前自动扫描本机已安装的 `3.12 / 3.11 / 3.10`，若目标版本已存在直接跳过，不重复下载。
- **独立环境防重复与版本核对**：安装强化学习 / 深度学习 / OpenCV 前若检测到已有环境，会先打印当前 Python 版本与核心依赖包版本，并提示选择：`[1] 跳过保留` / `[2] 增量修复` / `[3] 删除重建`。
- **镜像源防重复**：检测到 `pip` 全局源已是目标镜像时自动跳过。
- **WSL2 Ubuntu 22.04 防重复**：安装 ROS 2 Humble 前先用 `wsl -l -q` 检查是否已有 `Ubuntu-22.04`，已存在则跳过。
