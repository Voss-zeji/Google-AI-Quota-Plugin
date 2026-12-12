<h1 align="center">Google AI 查询插件</h1>

<p align="center">
  在 Windows 托盘查看 Earth Engine 项目额度和 Colab 算力余额。
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Windows-10%20%2F%2011-1665C0.png" alt="Windows 10 / 11">
  <img src="https://img.shields.io/badge/PowerShell-5.1%20%2F%207-384D77.png" alt="PowerShell 5.1 / 7">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-087E77.png" alt="MIT License"></a>
</p>

<p align="center">
  <strong>简体中文</strong> · <a href="README.en.md">English</a>
  &nbsp; · &nbsp; <a href="https://github.com/Voss-zeji/Google-AI-Quota-Plugin/archive/refs/heads/main.zip">下载 ZIP</a>
  &nbsp; · &nbsp; <a href="#快速开始">快速开始</a>
  &nbsp; · &nbsp; <a href="#数据与隐私">数据与隐私</a>
</p>

<table>
<tr>
<td width="43%" align="center">
<img src="results/preview.png" width="350" alt="使用虚构数据展示的额度概览">
</td>
<td valign="middle">

### 额度概览

在同一窗口查看每月剩余 EECU 小时、可用存储、资产数量和 Colab 余额。用量上报时间和下次重置时间分别显示。

### 用量记录

按项目或账号查看最近 100 条读数，完整历史保存在本机 SQLite 数据库。

### 账号权益

查看资格到期日、套餐和已记录的赠金。领取时前往 Google 官方页面确认。

### 切换语言

首次启动默认中文。点击右上角 **English**，或在托盘菜单中切换。窗口内也可按 <kbd>Ctrl</kbd> + <kbd>L</kbd>。点击 **中文** 可切回，重启后保留选择。

</td>
</tr>
</table>

## 快速开始

下载并解压 ZIP，在项目根目录打开 PowerShell。需要带有 `winsqlite3.dll` 的 Windows 10 或 11，以及 Windows PowerShell 5.1 或 PowerShell 7 的 STA 模式。界面使用 Inter 和 Noto Sans SC，缺少字体时自动回退。

**先运行离线自检**，无需登录 Google。

```powershell
powershell.exe -NoProfile -STA -File .\src\gee-quota.ps1 -SelfTest
```

两个服务可单独配置。完成其中一项后，运行以下命令打开窗口。

```powershell
powershell.exe -NoProfile -STA -File .\src\gee-quota.ps1
```

| 想做什么 | 如何操作 |
| --- | --- |
| 立即读取余额 | 点击「刷新」，或右键托盘图标选择「立即刷新」 |
| 关闭后继续更新 | 点击 × 收到托盘。默认每两小时刷新，可在窗口底部暂停 |
| 再次打开或彻底退出 | 左键点击托盘图标恢复窗口，右键选择「退出」结束进程 |
| 切换云项目 | 点击 Earth Engine 卡片上的项目 ID，选择已配置的项目 |
| 找到数据库 | 在「用量记录」页点击「查看本机 SQLite 数据库位置」 |

## 连接服务

### Earth Engine

1. 安装 [Google Cloud CLI](https://cloud.google.com/sdk/docs/install)，执行 `gcloud auth application-default login`。已有可用的用户 ADC 时可跳过登录。
2. 使用已注册 Earth Engine 的云项目。当前账号需要能读取 Cloud Monitoring 时间序列、Service Usage 配额和 Earth Engine 资产。
3. 把示例项目 ID 换成自己的 ID，直接启动。

```powershell
powershell.exe -NoProfile -STA -File .\src\gee-quota.ps1 -Project example-cloud-project
```

程序依次尝试 `-Project`、本机配置的首个项目、`GOOGLE_CLOUD_PROJECT` 环境变量。月用量取 Cloud Monitoring 最新的配额计数，上限优先使用 Service Usage 的生效值。横线表示数据缺失。非商业项目按太平洋时间重置，界面统一显示北京时间（UTC+8）。

[非商业配额层级](https://developers.google.com/earth-engine/guides/noncommercial_tiers) · [配额指标定义](https://cloud.google.com/monitoring/alerts/using-quota-metrics)

### Colab

本工具在 Windows 上验证了 [Google 官方 Colab CLI](https://github.com/googlecolab/google-colab-cli) 0.8.1 的 `usage` 和 `whoami`。上游尚未正式支持 Windows。CLI 要求 Python 3.12 或更高版本。

如果 PATH 中已有 `colab.exe`，可直接执行授权命令。否则先用 [uv](https://docs.astral.sh/uv/) 隔离安装。

```powershell
$cli = Join-Path $env:LOCALAPPDATA 'GEE-Colab-Quota\cli'
uv venv --python 3.12 $cli
uv pip install --python "$cli\Scripts\python.exe" google-colab-cli==0.8.1
```

```powershell
powershell.exe -NoProfile -STA -File .\src\gee-quota.ps1 -ConnectColab
```

只在官方 CLI 窗口输入 Google 授权码。查询不会启动计算运行时。首次连接会把账号散列标识保存到本机配置。若当前账号与配置不匹配，程序仍会显示余额，并暂停向原账号写入记录。

## 提醒与权益

低余额提醒默认在剩余 **10%** 时触发，资格预警默认提前 **90 天**。Colab 的阈值以月配额为基准，当前余额可能高于单月配额。

参照 [benefits.example.json](benefits.example.json) 编辑 `data/benefits.json`。首次连接前可以复制示例，已有配置时请保留 `accountHash`。改动项目列表后重启应用。

| 设置 | 填写内容 |
| --- | --- |
| `projects` | 根据 [Earth Engine 配置页](https://console.cloud.google.com/earth-engine/configuration) 填入 `id`、`tier`、`hours`、`partnerExpires`、`noncommercialExpires`。日期格式为 YYYY-MM-DD，未知值填 `null` |
| 套餐与核对时间 | `plan`、`monthlyCU`、`storageTB`、`monthlySkills`、`monthlyCloudUSD`、`verified` |
| `credits` | 每笔记录包括 `month`、`amount`、`expires`、`status` |
| 提醒阈值 | `warningPercent` 控制低余额百分比，`warningDays` 控制到期预警天数 |

**定时刷新只查询算力和资产。** 套餐、赠金状态和资格日期来自本机核对记录。可在 [Google 开发者计划](https://me.developers.google.com/benefits) 选择结算账号并应用赠金，抵扣符合条件的 Gemini API、AI Studio、Firebase 或 Google Maps API 用量。Gemini API 预付费账号须先购买预付额度并保持正余额。应用不会自动兑换或绑定账单。

[赠金规则](https://developers.google.com/profile/help/benefits) · [Gemini API 结算说明](https://ai.google.dev/gemini-api/docs/billing)

## 数据与隐私

| 文件 | 内容 |
| --- | --- |
| `data/usage.sqlite3` | `gee_readings` 按项目保存读数，`colab_readings` 按账号散列区分，`app_settings` 记录语言选择 |
| `data/benefits.json` | 本机账号标识、套餐、项目与提醒设置 |
| `data/colab-usage.csv` | 可选的旧版记录，导入后无需重复操作 |

路径相对于项目根目录。可通过 `-DataDirectory` 指定独立目录。整个 `data/` 已被 Git 忽略。数据库未额外加密，包含项目 ID 和使用记录。请勿公开真实配置、数据库、授权信息、原始 CSV 或账号截图。

<details>
<summary><strong>命令行查询与历史导入</strong></summary>

每次刷新保存一份快照。查看累计用量时应读取最新值，直接累加各行会重复计算。

```powershell
& .\src\gee-quota.ps1 -Once
& .\src\gee-quota.ps1 -History
& .\src\gee-quota.ps1 -GeeHistory -Project example-cloud-project
& .\src\gee-quota.ps1 -ImportCsv .\data\colab-usage.csv
```

导入前先绑定对应账号。支持的列为 `ObservedCST,RemainingCU,CUPerHour,ActiveSessions,Source`，时间格式为 `yyyy-MM-dd HH:mm:ss +08:00`。同一文件重复导入不会增加行数，导入失败时回滚并保留源文件。

</details>

<details>
<summary><strong>从旧版升级</strong></summary>

先从托盘退出应用。将原 `%LOCALAPPDATA%\GEE-Colab-Quota` 中的 `usage.sqlite3` 和 `benefits.json` 一起移到项目的 `data/`。遇到同名文件请先核对并备份。Colab CLI 和 Google 登录凭据沿用原位置。已使用项目数据目录的版本可直接重启，首次打开时自动创建语言偏好表。

</details>

<details>
<summary><strong>运行离线回归测试</strong></summary>

```powershell
powershell.exe -NoProfile -STA -File .\tests\QuotaHistory.Tests.ps1
```

测试在临时目录验证语言切换与持久化、托盘菜单、SQLite 导入与回滚、账号与项目隔离、日期边界和空值处理，不调用 Google 服务。

</details>

## 开源协议

[MIT License](LICENSE) · Copyright © 2026 [Voss-zeji](https://github.com/Voss-zeji)
