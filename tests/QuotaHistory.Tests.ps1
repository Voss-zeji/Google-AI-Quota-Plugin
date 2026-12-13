#requires -Version 5.1
# Offline regression checks. No Google requests or production database access.
$ErrorActionPreference = 'Stop'
$entry = Join-Path $PSScriptRoot '..\src\gee-quota.ps1'
$oldProject = $env:GOOGLE_CLOUD_PROJECT
$root = Join-Path ([IO.Path]::GetTempPath()) ('quota-test-' + [guid]::NewGuid().ToString('N'))
$testHome = Join-Path $root 'data'
$oldCsv = Join-Path $root 'old.csv'
[void][IO.Directory]::CreateDirectory($root)
try {
    $env:GOOGLE_CLOUD_PROJECT = $null
    . $entry -SelfTest -DataDirectory $testHome
    if ($quotaHome -ne $testHome) { throw 'Test data directory was not isolated' }
    if (Test-Path -LiteralPath $historyPath) { throw 'Initialization should be offline' }
    if ((Get-QuotaLanguage) -ne 'zh') { throw 'Default language' }
    foreach ($key in $catalog.Labels.Keys) {
        $pair = $catalog.Labels[$key]
        if ($pair.Count -ne 2 -or !$pair[0] -or !$pair[1]) { throw "Missing translation for $key" }
    }
    foreach ($match in [regex]::Matches($layout, 'DynamicResource Text\.(\w+)')) {
        if (!$catalog.Labels.ContainsKey($match.Groups[1].Value)) { throw "Missing WPF resource $match" }
    }
    $csv = @(
        'ObservedCST,RemainingCU,CUPerHour,ActiveSessions,Source'
        "2024-03-01 08:00:00 +08:00,1.25,0,0,Demo's 读数"
        '2024-03-01 08:00:00 +08:00,0,,,manual'
    )
    $csv | Set-Content -LiteralPath $oldCsv -Encoding UTF8
    $first = & $entry -DataDirectory $testHome -ImportCsv $oldCsv
    $second = & $entry -DataDirectory $testHome -ImportCsv $oldCsv
    $rows = @(& $entry -DataDirectory $testHome -History)
    if ($first.Imported -ne 2 -or $second.Imported -ne 0 -or $rows.Count -ne 2) { throw 'Repeat migration' }
    if ([double]$rows[0].RemainingCU -ne 0 -or $null -ne $rows[0].CUPerHour -or
        $rows[1].Source -ne "Demo's 读数" -or [double]$rows[1].RemainingCU -ne 1.25 -or
        $null -eq $rows[1].CUPerHour) { throw 'Null, zero, decimal or UTF-16 error' }
    @($csv[0], '2024-04-02 09:00:00 +08:00,2,0,0,manual', 'bad,invalid,0,0,manual') |
        Set-Content -LiteralPath $oldCsv -Encoding UTF8
    $rejected = $false
    try { Import-ColabHistory $oldCsv } catch { $rejected = $true }
    if (!$rejected -or @(Read-ColabHistory).Count -ne 2) { throw 'Failed import was not atomic' }

    $stamp = ([datetimeoffset]'2024-04-02T03:00:00Z').UtcDateTime
    $demo = [pscustomobject]@{
        Project='example-cloud-project'; CheckedUtc=$stamp; SampleUtc=$null
        ResetUtc=$stamp.AddMonths(1); LimitHours=250; UsedHours=$null; RemainingHours=$null
        DailyLimitSeconds=[long]::MaxValue; Assets=0; StorageBytes=0
    }
    Save-GeeReading $demo
    $saved = & $entry -DataDirectory $testHome -Project $demo.Project -GeeHistory
    if (!$saved -or $null -ne $saved.RemainingHours -or $null -eq $saved.Assets -or [int]$saved.Assets -ne 0 -or
        [long]$saved.DailyLimitSeconds -ne [long]::MaxValue -or $saved.ObservedCST -notlike '*11:00:00*') { throw 'GEE round trip' }
    if (@(Read-GeeHistory -ProjectId 'other-cloud-project').Count) { throw 'Project isolation' }
    [void](Save-ColabReading 3 1 1 ([datetimeoffset]::Now) 'manual' 'another-user')
    if (@(Read-ColabHistory).Count -ne 2) { throw 'Account isolation' }
    $state.Stamp = '04-02 11:00:00'
    $state.Project = $demo.Project
    Show-GeeSnapshot $demo
    Show-ColabReading $rows[0] 'Colab 尚未连接，请点击授权。'
    $ui.HistoryTab.IsChecked = $true
    $ui.GeeRecords.IsChecked = $true
    $state.Tray = New-QuotaTray
    try {
        if ($window.Title -ne 'Gemini 会员查询' -or !$window.Icon -or !$window.ShowInTaskbar -or
            $ui.AppMark.Source -ne $window.Icon -or !$state.Tray.Icon) { throw 'Window and tray identity' }
        $iconBytes = Get-MembershipIconBytes @(16,32,48,256)
        $stream = [IO.MemoryStream]::new($iconBytes)
        try {
            $decoder = [Windows.Media.Imaging.IconBitmapDecoder]::new($stream,'PreservePixelFormat','OnLoad')
            if ($decoder.Frames.Count -ne 4 -or $decoder.Frames[0].PixelWidth -ne 16 -or
                $decoder.Frames[3].PixelWidth -ne 256) { throw 'Invalid shortcut icon resolutions' }
        } finally { $stream.Dispose() }
        $ui.SwitchLanguage.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
        if ((Get-QuotaLanguage) -ne 'en' -or $window.Title -ne 'Gemini Membership' -or
            $state.Tray.ContextMenuStrip.Items[0].Text -ne 'Open Gemini Membership' -or $ui.GeeRecords.IsChecked -ne $true -or
            !$ui.HistoryTab.IsChecked -or $ui.Readings.View.Columns[1].Header -ne 'Hours left' -or
            $ui.CuNote.Text -notlike 'Click Connect*' -or $ui.Status.Text -notmatch 'UTC\+8' -or
            $ui.Readings.Items.Count -ne 1 -or $ui.Balance.Text -ne '0.00') { throw 'English switch or cached data' }
        $state.Tray.ContextMenuStrip.Items[2].PerformClick()
        if ((Get-QuotaLanguage) -ne 'zh' -or $ui.Readings.View.Columns[1].Header -ne '剩余小时' -or
            $state.Project -ne $demo.Project -or $work.Count -or @(Read-ColabHistory).Count -ne 2) {
            throw 'Tray switch, project selection or unintended refresh'
        }
    } finally { $state.Tray.Dispose(); $state.Tray = $null }
    'PASS  language resources, desktop and tray switches, persisted preference and unchanged readings'
    $ui.Minutes.Text = '35'
    $ui.SaveTimer.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
    if ($autoRefresh.Interval.TotalMinutes -ne 35 -or (Get-QuotaSetting 'refresh_minutes' '') -ne '35') { throw 'Refresh interval' }
    foreach ($bad in '0','1441','2.2','oops') {
        $ui.Minutes.Text = $bad
        Set-RefreshSchedule
        if ($state.PreferenceError -ne 'TimerError' -or $autoRefresh.Interval.TotalMinutes -ne 35) { throw 'Interval validation' }
    }
    $ui.Auto.IsChecked = $false
    Set-RefreshSchedule -Toggle
    if ((Get-QuotaSetting 'auto_refresh' '1') -ne '0' -or $autoRefresh.IsEnabled) { throw 'Pause' }
    $ui.Auto.IsChecked = $true
    $ui.Minutes.Text = '35'
    Set-RefreshSchedule -Toggle
    if ((Get-QuotaSetting 'auto_refresh' '0') -ne '1') { throw 'Resume' }
    $ui.AccountTab.IsChecked = $true
    if ($ui.Accounts.Visibility -ne 'Visible' -or $ui.Version.Text -ne 'v1.0.3') { throw 'Account navigation' }
    'PASS  account page, refresh interval, invalid input, pause and resume'

    # Synthetic text only. Do not read the system clipboard or start any login flow.
    $sampleText = @'
三月 '40
每月 $15的生成式 AI 和 Cloud 赠金
到期时间：2041年3月5日
选择结算账号
应用
Apr '40
$15 monthly GenAI & Cloud credits
Expires Apr 5, 2041
Remaining credit: $0.00
May 2040
Monthly $15 GenAI and Cloud developer credits
Expires on May 5, 2041
Applied to account
六月 '40
每月 $15的生成式 AI 和 Cloud 赠金
到期时间：2041年6月5日
剩余赠金：$3.75
'@
    $cards = @(ConvertFrom-DeveloperBenefits $sampleText)
    if ($cards.Count -ne 4 -or $cards[0].Remaining -ne 3.75 -or $cards[0].Month -ne '2040-06' -or
        $null -ne $cards[1].Remaining -or $cards[1].Status -ne 'applied' -or $null -eq $cards[2].Remaining -or
        $cards[2].Remaining -ne 0 -or $cards[3].Status -ne 'pending') { throw 'Credit recognition' }
    foreach ($invalid in @('random text',($sampleText.Replace('$3.75','€3.75')),($sampleText.Replace('$3.75','$99.00')),($sampleText + [Environment]::NewLine + $sampleText))) {
        $blocked=$false
        try { [void](ConvertFrom-DeveloperBenefits $invalid) } catch { $blocked=$true }
        if (!$blocked) { throw 'Ambiguous credits accepted' }
    }
    $testProfile = Join-Path $testHome 'benefits.json'
    '{"accountHash":"fixture","warningPercent":10,"warningDays":90}' | Set-Content -LiteralPath $testProfile -Encoding UTF8
    $blocked=$false
    try { Save-DeveloperCredits 'wrong' $cards } catch { $blocked=$true }
    if (!$blocked) { throw 'Cross-account write' }
    Save-DeveloperCredits 'fixture' $cards
    Save-DeveloperCredits 'fixture' $cards
    $savedCredits = @(Read-DeveloperCredits)
    if ($savedCredits.Count -ne 4 -or $null -ne $savedCredits[1].Remaining -or $null -eq $savedCredits[2].Remaining) { throw 'Credit history' }
    $claimed = $sampleText.Replace('选择结算账号','已领取').Replace('应用','剩余赠金：$12.50')
    Save-DeveloperCredits 'fixture' @(ConvertFrom-DeveloperBenefits $claimed)
    $state.Plan = Read-QuotaProfile
    Show-ColabReading ([pscustomobject]@{ObservedCST='2040-06-15 12:00:00 +08:00';RemainingCU='3.25';CUPerHour='0';ActiveSessions='0';AccountMatched=$true})
    $ui.BenefitsTab.IsChecked = $true
    if ($ui.Credits.Items.Count -ne 4 -or $ui.CreditTotal.Text -notlike '*$16.25*') { throw 'Claim and balance update' }
    Set-QuotaLanguage 'en'
    if ($ui.CreditTotal.Text -notlike 'Known balance*' -or $ui.Credits.Items[3].State -notmatch 'Applied') { throw 'English credit state' }
    $state.Account=$false
    Show-DeveloperCredits
    if ($ui.Credits.Items.Count -or $ui.SyncCredits.IsEnabled) { throw 'Unlinked credits' }
    'PASS  bilingual credit parsing, validation, status updates, zero vs unknown, persistence and account isolation'
    # The first observed value is a baseline, not the cost of that day.
    $series = Get-UsageActivity @() $true
    if ($series.First -or $null -ne $series.Amount) { throw 'Empty activity' }
    $samples = @(
        [pscustomobject]@{ ObservedCST='2024-02-03 18:00:00 +08:00'; UsedHours=60; ResetUTC='B'; SampleUTC='7' }
        [pscustomobject]@{ ObservedCST='2024-02-01 20:00:00 +08:00'; UsedHours=5; ResetUTC='B'; SampleUTC='6' }
        [pscustomobject]@{ ObservedCST='2024-02-01 18:00:00 +08:00'; UsedHours=2; ResetUTC='B'; SampleUTC='5' }
        [pscustomobject]@{ ObservedCST='2024-02-01 12:00:00 +08:00'; UsedHours=$null; ResetUTC='A'; SampleUTC=$null }
        [pscustomobject]@{ ObservedCST='2024-02-01 01:00:00 +08:00'; UsedHours=29; ResetUTC='A'; SampleUTC='3' }
        [pscustomobject]@{ ObservedCST='2024-01-31 23:30:00 +08:00'; UsedHours=25; ResetUTC='A'; SampleUTC='2' }
        [pscustomobject]@{ ObservedCST='2024-01-31 23:00:00 +08:00'; UsedHours=25; ResetUTC='A'; SampleUTC='2' }
        [pscustomobject]@{ ObservedCST='2024-01-31 21:00:00 +08:00'; UsedHours=22; ResetUTC='A'; SampleUTC='1' }
    )
    $series = Get-UsageActivity $samples $true
    if ($series.Amount -ne 10 -or $series.Intervals -ne 3 -or $series.Points.Count -ne 6 -or
        $series.Days[[datetime]'2024-02-01'].Amount -ne 7 -or $series.Days.Count -ne 3 -or
        $series.Days[[datetime]'2024-02-03'].Intervals -or $series.First.Hour -ne 21) { throw 'GEE delta/reset/gap rules' }
    Show-Activity $samples $true
    if (!$ui.CurveLine.Data -or $state.DateCells.Count -ne 4 -or $ui.PrevMonth -or $ui.NextMonth) { throw 'Continuous heatmap' }
    $state.DateCells[[datetime]'2024-01-31'].RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
    if ($ui.ChosenDate.Text -ne '2024-01-31' -or $ui.DayUsage.Text -notmatch '^3.00') { throw 'First month selection' }
    Select-ActivityDay ([datetime]'2024-02-02')
    if ($ui.DayUsage.Text -ne $txt.NoDay) { throw 'Missing day shown as zero' }
    Select-ActivityDay ([datetime]'2024-02-03')
    if ($ui.DayUsage.Text -ne $txt.Baseline) { throw 'Invalid interval shown as zero' }

    $start = [datetime]'2023-11-30'
    $wide = @(foreach ($i in 460..0) {
        $t = $start.AddDays($i)
        [pscustomobject]@{ ObservedCST=$t.ToString('yyyy-MM-dd 09:00:00')+' +08:00';UsedHours=$i;ResetUTC=$t.ToString('yyyy-MM');SampleUTC=$t.ToString('s') }
    })
    Show-Activity $wide $true
    if ($state.DateCells.Count -ne $wide.Count -or $ui.Cells.RowDefinitions.Count -ne 8) { throw 'Whole range must be visible' }
    foreach ($i in 0..460) {
        $d = $start.AddDays($i)
        $cell = $state.DateCells[$d]
        if (!$cell -or $cell.Tag -ne $d -or [Windows.Controls.Grid]::GetColumn($cell) -ne (1+[math]::Floor(($i+3)/7)) -or
            [Windows.Controls.Grid]::GetRow($cell) -ne (1+(($i+3)%7))) { throw "Lost day $i across week boundary" }
    }
    Select-ActivityDay ([datetime]'2024-02-29')
    Show-Activity $wide $true
    if ($ui.ChosenDate.Text -ne '2024-02-29') { throw 'Selected leap day not retained' }
    Show-Activity @() $true
    if ($state.DateCells.Count -or $ui.DayDetail.Visibility -ne 'Collapsed') { throw 'Empty grid still has readings' }
    $cu = @(foreach ($i in 4..0) {
        [pscustomobject]@{ObservedCST=('2024-03-01 0{0}:00:00 +08:00' -f $i); RemainingCU=@(9,9,8,12,10)[$i]}
    })
    if ((Get-UsageActivity $cu $false).Amount -ne 3 -or (Get-UsageActivity $cu[3..4] $false).Amount -ne 0 -or
        $null -ne (Get-UsageActivity @($cu[0]) $false).Amount) { throw 'Colab credits, zero and single sample' }
    $ui.ColabRecords.IsChecked = $true
    $ui.Details.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
    if ($ui.RawPanel.Visibility -ne 'Visible' -or $ui.Trends.Visibility -ne 'Collapsed') { throw 'Details toggle' }
    'PASS  continuous heatmap, 461-day year and leap-day coverage, selection, reset, recharge and missing days'

    $at = [datetimeoffset]'2040-12-30T22:00:00+08:00'
    $geminiText = '用量限额 当前用量 已使用 75% 重置时间：02:00 每周限额 重置时间：1月2日15:00 已使用 94%'
    $gemini = ConvertFrom-CreativeUsage Gemini $geminiText $at
    $note = ConvertFrom-CreativeUsage Notebook 'Current Gemini Notebook AI usage 0% used Resets at 11:00 PM Weekly limit 30% used Resets Jan 2 at 4:00 PM' $at
    $flow = ConvertFrom-CreativeUsage Flow 'Google Flow 活动记录 已包含 1,000 个 Google Flow 点数，每天还会额外获得 50 个 Google Flow 点数。Google Flow 抵用金 202 今天还剩 2 个 Flow 点数。AI 点数 0' $at
    $empty = ConvertFrom-CreativeUsage Flow 'Google Flow activity Google Flow credits 0 AI credits 25' $at
    if ($gemini.Current -ne 25 -or $gemini.Week -ne 6 -or $gemini.CurrentReset -ne '2040-12-31 02:00' -or
        $gemini.WeekReset -ne '2041-01-02 15:00' -or $note.Current -ne 100 -or $note.Week -ne 70 -or
        $note.WeekReset -ne '2041-01-02 16:00' -or $flow.Flow -ne 202 -or $flow.Daily -ne 2 -or
        $null -eq $flow.Extra -or $flow.Extra -ne 0 -or $flow.MonthlyCap -ne 1000 -or $flow.DailyCap -ne 50 -or
        $null -ne $empty.Daily -or $empty.Flow -ne 0 -or $empty.Extra -ne 25) { throw 'Usage parser' }
    if ((Get-CreativeStatus $gemini 10 $at.DateTime) -ne 'Low' -or
        (Get-CreativeStatus $gemini 10 $at.DateTime.AddHours(4)) -ne 'Stale' -or
        (Get-CreativeStatus $flow 10 $at.DateTime.AddDays(1)) -ne 'Stale' -or
        (Get-CreativeStatus $empty 10 $at.DateTime) -ne 'Low') { throw 'Media threshold or reset' }
    foreach ($bad in @('unrelated text', '当前 Gemini Notebook AI 用量 已使用 2% 每周限额 已使用 3%', '用量限额 当前用量 已使用 101% 每周限额 已使用 2%')) {
        $rejected = $false
        try { [void](ConvertFrom-CreativeUsage Gemini $bad $at) } catch { $rejected=$true }
        if (!$rejected) { throw 'Unrecognized media text accepted' }
    }
    $rejected = $false
    try { Save-CreativeUsage 'other-user' $note } catch { $rejected=$true }
    if (!$rejected) { throw 'Wrong account media update' }
    foreach ($sample in @($flow,$note,$gemini,$note)) { Save-CreativeUsage 'fixture' $sample }
    $mediaRows=@(Read-CreativeUsage)
    if ($mediaRows.Count -ne 3) { throw 'Incorrect saved media records' }
    $state.ExampleUsage=@{}
    foreach ($row in $mediaRows) { $state.ExampleUsage[$row.Service]=$row }
    $state.Account=$true
    $ui.CreativeTab.IsChecked=$true
    if ($ui.GeminiCurrentPct.Text -ne '25%' -or $ui.NotebookWeekPct.Text -ne '70%' -or $ui.FlowPoints.Text -ne '202' -or
        $ui.ExtraAI.Text -ne '0' -or $ui.GeminiCurrentBar.RenderTransform.ScaleX -ne 0.25) { throw 'Usage panel' }
    $state.Account=$false
    Show-CreativeUsage
    if ($ui.FlowPoints.Text -ne '—' -or $ui.NotebookSync.IsEnabled) { throw 'Hidden account data' }
    'PASS  media usage, zero vs unknown, account isolation, bilingual parsing, expiry and thresholds'

    $db = Open-QuotaDatabase
    try {
        if ($db.Run('PRAGMA integrity_check')[0].integrity_check -ne 'ok') { throw 'SQLite integrity' }
    } finally { $db.Dispose() }
    'PASS  SQLite migration, rollback, zero and NULL values, account/project separation, integrity'
} finally {
    $env:GOOGLE_CLOUD_PROJECT = $oldProject
    # Only remove files created inside this test's unique temporary directory.
    foreach ($file in @($oldCsv, (Join-Path $testHome 'usage.sqlite3'), (Join-Path $testHome 'benefits.json'))) {
        if ((Test-Path -LiteralPath $file) -and (Resolve-Path -LiteralPath $file).ProviderPath -eq $file) {
            Remove-Item -LiteralPath $file
        }
    }
    foreach ($dir in @($testHome, $root)) {
        if ((Test-Path -LiteralPath $dir) -and !(Get-ChildItem -LiteralPath $dir -Force)) {
            Remove-Item -LiteralPath $dir
        }
    }
}
