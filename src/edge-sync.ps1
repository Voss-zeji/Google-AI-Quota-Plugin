# The GUI owns the schedule. The Edge host can request a refresh or answer a pending query.
$edge = @{
    Sources = @('Gemini','Flow','Notebook','Credits')
    Results = @{}
    Linked = $false
    Pending = $false
    PipeName = 'GeminiMembership.Edge.' + [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
}

function Show-EdgeStatus {
    $ui.Refresh.IsEnabled = !$work.Count -and !$edge.Id
    $ui.ColabSignIn.IsEnabled = !$work.ContainsKey('Colab') -and !$edge.Id
    $ui.EdgeState.Text = if (!$edge.Linked) { $txt.EdgeOffline }
        elseif (!$state.Account) { $txt.CreativeAccount }
        else { $txt.EdgeOnline }
    $ui.EdgeState.Foreground = if ($edge.Linked -and $state.Account) { '#10535F' } else { '#905110' }
    $details = foreach ($source in $edge.Sources) {
        $name = switch ($source) {
            'Notebook' { 'NotebookLM' }
            'Credits' { $txt.EdgeCredits }
            default { $source }
        }
        $result = $edge.Results[$source]
        if ($result) { "$name  " + $txt["Edge$result"] }
        elseif ($edge.Id) { "$name  …" }
    }
    Set-QuotaNote $ui.EdgeDetails ($details -join '    ·    ')
    $ui.EdgeFolder.Visibility = if ($edge.Linked) { 'Collapsed' } else { 'Visible' }
}

function Get-EdgeProof([string]$Id, [string]$Account) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes($Id + ':' + $Account.ToLowerInvariant())
        [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','').ToLowerInvariant()
    } finally { $sha.Dispose() }
}

function Close-EdgePipe {
    if ($edge.Pipe) { $edge.Pipe.Dispose() }
    $edge.Pipe = $edge.Wait = $edge.Reader = $edge.Writer = $edge.Read = $null
    $edge.Linked = $false
    if ($edge.Id) { Complete-EdgeSync 'offline' }
}

function Open-EdgePipe {
    $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User
    if ($PSVersionTable.PSEdition -eq 'Desktop') {
        $security = [IO.Pipes.PipeSecurity]::new()
        $security.SetAccessRuleProtection($true,$false)
        $security.AddAccessRule([IO.Pipes.PipeAccessRule]::new($sid,'FullControl','Allow'))
        $edge.Pipe = [IO.Pipes.NamedPipeServerStream]::new($edge.PipeName,'InOut',1,'Byte','Asynchronous',0,0,$security)
    } else {
        $edge.Pipe = [IO.Pipes.NamedPipeServerStream]::new($edge.PipeName,'InOut',1,'Byte','Asynchronous, CurrentUserOnly')
    }
    $edge.Wait = $edge.Pipe.WaitForConnectionAsync()
}

function Start-EdgeSync {
    if (!$edge.Pending -or !$edge.Linked -or $edge.Id -or $work.ContainsKey('Colab')) { return }
    $edge.Pending = $false
    $key = $state.Plan.accountHash
    if (!$state.Account -or $key -notmatch '^[a-f0-9]{64}$' -or $key -ne (Read-QuotaProfile).accountHash) { return }
    $edge.Id = [guid]::NewGuid().ToString('N')
    $edge.Account = $key
    $edge.Results = @{}
    $edge.Deadline = [datetime]::UtcNow.AddSeconds(48)
    $payload = @{type='sync'; id=$edge.Id; proof=(Get-EdgeProof $edge.Id $key)}
    try { $edge.Writer.WriteLine(($payload | ConvertTo-Json -Compress)) }
    catch { Close-EdgePipe }
    Show-QuotaStatus
}

function Complete-EdgeSync([string]$Reason) {
    foreach ($source in $edge.Sources) {
        if (!$edge.Results.ContainsKey($source)) { $edge.Results[$source] = $Reason }
    }
    $edge.Id = $edge.Account = $null
    $state.Stamp = [TimeZoneInfo]::ConvertTimeFromUtc([datetime]::UtcNow,$beijing).ToString('MM-dd HH:mm:ss')
    Show-QuotaStatus
}

function Receive-EdgeMessage($Message) {
    if (!$edge.Linked) {
        if ($Message.type -cne 'hello' -or $Message.version -cne '1.0.3') { throw 'Incompatible Edge extension' }
        $edge.Linked = $true
        $edge.Writer.WriteLine('{"type":"ready"}')
        Start-EdgeSync
        Show-QuotaStatus
        return
    }
    if ($Message.type -ceq 'refresh') {
        if (!$work.Count -and !$edge.Id) { Start-QuotaRefresh }
        return
    }
    $source = $Message.source
    if ($Message.type -cne 'result' -or !$edge.Id -or $Message.id -cne $edge.Id -or
        $source -isnot [string] -or $source -cnotin $edge.Sources -or $edge.Results.ContainsKey($source)) { return }
    $result = $Message.status
    if (!$state.Account -or $edge.Account -ne (Read-QuotaProfile).accountHash) {
        $result = 'account'
    } elseif ($result -ceq 'ok' -and $Message.text -is [string] -and $Message.text.Length -le 16000) {
        try {
            if ($source -eq 'Credits') {
                $cards = @(ConvertFrom-DeveloperBenefits $Message.text)
                Save-DeveloperCredits $edge.Account $cards
                Show-DeveloperCredits
            } else {
                $reading = ConvertFrom-CreativeUsage $source $Message.text
                Save-CreativeUsage $edge.Account $reading
                Show-CreativeUsage
            }
        } catch {
            $result = if ($_.Exception.Message -in 'CreditFormat','CreditDuplicate','CreativeInvalid') { 'format' } else { 'failed' }
        }
    } elseif ($result -isnot [string] -or $result -cnotin 'account','signin','format','page','timeout') {
        $result = 'format'
    }
    $edge.Results[$source] = $result
    if ($edge.Results.Count -eq $edge.Sources.Count) { Complete-EdgeSync }
    else { Show-QuotaStatus }
}

# Poll completed tasks only. A closed browser must never block a tray action.
function Update-EdgePipe {
    try {
        if (!$edge.Pipe) { Open-EdgePipe }
        if ($edge.Wait) {
            if (!$edge.Wait.IsCompleted) { return }
            [void]$edge.Wait.GetAwaiter().GetResult()
            $edge.Wait = $null
            $encoding = [Text.UTF8Encoding]::new($false,$true)
            $edge.Reader = [IO.StreamReader]::new($edge.Pipe,$encoding,$false)
            $edge.Writer = [IO.StreamWriter]::new($edge.Pipe,$encoding)
            $edge.Writer.NewLine = [string][char]10
            $edge.Writer.AutoFlush = $true
            $edge.Deadline = [datetime]::UtcNow.AddSeconds(8)
            $edge.Read = $edge.Reader.ReadLineAsync()
        }
        if ([datetime]::UtcNow -gt $edge.Deadline) {
            if (!$edge.Linked) { throw 'Missing hello' }
            if ($edge.Id) { Complete-EdgeSync 'timeout' }
        }
        for ($i = 0; $i -lt 8 -and $edge.Read.IsCompleted; $i++) {
            $line = $edge.Read.GetAwaiter().GetResult()
            if (!$line -or $line.Length -gt 65536) { throw 'Disconnected' }
            $edge.Read = $edge.Reader.ReadLineAsync()
            Receive-EdgeMessage ($line | ConvertFrom-Json -ErrorAction Stop)
        }
    } catch {
        Close-EdgePipe
        Show-QuotaStatus
    }
}
