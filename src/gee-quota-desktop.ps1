# 由 gee-quota.ps1 加载。在当前 Windows 会话中只保留一个托盘实例。
Add-Type -AssemblyName PresentationFramework, System.Windows.Forms, System.Drawing
if (!$SelfTest) {
    $created = $false
    $wake = [Threading.EventWaitHandle]::new($false,'AutoReset','Local\GEE.Colab.Quota.Show',[ref]$created)
    if (!$created) {
        [void]$wake.Set()
        $wake.Dispose()
        return
    }
}
$layout = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'gee-quota.xaml') -Encoding UTF8 -Raw
$window = [Windows.Markup.XamlReader]::Parse($layout)
$window.MaxHeight = [Windows.SystemParameters]::WorkArea.Height - 12
$ui = @{}
foreach ($match in [regex]::Matches($layout, 'x:Name="(\w+)"')) {
    $name = $match.Groups[1].Value
    $ui[$name] = $window.FindName($name)
}
$state = @{ Plan=Read-QuotaProfile; Account=$false; Exit=$false; Project=$Project; Tray=$null }
function Format-QuotaNumber($Value, $Digits = 2) {
    if ($null -eq $Value -or [string]$Value -eq '') { return '—' }
    ([double]$Value).ToString("N$Digits", [cultureinfo]::InvariantCulture)
}

function Set-QuotaNote($Block, $Message) {
    $Block.Text = [string]$Message
    $Block.Visibility = if ($Message) { 'Visible' } else { 'Collapsed' }
}

function Get-ProjectProfile {
    $state.Plan.projects | Where-Object id -eq $state.Project | Select-Object -First 1
}

Import-LocalizedData -BindingVariable catalog -BaseDirectory $PSScriptRoot -FileName 'strings.psd1'
$txt = @{}

function Convert-QuotaMessage([string]$Message) {
    if (!$Message -or $state.Language -ne 'en') { return $Message }
    $parts = foreach ($part in $Message.Split('。')) {
        $term = $part.Trim()
        if (!$term) { continue }
        if ($catalog.English.ContainsKey($term)) { $catalog.English[$term] } else { $term }
    }
    $parts -join ' '
}

function Format-QuotaExpiry($Label, $Expiry) {
    if (!$Expiry.Date) { return "$Label  ·  $($txt.DateError)" }
    $hint = if ($Expiry.Days -lt 0) { $txt.Expired }
        elseif ($Expiry.Days -eq 0) { $txt.DueToday }
        elseif ($Expiry.Days -eq 1) { $txt.DueTomorrow }
        else { $txt.DaysLeft -f $Expiry.Days }
    if ($Label) { return $txt.Due -f $Label,$Expiry.Date,$hint }
    $line = $txt.CreditExpiry -f $Expiry.Date
    if ($Expiry.Days -le $state.Plan.warningDays) { $line += "   ·   $hint" }
    $line
}

function Show-PortfolioDates {
    $message = @()
    $dates = foreach ($p in $state.Plan.projects) {
        "$($p.id)   ·   $(Convert-QuotaMessage $p.tier)"
        foreach ($kind in 'Partner','Noncommercial') {
            $expiry = Get-QuotaExpiry $p.($kind + 'Expires')
            if (!$expiry) { continue }
            $line = Format-QuotaExpiry $txt[$kind] $expiry
            if ($p.id -eq $state.Project -and $expiry.Days -le $state.Plan.warningDays) { $message += $line }
            $line
        }
    }
    $ui.ExpiryLabel.Text = $message -join [Environment]::NewLine
    $ui.Expiry.Visibility = if ($message.Count) { 'Visible' } else { 'Collapsed' }
    $ui.AllDates.Text = $dates -join [Environment]::NewLine
    $ui.AllDates.ToolTip = $txt.DatesHint -f $state.Plan.verified
}

function Show-Benefits {
    $plan = $state.Plan
    if (!$state.Account -or !$plan.plan) {
        $ui.Subscription.Text = 'Google One'
        $ui.Entitlements.Text = $txt.CheckBenefits
        $ui.CreditHint.Text = $txt.CheckCredits
        $ui.Checked.Text = $ui.SkillsInfo.Text = ''
        $ui.Credits.ItemsSource = $null
        return
    }
    $ui.Subscription.Text = $plan.plan
    if ($plan.storageTB) { $ui.Subscription.Text += "  ·  $($plan.storageTB) TB" }
    $ui.Entitlements.Text = $txt.MonthlyAllowance -f (Format-QuotaNumber $plan.monthlyCU 0),(Format-QuotaNumber $plan.monthlyCloudUSD 0)
    $ui.Checked.Text = if ($plan.verified) { $txt.Verified -f $plan.verified } else { '' }
    $ui.CreditHint.Text = $txt.CreditSnapshot
    $ui.Credits.ItemsSource = @(foreach ($credit in $plan.credits) {
        $date = Get-QuotaExpiry $credit.expires
        [pscustomobject]@{
            AmountText = '$' + $credit.amount
            State = "$($credit.month)   ·   $(Convert-QuotaMessage $credit.status)"
            Deadline = $(if ($date) { Format-QuotaExpiry '' $date } else { '—' })
        }
    })
    $ui.SkillsInfo.Text = if ($plan.monthlySkills) { $txt.SkillsInfo -f $plan.monthlySkills } else { '' }
}

function Show-GeeSnapshot($Data, $Warning = '') {
    $state.GeeData = $Data
    $state.GeeWarning = $Warning
    $Warning = Convert-QuotaMessage $Warning
    $item = Get-ProjectProfile
    $ui.Projects.Content = if ($state.Project) { $state.Project + '    ▾' } else { $txt.NoProject }
    $ui.Projects.ToolTip = if ($state.Project) { $txt.SwitchProject } else { $txt.ProjectTip }
    $ui.Tier.Text = if (!$item) { $txt.NoTier }
        elseif ($item.hours -and $Data.LimitHours -and $item.hours -ne $Data.LimitHours) { $txt.TierChanged }
        elseif ($item.partnerExpires -and (Get-QuotaExpiry $item.partnerExpires).Days -lt 0) { $txt.PartnerCheck }
        else { Convert-QuotaMessage $item.tier }
    $ui.Remaining.Text = Format-QuotaNumber $Data.RemainingHours
    $pct = $Data.RemainingPercent
    $ui.Percentage.Text = if ($null -ne $pct) { '{0:N1}%' -f $pct } else { '—' }
    $ui.Arc.Data = $null
    if ($pct -gt 0) {
        $angle = [Math]::Min(99.999, [double]$pct) * [Math]::PI / 50
        $x = 53 + 40.5 * [Math]::Sin($angle)
        $y = 53 - 40.5 * [Math]::Cos($angle)
        $large = [int]($pct -gt 50)
        $ui.Arc.Data = [Windows.Media.Geometry]::Parse("M53,12.5 A40.5,40.5 0 $large 1 $x,$y")
    }
    $low = Test-QuotaLow $Data.RemainingHours $Data.LimitHours $state.Plan.warningPercent
    $ui.Arc.Stroke = if ($low) { '#D66525' } else { $window.Resources['Ocean'] }
    $ui.RingLabel.Text = if ($low) { $txt.Low } else { $txt.Remaining }
    $ui.Remaining.Foreground = if ($low) { '#9D3918' } else { '#162C4D' }
    $ui.Used.Text = $txt.Used + '  ' + (Format-QuotaNumber $Data.UsedHours)
    $ui.Limit.Text = $txt.Limit + '  ' + (Format-QuotaNumber $Data.LimitHours 0)
    $ui.Reset.Text = if ($Data.ResetUtc) {
        $txt.Reset + '  ' + [TimeZoneInfo]::ConvertTimeFromUtc($Data.ResetUtc,$beijing).ToString('MM-dd HH:mm')
    } else { '' }
    $ui.Sample.Text = if ($Data.SampleUtc) {
        $txt.Reported + '  ' + [TimeZoneInfo]::ConvertTimeFromUtc($Data.SampleUtc,$beijing).ToString('MM-dd HH:mm')
    } else { $txt.NoSample }
    $ui.Space.Text = if ($Data.StorageLimitBytes) {
        '{0:N2} GiB' -f (($Data.StorageLimitBytes - $Data.StorageBytes) / 1GB)
    } else { '—' }
    $ui.Space.ToolTip = if ($Data.StorageLimitBytes) { $txt.TotalSpace -f ($Data.StorageLimitBytes / 1GB) }
    $ui.Files.Text = if ($Data.AssetLimit) {
        '{0:N0} / {1:N0}' -f ($Data.AssetLimit - $Data.Assets), $Data.AssetLimit
    } else { '—' }
    $ui.Daily.Text = if ($null -eq $Data.DailyLimitSeconds) { '—' }
        elseif ($Data.DailyLimitSeconds -eq [long]::MaxValue) { $txt.NoCap }
        else { $txt.Hours -f ($Data.DailyLimitSeconds / 3600) }
    if ($Data.SampleUtc -and ([datetime]::UtcNow - $Data.SampleUtc).TotalHours -ge 1) {
        $Warning = $txt.Stale + $Warning
    }
    Set-QuotaNote $ui.GeeNote ($Warning + (Convert-QuotaMessage $Data.Notes))
    Show-PortfolioDates
}

function Show-ColabReading($Reading, $Warning = '') {
    $state.ColabLoaded = $true
    $state.Reading = $Reading
    $state.ColabWarning = $Warning
    $Warning = Convert-QuotaMessage $Warning
    $state.Account = [bool]$Reading.AccountMatched
    $ui.Balance.Text = Format-QuotaNumber $Reading.RemainingCU
    $ui.Rate.Text = Format-QuotaNumber $Reading.CUPerHour
    $ui.Sessions.Text = Format-QuotaNumber $Reading.ActiveSessions 0
    $ui.CuState.Text = if ($Reading) {
        $prefix = if ($Warning) { $txt.LastRecord } else { $txt.CheckedAt }
        "$prefix  " + ([datetimeoffset]$Reading.ObservedCST).ToString('MM-dd HH:mm')
    } else { $txt.NoReading }
    $ui.Authorize.Visibility = if ($Warning) { 'Visible' } else { 'Collapsed' }
    $ui.Plan.Text = if ($state.Account -and $state.Plan.plan) { $state.Plan.plan } else { $txt.NoPlan }
    $ui.Monthly.Text = if ($state.Account -and $state.Plan.monthlyCU) { $txt.MonthlyCU -f $state.Plan.monthlyCU } else { '' }
    $low = $state.Account -and (Test-QuotaLow ([double]$Reading.RemainingCU) $state.Plan.monthlyCU $state.Plan.warningPercent)
    $ui.Balance.Foreground = if ($low) { '#A63908' } else { '#2C3663' }
    if ($low) { $Warning = $txt.LowCU -f $state.Plan.warningPercent }
    if (!$Warning -and !$state.Account) {
        $Warning = $txt.NoLink
        $ui.Authorize.Visibility = 'Visible'
    }
    Set-QuotaNote $ui.CuNote $Warning
    Show-Benefits
}

function Show-QuotaHistory {
    $gee = $ui.GeeRecords.IsChecked
    $columns = $ui.Readings.View.Columns
    $columns[0].Header = $txt.Time
    $titles = if ($gee) { $txt.LeftHours,$txt.UsedHours,$txt.LeftPct } else { $txt.RemainingCU,$txt.Hourly,$txt.Count }
    foreach ($i in 1..3) { $columns[$i].Header = $titles[$i-1] }
    $rows = if ($gee) { Read-GeeHistory -Limit 100 -ProjectId $state.Project } else { Read-ColabHistory -Limit 100 }
    $label = if ($gee) { $state.Project } else { $txt.ColabUnits }
    $ui.HistorySummary.Text = $txt.HistorySummary -f $label
    $ui.Readings.ItemsSource = @(foreach ($r in $rows) {
        $time = ([datetimeoffset]$r.ObservedCST).ToString('yyyy-MM-dd HH:mm:ss')
        if ($gee) {
            $pct = if ($null -ne $r.RemainingPercent) { '{0:N1}%' -f [double]$r.RemainingPercent } else { '—' }
            [pscustomobject]@{Time=$time; Balance=Format-QuotaNumber $r.RemainingHours; Usage=Format-QuotaNumber $r.UsedHours; Detail=$pct}
        } else {
            [pscustomobject]@{Time=$time; Balance=Format-QuotaNumber $r.RemainingCU; Usage=Format-QuotaNumber $r.CUPerHour; Detail=Format-QuotaNumber $r.ActiveSessions 0}
        }
    })
}

function Show-QuotaStatus {
    $ui.Status.Text = if ($work.Count -or !$state.Stamp) {
        if ($state.Connecting) { $txt.SignIn } else { $txt.Loading }
    } else { $txt.Stamp -f $state.Stamp }
    if ($state.PreferenceError) { $ui.Status.Text = $txt[$state.PreferenceError] }
    if ($state.Tray) {
        $label = if ($state.ColabWarning) { $txt.CachedLabel } else { 'Colab' }
        $state.Tray.Text = "GEE  $($ui.Remaining.Text) EECU h    |    $label  $($ui.Balance.Text) CU"
    }
}

function Set-QuotaLanguage([ValidateSet('zh','en')][string]$Language) {
    $state.Language = $Language
    $index = [int]($Language -eq 'en')
    foreach ($key in $catalog.Labels.Keys) {
        $txt[$key] = $catalog.Labels[$key][$index]
        $window.Resources["Text.$key"] = $txt[$key]
    }
    if ($state.Tray) {
        $items = $state.Tray.ContextMenuStrip.Items
        $items[0].Text = $txt.OpenApp
        $items[1].Text = $txt.RefreshNow
        $items[2].Text = $txt.Language
        $items[3].Text = $txt.Exit
    }
    # Repaint existing values without querying Google or adding a new sample.
    Show-GeeSnapshot $state.GeeData $state.GeeWarning
    if ($state.ColabLoaded) { Show-ColabReading $state.Reading $state.ColabWarning }
    else { Show-Benefits }
    if ($ui.HistoryTab.IsChecked) { Set-QuotaPage 'HistoryPanel' }
    Show-QuotaStatus
}

function Switch-QuotaLanguage {
    $language = if ($state.Language -eq 'zh') { 'en' } else { 'zh' }
    $state.PreferenceError = $null
    try { Save-QuotaLanguage $language } catch { $state.PreferenceError = 'SaveError' }
    Set-QuotaLanguage $language
}

$ui.SwitchLanguage.Add_Click({ Switch-QuotaLanguage })
$window.Add_PreviewKeyDown({
    if ($_.Key -eq 'L' -and [Windows.Input.Keyboard]::Modifiers -eq 'Control') {
        $_.Handled = $true
        if (!$_.IsRepeat) { Switch-QuotaLanguage }
    }
})

$work = @{}
$poll = [Windows.Threading.DispatcherTimer]::new()
$poll.Interval = [timespan]::FromMilliseconds(250)
$autoRefresh = [Windows.Threading.DispatcherTimer]::new()
$autoRefresh.Interval = [timespan]::FromHours(2)

function Start-QuotaQuery([string]$Mode) {
    $service = if ($Mode -eq 'GeeOnly') { 'Gee' } else { 'Colab' }
    if ($work.ContainsKey($service)) { return }
    $power = [powershell]::Create()
    [void]$power.AddCommand($entry).AddParameter($Mode, $true).AddParameter('Project', $state.Project)
    [void]$power.AddParameter('DataDirectory', $quotaHome)
    $work[$service] = @{ Power = $power; Result = $power.BeginInvoke() }
    $ui.Refresh.IsEnabled = $false
    $ui.Projects.IsEnabled = !$work.ContainsKey('Gee')
    $ui.Authorize.IsEnabled = !$work.ContainsKey('Colab')
    $state.Connecting = $Mode -eq 'ConnectColab'
    Show-QuotaStatus
    $poll.Start()
}

function Start-QuotaRefresh {
    $state.Plan = Read-QuotaProfile
    Start-QuotaQuery 'GeeOnly'
    Start-QuotaQuery 'ColabOnly'
}

$poll.Add_Tick({
    foreach ($service in @($work.Keys)) {
        $job = $work[$service]
        if (!$job.Result.IsCompleted) { continue }
        try {
            $output = $job.Power.EndInvoke($job.Result)
            if ($output.Count -ne 1) { throw '查询没有返回有效读数。' }
            if ($service -eq 'Gee') { Show-GeeSnapshot $output[0] }
            else {
                $state.Plan = Read-QuotaProfile
                Show-ColabReading $output[0]
            }
            if ($ui.HistoryTab.IsChecked) { Set-QuotaPage 'HistoryPanel' }
        } catch {
            $message = $_.Exception.GetBaseException().Message
            if ($service -eq 'Gee') { Show-GeeSnapshot $null $message }
            else {
                $previous = try { Read-ColabHistory -Limit 1 } catch { $null }
                Show-ColabReading $previous $message
            }
        } finally {
            $job.Power.Dispose()
            $work.Remove($service)
        }
    }
    $ui.Projects.IsEnabled = !$work.ContainsKey('Gee')
    $ui.Authorize.IsEnabled = !$work.ContainsKey('Colab')
    if (!$work.Count) {
        $poll.Stop()
        $ui.Refresh.IsEnabled = $true
        $state.Stamp = [TimeZoneInfo]::ConvertTimeFromUtc([datetime]::UtcNow,$beijing).ToString('MM-dd HH:mm:ss')
        Show-QuotaStatus
    }
})
$autoRefresh.Add_Tick({ if ($ui.Auto.IsChecked -and !$work.Count) { Start-QuotaRefresh } })
$ui.Refresh.Add_Click({ Start-QuotaRefresh })
$ui.Pin.Add_Click({ $window.Topmost = $ui.Pin.IsChecked })
$ui.Authorize.Add_Click({ Start-QuotaQuery 'ConnectColab' })
$ui.OverviewTab.Add_Checked({ Set-QuotaPage 'Overview' })
$ui.HistoryTab.Add_Checked({ Set-QuotaPage 'HistoryPanel' })
$ui.ColabRecords.Add_Checked({ Set-QuotaPage 'HistoryPanel' })
$ui.GeeRecords.Add_Checked({ Set-QuotaPage 'HistoryPanel' })
$ui.BenefitsTab.Add_Checked({ Set-QuotaPage 'Benefits' })
function Set-QuotaPage($Name) {
    foreach ($page in 'Overview','HistoryPanel','Benefits') {
        $ui[$page].Visibility = if ($page -eq $Name) { 'Visible' } else { 'Collapsed' }
    }
    $ui.Pages.ScrollToHome()
    if ($Name -eq 'HistoryPanel') {
        try { Show-QuotaHistory } catch {
            $ui.Readings.ItemsSource = $null
            $ui.HistorySummary.Text = $txt.HistoryError
        }
    }
    if ($Name -eq 'Benefits') { Show-PortfolioDates; Show-Benefits }
}
$links = @{
    Claim='https://me.developers.google.com/benefits'
    CreditRules='https://developers.google.com/profile/help/benefits'
    Membership='https://one.google.com/manage-membership'
    AllPerks='https://one.google.com/benefits'
    Skills='https://skills.google/'
    Studio='https://aistudio.google.com/'
    Gemini='https://gemini.google.com/'
}
foreach ($name in $links.Keys) {
    $ui[$name].Tag = $links[$name]
    $ui[$name].Add_Click({ Start-Process -FilePath $this.Tag })
}
$ui.OpenLogs.Add_Click({ Start-Process -FilePath (Split-Path -Parent $historyPath) })
foreach ($name in 'EarthSettings','Expiry') {
    $ui[$name].Add_Click({
        Start-Process -FilePath "https://console.cloud.google.com/earth-engine/configuration?project=$($state.Project)"
    })
}
function Select-QuotaProject($Id) {
    if ($work.ContainsKey('Gee')) { return }
    $state.Project = $Id
    Show-GeeSnapshot $null
    Start-QuotaQuery 'GeeOnly'
}
$menu = [Windows.Controls.ContextMenu]::new()
foreach ($id in @($Project) + @($state.Plan.projects.id) | Select-Object -Unique) {
    if ($id -notmatch '^[a-z][a-z0-9-]{4,28}[a-z0-9]$') { continue }
    $option = [Windows.Controls.MenuItem]::new()
    $option.Header = $id
    $option.Add_Click({ Select-QuotaProject $this.Header })
    [void]$menu.Items.Add($option)
}
$ui.Projects.ContextMenu = $menu
$ui.Projects.Add_Click({
    $menu.PlacementTarget = $ui.Projects
    $menu.Placement = 'Bottom'
    $menu.IsOpen = $true
})

function Restore-QuotaWindow {
    $window.Show()
    $window.WindowState = 'Normal'
    [void]$window.Activate()
}
$ui.HideApp.Add_Click({ $window.Hide() })
$ui.Minimize.Add_Click({ $window.WindowState = 'Minimized' })
$ui.DragBar.Add_MouseLeftButtonDown({ if ($_.LeftButton -eq 'Pressed') { $window.DragMove() } })
$window.Add_Closing({
    if (!$state.Exit) { $_.Cancel = $true; $window.Hide() }
})
$window.Add_Closed({ $frame.Continue = $false })
$frame = [Windows.Threading.DispatcherFrame]::new()
$signalTimer = [Windows.Threading.DispatcherTimer]::new()
$signalTimer.Interval = [timespan]::FromMilliseconds(850)
$signalTimer.Add_Tick({
    if ($wake.WaitOne(0)) { Restore-QuotaWindow }
})

function New-QuotaTray {
    $icon = [Windows.Forms.NotifyIcon]::new()
    $icon.Text = $txt.WindowTitle
    $bitmap = [Drawing.Bitmap]::new(32,32)
    $canvas = [Drawing.Graphics]::FromImage($bitmap)
    $pen = [Drawing.Pen]::new([Drawing.Color]::White,2.8)
    try {
        $canvas.SmoothingMode = 'AntiAlias'
        $canvas.FillEllipse([Drawing.Brushes]::RoyalBlue,0,0,32,32)
        $canvas.DrawArc($pen,5,5,22,22,145,250)
        $canvas.DrawLine($pen,16,17,22,12)
        $canvas.FillEllipse([Drawing.Brushes]::White,13,14,6,6)
        $icon.Icon = [Drawing.Icon]::FromHandle($bitmap.GetHicon())
    } finally { $canvas.Dispose(); $pen.Dispose(); $bitmap.Dispose() }
    $popup = [Windows.Forms.ContextMenuStrip]::new()
    $open = $popup.Items.Add([string]$txt.OpenApp)
    $open.Add_Click({ Restore-QuotaWindow })
    $refresh = $popup.Items.Add([string]$txt.RefreshNow)
    $refresh.Add_Click({ if (!$work.Count) { Start-QuotaRefresh } })
    $languageItem = $popup.Items.Add([string]$txt.Language)
    $languageItem.Add_Click({ Switch-QuotaLanguage })
    $quit = $popup.Items.Add([string]$txt.Exit)
    $quit.Add_Click({ $state.Exit = $true; $window.Close() })
    $icon.ContextMenuStrip = $popup
    $icon.Add_MouseClick({ if ($_.Button -eq 'Left') { Restore-QuotaWindow } })
    $icon
}

$initialLanguage = 'zh'
if (!$SelfTest) {
    try { $initialLanguage = Get-QuotaLanguage } catch { $state.PreferenceError = 'LoadingError' }
}
Set-QuotaLanguage $initialLanguage
if ($SelfTest) {
    if ($autoRefresh.Interval.TotalHours -ne 2 -or !$ui.Auto.IsChecked -or ($Project -and !$menu.Items.Count)) { throw 'Refresh or projects' }
    Show-GeeSnapshot ([pscustomobject]@{RemainingPercent=5;RemainingHours=5;LimitHours=100})
    if ($ui.RingLabel.Text -ne '余量低' -or !$ui.Arc.Data) { throw 'GEE warning' }
    Show-GeeSnapshot $null
    $demo = [pscustomobject]@{ObservedCST='2026-12-01 19:00:00 +08:00';RemainingCU='0';CUPerHour='0';ActiveSessions='0';AccountMatched=$true}
    Show-ColabReading $demo
    if ($ui.Remaining.Text -ne '—' -or $ui.Balance.Text -ne '0.00' -or !$ui.Refresh) { throw 'Missing vs zero' }
    if ($state.Plan.monthlyCU -and $ui.CuNote.Visibility -ne 'Visible') { throw 'Colab warning' }
    $demo.AccountMatched = $false
    Show-ColabReading $demo
    if ($ui.Credits.Items.Count -or $ui.Monthly.Text) { throw 'Different account' }
    $testTray = New-QuotaTray
    try {
        $state.Tray = $testTray
        if ($testTray.ContextMenuStrip.Items.Count -ne 4) { throw 'Tray menu' }
        Set-QuotaLanguage 'en'
        if ($ui.OverviewTab.Content -ne 'Overview' -or $ui.SwitchLanguage.Content -ne '中文' -or
            $testTray.ContextMenuStrip.Items[3].Text -ne 'Quit' -or $ui.CuNote.Text -notlike 'Account not linked*') {
            throw 'English UI'
        }
        Set-QuotaLanguage 'zh'
        if ($ui.OverviewTab.Content -ne '额度概览' -or $ui.SwitchLanguage.Content -ne 'English') { throw 'Chinese UI' }
        $state.Tray = $null
    } finally { $testTray.Dispose() }
    'PASS  bilingual desktop and tray, account match, warnings and two-hour timer'
    return
}

try {
    $state.Tray = New-QuotaTray
    $state.Tray.Visible = $true
    $window.Show()
    Start-QuotaRefresh
    $autoRefresh.Start()
    $signalTimer.Start()
    [Windows.Threading.Dispatcher]::PushFrame($frame)
} finally {
    $signalTimer.Stop()
    $autoRefresh.Stop()
    $poll.Stop()
    if ($state.Tray) { $state.Tray.Visible = $false; $state.Tray.Dispose() }
    $wake.Dispose()
    foreach ($job in $work.Values) {
        $job.Power.Stop()
        $job.Power.Dispose()
    }
}
