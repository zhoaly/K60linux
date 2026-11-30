param([string]$UpstreamAlias='WLAN')
$ErrorActionPreference='Stop'
$ProgressPreference='SilentlyContinue'
[Console]::OutputEncoding=[Text.Encoding]::UTF8
if(-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Administrator token required'}
$usb=@(Get-NetAdapter | Where-Object {$_.MacAddress -eq '02-60-00-00-00-02' -and $_.Status -eq 'Up'})
if($usb.Count -ne 1){throw 'Expected exactly one active K60 USB network adapter'}
$up=Get-NetAdapter -Name $UpstreamAlias
if($up.Status -ne 'Up' -or $up.InterfaceGuid -eq $usb[0].InterfaceGuid){throw 'Invalid upstream adapter'}
$conflicts=@(Get-NetIPAddress -AddressFamily IPv4 | Where-Object {$_.IPAddress -like '192.168.137.*' -and $_.InterfaceIndex -ne $usb[0].ifIndex})
if($conflicts.Count){throw '192.168.137.0/24 conflicts with an existing interface'}
$share=New-Object -ComObject HNetCfg.HNetShare
$connections=@($share.EnumEveryConnection())
$public=$private=$null
foreach($connection in $connections){
 $props=$share.NetConnectionProps($connection)
 $config=$share.INetSharingConfigurationForINetConnection($connection)
 if($config.SharingEnabled -and $props.Guid -notin @(([guid]$up.InterfaceGuid).ToString('B'),([guid]$usb[0].InterfaceGuid).ToString('B'))){throw "Existing unrelated ICS connection: $($props.Name)"}
 if($props.Guid -eq ([guid]$up.InterfaceGuid).ToString('B')){$public=$config}
 if($props.Guid -eq ([guid]$usb[0].InterfaceGuid).ToString('B')){$private=$config}
}
if(-not $public -or -not $private){throw 'ICS adapters not found'}
$dir=Join-Path $env:LOCALAPPDATA 'K60\headless'
[void][IO.Directory]::CreateDirectory($dir)
$state=[ordered]@{Time=[DateTime]::UtcNow.ToString('o');Upstream=$up.Name;UpstreamGuid=$up.InterfaceGuid;UsbName=$usb[0].Name;UsbGuid=$usb[0].InterfaceGuid;PublicEnabled=$public.SharingEnabled;PrivateEnabled=$private.SharingEnabled;UsbIPv4=@(Get-NetIPAddress -InterfaceIndex $usb[0].ifIndex -AddressFamily IPv4 | Select-Object IPAddress,PrefixLength);SharedAccessStart=(Get-Service SharedAccess).StartType.ToString()}
$state | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $dir ('network-before-'+[DateTime]::UtcNow.ToString('yyyyMMddHHmmss')+'.json')) -Encoding UTF8
if(-not $public.SharingEnabled){$public.EnableSharing(0)}
if(-not $private.SharingEnabled){$private.EnableSharing(1)}
Set-Service SharedAccess -StartupType Automatic
Start-Sleep 3
$address=@(Get-NetIPAddress -InterfaceIndex $usb[0].ifIndex -AddressFamily IPv4 | Where-Object {$_.IPAddress -eq '192.168.137.1' -and $_.PrefixLength -eq 24})
if($address.Count -ne 1){throw 'ICS did not configure expected 192.168.137.1/24; inspect before configuring phone'}
"USB_ADAPTER=$($usb[0].Name) GUID=$($usb[0].InterfaceGuid) INDEX=$($usb[0].ifIndex)"
"UPSTREAM=$($up.Name)"
'ICS_GATEWAY=192.168.137.1/24'
'PHONE_ADDRESS=192.168.137.2/24'
'ICS_CONFIGURED=1'
