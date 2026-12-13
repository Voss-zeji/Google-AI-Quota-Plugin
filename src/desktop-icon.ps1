# Use the WPF drawing for the window, tray and Windows shell. Only the shortcut
# needs a file on disk. Its ICO directory points to PNG frames for different DPIs.
function Get-MembershipIconBytes([int[]]$Sizes) {
    $frames = foreach ($size in $Sizes) {
        $drawing = [Windows.Media.DrawingVisual]::new()
        $context = $drawing.RenderOpen()
        $context.DrawImage($window.Icon,[Windows.Rect]::new(0,0,$size,$size))
        $context.Close()
        $image = [Windows.Media.Imaging.RenderTargetBitmap]::new($size,$size,96,96,[Windows.Media.PixelFormats]::Pbgra32)
        $image.Render($drawing)
        $encoder = [Windows.Media.Imaging.PngBitmapEncoder]::new()
        $encoder.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($image))
        $buffer = [IO.MemoryStream]::new()
        try {
            $encoder.Save($buffer)
            [pscustomobject]@{ Size=$size; Bytes=$buffer.ToArray() }
        } finally { $buffer.Dispose() }
    }
    $icon = [IO.MemoryStream]::new()
    $writer = [IO.BinaryWriter]::new($icon)
    try {
        $writer.Write([uint16]0)
        $writer.Write([uint16]1)
        $writer.Write([uint16]$Sizes.Count)
        $offset = 6 + 16 * $Sizes.Count
        foreach ($frame in $frames) {
            # A width or height of 0 denotes 256 pixels in the ICO directory.
            $writer.Write([byte]($frame.Size % 256))
            $writer.Write([byte]($frame.Size % 256))
            $writer.Write([uint16]0)
            $writer.Write([uint16]1)
            $writer.Write([uint16]32)
            $writer.Write([uint32]$frame.Bytes.Length)
            $writer.Write([uint32]$offset)
            $offset += $frame.Bytes.Length
        }
        foreach ($frame in $frames) { $writer.Write($frame.Bytes) }
        return ,$icon.ToArray()
    } finally { $writer.Dispose() }
}

function New-MembershipShortcut {
    $desktop = [Environment]::GetFolderPath('DesktopDirectory')
    $name = if ((Get-QuotaLanguage) -eq 'en') { 'Gemini Membership' } else { 'Gemini 会员查询' }
    $target = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $path = Join-Path $desktop ($name + '.lnk')
    $shell = New-Object -ComObject WScript.Shell
    $link = $shell.CreateShortcut($path)
    if ((Test-Path -LiteralPath $path) -and ($link.TargetPath -ne $target -or !$link.Arguments.Contains($entry))) {
        throw 'An unrelated shortcut already uses this name.'
    }
    [void][IO.Directory]::CreateDirectory($quotaHome)
    $cache = Join-Path $quotaHome 'gemini-membership.ico'
    [IO.File]::WriteAllBytes($cache,(Get-MembershipIconBytes @(16,20,24,32,40,48,64,128,256)))
    $link.TargetPath = $target
    $link.Arguments = '-NoProfile -NonInteractive -STA -WindowStyle Hidden -File "' + $entry + '"'
    if ($DataDirectory) { $link.Arguments += ' -DataDirectory "' + $quotaHome + '"' }
    $link.WorkingDirectory = Split-Path -Parent $entry
    $link.IconLocation = "$cache,0"
    $link.Description = "$name · Earth Engine, Colab, Flow, Gemini & NotebookLM"
    $link.Save()
    $path
}
