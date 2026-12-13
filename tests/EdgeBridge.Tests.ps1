$ErrorActionPreference = 'Stop'
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$source = Join-Path $PSScriptRoot '..\src\EdgeBridge.cs'
$utf8 = [System.Text.UTF8Encoding]::new($false, $true)
$origin = 'chrome-extension://aljhmndogpmchdhdfompdganiofaknco/'
$folder = [IO.Directory]::CreateDirectory(
    (Join-Path ([IO.Path]::GetTempPath()) ('GeminiMembership.Edge.Test.' + [guid]::NewGuid().ToString('N'))))
$exe = Join-Path $folder.FullName 'EdgeBridge.exe'

function Wait-TestTask($Task, [string]$Operation) {
    if (!$Task.Wait(5000)) { throw "Timed out: $Operation" }
}

function Read-TestBytes([IO.Stream]$Stream, [int]$Length) {
    $bytes = [byte[]]::new($Length)
    $offset = 0
    while ($offset -lt $Length) {
        $read = $Stream.ReadAsync($bytes, $offset, $Length - $offset)
        Wait-TestTask $read 'read'
        if (!$read.Result) { throw 'Unexpected EOF' }
        $offset += $read.Result
    }
    return ,$bytes
}

function Invoke-TestBridge([scriptblock]$Check, [string]$Origin = $origin, [switch]$NoConnect, [switch]$Desktop) {
    $id = [guid]::NewGuid().ToString('N')
    if ($Desktop) {
        $edge.PipeName = "GeminiMembership.Edge.Test.$id"
        Open-EdgePipe
        $pipe = $edge.Pipe
    } else {
        $pipe = [IO.Pipes.NamedPipeServerStream]::new(
            "GeminiMembership.Edge.Test.$id", 'InOut', 1, 'Byte', 'Asynchronous')
    }
    $process = [Diagnostics.Process]::new()
    $started = $false
    try {
        $connection = if ($Desktop) { $edge.Wait } else { $pipe.WaitForConnectionAsync() }
        $process.StartInfo.FileName = $exe
        $process.StartInfo.Arguments = "$Origin $id --parent-window=0"
        $process.StartInfo.UseShellExecute = $false
        $process.StartInfo.CreateNoWindow = $true
        $process.StartInfo.RedirectStandardInput = $true
        $process.StartInfo.RedirectStandardOutput = $true
        $process.StartInfo.RedirectStandardError = $true
        $started = $process.Start()
        if (!$started) { throw 'Could not start bridge' }
        if (!$NoConnect) { Wait-TestTask $connection 'named pipe connection' }
        & $Check $process $pipe
        if (!$process.WaitForExit(5000)) { throw 'Bridge did not exit' }
        if ($process.ExitCode -ne 0 -or $process.StandardError.ReadToEnd() -or
            $process.StandardOutput.BaseStream.ReadByte() -ne -1) {
            throw 'Unexpected bridge exit or output'
        }
        if ($NoConnect -and $pipe.IsConnected) { throw 'Wrong origin connected to the pipe' }
    } finally {
        if ($started -and !$process.HasExited) {
            $process.Kill()
            $process.WaitForExit()
        }
        $process.Dispose()
        $pipe.Dispose()
    }
}

try {
    & $csc /nologo /target:exe /optimize+ /langversion:5 /define:BRIDGE_TEST "/out:$exe" $source
    if ($LASTEXITCODE -ne 0) { throw 'Edge bridge test build failed' }

    Invoke-TestBridge {
        param($process, $pipe)
        # Build Chinese text without depending on PowerShell 5.1's script encoding.
        $message = '{"text":"' + [char]0x4e2d + [char]0x6587 + '"}'
        $payload = $utf8.GetBytes($message)
        $input = $process.StandardInput.BaseStream
        $header = [BitConverter]::GetBytes([int]$payload.Length)
        $input.Write($header, 0, $header.Length)
        $input.Write($payload, 0, $payload.Length)
        $input.Flush()
        if ($utf8.GetString((Read-TestBytes $pipe ($payload.Length + 1))) -cne "$message`n") {
            throw 'Browser JSON was changed'
        }

        # Verify one desktop frame at the exact 64 KiB payload limit.
        $padded = $message.PadRight($message.Length + 65536 - $payload.Length)
        $line = $utf8.GetBytes("$padded`n")
        $send = $pipe.WriteAsync($line, 0, $line.Length)
        $output = $process.StandardOutput.BaseStream
        $length = [BitConverter]::ToInt32((Read-TestBytes $output 4), 0)
        if ($length -ne 65536 -or $utf8.GetString((Read-TestBytes $output $length)) -cne $padded) {
            throw 'Desktop JSON or frame length was changed'
        }
        Wait-TestTask $send 'test server write'
        $process.StandardInput.Close()
        # Keep the server open while checking the bridge exits on browser EOF.
    }
    Invoke-TestBridge {} -Origin ($origin.ToUpperInvariant()) -NoConnect
    Invoke-TestBridge {
        param($process)
        $header = [BitConverter]::GetBytes([int]65537)
        $input = $process.StandardInput.BaseStream
        $input.Write($header, 0, $header.Length)
        $input.Flush()
        # No payload or EOF. Reject immediately from the invalid length alone.
    }
    Invoke-TestBridge {
        param($process, $pipe)
        $input = $process.StandardInput.BaseStream
        $frame = [byte[]]@(3, 0, 0, 0, 123, 10, 125)
        $input.Write($frame, 0, $frame.Length)
        $input.Flush()
        $read = $pipe.ReadAsync([byte[]]::new(1), 0, 1)
        Wait-TestTask $read 'rejection of browser newline'
        if ($read.Result -ne 0) { throw 'Browser newline was forwarded' }
    }
    Invoke-TestBridge {
        param($process, $pipe)
        $input = $process.StandardInput.BaseStream
        $frame = [byte[]]@(2, 0, 0, 0, 0xc0, 0x80)
        $input.Write($frame, 0, $frame.Length)
        $input.Flush()
        $read = $pipe.ReadAsync([byte[]]::new(1), 0, 1)
        Wait-TestTask $read 'rejection of invalid UTF-8'
        if ($read.Result -ne 0) { throw 'Invalid UTF-8 was forwarded' }
    }
    Invoke-TestBridge {
        param($process, $pipe)
        $pipe.Dispose()
        # Keep browser stdin open while checking the bridge exits on pipe EOF.
    }
    'PASS  Edge bridge Chinese JSON, 64 KiB framing, exact origin, invalid length, invalid UTF-8, newline injection and both EOF directions'
    # Exercise the desktop end of the real named pipe with a throwaway account and database.
    $desktopEntry = Join-Path $PSScriptRoot '..\src\gee-quota.ps1'
    . $desktopEntry -SelfTest -DataDirectory $folder.FullName -Project example-cloud-project
    $fixtureKey = '1d76b62173c8ac67590fc988a265b13613528a9b5b8c7bd246d8a444d331b154'
    if ((Get-EdgeProof ('a'*32) $fixtureKey.ToUpperInvariant()) -cne
        'b350052f5f6bc81f9c541d7384b54aadc0aeb6d1bb3da85c4041e1d51cb0a25e') { throw 'Account proof' }
    @{accountHash=$fixtureKey} | ConvertTo-Json | Set-Content -LiteralPath $profilePath -Encoding UTF8
    $state.Plan = Read-QuotaProfile
    $state.Account = $true
    $state.GeeData = [pscustomobject]@{RemainingHours=70}
    $state.Reading = [pscustomobject]@{ObservedCST='2030-02-01T00:00:00+08:00';AccountMatched=$true}
    $state.ColabWarning = ''
    $edge.Pending = $true

    function Send-TestMessage($Message) {
        $payload = $utf8.GetBytes(($Message | ConvertTo-Json -Compress))
        $stdin = $process.StandardInput.BaseStream
        $stdin.Write([BitConverter]::GetBytes([int]$payload.Length),0,4)
        $stdin.Write($payload,0,$payload.Length)
        $stdin.Flush()
        Wait-TestTask $edge.Read 'desktop read'
        Update-EdgePipe
        if (!$edge.Linked) { throw 'Unexpected disconnect' }
    }
    function Read-TestMessage {
        $stdout = $process.StandardOutput.BaseStream
        $size = [BitConverter]::ToInt32((Read-TestBytes $stdout 4),0)
        $utf8.GetString((Read-TestBytes $stdout $size)) | ConvertFrom-Json
    }
    Invoke-TestBridge {
        param($process, $pipe)
        Update-EdgePipe
        Send-TestMessage @{type='hello';version='1.0.3'}
        if ((Read-TestMessage).type -ne 'ready') { throw 'Desktop handshake' }
        $msg = Read-TestMessage
        if ($msg.type -ne 'sync' -or $msg.proof -cne (Get-EdgeProof $msg.id $fixtureKey) -or $ui.Refresh.IsEnabled) {
            throw 'Missing or invalid sync request'
        }
        $items = @{
            Gemini='Usage limits Current usage 8% used Resets 14:29 Weekly limit 20% used Resets Jan 2 at 4:00 PM'
            Notebook='Current Gemini Notebook AI usage 0% used Resets 18:10 Weekly limit 0% used Resets Jan 2 at 4:00 PM'
            Flow='Google Flow activity Google Flow credits 200 You have 4 Flow credits left today AI credits 0'
            Credits=(@("Jan '30",'Gen AI Cloud credit $10','Expires Jan 1, 2031','Remaining credit $0') -join [char]10)
        }
        Send-TestMessage @{type='result';id='old';source='Gemini';status='ok';text=$items.Gemini}
        if ($edge.Results.Count) { throw 'Accepted stale response' }
        foreach ($name in $items.Keys) {
            Send-TestMessage @{type='result';id=$msg.id;source=$name;status='ok';text=$items[$name]}
            Send-TestMessage @{type='result';id=$msg.id;source=$name;status='account'}
        }
        if ($edge.Id -or !$ui.Refresh.IsEnabled -or $ui.Status.Text -notmatch '6/6' -or
            @(Read-CreativeUsage).Count -ne 3 -or @(Read-DeveloperCredits).Count -ne 1 -or
            (Read-DeveloperCredits).Remaining -ne 0) { throw "Six source results: $($ui.EdgeDetails.Text)" }

        # Stub only the two Google API calls for the button, extension and scheduler.
        $queries = [Collections.Generic.List[string]]::new()
        function Start-QuotaQuery([string]$Mode) { $queries.Add($Mode) }
        $ui.Refresh.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
        if (($queries -join ',') -ne 'GeeOnly,ColabOnly' -or !$edge.Pending) { throw 'Sync all button' }
        Start-EdgeSync
        $msg = Read-TestMessage
        Send-TestMessage @{type='result';id=$msg.id;source='Flow';status='account'}
        Send-TestMessage @{type='result';id=$msg.id;source='Credits';status='ok';text='unreadable'}
        $edge.Deadline = [datetime]::UtcNow.AddSeconds(-1)
        Update-EdgePipe
        if ($edge.Results.Gemini -ne 'timeout' -or $edge.Results.Flow -ne 'account' -or
            $edge.Results.Credits -ne 'format' -or ((Read-CreativeUsage | Where-Object Service -eq 'Flow').Flow -ne 200)) {
            throw 'Partial failure overwrote saved data'
        }
        Send-TestMessage @{type='refresh'}
        if ($queries.Count -ne 4 -or !$edge.Pending) { throw 'Extension refresh' }
        $edge.Pending = $false
        $timerFrame = [Windows.Threading.DispatcherFrame]::new()
        $autoRefresh.Add_Tick({ $autoRefresh.Stop(); $timerFrame.Continue = $false })
        $autoRefresh.Interval = [timespan]::FromMilliseconds(20)
        $autoRefresh.Start()
        [Windows.Threading.Dispatcher]::PushFrame($timerFrame)
        if ($queries.Count -ne 6 -or !$edge.Pending) { throw 'Timer did not queue all sources' }
        Start-EdgeSync
        $msg = Read-TestMessage
        @{accountHash=('f'*64)} | ConvertTo-Json | Set-Content -LiteralPath $profilePath -Encoding UTF8
        Send-TestMessage @{type='result';id=$msg.id;source='Flow';status='ok';text=$items.Flow}
        if ($edge.Results.Flow -ne 'account' -or @(Read-CreativeUsage).Count) { throw 'Account changed in flight' }
        Close-EdgePipe
    } -Desktop
    'PASS  desktop + native relay + SQLite, six sources, button, timer, browser action, account change, duplicate, timeout and fallback'
} finally {
    foreach ($name in 'benefits.json','usage.sqlite3') {
        $testFile = Join-Path $folder.FullName $name
        if (Test-Path -LiteralPath $testFile) { Remove-Item -LiteralPath $testFile }
    }
    if (Test-Path -LiteralPath $exe) { Remove-Item -LiteralPath $exe }
    [IO.Directory]::Delete($folder.FullName)
}
