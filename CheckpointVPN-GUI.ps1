# Giao diện cho Checkpoint VPN Auto Reconnect
# Nhập site / ID / mật khẩu một lần -> tự nhớ (config.json + password.dat mã hoá DPAPI).

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$Here       = Split-Path -Parent $MyInvocation.MyCommand.Path
$ConfigPath = Join-Path $Here 'config.json'
$PassPath   = Join-Path $Here 'password.dat'
$LogPath    = Join-Path $Here 'reconnect.log'
$Reconnect  = Join-Path $Here 'Reconnect-CheckpointVPN.ps1'
$Installer  = Join-Path $Here 'Install-AutoReconnect.ps1'
$TaskName   = 'Checkpoint VPN Auto Reconnect'

$Trac = @(
    "${env:ProgramFiles(x86)}\CheckPoint\Endpoint Connect\trac.exe",
    "${env:ProgramFiles(x86)}\CheckPoint\Endpoint Security\Endpoint Connect\trac.exe",
    "$env:ProgramFiles\CheckPoint\Endpoint Connect\trac.exe",
    "$env:ProgramFiles\CheckPoint\Endpoint Security\Endpoint Connect\trac.exe"
) | Where-Object { Test-Path $_ } | Select-Object -First 1

$script:Job = $null   # tiến trình reconnect đang chạy

# ---------------------------------------------------------------- helpers
function Load-Config {
    if (Test-Path $ConfigPath) { try { return Get-Content $ConfigPath -Raw | ConvertFrom-Json } catch { } }
    return $null
}

function Load-Password {
    if (-not (Test-Path $PassPath)) { return '' }
    try {
        $sec = (Get-Content $PassPath -Raw).Trim() | ConvertTo-SecureString
        $b = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
        try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($b) }
        finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($b) }
    } catch { return '' }
}

function Save-All {
    if ([string]::IsNullOrWhiteSpace($txtSite.Text) -or [string]::IsNullOrWhiteSpace($txtUser.Text)) {
        [System.Windows.Forms.MessageBox]::Show('Cần nhập Site và ID.', 'Thiếu thông tin', 'OK', 'Warning') | Out-Null
        return $false
    }
    $cfg = [ordered]@{
        Site             = $txtSite.Text.Trim()
        DisplayName      = $(if ($txtName.Text.Trim()) { $txtName.Text.Trim() } else { 'Work VPN' })
        AuthMethod       = $cboAuth.Text.Trim()
        Fingerprint      = $txtFp.Text.Trim()
        Username         = $txtUser.Text.Trim()
        NetworkWaitTries = 24
        ConnectRetries   = 3
    }
    $cfg | ConvertTo-Json | Set-Content $ConfigPath -Encoding UTF8
    if ($chkRemember.Checked -and $txtPass.Text.Length -gt 0) {
        ConvertTo-SecureString $txtPass.Text -AsPlainText -Force | ConvertFrom-SecureString |
            Set-Content $PassPath -Encoding ASCII -NoNewline
    } elseif (-not $chkRemember.Checked -and (Test-Path $PassPath)) {
        Remove-Item $PassPath -Force
    }
    return $true
}

function Get-Status {
    if (-not $Trac) { return 'Không tìm thấy trac.exe' }
    if (-not $txtSite.Text.Trim()) { return 'Chưa cấu hình' }
    $info = & $Trac info -s $txtSite.Text.Trim() 2>&1 | Out-String
    if ($info -match '(?im)status:\s*Connected')    { return 'Connected' }
    if ($info -match '(?im)status:\s*Connecting')   { return 'Đang kết nối...' }
    if ($info -match '(?i)no defined connections|not found|doesn.t exist') { return 'Chưa có site' }
    return 'Disconnected'
}

function Refresh-Status {
    $s = Get-Status
    $lblStatus.Text = "Trạng thái: $s"
    $lblStatus.ForeColor = $(if ($s -eq 'Connected') { 'ForestGreen' } elseif ($s -like 'Đang*') { 'DarkOrange' } else { 'Firebrick' })
    $tray.Text = "Checkpoint VPN - $s"
}

function Refresh-Log {
    if (Test-Path $LogPath) {
        $t = (Get-Content $LogPath -Tail 200 -Encoding UTF8) -join "`r`n"
        if ($txtLog.Text -ne $t) { $txtLog.Text = $t; $txtLog.SelectionStart = $txtLog.TextLength; $txtLog.ScrollToCaret() }
    }
}

function Refresh-TaskState {
    $t = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
    $script:Updating = $true
    $chkAuto.Checked = [bool]$t
    $script:Updating = $false
}

function Set-Busy([bool]$busy) {
    $btnConnect.Enabled = -not $busy
    $btnDisconnect.Enabled = -not $busy
    $btnConnect.Text = $(if ($busy) { 'Đang chạy...' } else { 'Lưu && Kết nối lại' })
}

function Start-Reconnect {
    if ($script:Job -and -not $script:Job.HasExited) { return }
    if (-not (Save-All)) { return }
    if (-not (Test-Path $PassPath)) {
        [System.Windows.Forms.MessageBox]::Show('Cần tích "Nhớ mật khẩu" và nhập mật khẩu để tool tự login.', 'Thiếu mật khẩu', 'OK', 'Warning') | Out-Null
        return
    }
    Set-Busy $true
    $script:Job = Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList @(
        '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$Reconnect`"", '-Force')
}

# ---------------------------------------------------------------- form
$form = New-Object System.Windows.Forms.Form
$form.Text = 'Checkpoint VPN Auto Reconnect'
$form.Size = New-Object System.Drawing.Size(560, 600)
$form.StartPosition = 'CenterScreen'
$form.FormBorderStyle = 'FixedSingle'
$form.MaximizeBox = $false
$form.Font = New-Object System.Drawing.Font('Segoe UI', 9.5)
$form.Icon = [System.Drawing.SystemIcons]::Shield

function Add-Row([string]$label, [int]$y, $ctrl) {
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $label; $l.Location = "16,$($y + 3)"; $l.Size = '130,22'
    $ctrl.Location = "150,$y"; $ctrl.Size = '370,24'
    $form.Controls.AddRange(@($l, $ctrl))
}

$txtSite = New-Object System.Windows.Forms.TextBox
$txtName = New-Object System.Windows.Forms.TextBox
$txtUser = New-Object System.Windows.Forms.TextBox
$txtPass = New-Object System.Windows.Forms.TextBox; $txtPass.UseSystemPasswordChar = $true
$cboAuth = New-Object System.Windows.Forms.ComboBox
$cboAuth.Items.AddRange(@('username-password', 'challenge-response', 'certificate', 'p12-certificate', 'securIDKeyFob', 'securIDPinPad', 'SoftID'))
$txtFp   = New-Object System.Windows.Forms.TextBox

Add-Row 'Site / Gateway:'  16 $txtSite
Add-Row 'Tên hiển thị:'    48 $txtName
Add-Row 'ID (username):'   80 $txtUser
Add-Row 'Mật khẩu:'       112 $txtPass
Add-Row 'Kiểu xác thực:'  144 $cboAuth
Add-Row 'Fingerprint:'    176 $txtFp

$chkShow = New-Object System.Windows.Forms.CheckBox
$chkShow.Text = 'Hiện mật khẩu'; $chkShow.Location = '150,208'; $chkShow.Size = '130,24'
$chkShow.Add_CheckedChanged({ $txtPass.UseSystemPasswordChar = -not $chkShow.Checked })

$chkRemember = New-Object System.Windows.Forms.CheckBox
$chkRemember.Text = 'Nhớ mật khẩu (mã hoá)'; $chkRemember.Location = '290,208'; $chkRemember.Size = '230,24'
$chkRemember.Checked = $true

$chkAuto = New-Object System.Windows.Forms.CheckBox
$chkAuto.Text = 'Tự kết nối lại khi wake / đăng nhập / mở khoá máy'
$chkAuto.Location = '150,236'; $chkAuto.Size = '370,24'

$btnConnect = New-Object System.Windows.Forms.Button
$btnConnect.Text = 'Lưu && Kết nối lại'; $btnConnect.Location = '150,270'; $btnConnect.Size = '180,34'
$btnConnect.BackColor = 'SteelBlue'; $btnConnect.ForeColor = 'White'; $btnConnect.FlatStyle = 'Flat'

$btnDisconnect = New-Object System.Windows.Forms.Button
$btnDisconnect.Text = 'Ngắt kết nối'; $btnDisconnect.Location = '340,270'; $btnDisconnect.Size = '180,34'

$lblStatus = New-Object System.Windows.Forms.Label
$lblStatus.Location = '16,316'; $lblStatus.Size = '504,24'
$lblStatus.Font = New-Object System.Drawing.Font('Segoe UI', 10.5, [System.Drawing.FontStyle]::Bold)

$txtLog = New-Object System.Windows.Forms.TextBox
$txtLog.Multiline = $true; $txtLog.ReadOnly = $true; $txtLog.ScrollBars = 'Vertical'
$txtLog.Location = '16,346'; $txtLog.Size = '504,200'
$txtLog.Font = New-Object System.Drawing.Font('Consolas', 8.5)
$txtLog.BackColor = 'White'

$form.Controls.AddRange(@($chkShow, $chkRemember, $chkAuto, $btnConnect, $btnDisconnect, $lblStatus, $txtLog))

# ---------------------------------------------------------------- tray
$tray = New-Object System.Windows.Forms.NotifyIcon
$tray.Icon = [System.Drawing.SystemIcons]::Shield
$tray.Text = 'Checkpoint VPN'
$tray.Visible = $true
$menu = New-Object System.Windows.Forms.ContextMenuStrip
$menu.Items.Add('Mở', $null, { $form.Show(); $form.WindowState = 'Normal'; $form.Activate() }) | Out-Null
$menu.Items.Add('Kết nối lại', $null, { Start-Reconnect }) | Out-Null
$menu.Items.Add('Thoát', $null, { $script:Quit = $true; $form.Close() }) | Out-Null
$tray.ContextMenuStrip = $menu
$tray.Add_DoubleClick({ $form.Show(); $form.WindowState = 'Normal'; $form.Activate() })

# Thu nhỏ -> ẩn xuống khay
$form.Add_Resize({ if ($form.WindowState -eq 'Minimized') { $form.Hide() } })

# ---------------------------------------------------------------- events
$btnConnect.Add_Click({ Start-Reconnect })

$btnDisconnect.Add_Click({
    if ($Trac) { & $Trac disconnect 2>&1 | Out-Null }
    Refresh-Status
})

$chkAuto.Add_CheckedChanged({
    if ($script:Updating) { return }
    if ($chkAuto.Checked) {
        if (-not (Save-All)) { Refresh-TaskState; return }
        if (-not (Test-Path $PassPath)) {
            [System.Windows.Forms.MessageBox]::Show('Cần nhớ mật khẩu thì mới tự login được.', 'Thiếu mật khẩu', 'OK', 'Warning') | Out-Null
            Refresh-TaskState; return
        }
        & $Installer | Out-Null
    } else {
        & $Installer -Uninstall | Out-Null
    }
    Refresh-TaskState
})

# Kiểm tra tiến trình reconnect + log mỗi 1s, trạng thái VPN mỗi 10s
$tick = 0
$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 1000
$timer.Add_Tick({
    $script:tick++
    Refresh-Log
    if ($script:Job -and $script:Job.HasExited) {
        $code = $script:Job.ExitCode
        $script:Job = $null
        Set-Busy $false
        Refresh-Status
        if ($code -eq 0) { $tray.ShowBalloonTip(3000, 'Checkpoint VPN', 'Đã kết nối lại thành công.', 'Info') }
        else             { $tray.ShowBalloonTip(5000, 'Checkpoint VPN', 'Kết nối lại thất bại, xem log.', 'Error') }
    } elseif ($script:tick % 10 -eq 0 -and -not $script:Job) {
        Refresh-Status
    }
})

$form.Add_FormClosing({
    param($s, $e)
    # Nút X: ẩn xuống khay thay vì thoát (thoát bằng menu khay)
    if (-not $script:Quit -and $e.CloseReason -eq 'UserClosing') { $e.Cancel = $true; $form.Hide(); return }
    $timer.Stop(); $tray.Visible = $false; $tray.Dispose()
})

# ---------------------------------------------------------------- load
$cfg = Load-Config
if ($cfg) {
    $txtSite.Text = $cfg.Site
    $txtName.Text = $cfg.DisplayName
    $txtUser.Text = $cfg.Username
    $txtFp.Text   = $cfg.Fingerprint
    $cboAuth.Text = $(if ($cfg.AuthMethod) { $cfg.AuthMethod } else { 'username-password' })
} else {
    $txtName.Text = 'Work VPN'
    $cboAuth.Text = 'username-password'
}
$txtPass.Text = Load-Password
if ($cfg -and -not $txtPass.Text) { $chkRemember.Checked = $false }

Refresh-TaskState
Refresh-Status
Refresh-Log
$timer.Start()

[System.Windows.Forms.Application]::Run($form)
