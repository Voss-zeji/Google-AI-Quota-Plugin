#requires -Version 5.1
# Register only the local native messaging host for the current Windows user.
[CmdletBinding()]
param([switch]$Uninstall)
$ErrorActionPreference = 'Stop'
$name = 'org.geminimembership.quota'
$key = "HKCU:\Software\Microsoft\Edge\NativeMessagingHosts\$name"
$folder = Join-Path (Split-Path -Parent $PSScriptRoot) 'data\edge'
$manifest = Join-Path $folder "$name.json"
$exe = Join-Path $folder 'EdgeBridge.exe'
$registered = if (Test-Path -LiteralPath $key) { (Get-Item -LiteralPath $key).GetValue('') }
if ($registered -and $registered -ne $manifest) {
    throw 'This host is registered to another installation. Unregister it from that folder first.'
}
if ($Uninstall) {
    if ($registered -eq $manifest) {
        $ownedKey = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($key.Substring(6),$true)
        try { $ownedKey.DeleteValue('') } finally { $ownedKey.Dispose() }
        'Edge native host unregistered. Local data and browser extensions were left intact.'
    }
    return
}
$compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (!(Test-Path -LiteralPath $compiler)) { $compiler = $compiler.Replace('Framework64','Framework') }
$source = Join-Path $PSScriptRoot 'EdgeBridge.cs'
$extension = Join-Path $PSScriptRoot 'edge-extension'
$publicKey = (Get-Content -LiteralPath (Join-Path $extension 'manifest.json') -Raw -Encoding UTF8 | ConvertFrom-Json).key
$sha = [Security.Cryptography.SHA256]::Create()
try { $hash = $sha.ComputeHash([Convert]::FromBase64String($publicKey)) }
finally { $sha.Dispose() }
$id = -join @(foreach ($b in $hash[0..15]) { [char](97+($b -shr 4)); [char](97+($b -band 15)) })
$origin = "chrome-extension://$id/"
if (!(Get-Content -LiteralPath $source -Raw -Encoding UTF8).Contains($origin)) { throw 'Extension ID mismatch' }
[void][IO.Directory]::CreateDirectory($folder)
& $compiler /nologo /target:exe /optimize+ /langversion:5 "/out:$exe" $source
if ($LASTEXITCODE -ne 0) { throw 'Build failed. Close the desktop app before reinstalling.' }
$settings = [ordered]@{
    name=$name; description='Gemini Membership local bridge'; path=$exe
    type='stdio'; allowed_origins=@($origin)
}
[IO.File]::WriteAllText($manifest, ($settings | ConvertTo-Json), [Text.UTF8Encoding]::new($false))
if (!(Test-Path -LiteralPath $key)) { [void](New-Item -Path $key -Force) }
Set-Item -LiteralPath $key -Value $manifest
if ((Get-Item -LiteralPath $key).GetValue('') -ne $manifest) { throw 'Host registration failed' }
"Local bridge registered for $id. At edge://extensions, load unpacked from:"
$extension
