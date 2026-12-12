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

function Show-PortfolioDates {
    $item = Get-ProjectProfile
    $message = @()
    if ($item.partnerExpires) {
        $expiry = Get-QuotaExpiry $item.partnerExpires
        if ($expiry.Days -le $state.Plan.warningDays) {
            $message += "Partner   ·   $($expiry.Date) 到期   ·   $($expiry.Hint)"
        }
    }
    if ($item.noncommercialExpires) {
        $expiry = Get-QuotaExpiry $item.noncommercialExpires
        if ($expiry.Days -le $state.Plan.warningDays) {
            $message += "非商业资格   ·   $($expiry.Date) 到期   ·   $($expiry.Hint)"
        }
    }
    $ui.ExpiryLabel.Text = $message -join [Environment]::NewLine
    $ui.Expiry.Visibility = if ($message.Count) { 'Visible' } else { 'Collapsed' }
    $dates = foreach ($p in $state.Plan.projects) {
        "$($p.id)   ·   $($p.tier)"
        if ($p.partnerExpires) { "Partner 到期  $($p.partnerExpires)   ·   $((Get-QuotaExpiry $p.partnerExpires).Hint)" }
        if ($p.noncommercialExpires) { "非商业资格到期  $($p.noncommercialExpires)   ·   $((Get-QuotaExpiry $p.noncommercialExpires).Hint)" }
    }
    $ui.AllDates.Text = $dates -join [Environment]::NewLine
    $ui.AllDates.ToolTip = '资格日期来自 Google Cloud 控制台，核对日期 ' + $state.Plan.verified
}

function Show-Benefits {
    $plan = $state.Plan
    if (!$state.Account -or !$plan.plan) {
        $ui.Subscription.Text = 'Google One'
        $ui.Entitlements.Text = '尚未核对当前账号的权益，请前往官方页面查看。'
        $ui.CreditHint.Text = '请在 Google 开发者计划核实账号权益。'
        $ui.Checked.Text = $ui.SkillsInfo.Text = ''
        $ui.Credits.ItemsSource = $null
        return
    }
    $ui.Subscription.Text = "$($plan.plan)  ·  $($plan.storageTB) TB"
    $ui.Entitlements.Text = "Colab 每月含 $($plan.monthlyCU) CU，开发者赠金每月 " + '$' + $plan.monthlyCloudUSD + '。'
    $ui.Checked.Text = "权益核对日期  $($plan.verified)   ·   续订日以订阅平台为准"
    $ui.CreditHint.Text = '以下为核对当日的赠金记录，领取状态请在官网确认。'
    $ui.Credits.ItemsSource = @(foreach ($credit in $plan.credits) {
        $date = Get-QuotaExpiry $credit.expires
        $deadline = $date.Date + ' 到期'
        if ($date.Days -le $plan.warningDays) { $deadline += '   ·   ' + $date.Hint }
        [pscustomobject]@{
            AmountText = '$' + $credit.amount
            State = "$($credit.month)   ·   $($credit.status)"
            Deadline = $deadline
        }
    })
    $ui.SkillsInfo.Text = "Google Skills 每月 $($plan.monthlySkills) 点，可用于课程和实验。"
}

function Show-GeeSnapshot($Data, $Warning = '') {
    $item = Get-ProjectProfile
    $ui.Projects.Content = if ($state.Project) { $state.Project + '    ▾' } else { '尚未设置项目' }
    $ui.Projects.ToolTip = if ($state.Project) { '切换云项目' } else { '使用 -Project 或本机配置指定 Google Cloud 项目。' }
    $ui.Tier.Text = if (!$item) { '等级待核对' }
        elseif ($item.hours -and $Data.LimitHours -and $item.hours -ne $Data.LimitHours) { '额度变更，请核对' }
        elseif ($item.partnerExpires -and (Get-QuotaExpiry $item.partnerExpires).Days -lt 0) { 'Partner 待复核' }
        else { $item.tier }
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
    $ui.RingLabel.Text = if ($low) { '余量低' } else { '剩余' }
    $ui.Remaining.Foreground = if ($low) { '#9D3918' } else { '#162C4D' }
    $ui.Used.Text = '已用  ' + (Format-QuotaNumber $Data.UsedHours)
    $ui.Limit.Text = '上限  ' + (Format-QuotaNumber $Data.LimitHours 0)
    $ui.Reset.Text = if ($Data.ResetUtc) {
        '下次重置  ' + [TimeZoneInfo]::ConvertTimeFromUtc($Data.ResetUtc,$beijing).ToString('MM-dd HH:mm')
    } else { '' }
    $ui.Sample.Text = if ($Data.SampleUtc) {
        '用量上报  ' + [TimeZoneInfo]::ConvertTimeFromUtc($Data.SampleUtc,$beijing).ToString('MM-dd HH:mm')
    } else { '暂无用量时间' }
    $ui.Space.Text = if ($Data.StorageLimitBytes) {
        '{0:N2} GiB' -f (($Data.StorageLimitBytes - $Data.StorageBytes) / 1GB)
    } else { '—' }
    $ui.Space.ToolTip = if ($Data.StorageLimitBytes) { '存储总量  {0:N0} GiB' -f ($Data.StorageLimitBytes / 1GB) }
    $ui.Files.Text = if ($Data.AssetLimit) {
        '{0:N0} / {1:N0}' -f ($Data.AssetLimit - $Data.Assets), $Data.AssetLimit
    } else { '—' }
    $ui.Daily.Text = if ($null -eq $Data.DailyLimitSeconds) { '—' }
        elseif ($Data.DailyLimitSeconds -eq [long]::MaxValue) { '未设上限' }
        else { '{0:N2} 小时' -f ($Data.DailyLimitSeconds / 3600) }
    if ($Data.SampleUtc -and ([datetime]::UtcNow - $Data.SampleUtc).TotalHours -ge 1) {
        $Warning = '用量已超过一小时未更新。' + $Warning
    }
    Set-QuotaNote $ui.GeeNote ($Warning + $Data.Notes)
    Show-PortfolioDates
}

function Show-ColabReading($Reading, $Warning = '') {
    $state.Account = [bool]$Reading.AccountMatched
    $ui.Balance.Text = Format-QuotaNumber $Reading.RemainingCU
    $ui.Rate.Text = Format-QuotaNumber $Reading.CUPerHour
    $ui.Sessions.Text = Format-QuotaNumber $Reading.ActiveSessions 0
    $ui.CuState.Text = if ($Reading) {
        $prefix = if ($Warning) { '历史记录' } else { '查询于' }
        "$prefix  " + ([datetimeoffset]$Reading.ObservedCST).ToString('MM-dd HH:mm')
    } else { '尚无记录' }
    $ui.Authorize.Visibility = if ($Warning) { 'Visible' } else { 'Collapsed' }
    $ui.Plan.Text = if ($state.Account -and $state.Plan.plan) { $state.Plan.plan } else { '套餐待核对' }
    $ui.Monthly.Text = if ($state.Account -and $state.Plan.monthlyCU) { "每月含 $($state.Plan.monthlyCU) CU" } else { '' }
    $low = $state.Account -and (Test-QuotaLow ([double]$Reading.RemainingCU) $state.Plan.monthlyCU $state.Plan.warningPercent)
    $ui.Balance.Foreground = if ($low) { '#A63908' } else { '#2C3663' }
    if ($low) { $Warning = "余额已降至每月配额的 $($state.Plan.warningPercent)% 或以下，请留意运行中的会话。" }
    if (!$Warning -and !$state.Account) {
        $Warning = '未匹配本机账号，未写入记录。首次使用请点击授权。'
        $ui.Authorize.Visibility = 'Visible'
    }
    Set-QuotaNote $ui.CuNote $Warning
    Show-Benefits
}

function Show-QuotaHistory {
    $gee = $ui.GeeRecords.IsChecked
    $columns = $ui.Readings.View.Columns
    $titles = if ($gee) { '剩余小时','已用小时','余量' } else { '剩余 CU','CU / 小时','会话' }
    foreach ($i in 1..3) { $columns[$i].Header = $titles[$i-1] }
    $rows = if ($gee) { Read-GeeHistory -Limit 100 -ProjectId $state.Project } else { Read-ColabHistory -Limit 100 }
    $label = if ($gee) { $state.Project } else { 'Colab 计算单元' }
    $ui.HistorySummary.Text = "$label  ·  北京时间  ·  最近 100 条"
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
    $ui.Status.Text = if ($Mode -eq 'ConnectColab') { '打开官方窗口中的 Google 链接，仅在该窗口粘贴授权码。' } else { '正在查询…' }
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
        $stamp = [TimeZoneInfo]::ConvertTimeFromUtc([datetime]::UtcNow,$beijing).ToString('MM-dd HH:mm:ss')
        $ui.Status.Text = "最近查询  $stamp   ·   北京时间   ·   关闭后保留在托盘"
        if ($state.Tray) {
            $cuLabel = if ($ui.CuState.Text -like '历史记录*') { 'Colab 上次' } else { 'Colab' }
            $state.Tray.Text = "GEE  $($ui.Remaining.Text) EECU h    |    $cuLabel  $($ui.Balance.Text) CU"
        }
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
            $ui.HistorySummary.Text = '无法读取本机历史记录。'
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
    $icon.Text = '算力额度 · Earth Engine / Colab'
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
    $open = $popup.Items.Add('打开算力额度')
    $open.Add_Click({ Restore-QuotaWindow })
    $refresh = $popup.Items.Add('立即刷新')
    $refresh.Add_Click({ if (!$work.Count) { Start-QuotaRefresh } })
    $quit = $popup.Items.Add('退出')
    $quit.Add_Click({ $state.Exit = $true; $window.Close() })
    $icon.ContextMenuStrip = $popup
    $icon.Add_MouseClick({ if ($_.Button -eq 'Left') { Restore-QuotaWindow } })
    $icon
}

Show-GeeSnapshot $null
Show-Benefits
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
        if ($testTray.ContextMenuStrip.Items.Count -ne 3) { throw 'Tray menu' }
    } finally { $testTray.Dispose() }
    'PASS  desktop, account match, warnings, two-hour timer and tray menu'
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
