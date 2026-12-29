# ==============================================================================
# HIWONDER · Windows 一键环境配置工具（参考鱼香 ROS 交互菜单风格）
#
# 一行命令启动：
#   国内 Gitee : irm https://gitee.com/hiwonder_official/hiwonder-install/raw/master/install.ps1 | iex
#   海外 GitHub: irm https://raw.githubusercontent.com/Hiwonder/hiwonder-install/main/install.ps1 | iex
# ==============================================================================
$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$EnvRoot = Join-Path $env:USERPROFILE ".hiwonder\envs"
if (-not (Test-Path $EnvRoot)) {
    New-Item -ItemType Directory -Path $EnvRoot -Force | Out-Null
}

$EnvPaths = @{
    "rl"     = Join-Path $EnvRoot "rl_py312"
    "dl"     = Join-Path $EnvRoot "dl_py312"
    "opencv" = Join-Path $EnvRoot "opencv_py312"
}
$LegacyDlPath = Join-Path $EnvRoot "dl_py311"

$Mirrors = @{
    "1" = @{ Name = "清华大学镜像源（推荐）"; Url = "https://pypi.tuna.tsinghua.edu.cn/simple"; Host = "pypi.tuna.tsinghua.edu.cn" }
    "2" = @{ Name = "阿里云镜像源";         Url = "https://mirrors.aliyun.com/pypi/simple";     Host = "mirrors.aliyun.com" }
    "3" = @{ Name = "中科大镜像源";         Url = "https://pypi.mirrors.ustc.edu.cn/simple";    Host = "pypi.mirrors.ustc.edu.cn" }
    "4" = @{ Name = "PyPI 官方源";          Url = "https://pypi.org/simple";                    Host = "pypi.org" }
}
$CurrentMirror = $Mirrors["1"]

$PythonSpecs = @{
    "3.12" = @{ Full = "3.12.8";  WingetId = "Python.Python.3.12"; Folder = "Python312" }
    "3.11" = @{ Full = "3.11.9";  WingetId = "Python.Python.3.11"; Folder = "Python311" }
    "3.10" = @{ Full = "3.10.11"; WingetId = "Python.Python.3.10"; Folder = "Python310" }
}

# PS 5.1: under $ErrorActionPreference="Stop", native stderr redirected via 2>$null / 2>&1 becomes a terminating NativeCommandError.
function Invoke-Native {
    param([scriptblock]$Block, [switch]$MergeStderr)
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        if ($MergeStderr) { & $Block 2>&1 | ForEach-Object { "$_" } } else { & $Block 2>$null }
    } finally { $ErrorActionPreference = $prevEap }
}

# ------------------------------------------------------------------------------
# Python 检测与防重复安装
# ------------------------------------------------------------------------------
function Find-Python {
    param([string]$Ver = "3.12")
    $spec = $PythonSpecs[$Ver]
    $folder = if ($spec) { $spec.Folder } else { "Python312" }

    foreach ($cand in @(
        "C:\$folder\python.exe",
        (Join-Path $env:LOCALAPPDATA "Programs\Python\$folder\python.exe")
    )) {
        if (Test-Path $cand) { return $cand }
    }

    $pyLauncher = Get-Command py.exe -ErrorAction SilentlyContinue
    if ($pyLauncher) {
        $prevEap = $ErrorActionPreference
        $ErrorActionPreference = "Continue"
        $probe = & py.exe "-$Ver" -c "import sys; print(sys.executable)" 2>$null
        $ec = $LASTEXITCODE
        $ErrorActionPreference = $prevEap
        if ($ec -eq 0 -and $probe) { return ($probe | Select-Object -First 1).ToString().Trim() }
    }

    $uvCmd = Get-Command uv.exe -ErrorAction SilentlyContinue
    if ($uvCmd) {
        $prevEap = $ErrorActionPreference
        $ErrorActionPreference = "Continue"
        $uvPy = & uv.exe python find $Ver 2>$null
        $ec = $LASTEXITCODE
        $ErrorActionPreference = $prevEap
        if ($ec -eq 0 -and $uvPy -and (Test-Path ($uvPy | Select-Object -First 1).ToString().Trim())) {
            return ($uvPy | Select-Object -First 1).ToString().Trim()
        }
    }
    return $null
}

function Ensure-Python {
    param([string]$Ver = "3.12")
    $existing = Find-Python -Ver $Ver
    if ($existing) {
        $vStr = Invoke-Native { & $existing --version }
        Write-Host "  [已存在，跳过重复安装] $vStr -> $existing" -ForegroundColor Green
        return $existing
    }

    $spec = $PythonSpecs[$Ver]
    if (-not $spec) {
        Write-Host "  [错误] 不支持的版本: $Ver" -ForegroundColor Red
        return $null
    }

    Write-Host "  未检测到 Python $Ver，正在自动安装 Python $($spec.Full)..." -ForegroundColor Cyan
    $winget = Get-Command winget.exe -ErrorAction SilentlyContinue
    if ($winget) {
        Write-Host "  -> 优先使用 winget 安装 $($spec.WingetId)..." -ForegroundColor White
        & winget.exe install -e --id $spec.WingetId --accept-package-agreements --accept-source-agreements --silent
        $p = Find-Python -Ver $Ver
        if ($p) {
            Write-Host "  [OK] Python $($spec.Full) 安装完成: $p" -ForegroundColor Green
            return $p
        }
    }

    $exeName = "python-$($spec.Full)-amd64.exe"
    $installer = Join-Path $env:TEMP $exeName
    $urls = @(
        "https://mirrors.huaweicloud.com/python/$($spec.Full)/$exeName",
        "https://www.python.org/ftp/python/$($spec.Full)/$exeName"
    )
    $downloaded = $false
    foreach ($u in $urls) {
        try {
            Write-Host "  -> 下载安装包: $u" -ForegroundColor White
            Invoke-WebRequest -Uri $u -OutFile $installer -UseBasicParsing -TimeoutSec 180
            $downloaded = $true
            break
        } catch {
            Write-Host "  -> 当前源不可用，切换备用源..." -ForegroundColor Yellow
        }
    }
    if (-not $downloaded) {
        Write-Host "  [错误] 下载失败，请检查网络或代理设置后重试。" -ForegroundColor Red
        return $null
    }

    Write-Host "  -> 静默安装中（自动配置 PATH）..." -ForegroundColor White
    Start-Process -FilePath $installer -ArgumentList "/quiet InstallAllUsers=0 PrependPath=1 Include_test=0" -Wait
    $p = Find-Python -Ver $Ver
    if ($p) {
        Write-Host "  [OK] Python $($spec.Full) 安装成功: $p" -ForegroundColor Green
        return $p
    }
    Write-Host "  [提示] 安装完成，请重新打开 PowerShell 后再次运行本工具。" -ForegroundColor Yellow
    return $null
}

# ------------------------------------------------------------------------------
# 重复环境与包版本检测（防止重复下载或版本错配）
# ------------------------------------------------------------------------------
function Check-ExistingEnv {
    param(
        [string]$EnvName,
        [string]$EnvDir,
        [string]$ExpectedPyPrefix,
        [string]$ProbePythonCode
    )
    $vpy = Join-Path $EnvDir "Scripts\python.exe"
    if (-not (Test-Path $vpy)) { return "create" }

    Write-Host ""
    Write-Host "  [检测到已有环境] $EnvName" -ForegroundColor Yellow
    $pyVer = Invoke-Native { & $vpy -c "import sys; print(sys.version.split()[0])" }
    $pyMatch = ($pyVer -and $pyVer.StartsWith($ExpectedPyPrefix))
    if ($pyMatch) {
        Write-Host "  Python 版本 : $pyVer (符合要求 $ExpectedPyPrefix.x)" -ForegroundColor Green
    } else {
        Write-Host "  Python 版本 : $pyVer (与目标版本 $ExpectedPyPrefix.x 不一致，建议重建！)" -ForegroundColor Red
    }

    $pkgReport = (Invoke-Native -MergeStderr { & $vpy -c $ProbePythonCode }) -join "`n"
    Write-Host "  已装依赖检测: $pkgReport" -ForegroundColor White
    Write-Host ""
    Write-Host "  该环境已存在，请选择处理方式：" -ForegroundColor Cyan
    Write-Host "    [1] 跳过安装（保留现有环境，不重复下载）" -ForegroundColor Green
    Write-Host "    [2] 增量修复（保留环境，仅补齐缺失或修正版本不符的包）"
    Write-Host "    [3] 删除并彻底重建干净环境"
    $ans = Read-Host "  请选择 [默认 1]"
    if ([string]::IsNullOrWhiteSpace($ans)) { $ans = "1" }
    switch ($ans.Trim()) {
        "1" { Write-Host "  -> 已跳过，保留现有环境。" -ForegroundColor Green; return "skip" }
        "2" { return "repair" }
        "3" {
            Remove-Item -Recurse -Force $EnvDir
            Write-Host "  -> 已清理旧环境，准备重新安装..." -ForegroundColor Yellow
            return "create"
        }
        default { return "skip" }
    }
}

function Detect-NvidiaCudaTag {
    $nv = Get-Command nvidia-smi.exe -ErrorAction SilentlyContinue
    if (-not $nv) { return $null }
    $out = (Invoke-Native { & nvidia-smi.exe }) -join "`n"
    if ($LASTEXITCODE -ne 0 -or -not $out) { return $null }
    if ($out -match "CUDA Version:\s*(\d+)\.(\d+)") {
        $maj = [int]$Matches[1]; $min = [int]$Matches[2]
        if ($maj -ge 13) { return "cu132" }
        if ($maj -eq 12 -and $min -ge 8) { return "cu128" }
        if ($maj -eq 12 -and $min -ge 6) { return "cu126" }
        if ($maj -eq 12) { return "cu124" }
        return "cu118"
    }
    return "cu124"
}

function Ensure-VCRedist {
    $vc140 = Join-Path $env:SystemRoot "System32\vcruntime140_1.dll"
    $msvcp = Join-Path $env:SystemRoot "System32\msvcp140.dll"
    if ((Test-Path $vc140) -and (Test-Path $msvcp)) {
        Write-Host "  [已存在，跳过] Visual C++ 2015-2022 运行库" -ForegroundColor Green
        return $true
    }

    Write-Host "  未检测到 Visual C++ 2015-2022 运行库（PyTorch 依赖此组件，缺失会导致 WinError 126 c10.dll），正在尝试自动安装..." -ForegroundColor Cyan
    $winget = Get-Command winget.exe -ErrorAction SilentlyContinue
    if ($winget) {
        try {
            & winget.exe install -e --id Microsoft.VCRedist.2015+.x64 --accept-package-agreements --accept-source-agreements --silent
        } catch {
            Write-Host "  -> winget 安装异常，尝试直接下载官方安装包..." -ForegroundColor Yellow
        }
    }

    if (-not ((Test-Path $vc140) -and (Test-Path $msvcp))) {
        $installer = Join-Path $env:TEMP "vc_redist.x64.exe"
        try {
            Invoke-WebRequest -Uri "https://aka.ms/vs/17/release/vc_redist.x64.exe" -OutFile $installer -UseBasicParsing -TimeoutSec 180
            Start-Process -FilePath $installer -ArgumentList "/install /quiet /norestart" -Wait
        } catch {
            Write-Host "  -> 自动下载或安装 VC++ 运行库失败：$($_.Exception.Message)" -ForegroundColor Yellow
        }
    }

    if ((Test-Path $vc140) -and (Test-Path $msvcp)) {
        Write-Host "  [OK] Visual C++ 2015-2022 运行库就绪" -ForegroundColor Green
        return $true
    }

    Write-Host "  [提示] 请以管理员身份手动安装 https://aka.ms/vs/17/release/vc_redist.x64.exe 后重试" -ForegroundColor Yellow
    return $false
}

function Apply-Mirror {
    param([hashtable]$MirrorObj)
    $script:CurrentMirror = $MirrorObj
    $py = Find-Python -Ver "3.12"
    if (-not $py) { $py = Find-Python -Ver "3.11" }
    if (-not $py) { $py = Find-Python -Ver "3.10" }

    if ($py) {
        $curPip = Invoke-Native { & $py -m pip config get global.index-url }
        $curPipFirst = $curPip | Select-Object -First 1
        if ($curPipFirst -and "$curPipFirst".Trim() -eq $MirrorObj.Url) {
            Write-Host "  [已配置，无需重复切换] 当前 pip 已是 $($MirrorObj.Name)" -ForegroundColor Green
            return
        }
    }

    if ($MirrorObj.Url -eq "https://pypi.org/simple") {
        if ($py) {
            Invoke-Native { & $py -m pip config unset global.index-url } | Out-Null
            Invoke-Native { & $py -m pip config unset global.trusted-host } | Out-Null
        }
        [Environment]::SetEnvironmentVariable("UV_DEFAULT_INDEX", $null, "User")
        Write-Host "  [OK] 已恢复 pip / uv 官方源。" -ForegroundColor Green
    } else {
        if ($py) {
            & $py -m pip config set global.index-url $MirrorObj.Url | Out-Null
            & $py -m pip config set global.trusted-host $MirrorObj.Host | Out-Null
        }
        [Environment]::SetEnvironmentVariable("UV_DEFAULT_INDEX", $MirrorObj.Url, "User")
        $env:UV_DEFAULT_INDEX = $MirrorObj.Url
        Write-Host "  [OK] 已将 pip 与 uv 全局镜像源切换为: $($MirrorObj.Name)" -ForegroundColor Green
    }
}

# ------------------------------------------------------------------------------
# 各功能模块子菜单
# ------------------------------------------------------------------------------
function Menu-Python {
    Write-Host ""
    Write-Host "---------------- [1] Python 多版本管理 ----------------" -ForegroundColor Cyan
    Write-Host "  [1] 安装 Python 3.12（强化学习 / 深度学习视觉 / OpenCV / WonderDuck / MicroDuck）" -ForegroundColor Green
    Write-Host "  [2] 安装 Python 3.11（Isaac Sim 5.x / 老项目兼容）"
    Write-Host "  [3] 安装 Python 3.10（Isaac Sim 4.5 / 老项目兼容）"
    Write-Host "  [4] 查看本机已安装的 Python 版本"
    Write-Host "  [0] 返回主菜单"
    $c = Read-Host "请选择"
    switch ($c.Trim()) {
        "1" { Ensure-Python -Ver "3.12" | Out-Null }
        "2" { Ensure-Python -Ver "3.11" | Out-Null }
        "3" { Ensure-Python -Ver "3.10" | Out-Null }
        "4" {
            Write-Host ""
            foreach ($v in @("3.12", "3.11", "3.10")) {
                $p = Find-Python -Ver $v
                if ($p) {
                    $vStr = Invoke-Native { & $p --version }
                    Write-Host "  [已安装] $vStr -> $p" -ForegroundColor Green
                } else {
                    Write-Host "  [未安装] Python $v" -ForegroundColor DarkGray
                }
            }
        }
    }
}

function Menu-Mirror {
    Write-Host ""
    Write-Host "------------------ [2] 一键切换国内镜像源 ------------------" -ForegroundColor Cyan
    Write-Host "  当前镜像: $($CurrentMirror.Name)"
    Write-Host "  [1] 清华大学镜像源（推荐）" -ForegroundColor Green
    Write-Host "  [2] 阿里云镜像源"
    Write-Host "  [3] 中科大镜像源"
    Write-Host "  [4] 恢复 PyPI 官方源"
    Write-Host "  [0] 返回主菜单"
    $c = Read-Host "请选择 [默认 1]"
    if ([string]::IsNullOrWhiteSpace($c)) { $c = "1" }
    if ($Mirrors.ContainsKey($c.Trim())) {
        Apply-Mirror -MirrorObj $Mirrors[$c.Trim()]
    }
}

function Menu-RL {
    $dir = $EnvPaths["rl"]
    $vpy = Join-Path $dir "Scripts\python.exe"
    Write-Host ""
    Write-Host "-------- [3] 强化学习与 MuJoCo 仿真环境（Python 3.12） --------" -ForegroundColor Cyan
    Write-Host "  核心依赖 : Python 3.12 + PyTorch + MuJoCo + Gymnasium + Stable-Baselines3"
    Write-Host "  [1] 一键自动安装（自动识别 NVIDIA GPU / CPU）" -ForegroundColor Green
    Write-Host "  [2] 强制安装 GPU 版（CUDA）"
    Write-Host "  [3] 强制安装 CPU 版"
    Write-Host "  [4] 安装 uv 包管理器"
    Write-Host "  [0] 返回主菜单"
    $c = Read-Host "请选择 [默认 1]"
    if ([string]::IsNullOrWhiteSpace($c)) { $c = "1" }
    if ($c.Trim() -eq "0") { return }

    $py = Ensure-Python -Ver "3.12"
    if (-not $py) { return }
    Apply-Mirror -MirrorObj $CurrentMirror

    if ($c.Trim() -eq "4") {
        $hasUv = Get-Command uv.exe -ErrorAction SilentlyContinue
        if ($hasUv) {
            $uvVer = Invoke-Native { & uv.exe --version }
            Write-Host "  [已存在，跳过重复安装] $uvVer" -ForegroundColor Green
            return
        }
        & $py -m pip install -i $CurrentMirror.Url --upgrade uv
        Write-Host "  [OK] uv 安装完成。" -ForegroundColor Green
        return
    }

    $probe = "import importlib, importlib.util; res=[]; [res.append(f'{p}='+getattr(importlib.import_module(m),'__version__','ok')) if importlib.util.find_spec(m) else res.append(f'{p}=缺失') for p,m in [('torch','torch'),('mujoco','mujoco'),('gymnasium','gymnasium'),('sb3','stable_baselines3')]]; print(' | '.join(res))"
    $act = Check-ExistingEnv -EnvName "强化学习 (Python 3.12)" -EnvDir $dir -ExpectedPyPrefix "3.12" -ProbePythonCode $probe
    if ($act -eq "skip") { return }

    if (-not (Test-Path $vpy)) { & $py -m venv $dir }
    & $vpy -m pip install --upgrade pip -i $CurrentMirror.Url
    Ensure-VCRedist | Out-Null

    $mode = switch ($c.Trim()) { "2" { "gpu" } "3" { "cpu" } default { "auto" } }
    $cudaTag = if ($mode -eq "cpu") { $null } elseif ($mode -eq "gpu") { "cu124" } else { Detect-NvidiaCudaTag }
    if ($cudaTag) {
        $idxTag = if ($cudaTag -eq "cu132") { "cu128" } else { $cudaTag }
        Write-Host "  -> 安装 PyTorch GPU 版 ($idxTag)..." -ForegroundColor Green
        & $vpy -m pip install torch --index-url "https://download.pytorch.org/whl/$idxTag"
    } else {
        Write-Host "  -> 安装 PyTorch CPU 版..." -ForegroundColor Yellow
        & $vpy -m pip install torch --index-url https://download.pytorch.org/whl/cpu
    }
    & $vpy -m pip install -i $CurrentMirror.Url mujoco gymnasium stable-baselines3 numpy matplotlib pillow imageio pyserial
    & $vpy -c "import torch, mujoco, gymnasium, stable_baselines3; print('[OK] 强化学习环境就绪 | PyTorch:', torch.__version__, '| CUDA:', torch.cuda.is_available(), '| MuJoCo:', mujoco.__version__)"
}

function Menu-DeepLearning {
    $dir = $EnvPaths["dl"]
    $vpy = Join-Path $dir "Scripts\python.exe"
    Write-Host ""
    Write-Host "---------- [4] 深度学习视觉环境（Python 3.12） ----------" -ForegroundColor Cyan
    Write-Host "  锁定规格 : Python 3.12 + torch==2.7.1/2.13.0 + ultralytics==8.4.182 + OpenCV"
    Write-Host "  [1] 一键自动安装（自动识别 CUDA 11.8/12.6/12.8/13.2 或 CPU）" -ForegroundColor Green
    Write-Host "  [0] 返回主菜单"
    $c = Read-Host "请选择 [默认 1]"
    if ([string]::IsNullOrWhiteSpace($c)) { $c = "1" }
    if ($c.Trim() -ne "1") { return }

    $py = Ensure-Python -Ver "3.12"
    if (-not $py) { return }
    Apply-Mirror -MirrorObj $CurrentMirror

    $probe = "import importlib, importlib.util; res=[]; [res.append(f'{p}='+getattr(importlib.import_module(m),'__version__','ok')) if importlib.util.find_spec(m) else res.append(f'{p}=缺失') for p,m in [('torch','torch'),('torchvision','torchvision'),('ultralytics','ultralytics'),('cv2','cv2')]]; print(' | '.join(res))"
    $act = Check-ExistingEnv -EnvName "深度学习视觉 (Python 3.12)" -EnvDir $dir -ExpectedPyPrefix "3.12" -ProbePythonCode $probe
    if ($act -eq "skip") { return }

    if (-not (Test-Path $vpy)) { & $py -m venv $dir }
    & $vpy -m pip install --upgrade pip -i $CurrentMirror.Url
    Ensure-VCRedist | Out-Null

    $tag = Detect-NvidiaCudaTag
    if ($tag -eq "cu132") {
        Write-Host "  -> CUDA 13.x: 安装 torch==2.13.0 torchvision==0.28.0 (cu132)" -ForegroundColor Green
        & $vpy -m pip install torch==2.13.0 torchvision==0.28.0 --index-url https://download.pytorch.org/whl/cu132
    } elseif ($tag) {
        $dlTag = if ($tag -in @("cu118", "cu126", "cu128")) { $tag } else { "cu126" }
        Write-Host "  -> NVIDIA GPU: 安装 torch==2.7.1 torchvision==0.22.1 ($dlTag)" -ForegroundColor Green
        & $vpy -m pip install torch==2.7.1 torchvision==0.22.1 --index-url "https://download.pytorch.org/whl/$dlTag"
    } else {
        Write-Host "  -> 安装 CPU 版 torch==2.7.1 torchvision==0.22.1" -ForegroundColor Yellow
        & $vpy -m pip install torch==2.7.1 torchvision==0.22.1 --index-url https://download.pytorch.org/whl/cpu
    }
    & $vpy -m pip install -i $CurrentMirror.Url ultralytics==8.4.182 opencv-python numpy matplotlib pillow
    & $vpy -c "import torch, torchvision, ultralytics, cv2; print('[OK] 深度学习环境就绪 | PyTorch:', torch.__version__, '| CUDA:', torch.cuda.is_available(), '| Ultralytics:', ultralytics.__version__, '| OpenCV:', cv2.__version__)"
}

function Menu-OpenCV {
    $dir = $EnvPaths["opencv"]
    $vpy = Join-Path $dir "Scripts\python.exe"
    Write-Host ""
    Write-Host "---------- [5] OpenCV 机器视觉环境（Python 3.12） ----------" -ForegroundColor Cyan
    Write-Host "  固定版本 : Python 3.12 + opencv-python + opencv-contrib-python + numpy + matplotlib"
    Write-Host "  [1] 一键安装 OpenCV 独立环境" -ForegroundColor Green
    Write-Host "  [0] 返回主菜单"
    $c = Read-Host "请选择 [默认 1]"
    if ([string]::IsNullOrWhiteSpace($c)) { $c = "1" }
    if ($c.Trim() -ne "1") { return }

    $py = Ensure-Python -Ver "3.12"
    if (-not $py) { return }
    Apply-Mirror -MirrorObj $CurrentMirror

    $probe = "import importlib, importlib.util; res=[]; [res.append(f'{p}='+getattr(importlib.import_module(m),'__version__','ok')) if importlib.util.find_spec(m) else res.append(f'{p}=缺失') for p,m in [('cv2','cv2'),('numpy','numpy'),('matplotlib','matplotlib')]]; print(' | '.join(res))"
    $act = Check-ExistingEnv -EnvName "OpenCV 机器视觉 (Python 3.12)" -EnvDir $dir -ExpectedPyPrefix "3.12" -ProbePythonCode $probe
    if ($act -eq "skip") { return }

    if (-not (Test-Path $vpy)) { & $py -m venv $dir }
    & $vpy -m pip install --upgrade pip -i $CurrentMirror.Url
    & $vpy -m pip install -i $CurrentMirror.Url opencv-python opencv-contrib-python numpy matplotlib pillow
    & $vpy -c "import cv2, numpy; print('[OK] OpenCV 环境就绪 | Python 3.12 | cv2:', cv2.__version__, '| numpy:', numpy.__version__)"
}

function Menu-ROS2 {
    Write-Host ""
    Write-Host "-------------- [6] ROS 2 Humble 开发环境 --------------" -ForegroundColor Cyan
    Write-Host "  目标版本 : ROS 2 Humble Hawksbill (Ubuntu 22.04 LTS · 清华源)"
    Write-Host "  [1] 检测并安装 WSL2 + Ubuntu 22.04（已装则自动跳过）" -ForegroundColor Green
    Write-Host "  [2] 显示 Ubuntu 22.04 清华源一键安装 ROS 2 Humble 命令"
    Write-Host "  [0] 返回主菜单"
    $c = Read-Host "请选择"
    switch ($c.Trim()) {
        "1" {
            $wsl = Get-Command wsl.exe -ErrorAction SilentlyContinue
            if ($wsl) {
                $list = (Invoke-Native { & wsl.exe -l -q }) -join "`n"
                if ($list -match "Ubuntu-22\.04") {
                    Write-Host "  [已存在，跳过重复安装] 本机 WSL2 已安装 Ubuntu-22.04。" -ForegroundColor Green
                    return
                }
            }
            Write-Host "  -> 正在安装 WSL2 + Ubuntu 22.04（首次启用 WSL 后按提示重启电脑）..." -ForegroundColor Cyan
            & wsl.exe --install -d Ubuntu-22.04
        }
        "2" {
            Write-Host ""
            Write-Host "在 Ubuntu 22.04 终端中依次执行（清华源加速）：" -ForegroundColor Green
            Write-Host '  sudo apt update && sudo apt install -y curl gnupg lsb-release'
            Write-Host '  sudo curl -sSL https://raw.githubusercontent.com/ros/rosdistro/master/ros.key -o /usr/share/keyrings/ros-archive-keyring.gpg'
            Write-Host '  echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/ros-archive-keyring.gpg] https://mirrors.tuna.tsinghua.edu.cn/ros2/ubuntu $(. /etc/os-release && echo $UBUNTU_CODENAME) main" | sudo tee /etc/apt/sources.list.d/ros2.list > /dev/null'
            Write-Host '  sudo apt update && sudo apt install -y ros-humble-desktop python3-colcon-common-extensions'
            Write-Host '  echo "source /opt/ros/humble/setup.bash" >> ~/.bashrc && source ~/.bashrc'
        }
    }
}

function Menu-CheckAll {
    Write-Host ""
    Write-Host "---------------- [7] 已安装环境版本自检 ----------------" -ForegroundColor Cyan
    $cudaTag = Detect-NvidiaCudaTag
    if ($cudaTag) {
        Write-Host "  显卡状态 : 检测到 NVIDIA GPU ($cudaTag)" -ForegroundColor Green
    } else {
        Write-Host "  显卡状态 : 未检测到 NVIDIA 独显 (CPU 模式)" -ForegroundColor Yellow
    }

    $checks = @(
        @{ Key = "rl";     Name = "强化学习 (Python 3.12)"; Code = "import sys, torch, mujoco, gymnasium; print('OK | Py', sys.version.split()[0], '| torch', torch.__version__, '| CUDA', torch.cuda.is_available(), '| mujoco', mujoco.__version__)" },
        @{ Key = "dl";     Name = "深度学习 (Python 3.12)"; Code = "import sys, torch, ultralytics, cv2; print('OK | Py', sys.version.split()[0], '| torch', torch.__version__, '| CUDA', torch.cuda.is_available(), '| yolo', ultralytics.__version__, '| cv2', cv2.__version__)" },
        @{ Key = "opencv"; Name = "OpenCV   (Python 3.12)"; Code = "import sys, cv2, numpy; print('OK | Py', sys.version.split()[0], '| cv2', cv2.__version__, '| numpy', numpy.__version__)" }
    )
    foreach ($item in $checks) {
        $vpy = Join-Path $EnvPaths[$item.Key] "Scripts\python.exe"
        if (Test-Path $vpy) {
            $res = Invoke-Native -MergeStderr { & $vpy -c $item.Code }
            Write-Host "  [$($item.Name)] $($res -join ' ')" -ForegroundColor Green
        } else {
            Write-Host "  [$($item.Name)] 未安装" -ForegroundColor DarkGray
        }
    }
}

function Menu-Clean {
    Write-Host ""
    Write-Host "---------------- [8] 清理或重置独立环境 ----------------" -ForegroundColor Cyan
    Write-Host "  [1] 删除强化学习环境"
    Write-Host "  [2] 删除深度学习环境"
    Write-Host "  [3] 删除 OpenCV 环境"
    Write-Host "  [4] 清理 pip 本地下载缓存"
    Write-Host "  [0] 返回主菜单"
    $c = Read-Host "请选择"
    switch ($c.Trim()) {
        "1" { if (Test-Path $EnvPaths['rl'])     { Remove-Item -Recurse -Force $EnvPaths['rl'];     Write-Host "  [OK] 已删除强化学习环境" -ForegroundColor Green } }
        "2" {
            if (Test-Path $EnvPaths['dl']) { Remove-Item -Recurse -Force $EnvPaths['dl']; Write-Host "  [OK] 已删除深度学习环境" -ForegroundColor Green }
            if (Test-Path $LegacyDlPath)   { Remove-Item -Recurse -Force $LegacyDlPath;   Write-Host "  [OK] 已删除旧版 dl_py311 环境" -ForegroundColor Green }
        }
        "3" { if (Test-Path $EnvPaths['opencv']) { Remove-Item -Recurse -Force $EnvPaths['opencv']; Write-Host "  [OK] 已删除 OpenCV 环境" -ForegroundColor Green } }
        "4" {
            $py = Find-Python -Ver "3.12"; if (-not $py) { $py = Find-Python -Ver "3.11" }
            if ($py) { & $py -m pip cache purge }
        }
    }
}

# ------------------------------------------------------------------------------
# 主菜单
# ------------------------------------------------------------------------------
while ($true) {
    Write-Host ""
    Write-Host "================================================================" -ForegroundColor Cyan
    Write-Host "              HIWONDER · Windows 一键环境配置工具" -ForegroundColor Cyan
    Write-Host "================================================================" -ForegroundColor Cyan
    Write-Host "  当前镜像源 : $($CurrentMirror.Name)"
    Write-Host ""
    Write-Host "  [1] Python 多版本管理（3.12 / 3.11 / 3.10）"
    Write-Host "  [2] 一键切换国内镜像源（清华 / 阿里 / 中科大 / 官方源）"
    Write-Host "  [3] 强化学习与 MuJoCo 环境（Python 3.12 · 自动识别 GPU/CPU）" -ForegroundColor Green
    Write-Host "  [4] 深度学习视觉环境      （Python 3.12 · YOLO26）"
    Write-Host "  [5] OpenCV 机器视觉环境   （Python 3.12）"
    Write-Host "  [6] ROS 2 Humble 开发环境 （WSL2 Ubuntu 22.04）"
    Write-Host "  [7] 已安装环境版本自检"
    Write-Host "  [8] 清理或重置独立环境 / 缓存"
    Write-Host "  [0] 退出"
    Write-Host "================================================================" -ForegroundColor Cyan
    $choice = Read-Host "请输入功能编号并按回车"

    switch ($choice.Trim()) {
        "1" { Menu-Python }
        "2" { Menu-Mirror }
        "3" { Menu-RL }
        "4" { Menu-DeepLearning }
        "5" { Menu-OpenCV }
        "6" { Menu-ROS2 }
        "7" { Menu-CheckAll }
        "8" { Menu-Clean }
        "0" { Write-Host "已退出配置工具。"; break }
        default { Write-Host "请输入 0~8 之间的数字。" -ForegroundColor Yellow }
    }
    if ($choice.Trim() -eq "0") { break }
}
