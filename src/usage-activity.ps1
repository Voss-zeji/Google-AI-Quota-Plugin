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
    $date = $Date.Date
    $cell = $state.DateCells[$date]
    if (!$cell) { return }
    if ($state.SelectedCell) {
        $state.SelectedCell.ClearValue([Windows.Controls.Control]::BorderBrushProperty)
        $state.SelectedCell.ClearValue([Windows.Controls.Control]::BorderThicknessProperty)
    }
    $cell.BorderBrush = '#132D56'
    $cell.BorderThickness = [Windows.Thickness]::new(1.4)
    $state.SelectedCell = $cell
    $state.Day = $date
    $day = $state.Series.Days[$date]
    $ui.DaySwatch.Background = $cell.Background
    $ui.ChosenDate.Text = $date.ToString('yyyy-MM-dd')
    $ui.DayUsage.Text = Format-ActivityDay $day
    $ui.DayCount.Text = if ($day) { $txt.DaySamples -f $day.Samples,$day.Intervals } else { '' }
}

function Add-HeatmapLabel([string]$Text, [int]$Column, [int]$Row, [int]$Span = 1) {
    $label = [Windows.Controls.TextBlock]::new()
    $label.Text = $Text
    $label.FontSize = 11
    $label.Foreground = '#415C78'
    $label.VerticalAlignment = 'Center'
    $label.HorizontalAlignment = if ($Row -eq 0) { 'Left' } else { 'Center' }
    $label.Margin = '1,0'
    [Windows.Controls.Grid]::SetColumn($label,$Column)
    [Windows.Controls.Grid]::SetColumnSpan($label,$Span)
    [Windows.Controls.Grid]::SetRow($label,$Row)
    [void]$ui.Cells.Children.Add($label)
}

function Show-ActivityGrid([datetime]$SelectedDate) {
    $s = $state.Series
    $grid = $ui.Cells
    $grid.Children.Clear()
    $grid.ColumnDefinitions.Clear()
    $grid.RowDefinitions.Clear()
    $state.DateCells = @{}
    $state.SelectedCell = $null
    $ui.DayDetail.Visibility = if ($s.First) { 'Visible' } else { 'Collapsed' }
    $ui.EmptyGrid.Visibility = if ($s.First) { 'Collapsed' } else { 'Visible' }
    $colors = if ($ui.GeeRecords.IsChecked) { '#D7E7EB','#9DE2D6','#50C4B1','#138C7C','#035E53' }
        else { '#DDE7F6','#B0D2FA','#76ABEF','#446FC7','#244F9E' }
    $ui.Legend.Children.Clear()
    foreach ($c in $colors) {
        $swatch = [Windows.Controls.Border]::new()
        $swatch.Background = $c; $swatch.Width=13; $swatch.Height=11; $swatch.CornerRadius=3; $swatch.Margin='1.5,0'
        [void]$ui.Legend.Children.Add($swatch)
    }
    if (!$s.First) { return }

    $first = $s.First.Date
    $last = $s.Last.Date
    $count = ($last - $first).Days + 1
    # Short histories get a single date strip. After two weeks every column is a
    # Monday-to-Sunday week, with no breaks or padded months at year boundaries.
    $strip = $count -le 14
    $offset = ([int]$first.DayOfWeek + 6) % 7
    $columns = if ($strip) { $count } else { [int][math]::Ceiling(($count + $offset) / 7.0) }
    $grid.Height = if ($strip) { 108 } else { [math]::Min(145.0, [math]::Max(112.0, 21 + 3080.0/$columns)) }
    $header = [Windows.Controls.RowDefinition]::new()
    $header.Height = 21
    [void]$grid.RowDefinitions.Add($header)
    $rows = if ($strip) { 1 } else { 7 }
    for ($i=0; $i -lt $rows; $i++) {
        [void]$grid.RowDefinitions.Add([Windows.Controls.RowDefinition]::new())
    }
    if (!$strip) {
        $axis = [Windows.Controls.ColumnDefinition]::new()
        $axis.Width = 21
        [void]$grid.ColumnDefinitions.Add($axis)
    }
    for ($i=0; $i -lt $columns; $i++) {
        [void]$grid.ColumnDefinitions.Add([Windows.Controls.ColumnDefinition]::new())
    }
    $weekdays = $txt.WeekDays.Split(' ')
    if ($strip) {
        Add-HeatmapLabel ('{0:yyyy-MM-dd}   –   {1:yyyy-MM-dd}' -f $first,$last) 0 0 $columns
    } else {
        foreach ($i in 0,2,4,6) { Add-HeatmapLabel $weekdays[$i] 0 ($i+1) }
        # Keep the January year marker legible even when years share the same row.
        $stride = if ($columns -le 46) { 1 } elseif ($columns -le 88) { 2 }
            elseif ($columns -le 130) { 3 } elseif ($columns -le 260) { 6 } else { 12 }
        $nextFree = 0
        for ($m=$first; $m -le $last; $m=$m.AddDays(1-$m.Day).AddMonths(1)) {
            if (($m.Month-1) % $stride) { continue }
            $week = [int][math]::Floor((($m-$first).Days + $offset)/7.0)
            $year = $m.Month -eq 1 -or ($m -eq $first -and $stride -eq 1)
            $name = if ($year -and $stride -eq 1) { $m.ToString('yyyy-MM') }
                elseif ($year) { $m.ToString('yyyy') }
                elseif ($state.Language -eq 'zh') { "$($m.Month)月" }
                else { $m.ToString('MMM',[cultureinfo]::InvariantCulture) }
            $minWidth = if ($name.Length -gt 4) { 58 } else { 34 }
            $span = [int][math]::Ceiling($minWidth * $columns / 401.0)
            $jan = [datetime]::new($m.Year+1,1,1)
            if ($jan -le $last -and $week+$span -gt [math]::Floor((($jan-$first).Days+$offset)/7)) { continue }
            $week = [math]::Min($week,$columns-$span)
            if ($week -lt $nextFree) { continue }
            Add-HeatmapLabel $name ($week+1) 0 $span
            $nextFree = $week + $span
        }
    }
    $margin = [math]::Min(1.5, 48.0/$columns)
    for ($i=0; $i -lt $count; $i++) {
        $d = $first.AddDays($i)
        $day = $s.Days[$d]
        $cell = [Windows.Controls.Button]::new()
        $cell.Style = $window.Resources['DayCell']
        $cell.Tag = $d
        $cell.Margin = [Windows.Thickness]::new($margin)

        $cell.ToolTip = $d.ToString('yyyy-MM-dd') + '   ·   ' + (Format-ActivityDay $day)
        [Windows.Controls.ToolTipService]::SetInitialShowDelay($cell,100)
        [Windows.Automation.AutomationProperties]::SetName($cell,$cell.ToolTip)
        $level = if (!$day.Intervals) { -1 } elseif ($day.Amount -eq 0) { 0 }
            else { [int][math]::Ceiling(4 * [math]::Sqrt($day.Amount/$s.Peak)) }
        $cell.Background = if ($level -lt 0) { '#B8FFFFFF' } else { $colors[$level] }
        $cell.Foreground = if ($level -ge 3) { 'White' } else { '#183959' }
        if ($strip) {
            $col = $i
            $row = 1
            $caption = [Windows.Controls.TextBlock]::new()
            $caption.TextAlignment = 'Center'
            $caption.LineHeight = 21
            $caption.FontSize = if ($count -le 4) { 14 } else { 12 }
            $caption.FontWeight = 'SemiBold'
            $caption.Text = if ($count -le 4) {
                $amount = if (!$day.Intervals) { '—' } elseif ($count -ge 3) { Format-QuotaNumber $day.Amount }
                    else { Format-ActivityDay $day }
                $d.ToString('MM/dd') + [Environment]::NewLine + $amount
            } else { $weekdays[($i+$offset)%7] + [Environment]::NewLine + $d.ToString('dd') }
            $cell.Content = $caption
        } else {
            $col = 1 + [int][math]::Floor(($offset+$i)/7.0)
            $row = 1 + (($offset+$i)%7)
            if ($columns -le 17) { $cell.Content = [string]$d.Day; $cell.FontSize = 10.5 }
        }
        [Windows.Controls.Grid]::SetColumn($cell,$col)
        [Windows.Controls.Grid]::SetRow($cell,$row)
        $cell.Add_Click({ Select-ActivityDay $this.Tag })
        $state.DateCells[$d]=$cell
        [void]$grid.Children.Add($cell)
    }
    if ($SelectedDate -lt $first -or $SelectedDate -gt $last) { $SelectedDate = $last }
    Select-ActivityDay $SelectedDate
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
    Show-ActivityGrid $date
}
