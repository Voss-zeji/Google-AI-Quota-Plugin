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
        $ui.SwitchLanguage.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
        if ((Get-QuotaLanguage) -ne 'en' -or $ui.GeeRecords.IsChecked -ne $true -or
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
    if ($ui.Accounts.Visibility -ne 'Visible' -or $ui.Version.Text -ne 'v1.0.1') { throw 'Account navigation' }
    'PASS  1.0.1 account page, refresh interval, invalid input, pause and resume'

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
