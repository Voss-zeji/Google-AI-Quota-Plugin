# SQLite 的文件与密钥分开。这里只存账号标识的散列值、项目 ID 和读数。
$historyPath = Join-Path $quotaHome 'usage.sqlite3'
if (!('QuotaDatabase' -as [type])) {
    Add-Type -Path (Join-Path $PSScriptRoot 'QuotaDatabase.cs')
}

function Open-QuotaDatabase {
    [void][IO.Directory]::CreateDirectory($quotaHome)
    $db = [QuotaDatabase]::new($historyPath)
    try {
        [void]$db.Run('CREATE TABLE IF NOT EXISTS app_settings (name TEXT PRIMARY KEY, value TEXT NOT NULL)')
        [void]$db.Run(@'
CREATE TABLE IF NOT EXISTS creative_usage (
  account_key TEXT NOT NULL, service TEXT NOT NULL CHECK(service IN ('Gemini','Notebook','Flow')),
  checked_cst TEXT NOT NULL, session_pct INTEGER CHECK(session_pct BETWEEN 0 AND 100),
  week_pct INTEGER CHECK(week_pct BETWEEN 0 AND 100), session_reset TEXT, week_reset TEXT,
  flow_points INTEGER CHECK(flow_points>=0), daily_points INTEGER CHECK(daily_points BETWEEN 0 AND flow_points),
  extra_points INTEGER CHECK(extra_points>=0), monthly_cap INTEGER, daily_cap INTEGER,
  PRIMARY KEY(account_key,service))
'@)
        [void]$db.Run(@'
CREATE TABLE IF NOT EXISTS developer_credits (
  account_key TEXT NOT NULL, grant_month TEXT NOT NULL, issued_cents INTEGER NOT NULL CHECK(issued_cents>0),
  remaining_cents INTEGER CHECK(remaining_cents BETWEEN 0 AND issued_cents),
  status TEXT NOT NULL CHECK(status IN ('pending','applied','expired')), expires_on TEXT NOT NULL,
  checked_cst TEXT NOT NULL, PRIMARY KEY(account_key, grant_month))
'@)
        [void]$db.Run(@'
CREATE TABLE IF NOT EXISTS colab_readings (
  id INTEGER PRIMARY KEY, account_key TEXT NOT NULL, observed_cst TEXT NOT NULL,
  remaining_cu REAL NOT NULL CHECK(remaining_cu>=0), cu_per_hour REAL CHECK(cu_per_hour>=0),
  active_sessions INTEGER CHECK(active_sessions>=0), source TEXT NOT NULL, import_key TEXT,
  UNIQUE(account_key, import_key))
'@)
        [void]$db.Run(@'
CREATE TABLE IF NOT EXISTS gee_readings (
  id INTEGER PRIMARY KEY, project TEXT NOT NULL, checked_cst TEXT NOT NULL, sample_utc TEXT,
  reset_utc TEXT NOT NULL, used_hours REAL, limit_hours REAL, remaining_hours REAL, remaining_pct REAL,
  daily_limit_seconds INTEGER, storage_bytes INTEGER, storage_limit_bytes INTEGER,
  assets INTEGER, asset_limit INTEGER)
'@)
        [void]$db.Run('CREATE INDEX IF NOT EXISTS gee_time ON gee_readings(project, checked_cst DESC)')
        [void]$db.Run('CREATE INDEX IF NOT EXISTS colab_time ON colab_readings(account_key, observed_cst DESC)')
        $db
    } catch { $db.Dispose(); throw }
}

function Get-QuotaSetting([string]$Name, $Default) {
    if (!(Test-Path -LiteralPath $historyPath)) { return $Default }
    $db = Open-QuotaDatabase
    try {
        $row = $db.Run('SELECT value FROM app_settings WHERE name=?',$Name)
        if ($row.Count) { return $row[0].value }
        $Default
    } finally { $db.Dispose() }
}

function Save-QuotaSetting([string]$Name, [string]$Value) {
    $db = Open-QuotaDatabase
    try {
        [void]$db.Run('INSERT OR REPLACE INTO app_settings (name,value) VALUES (?,?)', $Name, $Value)
    } finally { $db.Dispose() }
}

function Get-QuotaLanguage {
    if ((Get-QuotaSetting 'language' 'zh') -eq 'en') { return 'en' }
    'zh'
}

function Get-HistoryAccount {
    $key = (Read-QuotaProfile).accountHash
    if ($key) { return $key }
    'local'
}

function Read-ColabHistory([int]$Limit = -1) {
    $db = Open-QuotaDatabase
    try {
        $sql = @'
SELECT observed_cst AS ObservedCST, remaining_cu AS RemainingCU, cu_per_hour AS CUPerHour,
       active_sessions AS ActiveSessions, source AS Source
FROM colab_readings WHERE account_key=? ORDER BY observed_cst DESC,id DESC LIMIT ?
'@
        foreach ($row in $db.Run($sql,(Get-HistoryAccount),$Limit)) { [pscustomobject]$row }
    } finally { $db.Dispose() }
}

function Read-GeeHistory([int]$Limit = -1, [string]$ProjectId = $Project) {
    $db = Open-QuotaDatabase
    try {
        $sql = @'
SELECT checked_cst AS ObservedCST, project AS Project, sample_utc AS SampleUTC, reset_utc AS ResetUTC,
       used_hours AS UsedHours, limit_hours AS LimitHours, remaining_hours AS RemainingHours,
       remaining_pct AS RemainingPercent, daily_limit_seconds AS DailyLimitSeconds,
       storage_bytes AS StorageBytes, storage_limit_bytes AS StorageLimitBytes,
       assets AS Assets, asset_limit AS AssetLimit
FROM gee_readings WHERE project=? ORDER BY checked_cst DESC,id DESC LIMIT ?
'@
        foreach ($row in $db.Run($sql,$ProjectId,$Limit)) { [pscustomobject]$row }
    } finally { $db.Dispose() }
}

function Add-ColabRow($Db, $Account, $Reading, $ImportKey = $null) {
    $sql = @'
INSERT INTO colab_readings (account_key,observed_cst,remaining_cu,cu_per_hour,active_sessions,source,import_key)
VALUES (?,?,?,?,?,?,?) ON CONFLICT(account_key,import_key) DO NOTHING
'@
    $hourly = if ([string]$Reading.CUPerHour -ne '') { [decimal]$Reading.CUPerHour }
    $sessions = if ([string]$Reading.ActiveSessions -ne '') { [int]$Reading.ActiveSessions }
    [void]$Db.Run($sql, $Account, $Reading.ObservedCST, [decimal]$Reading.RemainingCU,
        $hourly, $sessions, $Reading.Source, $ImportKey)
}

function Save-ColabReading($Balance, $Hourly, $Count, $Timestamp, $Source, $Account = (Get-HistoryAccount)) {
    if ($Timestamp -gt [datetimeoffset]::Now.AddMinutes(1)) { throw '记录时间不能晚于现在。' }
    $reading = [pscustomobject]@{
        ObservedCST = [TimeZoneInfo]::ConvertTime([datetimeoffset]$Timestamp, $beijing).ToString('yyyy-MM-dd HH:mm:ss zzz')
        RemainingCU = [string]$Balance
        CUPerHour = [string]$Hourly
        ActiveSessions = [string]$Count
        Source = $Source
    }
    $db = Open-QuotaDatabase
    try { Add-ColabRow $db $Account $reading } finally { $db.Dispose() }
    $reading
}

function Import-ColabHistory([string]$Path) {
    $rows = @(Import-Csv -LiteralPath $Path -Encoding UTF8)
    if (!$rows.Count) { throw 'CSV 里没有可导入的记录。' }
    $account = Get-HistoryAccount
    $db = Open-QuotaDatabase
    try {
        [void]$db.Run('BEGIN IMMEDIATE')
        $added = 0
        $i = 0
        foreach ($row in $rows) {
            $i++
            if ($row.RemainingCU -notmatch '^\d+(\.\d+)?$' -or $row.CUPerHour -notmatch '^(\d+(\.\d+)?)?$' -or
                $row.ActiveSessions -notmatch '^\d*$' -or !$row.Source) { throw "CSV 第 $i 条记录无效，已取消导入。" }
            $time = [datetimeoffset]::ParseExact($row.ObservedCST,'yyyy-MM-dd HH:mm:ss zzz',[cultureinfo]::InvariantCulture)
            $row.ObservedCST = [TimeZoneInfo]::ConvertTime($time,$beijing).ToString('yyyy-MM-dd HH:mm:ss zzz')
            # 同一份旧表重复导入不增加记录，同秒的多次真实查询各自保留。
            $key = "$i|$($row.ObservedCST)|$($row.Source)|$($row.RemainingCU)|$($row.CUPerHour)|$($row.ActiveSessions)"
            Add-ColabRow $db $account $row $key
            $added += [int]$db.Run('SELECT changes() AS n')[0].n
        }
        [void]$db.Run('COMMIT')
        [pscustomobject]@{ Rows=$i; Imported=$added; Skipped=$i-$added }
    } finally { $db.Dispose() } # 连接关闭时自动回滚未提交的事务。
}

function Save-GeeReading($Data) {
    if ($null -eq $Data.UsedHours -and $null -eq $Data.LimitHours -and $null -eq $Data.StorageBytes) { return }
    $db = Open-QuotaDatabase
    try {
        $sql = @'
INSERT INTO gee_readings (project,checked_cst,sample_utc,reset_utc,used_hours,limit_hours,remaining_hours,
  remaining_pct,daily_limit_seconds,storage_bytes,storage_limit_bytes,assets,asset_limit)
VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)
'@
        $time = [TimeZoneInfo]::ConvertTime([datetimeoffset]$Data.CheckedUtc,$beijing).ToString('yyyy-MM-dd HH:mm:ss zzz')
        $sample = if ($Data.SampleUtc) { $Data.SampleUtc.ToString('o') }
        [void]$db.Run($sql, $Data.Project, $time, $sample, $Data.ResetUtc.ToString('o'),
            $Data.UsedHours, $Data.LimitHours, $Data.RemainingHours, $Data.RemainingPercent,
            $Data.DailyLimitSeconds, $Data.StorageBytes, $Data.StorageLimitBytes, $Data.Assets, $Data.AssetLimit)
    } finally { $db.Dispose() }
}
