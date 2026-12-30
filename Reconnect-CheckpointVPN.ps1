<#
.SYNOPSIS
  Tự động xoá site Check Point Endpoint Security, thêm lại và login lại.

.USAGE
  Lần đầu (nhập site / user / mật khẩu, lưu mã hoá theo tài khoản Windows):
      .\Reconnect-CheckpointVPN.ps1 -Setup
  Chạy reconnect (bỏ qua nếu đang Connected):
      .\Reconnect-CheckpointVPN.ps1
  Ép xoá + thêm + login lại kể cả khi đang connected:
      .\Reconnect-CheckpointVPN.ps1 -Force
#>
param(
    [switch]$Setup,
    [switch]$Force,
    [int]$DelaySeconds = 0
)

$ErrorActionPreference = 'Stop'
$Here       = Split-Path -Parent $MyInvocation.MyCommand.Path
$ConfigPath = Join-Path $Here 'config.json'
$PassPath   = Join-Path $Here 'password.dat'   # DPAPI: chỉ đúng user Windows này trên đúng máy này giải mã được
$LogPath    = Join-Path $Here 'reconnect.log'
$LockPath   = Join-Path $env:TEMP 'checkpoint-autovpn.lock'

function Write-Log([string]$msg) {
    $line = "{0:yyyy-MM-dd HH:mm:ss}  {1}" -f (Get-Date), $msg
    Write-Host $line
    Add-Content -Path $LogPath -Value $line -Encoding UTF8
    # Giữ log gọn: tối đa ~2000 dòng
    $lines = Get-Content $LogPath -ErrorAction SilentlyContinue
    if ($lines.Count -gt 2000) { $lines | Select-Object -Last 1000 | Set-Content $LogPath -Encoding UTF8 }
}

function Find-Trac {
    $candidates = @(
        "${env:ProgramFiles(x86)}\CheckPoint\Endpoint Connect\trac.exe",
        "${env:ProgramFiles(x86)}\CheckPoint\Endpoint Security\Endpoint Connect\trac.exe",
        "$env:ProgramFiles\CheckPoint\Endpoint Connect\trac.exe",
        "$env:ProgramFiles\CheckPoint\Endpoint Security\Endpoint Connect\trac.exe"
    )
    foreach ($c in $candidates) { if (Test-Path $c) { return $c } }
    throw "Không tìm thấy trac.exe của Check Point Endpoint Security."
}

function Invoke-Trac([string[]]$TracArgs, [string]$StdIn = $null) {
    # Không log tham số -p để không lộ mật khẩu
    $shown = @(); $hide = $false
    foreach ($a in $TracArgs) { if ($hide) { $shown += '******'; $hide = $false } else { $shown += $a; if ($a -eq '-p') { $hide = $true } } }
    Write-Log ("trac " + ($shown -join ' '))

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $script:Trac
    $psi.Arguments = ($TracArgs | ForEach-Object { if ($_ -match '[\s"]') { '"' + ($_ -replace '"','\"') + '"' } else { $_ } }) -join ' '
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.RedirectStandardInput = $true
    $psi.CreateNoWindow = $true
    $p = [System.Diagnostics.Process]::Start($psi)
    if ($StdIn) { $p.StandardInput.WriteLine($StdIn) }
    $p.StandardInput.Close()
    $out = $p.StandardOutput.ReadToEnd() + $p.StandardError.ReadToEnd()
    if (-not $p.WaitForExit(120000)) { $p.Kill(); $out += "`n[timeout 120s]" }
    $out = $out.Trim()
    if ($out) { Write-Log ("  -> " + ($out -replace "`r?`n", ' | ')) }
    return $out
}

function Get-Password {
    if (-not (Test-Path $PassPath)) { throw "Chưa có mật khẩu. Chạy: .\Reconnect-CheckpointVPN.ps1 -Setup" }
    $sec = (Get-Content $PassPath -Raw).Trim() | ConvertTo-SecureString
    $b = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
    try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($b) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($b) }
}

function Test-Connected($cfg) {
    $info = & $script:Trac info -s $cfg.Site 2>&1 | Out-String
    return ($info -match '(?im)status:\s*Connected')
}

function Wait-Network($cfg) {
    # Sau khi wake, card mạng/Wi-Fi cần vài giây. Chờ tới khi resolve + mở được cổng 443 của gateway.
    $host_ = ($cfg.Site -replace '^https?://','') -replace '[:/].*$',''
    for ($i = 1; $i -le $cfg.NetworkWaitTries; $i++) {
        try {
            $tcp = New-Object System.Net.Sockets.TcpClient
            $iar = $tcp.BeginConnect($host_, 443, $null, $null)
            if ($iar.AsyncWaitHandle.WaitOne(3000) -and $tcp.Connected) { $tcp.Close(); return $true }
            $tcp.Close()
        } catch { }
        Write-Log "Chờ mạng... ($i/$($cfg.NetworkWaitTries))"
        Start-Sleep -Seconds 5
    }
    return $false
}

# ------------------------- SETUP -------------------------
if ($Setup) {
    $old = if (Test-Path $ConfigPath) { Get-Content $ConfigPath -Raw | ConvertFrom-Json } else { $null }
    function Ask($label, $default) {
        $v = Read-Host ("{0}{1}" -f $label, $(if ($default) { " [$default]" } else { '' }))
        if ([string]::IsNullOrWhiteSpace($v)) { $default } else { $v.Trim() }
    }
    $cfg = [ordered]@{
        Site             = Ask 'Địa chỉ site/gateway (vd vpn.congty.vn)' $old.Site
        DisplayName      = Ask 'Tên hiển thị' $(if ($old.DisplayName) { $old.DisplayName } else { 'Work VPN' })
        AuthMethod       = Ask 'Kiểu xác thực' $(if ($old.AuthMethod) { $old.AuthMethod } else { 'username-password' })
        Fingerprint      = Ask 'Fingerprint gateway (Enter để bỏ trống, script sẽ tự chấp nhận)' $old.Fingerprint
        Username         = Ask 'Username' $old.Username
        NetworkWaitTries = 24
        ConnectRetries   = 3
    }
    $pw = Read-Host 'Mật khẩu (Enter để giữ mật khẩu cũ)' -AsSecureString
    if ($pw.Length -gt 0) { $pw | ConvertFrom-SecureString | Set-Content $PassPath -Encoding ASCII -NoNewline }
    $cfg | ConvertTo-Json | Set-Content $ConfigPath -Encoding UTF8
    Write-Host "Đã lưu cấu hình vào $ConfigPath (mật khẩu mã hoá DPAPI trong password.dat)." -ForegroundColor Green
    $go = Read-Host 'Chạy thử reconnect ngay? (y/N)'
    if ($go -notmatch '^[yY]') { return }
    $Force = $true
}

# ------------------------- MAIN -------------------------
if (-not (Test-Path $ConfigPath)) { throw "Chưa có config.json. Chạy: .\Reconnect-CheckpointVPN.ps1 -Setup" }
$cfg = Get-Content $ConfigPath -Raw | ConvertFrom-Json
$script:Trac = Find-Trac

# Chặn chạy chồng (wake + logon có thể bắn cùng lúc)
$lock = $null
try { $lock = [System.IO.File]::Open($LockPath, 'OpenOrCreate', 'ReadWrite', 'None') }
catch { Write-Log "Đang có một phiên reconnect khác chạy, bỏ qua."; return }

try {
    if ($DelaySeconds -gt 0) { Start-Sleep -Seconds $DelaySeconds }
    Write-Log "===== Bắt đầu (site: $($cfg.Site), force: $Force) ====="

    if (-not $Force -and (Test-Connected $cfg)) { Write-Log "Đang Connected, không cần làm gì."; return }

    if (-not (Wait-Network $cfg)) { Write-Log "Không tới được $($cfg.Site):443 sau khi chờ. Dừng."; exit 2 }

    $password = Get-Password
    $ok = $false
    for ($try = 1; $try -le $cfg.ConnectRetries -and -not $ok; $try++) {
        Write-Log "--- Lượt $try/$($cfg.ConnectRetries) ---"

        Invoke-Trac @('disconnect') | Out-Null
        Invoke-Trac @('delete', '-s', $cfg.Site) | Out-Null
        Start-Sleep -Seconds 2

        $create = @('create', '-s', $cfg.Site, '-di', $cfg.DisplayName, '-a', $cfg.AuthMethod)
        if ($cfg.Fingerprint) { $create += @('-f', $cfg.Fingerprint) }
        # Nếu không có fingerprint, trac sẽ hỏi chấp nhận chứng chỉ -> trả lời 'y'
        Invoke-Trac $create 'y' | Out-Null
        Start-Sleep -Seconds 2

        $out = Invoke-Trac @('connect', '-s', $cfg.Site, '-u', $cfg.Username, '-p', $password)
        Start-Sleep -Seconds 3
        if ($out -match '(?i)connection was successfully established' -or (Test-Connected $cfg)) { $ok = $true }
        elseif ($try -lt $cfg.ConnectRetries) { Start-Sleep -Seconds 10 }
    }
    $password = $null

    if ($ok) { Write-Log "KẾT NỐI THÀNH CÔNG." }
    else     { Write-Log "THẤT BẠI sau $($cfg.ConnectRetries) lượt. Xem log phía trên."; exit 1 }
}
catch { Write-Log ("LỖI: " + $_.Exception.Message); exit 3 }
finally {
    if ($lock) { $lock.Close() }
}
