[Console]::OutputEncoding=[Text.Encoding]::UTF8
$ProgressPreference='SilentlyContinue'
$ErrorActionPreference='Continue'
$fb=Join-Path $env:LOCALAPPDATA 'K60\platform-tools\fastboot.exe'
$image=Join-Path $env:LOCALAPPDATA 'K60\power-candidate.img'
if((Get-FileHash -LiteralPath $image -Algorithm SHA256).Hash -ne '694ec73bf5813e838f5b74eea19670a53ff3198801530c1f2a994c4b09ea0300'){throw 'Candidate image hash mismatch'}
$limit=[DateTime]::UtcNow.AddMinutes(5)
do{
 $rows=@(& $fb devices | Where-Object {$_ -match '^\S+\s+fastboot(?:\s|$)'})
 if($rows.Count -gt 1){throw 'Multiple Fastboot devices'}
 if($rows.Count -eq 1){break}
 Start-Sleep 3
}while([DateTime]::UtcNow -lt $limit)
if($rows.Count -ne 1){throw 'Physical Fastboot not found'}
$id=($rows[0] -split '\s+')[0]
function Read-BootVar([string]$name){
 $lines=@(& $fb -s $id getvar $name 2>&1 | ForEach-Object {"$_"})
 if($LASTEXITCODE -ne 0){throw "getvar failed: $name"}
 $row=$lines | Where-Object {$_ -match ('^'+[regex]::Escape($name)+':\s*')} | Select-Object -First 1
 if(-not $row){throw "Missing $name"}
 $row.Substring($name.Length+1).Trim()
}
if((Read-BootVar product) -ne 'mondrian' -or (Read-BootVar current-slot) -ne 'b' -or (Read-BootVar is-userspace) -ne 'no'){throw 'Device/slot/mode preflight mismatch'}
foreach($name in 'current-slot','slot-successful:b','slot-retry-count:b','slot-unbootable:b'){"$name=$(Read-BootVar $name)"}
& $fb -s $id boot $image 2>&1 | ForEach-Object {"$_"}
if($LASTEXITCODE -ne 0){throw 'Temporary candidate boot failed'}
'CANDIDATE_FASTBOOT_BOOT_ACCEPTED=1'
