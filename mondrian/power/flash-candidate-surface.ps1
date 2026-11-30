[Console]::OutputEncoding=[Text.Encoding]::UTF8
$ProgressPreference='SilentlyContinue'
$ErrorActionPreference='Continue'
$root=Join-Path $env:LOCALAPPDATA 'K60'
$fb=Join-Path $root 'platform-tools\fastboot.exe'
$image=Join-Path $root 'power-candidate.img'
$backup=Join-Path $root 'firmware\V14.0.28.0.TMNCNXM\boot-probes\ubuntu-internal-long-run\boot-mondrian-ubuntu-internal-long-run.img'
if ((Get-Item $image).Length -ne 119246848 -or (Get-FileHash $image).Hash -ne '694ec73bf5813e838f5b74eea19670a53ff3198801530c1f2a994c4b09ea0300') { throw 'Candidate mismatch' }
if ((Get-Item $backup).Length -ne 119246848 -or (Get-FileHash $backup).Hash -ne '44f6fe6c0a7f2b498af0eda0d16fd1f6cd6314d22143799429006f12e883b892') { throw 'Ubuntu rollback image mismatch' }
$until=[DateTime]::UtcNow.AddMinutes(5)
do {
 $rows=@(& $fb devices | Where-Object { $_ -match '^\S+\s+fastboot(?:\s|$)' })
 if($rows.Count -gt 1){throw 'Multiple fastboot devices'}
 if($rows.Count -eq 1){break}
 Start-Sleep 3
} while([DateTime]::UtcNow -lt $until)
if($rows.Count -ne 1){throw 'Fastboot device not found'}
$serial=($rows[0] -split '\s+')[0]
function Read-BootVar([string]$name){
 $lines=@(& $fb -s $serial getvar $name 2>&1 | ForEach-Object {"$_"})
 if($LASTEXITCODE -ne 0){throw "getvar failed: $name"}
 $row=$lines | Where-Object {$_ -match ('^'+[regex]::Escape($name)+':\s*')} | Select-Object -First 1
 if(-not $row){throw "Missing $name"}
 $row.Substring($name.Length+1).Trim()
}
if((Read-BootVar product) -ne 'mondrian' -or (Read-BootVar current-slot) -ne 'b' -or (Read-BootVar is-userspace) -ne 'no' -or (Read-BootVar unlocked) -ne 'yes' -or (Read-BootVar 'partition-size:boot_b') -ne '0xC000000'){throw 'Device, slot, lock or partition preflight mismatch'}
foreach($name in 'current-slot','slot-successful:b','slot-retry-count:b','slot-unbootable:b'){"$name=$(Read-BootVar $name)"}
'PREFLIGHT_OK=1'
& $fb -s $serial flash boot_b $image 2>&1 | ForEach-Object {"$_"}
if($LASTEXITCODE -ne 0){throw 'boot_b flash failed; stay in Fastboot'}
'BOOT_B_FLASH_OK=1'
& $fb -s $serial reboot 2>&1 | ForEach-Object {"$_"}
if($LASTEXITCODE -ne 0){throw 'Reboot command failed; inspect Fastboot'}
'REBOOT_REQUESTED=1'
