
& {
$ErrorActionPreference='Continue'
if(-not([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Administrator required'}
$bad=[System.Collections.Generic.List[string]]::new()
function Do($n,$a){try{& $a;Write-Host "[OK] $n" -ForegroundColor Green}catch{$bad.Add("$n : $($_.Exception.Message)");Write-Host "[FAIL] $n : $($_.Exception.Message)" -ForegroundColor Red}}
Write-Host "`n=== TAILSCALE FULL WIPE ===" -ForegroundColor Cyan

Do 'Stop processes' {
Get-CimInstance Win32_Process | Where-Object {($_.Name+' '+$_.ExecutablePath+' '+$_.CommandLine) -match '(?i)tailscale|tailscaled|tailscale-ipn'} | ForEach-Object {Stop-Process -Id $_.ProcessId -Force -ErrorAction Stop}
}
Do 'Uninstall registered applications' {
$roots=@('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall','HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall')
foreach($r in $roots){Get-ChildItem $r | ForEach-Object {$v=Get-ItemProperty $_.PSPath;if($v.DisplayName -match '(?i)Tailscale'){if($_.PSChildName -match '^\{[0-9A-Fa-f-]+\}$'){$p=Start-Process msiexec.exe -ArgumentList "/x $($_.PSChildName) /qn /norestart" -Wait -PassThru;if($p.ExitCode -notin @(0,1605,1614,3010)){throw "MSI $($p.ExitCode)"}}elseif($v.QuietUninstallString -or $v.UninstallString){$u=$v.QuietUninstallString;if(!$u){$u=$v.UninstallString};if($u -match '(?i)msiexec.*?(\{[^}]+\})'){$p=Start-Process msiexec.exe -ArgumentList "/x $($Matches[1]) /qn /norestart" -Wait -PassThru;if($p.ExitCode -notin @(0,1605,1614,3010)){throw "MSI $($p.ExitCode)"}}else{Write-Warning "Non-MSI uninstaller requires review: $u"}}}}}
}
Do 'Remove services and drivers' {
Get-CimInstance Win32_Service | Where-Object {($_.Name+' '+$_.DisplayName+' '+$_.PathName) -match '(?i)tailscale|tailscaled'} | ForEach-Object {Stop-Service $_.Name -Force -ErrorAction SilentlyContinue;sc.exe delete $_.Name | Out-Null}
}
Do 'Remove scheduled tasks' {
Get-ScheduledTask | Where-Object {($_.TaskName+' '+$_.TaskPath) -match '(?i)tailscale'} | Unregister-ScheduledTask -Confirm:$false
}
Do 'Remove network adapters' {
Get-NetAdapter -IncludeHidden | Where-Object {($_.Name+' '+$_.InterfaceDescription) -match '(?i)tailscale'} | ForEach-Object {Disable-NetAdapter -Name $_.Name -Confirm:$false -ErrorAction SilentlyContinue;if($_.InterfaceGuid){pnputil.exe /remove-device "$($_.InterfaceGuid)"}}
}
Do 'Remove Tailscale driver packages' {
$b=(pnputil.exe /enum-drivers | Out-String) -split '(?=Published Name\s*:)'
foreach($x in $b){if($x -match '(?i)tailscale' -and $x -match '(?i)Published Name\s*:\s*(oem\d+\.inf)'){pnputil.exe /delete-driver $Matches[1] /uninstall /force}}
}
Do 'Remove all-user files, data, caches and shortcuts' {
$paths=@("$env:ProgramFiles\Tailscale","${env:ProgramFiles(x86)}\Tailscale","$env:ProgramData\Tailscale","$env:ProgramData\Tailscale IPN","$env:LOCALAPPDATA\Tailscale","$env:APPDATA\Tailscale","$env:USERPROFILE\.tailscale")
Get-ChildItem C:\Users -Directory | ForEach-Object {$u=$_.FullName;$paths+=@("$u\AppData\Local\Tailscale","$u\AppData\Local\Tailscale IPN","$u\AppData\Roaming\Tailscale","$u\AppData\Roaming\Tailscale IPN","$u\.tailscale","$u\Desktop","$u\AppData\Roaming\Microsoft\Windows\Start Menu","$u\AppData\Roaming\Microsoft\Internet Explorer\Quick Launch")}
$paths|Select-Object -Unique|ForEach-Object {if(Test-Path $_){if($_ -match '(?i)Desktop|Start Menu|Quick Launch'){Get-ChildItem $_ -Recurse -Force -ErrorAction SilentlyContinue | Where-Object Name -Match '(?i)tailscale' | Remove-Item -Recurse -Force -ErrorAction Stop}else{Remove-Item $_ -Recurse -Force -ErrorAction Stop}}}
foreach($d in @("$env:ProgramData\Microsoft\Windows\Start Menu\Programs","$env:PUBLIC\Desktop")){Get-ChildItem $d -Recurse -Force -ErrorAction SilentlyContinue | Where-Object Name -Match '(?i)tailscale' | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue}
}
Do 'Remove machine registry traces' {
$keys=@('HKLM:\SOFTWARE\Tailscale','HKLM:\SOFTWARE\WOW6432Node\Tailscale','HKLM:\SYSTEM\CurrentControlSet\Services\Tailscale','HKLM:\SYSTEM\CurrentControlSet\Services\TailscaleIPN','HKLM:\SYSTEM\CurrentControlSet\Services\TailscaleTunnel','HKLM:\SOFTWARE\Classes\tailscale','HKLM:\SOFTWARE\Classes\tailscale-ipn')
foreach($k in $keys){if(Test-Path $k){Remove-Item $k -Recurse -Force -ErrorAction Stop}}
foreach($r in @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall','HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall')){Get-ChildItem $r | ForEach-Object {if((Get-ItemProperty $_.PSPath).DisplayName -match '(?i)Tailscale'){Remove-Item $_.PSPath -Recurse -Force}}}
}
Do 'Remove per-user registry traces' {
Get-ChildItem Registry::HKEY_USERS | ForEach-Object {$base=$_.PSPath;foreach($k in @("$base\Software\Tailscale","$base\Software\Classes\tailscale","$base\Software\Classes\tailscale-ipn")){if(Test-Path $k){Remove-Item $k -Recurse -Force}}}
}
Do 'Remove Windows Installer and AppX remnants' {
Get-AppxPackage -AllUsers -ErrorAction SilentlyContinue | Where-Object {$_.Name -match '(?i)Tailscale'} | ForEach-Object {Remove-AppxPackage -Package $_.PackageFullName -AllUsers -ErrorAction Stop}
}
Do 'Flush DNS' {ipconfig.exe /flushdns | Out-Null}

Write-Host "`n=== FINAL VERIFICATION ===" -ForegroundColor Cyan
$left=@()
$left+=Get-CimInstance Win32_Service | Where-Object {($_.Name+' '+$_.DisplayName+' '+$_.PathName) -match '(?i)tailscale|tailscaled'}
$left+=Get-CimInstance Win32_Process | Where-Object {($_.Name+' '+$_.ExecutablePath) -match '(?i)tailscale|tailscaled'}
$left+=Get-NetAdapter -IncludeHidden | Where-Object {($_.Name+' '+$_.InterfaceDescription) -match '(?i)tailscale'}
if($left.Count){Write-Host "Remaining active components: $($left.Count)" -ForegroundColor Yellow}else{Write-Host 'No matching active services, processes or adapters.' -ForegroundColor Green}
if($bad.Count){Write-Host "`nFailed operations ($($bad.Count)):" -ForegroundColor Red;$bad|ForEach-Object {Write-Host $_ -ForegroundColor Red}}
Write-Host "`nRestart Windows to finalize pending driver and service removal." -ForegroundColor Yellow
}
