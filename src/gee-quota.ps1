#requires -Version 5.1
<#
  无参数打开桌面窗口。-Once 查询并记录两项额度，-History 和 -GeeHistory 读取各自历史。
  -ImportCsv 从旧 Colab CSV 导入记录。-Project 指定当前 Earth Engine 项目。
  -ConnectColab 启动单独的 Google 授权。-ColabOnly 仅查询并记录 Colab 余额。
  -RecordColab 12.34 -Rate 0 -Sessions 0 保存一次资源面板读数，-SelfTest 执行离线检查。
  -CreateShortcut 为当前用户建立带应用图标的桌面快捷方式。
  GEE 依赖本机 gcloud 用户 ADC，不另存登录凭据。Colab 属于账号，与 GEE 项目无关。
#>
param(
    [string]$Project,
    [switch]$GeeHistory,
    [switch]$Credits,
    [switch]$CreativeUsage,
    [switch]$ConnectGee,
    [string]$ImportCsv,
    [switch]$Once,
    [switch]$GeeOnly,
    [switch]$History,
    [switch]$ConnectColab,
    [switch]$ColabOnly,
    [ValidateRange(0, 1000000000)][decimal]$RecordColab,
    [ValidateRange(0, 1000000000)][decimal]$Rate,
    [ValidateRange(0, 1000000)][int]$Sessions,
    [datetimeoffset]$ObservedAt = [datetimeoffset]::Now,
    [switch]$SelfTest,
    [switch]$CreateShortcut,
    [string]$DataDirectory
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$pacific = [TimeZoneInfo]::FindSystemTimeZoneById('Pacific Standard Time')
$beijing = [TimeZoneInfo]::FindSystemTimeZoneById('China Standard Time')
$quotaHome = if ($DataDirectory) {
    $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($DataDirectory)
} else {
    Join-Path (Split-Path -Parent $PSScriptRoot) 'data'
}
$profilePath = Join-Path $quotaHome 'benefits.json'
function Read-QuotaProfile {
    if (!(Test-Path -LiteralPath $profilePath)) {
        return [pscustomobject]@{ warningPercent=10; warningDays=90; projects=@() }
    }
    try {
        $settings = Get-Content -LiteralPath $profilePath -Encoding UTF8 -Raw | ConvertFrom-Json
        if ($null -eq $settings.warningPercent) { $settings | Add-Member -NotePropertyName warningPercent -NotePropertyValue 10 -Force }
        if ($null -eq $settings.warningDays) { $settings | Add-Member -NotePropertyName warningDays -NotePropertyValue 90 -Force }
        $settings
    } catch { return $null }
}

$config = Read-QuotaProfile
if (!$Project) { $Project = @($config.projects)[0].id }
if (!$Project) { $Project = $env:GOOGLE_CLOUD_PROJECT }
if ($Project -and $Project -notmatch '^[a-z][a-z0-9-]{4,28}[a-z0-9]$') { throw '云项目 ID 格式不正确。' }
. (Join-Path $PSScriptRoot 'quota-history.ps1')
. (Join-Path $PSScriptRoot 'developer-credits.ps1')
. (Join-Path $PSScriptRoot 'creative-usage.ps1')
if ($CreativeUsage) { Read-CreativeUsage; return }
if ($Credits) { Read-DeveloperCredits; return }
if ($ImportCsv) { Import-ColabHistory $ImportCsv; return }
if ($History) { Read-ColabHistory; return }
if ($GeeHistory) { Read-GeeHistory; return }
function Update-ColabReading {
    $sample = & (Join-Path $PSScriptRoot 'colab-quota.ps1') -Connect:$ConnectColab
    if ($null -eq $sample.Balance) { throw 'Colab 未返回余额。' }
    $plan = Read-QuotaProfile
    if ($ConnectColab -and $sample.AccountHash -and !$plan.accountHash) {
        if (!$plan -and (Test-Path -LiteralPath $profilePath)) { throw '权益配置无法读取，已保留原文件。' }
        if (!$plan) { $plan = [pscustomobject]@{ warningPercent=10; warningDays=90; projects=@() } }
        $plan | Add-Member -NotePropertyName accountHash -NotePropertyValue $sample.AccountHash -Force
        [void][IO.Directory]::CreateDirectory($quotaHome)
        $plan | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $profilePath -Encoding UTF8
    }
    $linked = $sample.AccountHash -and $sample.AccountHash -eq $plan.accountHash
    if ($linked) {
        $record = Save-ColabReading $sample.Balance $sample.Rate $sample.Sessions $sample.ObservedAt 'Colab CLI' $sample.AccountHash
    } else {
        # 账号切换或暂时无法核验时，仍显示本次余额，避免混入原账号的历史。
        $record = [pscustomobject]@{
            ObservedCST = [TimeZoneInfo]::ConvertTime($sample.ObservedAt,$beijing).ToString('yyyy-MM-dd HH:mm:ss zzz')
            RemainingCU = $sample.Balance; CUPerHour = $sample.Rate; ActiveSessions = $sample.Sessions
        }
    }
    $record | Add-Member -NotePropertyName AccountHint -NotePropertyValue $sample.AccountHint
    $record | Add-Member -NotePropertyName AccountMatched -NotePropertyValue $linked -PassThru
}
if ($ConnectColab -or $ColabOnly) { Update-ColabReading; return }
if ($PSBoundParameters.ContainsKey('RecordColab')) {
    $hourly = if ($PSBoundParameters.ContainsKey('Rate')) { $Rate }
    $count = if ($PSBoundParameters.ContainsKey('Sessions')) { $Sessions }
    Save-ColabReading $RecordColab $hourly $count $ObservedAt 'Colab web'
    return
}

function Get-GeePeriod([datetime]$Utc) {
    $local = [TimeZoneInfo]::ConvertTimeFromUtc($Utc, $pacific)
    $first = [datetime]::new($local.Year, $local.Month, 1)
    [pscustomobject]@{
        Start = [TimeZoneInfo]::ConvertTimeToUtc($first, $pacific)
        Reset = [TimeZoneInfo]::ConvertTimeToUtc($first.AddMonths(1), $pacific)
    }
}

function Find-CloudCli {
    $locations = @(
        "$env:LOCALAPPDATA\GEE-Colab-Quota\google-cloud-sdk\bin\gcloud.cmd",
        "$env:LOCALAPPDATA\Google\Cloud SDK\google-cloud-sdk\bin\gcloud.cmd",
        "$env:ProgramFiles\Google\Cloud SDK\google-cloud-sdk\bin\gcloud.cmd",
        "${env:ProgramFiles(x86)}\Google\Cloud SDK\google-cloud-sdk\bin\gcloud.cmd"
    )
    foreach ($file in $locations) { if (Test-Path -LiteralPath $file -PathType Leaf) { return $file } }
    (Get-Command gcloud.cmd -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1).Source
}

function Connect-GeeAccount {
    $cli = Find-CloudCli
    if (!$cli) { throw '未找到 Google Cloud CLI，请先安装。' }
    # This runs only after the user chooses to sign in. Never log or copy the ADC.
    $login = Start-Process -FilePath $cli -ArgumentList 'auth application-default login --disable-quota-project' -WindowStyle Normal -PassThru
    try {
        while (!$login.HasExited) { Start-Sleep -Milliseconds 300 }
        if ($login.ExitCode -ne 0) { throw 'Google Cloud 登录未完成。' }
    } finally { $login.Dispose() }
}

function Get-GoogleHeaders {
    $path = Join-Path $env:APPDATA 'gcloud\application_default_credentials.json'
    if (!(Test-Path -LiteralPath $path)) { throw '缺少 Google 登录，请先执行 gcloud auth application-default login。' }
    try {
        $adc = Get-Content -LiteralPath $path -Encoding UTF8 -Raw | ConvertFrom-Json
        if ($adc.type -ne 'authorized_user') { throw 'ADC' }
        $token = Invoke-RestMethod -Uri 'https://oauth2.googleapis.com/token' -Method Post -Body @{
            grant_type = 'refresh_token'
            client_id = $adc.client_id
            client_secret = $adc.client_secret
            refresh_token = $adc.refresh_token
        } -MaximumRedirection 0 -TimeoutSec 15
        if (!$token.access_token) { throw 'OAuth' }
        @{ Authorization = "Bearer $($token.access_token)" }
    } catch {
        throw 'Google 登录刷新失败，请检查网络和本机 gcloud 用户授权。'
    }
}

function Get-GeeCounter($Headers, $Period, $Utc, $Kind) {
    # 月用量是 GAUGE，直接取本周期内最新的点。不可对各时刻累加。
    $filter = 'metric.type="serviceruntime.googleapis.com/quota/' + $Kind +
        '" AND resource.type="consumer_quota" AND resource.labels.project_id="' + $Project +
        '" AND resource.labels.location="global" AND resource.labels.service="earthengine.googleapis.com"' +
        ' AND metric.labels.quota_metric="earthengine.googleapis.com/monthly_eecu_usage_time"'
    $url = "https://monitoring.googleapis.com/v3/projects/$Project/timeSeries?view=FULL&pageSize=1" +
        "&filter=$([Uri]::EscapeDataString($filter))&interval.startTime=$($Period.Start.ToString('s'))Z" +
        "&interval.endTime=$($Utc.ToString('s'))Z"
    $series = Invoke-RestMethod -Uri $url -Headers $Headers -TimeoutSec 15 -MaximumRedirection 0
    if ($series.executionErrors) { throw 'Monitoring' }
    if ($series.timeSeries) {
        $point = $series.timeSeries[0].points[0]
        $stamp = ([datetimeoffset]$point.interval.endTime).UtcDateTime
        if ($stamp -ge $Period.Start -and $stamp -lt $Period.Reset -and $null -ne $point.value.int64Value) {
            [pscustomobject]@{ Seconds = [long]$point.value.int64Value; Utc = $stamp }
        }
    }
}

function Get-GeeLimit($Metrics, $Name) {
    $item = $Metrics | Where-Object metric -eq "earthengine.googleapis.com/$Name"
    $value = $item.consumerQuotaLimits.quotaBuckets.effectiveLimit
    if ($null -ne $value) { [long]$value }
}

function Get-GeeBalance($Limit, $Used) {
    if ($null -ne $Limit -and $Limit -gt 0 -and $Limit -ne [long]::MaxValue -and
        $null -ne $Used -and $Used -ge 0) {
        $left = [Math]::Max(0.0, [double]$Limit - $Used)
        [pscustomobject]@{ Hours = $left / 3600; Percent = 100 * $left / $Limit }
    }
}

function Get-GeeSnapshot {
    if (!$Project) { throw '请用 -Project 传入项目 ID，或在本机 benefits.json 中设置项目。' }
    $headers = Get-GoogleHeaders
    $hint = $null
    try {
        $user = Invoke-RestMethod -Uri 'https://www.googleapis.com/oauth2/v2/userinfo?fields=email' -Headers $headers -TimeoutSec 6 -MaximumRedirection 0
        if ($user.email -match '^(.)(?:[^@]*)@([^@]+)$') { $hint = $Matches[1] + '***@' + $Matches[2] }
    } catch { } # An ADC without userinfo.email may still read project quotas.
    $now = [datetime]::UtcNow
    $period = Get-GeePeriod $now
    $issues = @()
    $usage = $monthly = $daily = $assets = $null
    try {
        $usage = Get-GeeCounter $headers $period $now 'allocation/usage'
        if (!$usage) { $issues += '本月暂无用量记录，余量未知' }
    } catch { $issues += '用量读取失败，请检查网络或 Monitoring 权限' }

    try {
        $url = "https://serviceusage.googleapis.com/v1beta1/projects/$Project/services/earthengine.googleapis.com/consumerQuotaMetrics?view=FULL"
        $data = Invoke-RestMethod -Uri $url -Headers $headers -TimeoutSec 15 -MaximumRedirection 0
        $monthly = Get-GeeLimit $data.metrics 'monthly_eecu_usage_time'
        $daily = Get-GeeLimit $data.metrics 'daily_eecu_usage_time'
    } catch { $issues += '项目配额配置读取失败' }
    if ($null -eq $monthly) {
        try { $monthly = (Get-GeeCounter $headers $period $now 'limit').Seconds }
        catch { $issues += '月上限读取失败' }
    }

    try {
        $url = "https://earthengine.googleapis.com/v1/projects/$Project/assets?fields=quota"
        $eeHeaders = $headers + @{ 'x-goog-user-project' = $Project }
        $assets = (Invoke-RestMethod -Uri $url -Headers $eeHeaders -TimeoutSec 15 -MaximumRedirection 0).quota
        if (!$assets.maxSizeBytes -or !$assets.maxAssets) { throw 'FolderQuota' }
    } catch { $assets = $null; $issues += '资产额度读取失败' }

    $balance = Get-GeeBalance $monthly $usage.Seconds
    $snapshot = [pscustomobject]@{
        Project = $Project
        AccountHint = $hint
        CheckedUtc = [datetime]::UtcNow
        SampleUtc = $usage.Utc
        ResetUtc = $period.Reset
        UsedHours = $(if ($usage) { $usage.Seconds / 3600 })
        LimitHours = $(if ($null -ne $monthly -and $monthly -ne [long]::MaxValue) { $monthly / 3600 })
        RemainingHours = $balance.Hours
        RemainingPercent = $balance.Percent
        DailyLimitSeconds = $daily
        # Earth Engine 的 JSON 在空根目录省略零值；仅在配额对象存在时补零。
        StorageBytes = $(if ($assets) { [long]$assets.sizeBytes })
        StorageLimitBytes = $(if ($assets) { [long]$assets.maxSizeBytes })
        Assets = $(if ($assets) { [long]$assets.assetCount })
        AssetLimit = $(if ($assets) { [long]$assets.maxAssets })
        Notes = $issues -join '。'
    }
    try { Save-GeeReading $snapshot }
    catch { $snapshot.Notes += ' 本次读数未能写入本机数据库。' }
    $snapshot
}

if ($ConnectGee) { Connect-GeeAccount; Get-GeeSnapshot; return }
if ($GeeOnly) { Get-GeeSnapshot; return }
if ($Once) {
    $snapshot = [ordered]@{ Gee = $null; Colab = $null; GeeError = ''; ColabError = '' }
    try { $snapshot.Gee = Get-GeeSnapshot } catch { $snapshot.GeeError = $_.Exception.Message }
    try { $snapshot.Colab = Update-ColabReading } catch { $snapshot.ColabError = $_.Exception.Message }
    [pscustomobject]$snapshot
    return
}

function Get-QuotaExpiry($Date, $Today = [TimeZoneInfo]::ConvertTimeFromUtc([datetime]::UtcNow, $beijing).Date) {
    if (!$Date) { return }
    $deadline = [datetime]::MinValue
    if (![datetime]::TryParseExact($Date,'yyyy-MM-dd',[cultureinfo]::InvariantCulture,[Globalization.DateTimeStyles]::None,[ref]$deadline)) {
        return [pscustomobject]@{ Days=0; Date=$null }
    }
    $days = ($deadline - $Today).Days
    [pscustomobject]@{ Days=$days; Date=$Date }
}

function Test-QuotaLow($Available, $Full, $Threshold) {
    return ($null -ne $Available -and $Full -gt 0 -and $Available * 100 -le $Full * $Threshold)
}

if ($SelfTest) {
    & (Join-Path $PSScriptRoot 'colab-quota.ps1') -SelfTest
    $winter = Get-GeePeriod ([datetimeoffset]'2026-12-31T23:59:59Z').UtcDateTime
    $summer = Get-GeePeriod ([datetimeoffset]'2026-07-01T06:59:59Z').UtcDateTime
    if ($winter.Reset.ToString('s') -ne '2027-01-01T08:00:00' -or
        $summer.Reset.ToString('s') -ne '2026-07-01T07:00:00') { throw 'Pacific month boundary' }
    $test = Get-GeeBalance 360000 90000
    if ($test.Hours -ne 75 -or $test.Percent -ne 75 -or
        (Get-GeeBalance 360000 360001).Hours -ne 0 -or
        (Get-GeeBalance 360000 0).Percent -ne 100 -or
        (Get-GeeBalance 360000 $null) -or (Get-GeeBalance ([long]::MaxValue) 0)) { throw 'Quota math' }
    $today = [datetime]'2024-03-01'
    if ((Get-QuotaExpiry '2024-03-15' $today).Days -ne 14 -or (Get-QuotaExpiry '2024-03-01' $today).Days -ne 0 -or
        (Get-QuotaExpiry '2024-02-29' $today).Days -ne -1 -or !(Test-QuotaLow 5 50 10) -or
        (Test-QuotaLow 6 50 10) -or (Test-QuotaLow $null 50 10)) { throw 'Warning thresholds' }
    'PASS  Pacific month, quota math, expiry and low-balance thresholds'
}
$entry = $PSCommandPath
. (Join-Path $PSScriptRoot 'gee-quota-desktop.ps1')
