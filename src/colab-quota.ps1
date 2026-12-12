#requires -Version 5.1
# 只用 Google 官方 CLI 的 usage 命令。OAuth、凭据存储和续期由 CLI 自行处理。
param([switch]$Connect, [switch]$SelfTest)
$ErrorActionPreference = 'Stop'
$cli = Join-Path $env:LOCALAPPDATA 'GEE-Colab-Quota\cli\Scripts\colab.exe'

function ConvertFrom-ColabUsage([string]$Text) {
    $pattern = 'Current balance:\s*(?<cu>\d+(?:\.\d+)?)\s+compute units\s+' +
               'Usage rate:\s*(?<rate>\d+(?:\.\d+)?)/hr\s+' +
               'Active assignments:\s*(?<count>\d+)\b'
    if ($Text -notmatch $pattern) { throw 'Colab 没有返回完整读数，未写入历史记录。' }
    [pscustomobject]@{
        Balance = [decimal]$Matches.cu
        Rate = [decimal]$Matches.rate
        Sessions = [int]$Matches.count
        ObservedAt = [datetimeoffset]::Now
    }
}

if ($SelfTest) {
    $zero = ConvertFrom-ColabUsage 'Current balance: 0.00 compute units  Usage rate: 1.50/hr  Active assignments: 2'
    if ($zero.Balance -ne 0 -or $zero.Rate -ne 1.5 -or $zero.Sessions -ne 2) { throw 'Colab values' }
    $invalid = try { ConvertFrom-ColabUsage 'Current balance: 0.00 compute units' } catch { 'rejected' }
    if ($invalid -ne 'rejected') { throw 'Missing Colab metrics' }
    'PASS  Colab CLI values and missing fields'
    return
}

if (!(Test-Path -LiteralPath $cli -PathType Leaf)) {
    $cli = (Get-Command colab.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1).Source
    if (!$cli) { throw '未找到官方 Colab CLI，请先安装 google-colab-cli。' }
}
if ($Connect) {
    # 授权码仅由用户在官方程序中输入。
    $login = Start-Process -FilePath $cli -ArgumentList 'usage' -WindowStyle Normal -PassThru
    try {
        while (!$login.HasExited) { Start-Sleep -Milliseconds 300 }
        if ($login.ExitCode -ne 0) { throw 'Colab 授权未完成，请在官方窗口核对登录。' }
    } finally { $login.Dispose() }
}

# 定时更新不触发交互式登录，也不将 CLI 的授权提示、链接或诊断内容写入历史。
$prevTimeout = $env:COLAB_CLI_REQUEST_TIMEOUT
try {
    $env:COLAB_CLI_REQUEST_TIMEOUT = '20'
    $ErrorActionPreference = 'Continue'
    $lines = $null | & $cli usage 2>$null
    $exitStatus = $LASTEXITCODE
    if ($exitStatus -eq 0) {
        $identity = $null | & $cli whoami 2>$null | Where-Object { $_ -match '^Email:\s+' }
    }
} finally {
    $ErrorActionPreference = 'Stop'
    $env:COLAB_CLI_REQUEST_TIMEOUT = $prevTimeout
}
if ($exitStatus -ne 0) {
    if ($lines -match 'Enter the authorization code') { throw 'Colab 尚未连接，请点击授权。' }
    throw 'Colab 查询失败，请检查网络或重新授权。'
}
$reading = ConvertFrom-ColabUsage ($lines -join ' ')
$key = ''
$hint = $null
if ([string]$identity -match '^Email:\s+(\S+@\S+)\s*$') {
    $address = $Matches[1].ToLowerInvariant()
    $hint = $address -replace '^(.)([^@]*)@', '$1***@'
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $email = [Text.Encoding]::UTF8.GetBytes($address)
        $key = [BitConverter]::ToString($sha.ComputeHash($email)).Replace('-','')
    } finally { $sha.Dispose() }
}
$reading | Add-Member -NotePropertyName AccountHint -NotePropertyValue $hint
$reading | Add-Member -NotePropertyName AccountHash -NotePropertyValue $key -PassThru
