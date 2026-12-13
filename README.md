<h1 align="center">Gemini 会员查询</h1>

<p align="center">
  用 Windows 托盘和 Edge 一键同步六项 Google AI 额度，按需查询或定时更新。
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Windows-10%20%2F%2011-1665C0.png" alt="Windows 10 / 11">
  <img src="https://img.shields.io/badge/PowerShell-5.1%20%2F%207-384D77.png" alt="PowerShell 5.1 / 7">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-087E77.png" alt="MIT License"></a>
</p>

<p align="center">
  <a href="https://github.com/Voss-zeji/Google-AI-Quota-Plugin/releases/tag/v1.0.3">v1.0.3</a> &nbsp; · &nbsp; <strong>简体中文</strong> · <a href="README.en.md">English</a>
  &nbsp; · &nbsp; <a href="https://github.com/Voss-zeji/Google-AI-Quota-Plugin/archive/refs/tags/v1.0.3.zip">下载 v1.0.3 ZIP</a>
  &nbsp; · &nbsp; <a href="#快速开始">快速开始</a>
  &nbsp; · &nbsp; <a href="#连接-edge">连接 Edge</a>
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

从首条本机记录开始，一屏查看跨月热力图和累计消耗曲线。点选日期看详情，或切回最近 100 条原始读数。

### 账号权益

查看资格到期日、套餐及每笔赠金的剩余金额。领取后从 Edge 更新余额，同时保留手动核对入口。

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

GEE 和 Colab 可分别配置。运行下面的命令打开桌面应用。要查询全部六项，请继续完成 [Edge 设置](#连接-edge)。

```powershell
powershell.exe -NoProfile -STA -File .\src\gee-quota.ps1
```

**桌面快捷方式**（可选）  在当前目录运行以下命令即可生成带星芒图标的快捷方式。最小化时在任务栏恢复窗口，点击 × 后可从系统托盘恢复。

```powershell
powershell.exe -NoProfile -STA -File .\src\gee-quota.ps1 -CreateShortcut
```

| 想做什么 | 如何操作 |
| --- | --- |
| 立即读取余额 | 点击「全部同步」，或在托盘菜单选择「全部同步」 |
| 关闭后继续更新 | 点击 × 隐藏到系统托盘。取消勾选「自动刷新」可暂停后台查询 |
| 调整刷新间隔 | 底部输入 1 至 1440 的整数分钟数，按回车或点「应用」。默认 120 分钟，重启保留间隔和开关 |
| 登录或核对账号 | 打开「账号登录」，分别查看 Earth Engine、Colab 和浏览器的登录入口 |
| 再次打开或彻底退出 | 左键点击托盘图标恢复窗口，右键选择「退出」结束进程 |
| 切换云项目 | 点击 Earth Engine 卡片上的项目 ID，选择已配置的项目 |
| 找到数据库 | 在「用量记录 → 原始读数」点击「查看本机 SQLite 数据库位置」 |

## 连接 Edge

<table><tr>
<td width="42%"><img src="results/accounts.png" alt="使用虚构数据演示账号页的四项 Edge 网页同步状态"></td>
<td valign="middle">

### 一次查询六项

**Earth Engine** 和 **Colab** 使用本机官方授权。**Gemini、Flow、NotebookLM 和开发者赠金** 使用 Edge 当前的 Google 登录。需要同时运行桌面应用和已加载扩展的 Edge 配置文件。

点 **全部同步**、托盘同名菜单或扩展图标即可查询。窗口底部显示本轮成功数，**账号登录 → Edge 网页同步** 列出各项结果。预览图均使用示例数据。

### 何时会刷新

桌面启动时查询一次。之后按底部设定的间隔更新，默认每 120 分钟。点 × 后留在托盘继续运行。暂停自动刷新仍可主动查询。

</td></tr></table>

1. 在 **账号登录** 验证 Colab，确保 Edge 中四个网页默认打开同一 Google 账号。如果还没配置官方工具，请参考下方的 [Earth Engine](#earth-engine) 和 [Colab](#colab)。
2. 从托盘退出旧版应用。在项目根目录运行下面的安装命令。脚本使用 Windows 自带的 .NET Framework 编译器，在当前用户下注册[本地消息主机](https://learn.microsoft.com/en-us/microsoft-edge/extensions/developer-guide/native-messaging)。不用管理员权限。

```powershell
powershell.exe -NoProfile -File .\src\install-edge.ps1
```

3. 在已登录的 Edge 配置文件打开 `edge://extensions`，启用「开发人员模式」，点击「加载解压缩的扩展」，选择 **`src\edge-extension` 整个目录**。检查权限后确认。只在一个配置文件中加载，保留该目录。[微软图解](https://learn.microsoft.com/en-us/microsoft-edge/extensions/getting-started/extension-sideloading)
4. 打开桌面应用。扩展每分钟尝试恢复断开的本机连接，点扩展图标也可立即连接。看到 **Edge 已连接** 后点击 **全部同步**，检查页脚的 **6/6**。

每轮会短暂打开四个后台标签页。扩展只处理本轮新建的页面，切到某个查询页会中止该页的读取并保留这个标签。NotebookLM 只会打开「设置 → 用量」。扩展不会领取赠金、修改结算设置、创建内容或启动计算任务。

| 遇到的情况 | 处理方法 |
| --- | --- |
| Edge 未连接或图标显示 ! | 检查本机应用、扩展和安装目录，点扩展图标重连。GEE 和 Colab 仍可独立查询。 |
| 账号不符、请核对登录 | 在已加载扩展的 Edge 中分别打开下方官网，确认当前账号与绑定的 Colab 账号一致。 |
| 页面不可用、读数不完整、超时 | 检查网络和四个站点的访问权限。页面变动或无法识别时保留原读数，支持下方的手动同步。 |

升级时从托盘退出应用，保留 `data/`，重新运行安装命令，在 Edge 扩展页点「重新加载」。移动目录前先运行 `powershell.exe -NoProfile -File .\src\install-edge.ps1 -Uninstall` 取消本机注册，再从 Edge 中移除扩展。卸载不会删除数据库。

## 用量趋势与每日热力图

在 **用量记录** 中切换 Earth Engine 和 Colab。曲线从当前项目或账号的第一条本机记录开始，首个数值只作起点。

热力图从首日一直排到最新记录日。两周内用日期条直接对比，超过两周后每列是一周，从星期一排到星期日。月份和年份标在顶部，整段记录自动适配窗口。悬停或点选格子可查日期和用量，选中后还能查看查询次数和有效差值段数。

| 服务 | 计算方式 |
| --- | --- |
| Earth Engine | 累计同一配额周期的已用 EECU 小时增量。跳过相同上报点，月度重置和计数下调后重新起算。 |
| Colab | 累计相邻余额的降幅。充值或到账增加的余额不算消耗，点数过期也可能造成下降。 |

以北京时间的查询日期归档，跨日差值记在后一次查询日。间隔超过 24 小时的读数之间不推算。颜色越深代表该服务的观测消耗越多，最浅色表示零消耗，白格表示没有可比较的读数。记录范围外不填充数据。

<table><tr>
<td width="50%"><img src="results/activity.png" alt="虚构数据展示六个月连续热力图和累计用量"></td>
<td width="50%"><img src="results/creative.png" alt="模拟数据的 Flow、Gemini 和 NotebookLM 剩余额度"></td>
</tr></table>

## 创作与研究

连接 Edge 后，点 **全部同步** 即可更新三张卡片。需要手动核对时，在对应官网复制完整用量面板，点卡片上的 **手动**，检查预览并确认。官网链接通过默认浏览器打开。

| 卡片 | 在哪里查询 | 可用数据 |
| --- | --- | --- |
| [Google Flow](https://flow.google.com/) | 选择「查看用量」，在 [Flow 活动记录](https://one.google.com/ai/activity?utm_source=flow&utm_medium=web&utm_campaign=flow_ai_credits_page) 全选并复制 | Flow 余额包含当日剩余点数，通用 AI 点数单独显示。单个视频的点数开销随生成设置变化。[官方说明](https://support.google.com/flow/answer/16526234) |
| [Gemini](https://gemini.google.com/app) | 复制[用量限额](https://gemini.google.com/usage)中的当前用量和每周限额 | 余量按已用百分比换算。图片、视频和音乐生成消耗的算力各不相同，剩余百分比无法直接换算成可生成的次数。[官方说明](https://support.google.com/gemini/answer/16275805) |
| [NotebookLM / Gemini Notebook](https://notebook.google.com/) | 右上角「设置 → 用量」，复制弹窗中的当前用量和每周限额 | 单独显示该产品的剩余百分比和重置时间。[官方说明](https://support.google.com/gemininotebook/answer/17670842) |

仅在点击手动同步按钮时读取剪贴板，网页原文不入库。数据按绑定账号隔离。卡片显示上次同步时间，重置时间按浏览器使用北京时间解析。余额触及本机提醒阈值时会标记，Gemini 和 Notebook 到达重置时间后会提示重新同步。Flow 在北京时间跨日后提示核对，这只是本机对旧快照的提醒，实际点数以官网为准。

## 登录与连接

打开 **账号登录** 查看连接状态和脱敏邮箱。Earth Engine、Colab 和开发者权益页使用独立登录。插件不会读取浏览器 Cookie，也不会要求在插件里填写密码或授权码。

- **Earth Engine** 使用 Google Cloud CLI 的用户 ADC。点击「重新登录」并确认后，会更新本机 ADC，也会影响使用同一 ADC 的其他程序。未找到 gcloud 时可通过安装入口获取 CLI。
- **Colab** 的「登录 / 验证」会启动官方 CLI。已有登录会被验证，缺少登录时按官方窗口提示授权。
- **Edge 网页同步** 的「权益网页登录」打开官方权益页。请确认使用与本机 Colab 绑定相同的 Google 账号。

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

## 领取后同步赠金

1. 打开 **账号权益 → 查看 / 领取**，核对 Google 账号，等待官网的月度赠金卡片加载完毕。领取需要在 Google 页面选择结算账号并确认。
2. 领取后点 **全部同步** 或等待下一次定时更新，检查月份、剩余金额、到期日及同步时间。可到 [Cloud Billing](https://console.cloud.google.com/billing/credits) 复核。
3. 手动方式仍可用。在[开发者计划权益页](https://me.developers.google.com/benefits)按 <kbd>Ctrl</kbd> + <kbd>A</kbd>、<kbd>Ctrl</kbd> + <kbd>C</kbd>，回到「账号权益」点 **手动同步**，核对预览后保存。

余额是上次成功同步的快照。支持中英文月度美元赠金卡片。按绑定账号和月份更新，同一个月不会重复累计。已过期、待领取的赠金不计入可用金额。已应用的卡片未显示余额时，自动同步保留原记录。

## 提醒与权益

低余额提醒默认在剩余 **10%** 时触发，资格预警默认提前 **90 天**。Colab 的阈值以月配额为基准，当前余额可能高于单月配额。

参照 [benefits.example.json](benefits.example.json) 编辑 `data/benefits.json`。首次连接前可以复制示例，已有配置时请保留 `accountHash`。改动项目列表后重启应用。

| 设置 | 填写内容 |
| --- | --- |
| `projects` | 根据 [Earth Engine 配置页](https://console.cloud.google.com/earth-engine/configuration) 填入 `id`、`tier`、`hours`、`partnerExpires`、`noncommercialExpires`。日期格式为 YYYY-MM-DD，未知值填 `null` |
| 套餐与核对时间 | `plan`、`monthlyCU`、`storageTB`、`monthlySkills`、`monthlyCloudUSD`、`verified` |
| `credits` | 每笔记录包括 `month`、`amount`、`expires`、`status` |
| 提醒阈值 | `warningPercent` 控制低余额百分比，`warningDays` 控制到期预警天数 |

套餐和资格日期来自本机配置，已同步的赠金优先使用 SQLite 记录。可在 [Google 开发者计划](https://me.developers.google.com/benefits) 选择结算账号并应用赠金，抵扣符合条件的 Gemini API、AI Studio、Firebase 或 Google Maps API 用量。Gemini API 预付费账号须先购买预付额度并保持正余额。应用不会自动兑换或绑定账单。

[赠金规则](https://developers.google.com/profile/help/benefits) · [Gemini API 结算说明](https://ai.google.dev/gemini-api/docs/billing)

## 数据与隐私

扩展仅获准访问 `gemini.google.com`、`one.google.com`、`notebook.google.com` 和 `me.developers.google.com`。它在页面内将当前账号与本机绑定账号做一次性散列比对，只回传额度字段、状态和时间。浏览器通过本机消息主机与当前 Windows 用户的命名管道通信。扩展不申请 Cookie、剪贴板、历史记录或调试权限，不上传数据到第三方服务。手动模式仅由桌面端在你按下按钮后读取剪贴板。

| 文件 | 内容 |
| --- | --- |
| `data/usage.sqlite3` | `gee_readings` 按项目保存读数，`colab_readings` 按账号散列区分，`creative_usage` 保存创作与研究页的用量快照，`developer_credits` 保存每月赠金状态与余额，`app_settings` 记录语言、刷新间隔及开关 |
| `data/edge/` | 本机编译的通信程序和包含安装路径的主机清单，仅用于 Edge 连接 |
| `data/benefits.json` | 本机账号标识、套餐、项目与提醒设置 |
| `data/colab-usage.csv` | 可选的旧版记录，导入后无需重复操作 |
| `data/gemini-membership.ico` | 创建 Windows 快捷方式时生成的多尺寸图标缓存，可用 `-CreateShortcut` 重新生成 |

路径相对于项目根目录。可通过 `-DataDirectory` 指定独立目录。整个 `data/` 已被 Git 忽略。数据库未额外加密，包含项目 ID 和使用记录。请勿公开真实配置、数据库、授权信息、原始 CSV 或账号截图。

<details>
<summary><strong>命令行查询与历史导入</strong></summary>

`-Once` 只查询 GEE 和 Colab。`-Credits` 和 `-CreativeUsage` 读取已保存的快照。六项联动由桌面应用负责。查看累计用量时应读取最新值，直接累加各行会重复计算。

```powershell
& .\src\gee-quota.ps1 -Once
& .\src\gee-quota.ps1 -Credits
& .\src\gee-quota.ps1 -CreativeUsage
& .\src\gee-quota.ps1 -History
& .\src\gee-quota.ps1 -GeeHistory -Project example-cloud-project
& .\src\gee-quota.ps1 -ImportCsv .\data\colab-usage.csv
```

导入前先绑定对应账号。支持的列为 `ObservedCST,RemainingCU,CUPerHour,ActiveSessions,Source`，时间格式为 `yyyy-MM-dd HH:mm:ss +08:00`。同一文件重复导入不会增加行数，导入失败时回滚并保留源文件。

</details>

<details>
<summary><strong>从旧版升级</strong></summary>

先从托盘退出应用。将原 `%LOCALAPPDATA%\GEE-Colab-Quota` 中的 `usage.sqlite3` 和 `benefits.json` 一起移到项目的 `data/`。遇到同名文件请先核对并备份。Colab CLI 和 Google 登录凭据沿用原位置。已使用项目数据目录的版本可直接重启，首次打开时自动补齐设置和赠金表，原有记录保留。

</details>

<details>
<summary><strong>运行离线回归测试</strong></summary>

```powershell
powershell.exe -NoProfile -STA -File .\tests\QuotaHistory.Tests.ps1
powershell.exe -NoProfile -STA -File .\tests\EdgeBridge.Tests.ps1
node --test .\tests\edge-extension.test.js
```

扩展测试使用 Node.js 22，无需安装 npm 包。测试在临时目录验证 Edge 消息收发、账号比对、定时触发、页面字段提取、连续热力图、跨年与闰日、任务栏与托盘图标、双语切换、用量解析、账号隔离及 SQLite 读写。测试不调用 Google 服务。

</details>

## 开源协议

[MIT License](LICENSE) · Copyright © 2026 [Voss-zeji](https://github.com/Voss-zeji)
