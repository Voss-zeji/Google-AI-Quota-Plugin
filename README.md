# Google AI 查询插件

一个 Windows 托盘应用，用来查看 Earth Engine 项目算力、资产空间和 Colab 账号余额。打开后默认每两小时刷新一次，也可以手动刷新。关闭窗口后应用留在托盘，右键托盘图标可彻底退出。

<img src="results/preview.png" width="420" alt="使用虚构数据展示额度、存储和资格到期提醒">

## 快速开始

适用于带有 `winsqlite3.dll` 的 Windows 10 / 11 桌面系统，使用 Windows PowerShell 5.1 或 PowerShell 7 的 STA 模式。界面优先使用 Inter 和 Noto Sans SC。缺少字体时回退到 Segoe UI 和微软雅黑。字体无需单独安装。

以下命令在仓库根目录运行。先执行离线自检，再按需配置服务。两个服务可独立使用。

```powershell
powershell.exe -NoProfile -STA -File .\src\gee-quota.ps1 -SelfTest
```

### Earth Engine

1. 安装 [Google Cloud CLI](https://cloud.google.com/sdk/docs/install)，通过 `gcloud auth application-default login` 配置用户 ADC。已有有效 ADC 可直接复用。
2. 选择已注册 Earth Engine 且有权限读取 Monitoring 时间序列、Service Usage 配额和 Earth Engine 资产的项目。把下方示例 ID 换成自己的项目 ID。

```powershell
powershell.exe -NoProfile -STA -File .\src\gee-quota.ps1 -Project example-cloud-project
```

项目依次从 `-Project`、本机配置中的首个项目、`GOOGLE_CLOUD_PROJECT` 环境变量获取。月度用量取 Cloud Monitoring 最新的月度配额计数，配额上限优先取 Service Usage 的生效值。缺失数据用横线表示。非商业项目的月额度按太平洋时间重置，界面折算成北京时间。详见 [Earth Engine 非商业层级](https://developers.google.com/earth-engine/guides/noncommercial_tiers) 和 [Cloud Monitoring 配额指标](https://cloud.google.com/monitoring/alerts/using-quota-metrics)。

### Colab

使用 [Google 官方 Colab CLI](https://github.com/googlecolab/google-colab-cli)。本工具在 Windows 上实测过 CLI 0.8.1 的 `usage` 和 `whoami`，上游尚未正式支持 Windows。依赖 Python 3.12 或更高版本。已有 `colab.exe` 在 PATH 中时可跳过安装。若已安装 uv，可使用以下隔离安装方式。

```powershell
$cli = Join-Path $env:LOCALAPPDATA 'GEE-Colab-Quota\cli'
uv venv --python 3.12 $cli
uv pip install --python "$cli\Scripts\python.exe" google-colab-cli==0.8.1
powershell.exe -NoProfile -STA -File .\src\gee-quota.ps1 -ConnectColab
```

只在官方 CLI 窗口输入 Google 返回的授权码。程序不启动计算运行时。首次连接会把本机 CLI 账号的散列标识写入用户配置。若登录账号与配置不一致，界面显示本次余额并暂停写入原账号的历史。

### 本机配置和权益

配置文件为项目根目录下的 `data/benefits.json`。可参照[配置示例](benefits.example.json)在本机编辑。首次连接前可以把示例复制到此位置，已有配置时保留原来的 `accountHash`。更改项目列表后重启应用。

- `projects` 支持多个项目。按 [项目配置页](https://console.cloud.google.com/earth-engine/configuration) 填写 `tier`、`hours`、`partnerExpires` 和 `noncommercialExpires`。日期用 YYYY-MM-DD，未知值留空或填 null。
- 在核对套餐后填写 `plan`、`monthlyCU`、`storageTB`、`monthlySkills`、`monthlyCloudUSD`、`verified`。赠金记录 `credits` 每项包含 `month`、`amount`、`expires` 和 `status`。这些字段是本机核对记录，定时刷新只查询算力和资产用量。
- 低余额提醒默认阈值为 10%，资格预警为提前 90 天。Colab 按月配额计算阈值，余额可能高于月配额。

[Google 开发者计划赠金](https://me.developers.google.com/benefits)需要选择 Cloud 结算账号并应用，可抵扣符合条件的 Gemini API、AI Studio、Firebase 和 Google Maps API 等用量。Gemini API 预付费账号须先购买预付额度并保持正余额。应用只打开官方页面，领取和结算由用户确认。详见[赠金规则](https://developers.google.com/profile/help/benefits)和 [Gemini API 结算说明](https://ai.google.dev/gemini-api/docs/billing)。

## 数据与查询

查询记录保存在项目根目录下的 `data/usage.sqlite3`。数据库包含 `gee_readings` 和 `colab_readings` 两张表。GEE 按项目保存，Colab 按账号散列分隔。每次刷新记录一份快照，累计用量不能把不同快照相加。界面显示最近 100 条，命令行可查询完整记录。

旧版升级时，先从托盘退出应用，把原 `%LOCALAPPDATA%\GEE-Colab-Quota` 中的 `usage.sqlite3` 和 `benefits.json` 一起移到项目的 `data/`。可将原始 CSV 保留为 `data/colab-usage.csv`，已导入的记录无需再次导入。遇到同名文件请先核对并备份。Colab CLI 和 Google 登录凭据沿用原位置。

默认路径以脚本所在项目为准。从其他目录启动也会使用同一份数据。需要隔离测试时可传入 `-DataDirectory` 指定独立的数据目录。整个 `data/` 已被 Git 忽略。

```powershell
& .\src\gee-quota.ps1 -Once
& .\src\gee-quota.ps1 -History
& .\src\gee-quota.ps1 -GeeHistory -Project example-cloud-project
```

在绑定对应账号后，用 `-ImportCsv` 传入旧文件路径。支持的列是 `ObservedCST,RemainingCU,CUPerHour,ActiveSessions,Source`，时间格式为 `yyyy-MM-dd HH:mm:ss +08:00`。同一文件重复导入不会增加行数。导入失败时回滚，保留源文件。

数据库没有额外加密，含有项目 ID 和余额记录。请将数据库、个人配置、CLI 凭据、原始 CSV 和实际账号截图保留在本机。分享问题时用示例数据复现。

## 回归检查

```powershell
powershell.exe -NoProfile -STA -File .\tests\QuotaHistory.Tests.ps1
```

测试在独立的临时数据目录验证 SQLite 导入、回滚、账号与项目隔离、零值与缺失值、日期边界和桌面控件，不调用 Google 服务。
