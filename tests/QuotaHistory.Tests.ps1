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
    $db = Open-QuotaDatabase
    try {
        if ($db.Run('PRAGMA integrity_check')[0].integrity_check -ne 'ok') { throw 'SQLite integrity' }
    } finally { $db.Dispose() }
    'PASS  SQLite migration, rollback, zero and NULL values, account/project separation, integrity'
} finally {
    $env:GOOGLE_CLOUD_PROJECT = $oldProject
    # Only remove files created inside this test's unique temporary directory.
    foreach ($file in @($oldCsv, (Join-Path $testHome 'usage.sqlite3'))) {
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
