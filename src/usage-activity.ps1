# Input is the application's snapshot list, newest first. Use local check times for both services.
function Get-UsageActivity([object[]]$Rows, [bool]$Gee) {
    $days = @{}
    $points = [Collections.Generic.List[object]]::new()
    $previous = $null
    $sum = 0.0
    $intervals = 0
    $peak = 0.0
    for ($i = $Rows.Count-1; $i -ge 0; $i--) {
        $r = $Rows[$i]
        $time = [datetimeoffset]::Parse($r.ObservedCST,[cultureinfo]::InvariantCulture).DateTime
        if (!$days.ContainsKey($time.Date)) {
            $days[$time.Date] = [pscustomobject]@{ Samples=0; Intervals=0; Amount=0.0 }
        }
        $day = $days[$time.Date]
        $day.Samples++
        $value = if ($Gee) { $r.UsedHours } else { $r.RemainingCU }
        if ($null -eq $value -or [string]$value -eq '') { continue }
        if ($Gee -and $previous -and $r.SampleUTC -and $r.SampleUTC -eq $previous.Sample) { continue }

        # A reset, credit increase, correction or long gap starts a new baseline.
        $delta = $null
        if ($previous -and $time -gt $previous.Time -and ($time - $previous.Time).TotalHours -le 24) {
            if ($Gee) {
                if ($r.ResetUTC -and $r.ResetUTC -eq $previous.Period -and [double]$value -ge $previous.Value) {
                    $delta = [double]$value - $previous.Value
                }
            } elseif ([double]$value -le $previous.Value) {
                $delta = $previous.Value - [double]$value
            }
        }
        if ($null -ne $delta) {
            $day.Amount += $delta
            $day.Intervals++
            $intervals++
            $sum += $delta
            $peak = [math]::Max($peak, $day.Amount)
        }
        $previous = [pscustomobject]@{
            Time=$time; Value=[double]$value; Period=$r.ResetUTC; Sample=$r.SampleUTC
            Delta=$delta; Total=$sum
        }
        $points.Add($previous)
    }
    $first = if ($Rows.Count) { ([datetimeoffset]$Rows[-1].ObservedCST).DateTime }
    $last = if ($Rows.Count) { ([datetimeoffset]$Rows[0].ObservedCST).DateTime }
    [pscustomobject]@{
        First=$first; Last=$last; Days=$days; Peak=$peak; Points=$points
        Amount=$(if ($intervals) { $sum }); Intervals=$intervals
    }
}

function Show-UsageCurve($Series) {
    $ui.CurveDots.Children.Clear()
    $ui.CurveLine.Data = $ui.CurveArea.Data = $null
    $ui.CurveFrom.Text = $ui.CurveTo.Text = ''
    if (!$Series.First) { return }
    $stamp = if ($Series.First.Year -ne $Series.Last.Year) { 'yyyy-MM-dd' } else { 'MM-dd HH:mm' }
    $ui.CurveFrom.Text = $Series.First.ToString($stamp)
    $ui.CurveTo.Text = $Series.Last.ToString($stamp)
    if (!$Series.Points.Count) { return }
    $span = [math]::Max(1.0, ($Series.Last - $Series.First).TotalSeconds)
    $height = [math]::Max(0.000001, [double]$Series.Amount)
    $line = [Text.StringBuilder]::new()
    $area = [Text.StringBuilder]::new()
    $lastX = $null
    $xColumn = -1
    foreach ($p in $Series.Points) {
        $x = 6 + [math]::Round(388 * ($p.Time - $Series.First).TotalSeconds / $span, 2)
        $y = [math]::Round(84 - 72 * $p.Total / $height, 2)
        if ($null -eq $p.Delta) {
            if ($null -ne $lastX) { [void]$area.Append("L$lastX,92 Z ") }
            [void]$area.Append("M$x,92 ")
            [void]$line.Append("M$x,$y ")
        } elseif ([int]$x -eq $xColumn -and $p -ne $Series.Points[-1]) { continue }
        else { [void]$line.Append("L$x,$y ") }
        [void]$area.Append("L$x,$y ")
        $lastX = $x
        $xColumn = [int]$x
        $isLast = $p -eq $Series.Points[-1]
        if ($isLast -or $Series.Points.Count -le 45) {
            $dot = [Windows.Shapes.Ellipse]::new()
            $size = if ($isLast) { 10 } else { 6 }
            $dot.Width = $dot.Height = $size
            $dot.Fill = $state.Accent
            $dot.Stroke = 'White'
            $dot.StrokeThickness = 1.4
            $dot.ToolTip = '{0:yyyy-MM-dd HH:mm}   ·   {1:N2} {2}' -f $p.Time,$p.Total,$state.ActivityUnit
            [Windows.Controls.Canvas]::SetLeft($dot,$x - $size/2)
            [Windows.Controls.Canvas]::SetTop($dot,$y - $size/2)
            [void]$ui.CurveDots.Children.Add($dot)
        }
    }
    [void]$area.Append("L$lastX,92 Z")
    $ui.CurveLine.Stroke = $state.Accent
    $ui.CurveArea.Fill = $state.Accent
    $ui.CurveLine.Data = [Windows.Media.Geometry]::Parse($line.ToString())
    $ui.CurveArea.Data = [Windows.Media.Geometry]::Parse($area.ToString())
}

function Format-ActivityDay($Day) {
    if (!$Day) { return $txt.NoDay }
    if (!$Day.Intervals) { return $txt.Baseline }
    '{0:N2} {1}' -f $Day.Amount,$state.ActivityUnit
}

function Select-ActivityDay([datetime]$Date) {
    $state.Day = $Date.Date
    $day = $state.Series.Days[$Date.Date]
    $ui.ChosenDate.Text = $Date.ToString('yyyy-MM-dd')
    $ui.DayUsage.Text = Format-ActivityDay $day
    $ui.DayCount.Text = if ($day) { $txt.DaySamples -f $day.Samples,$day.Intervals } else { '' }
    foreach ($cell in $ui.Cells.Children) {
        if ($cell -is [Windows.Controls.Button]) {
            $cell.BorderBrush = if ($cell.Tag -eq $Date.Date) { '#193469' } else { 'Transparent' }
        }
    }
}

function Show-ActivityMonth([datetime]$Date) {
    $s = $state.Series
    $state.Month = $Date.Date.AddDays(1-$Date.Day)
    $end = $state.Month.AddMonths(1)
    $ui.Month.Text = $state.Month.ToString('yyyy-MM')
    $ui.PrevMonth.IsEnabled = $s.First -and $s.First.Date -lt $state.Month
    $ui.NextMonth.IsEnabled = $s.Last -and $s.Last.Date -ge $end
    $ui.Cells.Children.Clear()
    $labels = $txt.WeekDays.Split(' ')
    foreach ($label in $labels) {
        $t = [Windows.Controls.TextBlock]::new()
        $t.Text = $label; $t.FontSize = 11; $t.Foreground = '#4D657C'
        $t.HorizontalAlignment = $t.VerticalAlignment = 'Center'
        [void]$ui.Cells.Children.Add($t)
    }
    $offset = ([int]$state.Month.DayOfWeek + 6) % 7
    $colors = if ($ui.GeeRecords.IsChecked) { '#D9EBE9','#A2E1D4','#5CC9B6','#179581','#006359' }
        else { '#E4ECFA','#BDD6FC','#80ACF0','#4C78CD','#244F9E' }
    $ui.Legend.Children.Clear()
    foreach ($c in $colors) {
        $swatch = [Windows.Controls.Border]::new()
        $swatch.Background = $c; $swatch.Width=16; $swatch.Height=11; $swatch.CornerRadius=3; $swatch.Margin='0,0,3,0'
        [void]$ui.Legend.Children.Add($swatch)
    }
    for ($i = 0; $i -lt 42; $i++) {
        $d = $state.Month.AddDays($i-$offset)
        if ($d -lt $state.Month -or $d -ge $end -or !$s.First -or $d -lt $s.First.Date -or $d -gt $s.Last.Date) {
            $blank = [Windows.Controls.TextBlock]::new()
            if ($d -ge $state.Month -and $d -lt $end) { $blank.Text = [string]$d.Day }
            $blank.Foreground = '#788B9E'; $blank.FontSize = 11
            $blank.VerticalAlignment = $blank.HorizontalAlignment = 'Center'
            [void]$ui.Cells.Children.Add($blank)
            continue
        }
        $day = $s.Days[$d]
        $cell = [Windows.Controls.Button]::new()
        $cell.Style = $window.Resources['DayCell']
        $cell.Tag = $d
        $cell.Content = [string]$d.Day
        $cell.ToolTip = $d.ToString('yyyy-MM-dd') + '   ·   ' + (Format-ActivityDay $day)
        [Windows.Automation.AutomationProperties]::SetName($cell,$cell.ToolTip)
        $level = if (!$day.Intervals) { -1 } elseif ($day.Amount -eq 0) { 0 }
            else { [int][math]::Ceiling(4 * [math]::Sqrt($day.Amount/$s.Peak)) }
        $cell.Background = if ($level -lt 0) { '#A5FFFFFF' } else { $colors[$level] }
        $cell.Foreground = if ($level -ge 3) { 'White' } else { '#183959' }
        $cell.Add_Click({ Select-ActivityDay $this.Tag })
        [void]$ui.Cells.Children.Add($cell)
    }
    $selected = if (!$s.Last) { $Date } elseif ($Date -gt $s.Last.Date) { $s.Last.Date }
        elseif ($Date -lt $s.First.Date) { $s.First.Date } else { $Date }
    Select-ActivityDay $selected
}

function Show-Activity($Rows, [bool]$Gee) {
    $current = if ($Gee) { 'gee:' + $state.Project } else { 'colab' }
    $old = $state.Series
    $s = Get-UsageActivity $Rows $Gee
    $state.Series = $s
    $state.Accent = if ($Gee) { '#078778' } else { '#326AD2' }
    $state.ActivityUnit = if ($Gee) { 'EECU h' } else { 'CU' }
    $ui.TotalActivity.Text = Format-QuotaNumber $s.Amount
    $ui.TotalActivity.Foreground = $state.Accent
    $ui.ActivityUnit.Text = $state.ActivityUnit
    $ui.ActivityTitle.Text = if ($Gee) { $txt.GeeActivity } else { $txt.ColabActivity }
    $ui.ActivityStart.Text = if ($s.First) { $txt.Since -f $s.First.ToString('yyyy-MM-dd') } else { $txt.NoHistory }
    $ui.ActivityHint.Text = if ($Gee) { $txt.GeeMethod } else { $txt.ColabMethod }
    $ui.ActivityEmpty.Visibility = if (!$s.Intervals) { 'Visible' } else { 'Collapsed' }
    Show-UsageCurve $s
    $date = if (!$s.Last) { [datetime]::Today }
        elseif ($state.ActivityKey -eq $current -and $state.Day -and $old.Last -and $state.Day -ne $old.Last.Date) { $state.Day }
        else { $s.Last.Date }
    $state.ActivityKey = $current
    Show-ActivityMonth $date
}
