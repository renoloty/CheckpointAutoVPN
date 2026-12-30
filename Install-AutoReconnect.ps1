<#
  Tạo Scheduled Task chạy Reconnect-CheckpointVPN.ps1 (ẩn cửa sổ) khi:
    - Máy thức dậy từ Sleep/Hibernate (Power-Troubleshooter event 1)
    - Thoát Modern Standby (Kernel-Power event 507)
    - Đăng nhập Windows / mở khoá máy
  Chạy dưới tài khoản hiện tại (cần để giải mã password.dat). Không cần quyền admin.
  Gỡ:  .\Install-AutoReconnect.ps1 -Uninstall
#>
param([switch]$Uninstall)

$TaskName = 'Checkpoint VPN Auto Reconnect'

if ($Uninstall) {
    Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
    Write-Host "Đã gỡ task '$TaskName'." -ForegroundColor Yellow
    return
}

$Here   = Split-Path -Parent $MyInvocation.MyCommand.Path
$Script = Join-Path $Here 'Reconnect-CheckpointVPN.ps1'
if (-not (Test-Path (Join-Path $Here 'config.json'))) {
    Write-Host "Chưa có config. Chạy trước: .\Reconnect-CheckpointVPN.ps1 -Setup" -ForegroundColor Red
    return
}

$User = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
$TaskArgs = "--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$Script`" -DelaySeconds 10"

function Esc([string]$s) { [System.Security.SecurityElement]::Escape($s) }

$xml = @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.4" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo>
    <Description>Tự xoá / thêm lại site Check Point Endpoint Security và login lại sau khi wake hoặc đăng nhập.</Description>
  </RegistrationInfo>
  <Triggers>
    <EventTrigger>
      <Enabled>true</Enabled>
      <Subscription>&lt;QueryList&gt;&lt;Query Id="0" Path="System"&gt;&lt;Select Path="System"&gt;*[System[Provider[@Name='Microsoft-Windows-Power-Troubleshooter'] and EventID=1]]&lt;/Select&gt;&lt;/Query&gt;&lt;/QueryList&gt;</Subscription>
    </EventTrigger>
    <EventTrigger>
      <Enabled>true</Enabled>
      <Subscription>&lt;QueryList&gt;&lt;Query Id="0" Path="System"&gt;&lt;Select Path="System"&gt;*[System[Provider[@Name='Microsoft-Windows-Kernel-Power'] and EventID=507]]&lt;/Select&gt;&lt;/Query&gt;&lt;/QueryList&gt;</Subscription>
    </EventTrigger>
    <LogonTrigger>
      <Enabled>true</Enabled>
      <UserId>$(Esc $User)</UserId>
      <Delay>PT20S</Delay>
    </LogonTrigger>
    <SessionStateChangeTrigger>
      <Enabled>true</Enabled>
      <StateChange>SessionUnlock</StateChange>
      <UserId>$(Esc $User)</UserId>
    </SessionStateChangeTrigger>
  </Triggers>
  <Principals>
    <Principal id="Author">
      <UserId>$(Esc $User)</UserId>
      <LogonType>InteractiveToken</LogonType>
      <RunLevel>LeastPrivilege</RunLevel>
    </Principal>
  </Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <ExecutionTimeLimit>PT15M</ExecutionTimeLimit>
    <StartWhenAvailable>true</StartWhenAvailable>
    <Enabled>true</Enabled>
  </Settings>
  <Actions Context="Author">
    <Exec>
      <Command>conhost.exe</Command>
      <Arguments>$(Esc $TaskArgs)</Arguments>
      <WorkingDirectory>$(Esc $Here)</WorkingDirectory>
    </Exec>
  </Actions>
</Task>
"@

Register-ScheduledTask -TaskName $TaskName -Xml $xml -Force | Out-Null
Write-Host "Đã tạo task '$TaskName' cho $User." -ForegroundColor Green
Write-Host "Từ giờ mỗi lần wake / đăng nhập / mở khoá, VPN sẽ tự kết nối lại. Log: $(Join-Path $Here 'reconnect.log')"
