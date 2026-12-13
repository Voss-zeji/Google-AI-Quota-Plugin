# Only parse the visible fields of the selected Google usage panel.
# Never retain the source text, account name, prompts or notebook titles.
function Get-UsageReset([string]$Part, [datetime]$Checked) {
    if ($Part -notmatch '(?:重置时间|下次重置|刷新时间|resets?|refreshes)\s*[:：]?\s*(?:(?:(?<m>\d{1,2})月\s*(?<d>\d{1,2})日|(?<en>[A-Za-z]{3,9})\s+(?<d>\d{1,2}))\s*,?\s*)?(?:at\s*)?(?<h>\d{1,2}):(?<n>\d\d)\s*(?<ampm>[ap]m)?') { return }
    $date = $Checked.Date
    $h = [int]$Matches.h; $minute = [int]$Matches.n
    if ($h -gt 23 -or $minute -gt 59) { throw 'CreativeInvalid' }
    if ($Matches.ampm) {
        if ($h -lt 1 -or $h -gt 12) { throw 'CreativeInvalid' }
        $h = ($h % 12) + 12 * [int]($Matches.ampm -eq 'pm')
    }
    if ($Matches.d) {
        $month = if ($Matches.en) {
            [datetime]::ParseExact($Matches.en.Substring(0,3),'MMM',[cultureinfo]::InvariantCulture).Month
        } else { [int]$Matches.m }
        try { $date = [datetime]::new($date.Year,$month,[int]$Matches.d) } catch { throw 'CreativeInvalid' }
        if ($date.Month -eq 1 -and $Checked.Month -eq 12) { $date = $date.AddYears(1) }
    }
    $reset = $date.AddHours($h).AddMinutes($minute)
    if (!$Matches.d -and $reset -lt $Checked -and $Checked.Hour -ge 19 -and $h -lt 5) {
        $reset = $reset.AddDays(1)
    }
    $reset.ToString('yyyy-MM-dd HH:mm')
}

function Get-PercentLeft([string]$Part) {
    if ($Part -match '(?:已使用|已用|used)\s*[:：]?\s*(\d{1,3})\s*%|(?<![\d.])(\d{1,3})\s*%\s*(?:used|已使用)') {
        $used = if ($Matches[1]) { [int]$Matches[1] } else { [int]$Matches[2] }
        if ($used -le 100) { return 100-$used }
    }
    throw 'CreativeInvalid'
}

function ConvertFrom-CreativeUsage(
    [ValidateSet('Gemini','Notebook','Flow')] [string]$Service,
    [string]$Text, [datetimeoffset]$Timestamp = [datetimeoffset]::Now
) {
    if (!$Text -or $Text.Length -gt 150000) { throw 'CreativeInvalid' }
    $checked = [TimeZoneInfo]::ConvertTime($Timestamp,$beijing)
    $clean = ($Text -replace '[\u200b-\u200f\ufeff]','' -replace '\s+',' ').Trim()
    $r = [ordered]@{Service=$Service; CheckedCST=$checked.ToString('yyyy-MM-dd HH:mm:ss zzz')}
    if ($Service -eq 'Flow') {
        $number = '([0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?![0-9,.])'
        $label = '(?:Google )?Flow (?:抵用金|点数|credits?)'
        if ($clean -notmatch '(?:Google Flow 活动记录|Google Flow (?:credits? )?activity)' -or
            $clean -notmatch ($label+'\s*[:：]?\s*'+$number)) { throw 'CreativeInvalid' }
        $r.Flow = [int]($Matches[1] -replace ',','')
        if ($clean -match ('(?:今天还剩|(?:you have|remaining today)\s*:?)\s*'+$number+'\s*(?:个\s*(?:Google )?Flow 点数|(?:Google )?Flow credits? (?:left|remaining) today)')) {
            $r.Daily = [int]($Matches[1] -replace ',','')
            if ($r.Daily -gt $r.Flow) { throw 'CreativeInvalid' }
        }
        if ($clean -match ('(?:AI 点数|AI credits?)\s*[:：]?\s*'+$number)) { $r.Extra = [int]($Matches[1] -replace ',','') }
        if ($clean -match ('(?:已包含|includes?)\s*'+$number+'\s*(?:个\s*)?Google Flow (?:点数|credits?)')) {
            $r.MonthlyCap = [int]($Matches[1] -replace ',','')
        }
        if ($clean -match ('(?:每天还会额外获得|(?:additional|extra))\s*'+$number+'\s*(?:个\s*)?Google Flow (?:点数|credits?)')) {
            $r.DailyCap = [int]($Matches[1] -replace ',','')
        }
    } else {
        $notebook = '当前\s*(?:Gemini Notebook|NotebookLM)\s*AI 用量|Current (?:Gemini Notebook|NotebookLM) (?:AI )?usage'
        $header = if ($Service -eq 'Notebook') { $notebook } else { '当前用量|current (?:AI )?usage' }
        if ($Service -eq 'Gemini' -and ($clean -match $notebook -or $clean -notmatch '用量限额|usage limits|Gemini usage')) { throw 'CreativeInvalid' }
        $panels = [regex]::Matches($clean, ('(?i)(?:'+$header+')(?<current>.{1,170}?)(?:每周限额|每周用量限额|weekly (?:usage )?limit)(?<week>.{1,130})'))
        if ($panels.Count -ne 1) { throw 'CreativeInvalid' }
        foreach ($period in 'Current','Week') {
            $part = $panels[0].Groups[$period.ToLowerInvariant()].Value
            $r[$period] = Get-PercentLeft $part
            $r[$period+'Reset'] = Get-UsageReset $part $checked.DateTime
        }
    }
    [pscustomobject]$r
}

function Save-CreativeUsage([string]$Account, $Reading) {
    if (!$Account -or $Account -ne (Read-QuotaProfile).accountHash) { throw 'CreativeAccount' }
    $db = Open-QuotaDatabase
    try {
        $sql = @'
INSERT INTO creative_usage (account_key,service,checked_cst,session_pct,week_pct,session_reset,week_reset,
 flow_points,daily_points,extra_points,monthly_cap,daily_cap) VALUES (?,?,?,?,?,?,?,?,?,?,?,?)
ON CONFLICT(account_key,service) DO UPDATE SET
 checked_cst=excluded.checked_cst,session_pct=excluded.session_pct,week_pct=excluded.week_pct,
 session_reset=excluded.session_reset,week_reset=excluded.week_reset,
 flow_points=excluded.flow_points,daily_points=excluded.daily_points,extra_points=excluded.extra_points,
 monthly_cap=excluded.monthly_cap,daily_cap=excluded.daily_cap
WHERE excluded.checked_cst >= creative_usage.checked_cst
'@
        [void]$db.Run($sql,$Account,$Reading.Service,$Reading.CheckedCST,$Reading.Current,$Reading.Week,
            $Reading.CurrentReset,$Reading.WeekReset,$Reading.Flow,$Reading.Daily,$Reading.Extra,
            $Reading.MonthlyCap,$Reading.DailyCap)
    } finally { $db.Dispose() }
}

function Read-CreativeUsage {
    $key = (Read-QuotaProfile).accountHash
    if (!$key -or !(Test-Path -LiteralPath $historyPath)) { return }
    $db = Open-QuotaDatabase
    try {
        $sql = @'
SELECT service AS Service, checked_cst AS CheckedCST, session_pct AS Current, week_pct AS Week,
 session_reset AS CurrentReset,week_reset AS WeekReset,flow_points AS Flow,daily_points AS Daily,
 extra_points AS Extra,monthly_cap AS MonthlyCap,daily_cap AS DailyCap
FROM creative_usage WHERE account_key=? ORDER BY service
'@
        foreach ($row in $db.Run($sql,$key)) { [pscustomobject]$row }
    } finally { $db.Dispose() }
}

function Get-CreativeStatus($Reading, [int]$Threshold, [datetime]$Now) {
    if (!$Reading) { return 'Missing' }
    $seen = ([datetimeoffset]$Reading.CheckedCST).DateTime
    if ($Reading.Service -eq 'Flow') {
        if ($seen.Date -ne $Now.Date) { return 'Stale' }
        $cap = [int]$Reading.MonthlyCap + [int]$Reading.DailyCap
        if ([int]$Reading.Flow -eq 0 -or (Test-QuotaLow ([int]$Reading.Flow) $cap $Threshold)) { return 'Low' }
        return 'Fresh'
    }
    $low = $false
    foreach ($period in 'Current','Week') {
        $reset = $Reading.($period+'Reset')
        $hours = if ($period -eq 'Current') { 5 } else { 168 }
        if (($reset -and $Now -ge [datetime]::ParseExact($reset,'yyyy-MM-dd HH:mm',[cultureinfo]::InvariantCulture)) -or
            ($Now-$seen).TotalHours -ge $hours) { return 'Stale' }
        if ($null -ne $Reading.$period -and [int]$Reading.$period -le $Threshold) { $low = $true }
    }
    if ($low) { return 'Low' }
    'Fresh'
}

function Format-UsagePercent($Value) {
    if ($null -eq $Value) { return '—' }
    "$Value%"
}

function Show-CreativeUsage([datetime]$Now = [TimeZoneInfo]::ConvertTimeFromUtc([datetime]::UtcNow,$beijing)) {
    $byService = @{}
    $note = if (!$state.Account) { $txt.CreativeAccount } else { '' }
    if ($state.Account -and !$SelfTest) {
        try { foreach ($row in Read-CreativeUsage) { $byService[$row.Service] = $row } }
        catch { $note = $txt.HistoryError }
    }
    if ($SelfTest -and $state.Account -and $state.ExampleUsage) { $byService = $state.ExampleUsage }
    $notifications = @()
    $state.NextMediaCheck = $null
    foreach ($service in 'Gemini','Notebook','Flow') {
        $item = $byService[$service]
        $status = Get-CreativeStatus $item $state.Plan.warningPercent $now
        if ($item -and $status -ne 'Stale') {
            # Recheck once at the next reset, including while the app is in the tray.
            $seen = ([datetimeoffset]$item.CheckedCST).DateTime
            $due = if ($service -eq 'Flow') { $seen.Date.AddDays(1) } else { $seen.AddHours(5) }
            foreach ($stamp in $item.CurrentReset,$item.WeekReset) {
                if ($stamp) {
                    $resetAt = [datetime]::ParseExact($stamp, 'yyyy-MM-dd HH:mm', [cultureinfo]::InvariantCulture)
                    if ($resetAt -lt $due) { $due = $resetAt }
                }
            }
            if (!$state.NextMediaCheck -or $due -lt $state.NextMediaCheck) { $state.NextMediaCheck = $due }
        }
        $ui[$service+'Sync'].IsEnabled = $state.Account -and !$work.ContainsKey('Colab')
        $ui[$service+'Stamp'].Text = if (!$item) { $txt.MediaNoData } else {
            $txt.MediaRecorded -f ([datetimeoffset]$item.CheckedCST).ToString('MM-dd HH:mm')
        }
        $flag = $ui[$service+'Flag']
        $flag.Text = switch ($status) {
            'Low' { $notifications += $service; $txt.Low }
            'Stale' { $txt.MediaStale }
            default { '' }
        }
        $flag.Visibility = if ($flag.Text) { 'Visible' } else { 'Collapsed' }
        if ($service -eq 'Flow') {
            $ui.FlowPoints.Text = Format-QuotaNumber $item.Flow 0
            $ui.FlowToday.Text = Format-QuotaNumber $item.Daily 0
            $ui.ExtraAI.Text = Format-QuotaNumber $item.Extra 0
            $ui.FlowPlan.Text = if ($item.MonthlyCap -and $item.DailyCap) {
                $txt.FlowPlan -f (Format-QuotaNumber $item.MonthlyCap 0),$item.DailyCap
            } else { $txt.FlowPlanDefault }
            continue
        }
        foreach ($period in 'Current','Week') {
            $prefix = $service + $period
            $value = $item.$period
            $ui[$prefix+'Pct'].Text = Format-UsagePercent $value
            $ui[$prefix+'Bar'].RenderTransform = [Windows.Media.ScaleTransform]::new(([double]$value / 100),1.0)
            $ui[$prefix+'Bar'].Background = if ($status -eq 'Stale') { '#98A7BB' }
                elseif ($null -ne $value -and [int]$value -le $state.Plan.warningPercent) { '#E38238' }
                elseif ($service -eq 'Gemini') { '#426BE1' } else { '#805FC6' }
            $reset = $item.($period+'Reset')
            $ui[$prefix+'Reset'].Text = if ($reset) { $txt.MediaReset -f $reset.Substring(5) } else { '' }
        }
    }
    $ui.CreativeTab.Content = $txt.Creative + $(if ($notifications.Count) { ' •' } else { '' })
    Set-QuotaNote $ui.MediaNote $note
}

function Sync-CreativeUsage([string]$Service) {
    if (!$state.Account -or $work.ContainsKey('Colab')) { return }
    try {
        $key = $state.Plan.accountHash
        $record = ConvertFrom-CreativeUsage $Service ([Windows.Clipboard]::GetText())
        $details = if ($Service -eq 'Flow') {
            $txt.FlowPreview -f $record.Flow,(Format-QuotaNumber $record.Daily 0),(Format-QuotaNumber $record.Extra 0)
        } else {
            $txt.MediaPreview -f $record.Current,$record.Week
        }
        $question = ($txt.MediaConfirm -f $state.Reading.AccountHint) + [Environment]::NewLine + $details
        if ([Windows.MessageBox]::Show($window,$question,$Service,'YesNo','Question','No') -ne 'Yes') { return }
        Save-CreativeUsage $key $record
        Show-CreativeUsage
    } catch {
        $reason = $_.Exception.Message
        $label = if ($reason -in 'CreativeInvalid','CreativeAccount') { $txt[$reason] } else { $txt.MediaFailed }
        Set-QuotaNote $ui.MediaNote $label
    }
}
