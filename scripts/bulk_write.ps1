# Windows PowerShell 5.1. Keep this process alive from stock through readback.
[CmdletBinding(DefaultParameterSetName='Check')]
param(
    [Parameter(Mandatory=$true)][string]$Work,
    [Parameter(Mandatory=$true)][ValidateSet('dump323','public350')][string]$Recovery,
    [Parameter(ParameterSetName='Check')][switch]$CheckFiles,
    [Parameter(Mandatory=$true,ParameterSetName='Session')][switch]$Session
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$Work=(Resolve-Path -LiteralPath $Work).ProviderPath
$dd=Join-Path $Work 'bin\dd.exe'
$aboot=Join-Path $Work 'bin\aboot_vuln_padded512.mbn'
$want=@{
  $dd='2f3d16ef80d336ff1d270af9c101443a6426600b6d7c6506d984cdbdc7c6e8f9'
  $aboot='bfd297f03cae74f0e249b15eb9c086d4dd9cd6ea6514324188d43c7b54926125'
}
if ($Recovery -ceq 'public350') {
  $twrp=Join-Path $Work 'bin\thor-twrp-3.5.0_9-0.img'
  $twrpBytes=9748480
  $want[$twrp]='39271cac231ee0fc9396f1a0d62f4f1211bb9faf27f7af25a82ce6de9bf8ad92'
  Write-Warning 'Unverified near-match: initial bulk write of public TWRP 3.5.0_9-0.'
} else {
  $twrp=Join-Path $Work 'bin\recovery-3.2.3-1.img'
  $twrpBytes=10485760
  $want[$twrp]='62653cafc031a49eb6fe60e6f08bc75133990e10e87db82821b04cb53b7a4707'
}
function Assert-Binding {
  & python.exe -B (Join-Path $PSScriptRoot 'identity.py') bound
  if ($LASTEXITCODE -ne 0 -or (Resolve-Path -LiteralPath $env:HDX_WORK).ProviderPath -ne $Work) {
    throw 'Wrong stage 00 session'
  }
}
function Assert-Inputs {
  Assert-Binding
  if ($record.start -cne 'locked' -or $record.recovery -cne $Recovery -or
      ($Recovery -ceq 'public350' -and $record.tier -cne 'near-match') -or
      (Get-Content -LiteralPath "$Work\codes\device.txt" -Raw).Trim() -cne $record.serial) {
    throw 'Wrong stage 00 plan or code owner'
  }
  if ((Get-Item -LiteralPath $aboot).Length -ne 347648 -or
      (Get-Item -LiteralPath $twrp).Length -ne $twrpBytes) { throw 'Invalid image lengths' }
  foreach ($path in $want.Keys) {
    if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $want[$path]) { throw "Bad input: $path" }
  }
  $hashes=foreach ($name in 'run1','run2','unlock.code') {
    $file=Join-Path $Work "codes\$name"
    if ((Get-Item -LiteralPath $file).Length -ne 256) { throw 'Invalid code length' }
    (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash
  }
  if (@($hashes | Select-Object -Unique).Count -ne 1) { throw 'Code copies differ' }
}

function Invoke-Checkpoint {
  & python.exe -B (Join-Path $PSScriptRoot 'state.py') $Work @args
  if ($LASTEXITCODE -ne 0) { throw 'Checkpoint failed. Stop.' }
}

function Get-Inventory {
  $os = @(Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop)
  if ($os.Count -ne 1 -or $os[0].SystemDrive -notmatch '^[A-Z]:$' -or
      $os[0].LastBootUpTime -isnot [datetime]) { throw 'Unknown Windows boot' }
  $system = @(Get-Partition -DriveLetter $os[0].SystemDrive[0] -ErrorAction Stop)
  if ($system.Count -ne 1 -or $null -eq $system[0].DiskNumber) { throw 'Unknown OS disk' }
  $disks = @{}
  foreach ($d in Get-Disk -ErrorAction Stop) {
    if ($null -eq $d.Number -or $disks.ContainsKey([int]$d.Number) -or
        [string]::IsNullOrWhiteSpace($d.FriendlyName) -or $d.Size -le 0) { throw 'Ambiguous inventory' }
    $disks[[int]$d.Number] = $d
  }
  $osDisk = [int]$system[0].DiskNumber
  if (!$disks.ContainsKey($osDisk)) { throw 'OS disk absent from inventory' }
  [pscustomobject]@{ Disks=$disks; OS=$osDisk; Boot=$os[0].LastBootUpTime }
}

function Get-OptionalProperty($item, [string]$name) {
  $property = $item.PSObject.Properties[$name]
  if ($null -ne $property) { return $property.Value }
}

function Assert-ClearFlags($item, [string[]]$fields, [string]$message) {
  foreach ($field in $fields) {
    $value = Get-OptionalProperty $item $field
    if ($value -isnot [bool] -or $value) { throw "$message ($field)" }
  }
}

function Assert-SameDisk($old, $current) {
  foreach ($key in 'Number','Size','FriendlyName','IsBoot','IsSystem') {
    if ($old.$key -cne $current.$key) { throw "Disk changed: $key" }
  }
  foreach ($key in 'Path','UniqueId') {
    $a = Get-OptionalProperty $old $key
    $b = Get-OptionalProperty $current $key
    if ($a -and $a -cne $b) { throw "Disk changed: $key" }
  }
}

function Get-ConnectionEvidence([int]$number) {
  $connection = [pscustomobject]@{ Id=$null; Time=$null; UsbSerial=$null }
  try {
    $drive = @(Get-CimInstance -ClassName Win32_DiskDrive -Filter "Index=$number" -ErrorAction Stop)
    if ($drive.Count -ne 1 -or [string]::IsNullOrWhiteSpace($drive[0].PNPDeviceID)) {
      return $connection
    }
    $connection.Id = $drive[0].PNPDeviceID
    $property = Get-PnpDeviceProperty -InstanceId $connection.Id -KeyName DEVPKEY_Device_LastArrivalDate -ErrorAction Stop
    if ($property.Data -is [datetime]) { $connection.Time = $property.Data.ToUniversalTime() }
  } catch {
    # Some bulk-mode disks expose neither a USB serial nor arrival metadata.
  }
  try {
    $id = $connection.Id
    for ($level=0; $id -and $level -lt 8; $level++) {
      if ($id -match '^USB\\VID_[0-9A-F]{4}&PID_[0-9A-F]{4}\\([A-Z0-9_-]+)$') {
        $serial = $Matches[1]
        $capability = Get-PnpDeviceProperty -InstanceId $id -KeyName DEVPKEY_Device_Capabilities -ErrorAction Stop
        # CM_DEVCAP_UNIQUEID distinguishes a device-provided ID from a location ID.
        if ($capability.Data -band 0x10) { $connection.UsbSerial = $serial }
        break
      }
      $parent = Get-PnpDeviceProperty -InstanceId $id -KeyName DEVPKEY_Device_Parent -ErrorAction Stop
      $id = $parent.Data
    }
  } catch {
    # An unavailable serial at selection is allowed.
  }
  return $connection
}

function Assert-Baseline($before, $now) {
  if ($before.Boot -ne $now.Boot -or $before.OS -ne $now.OS) { throw 'Windows boot or OS disk changed' }
  foreach ($n in $before.Disks.Keys) {
    if (!$now.Disks.ContainsKey($n)) { throw 'A baseline disk disappeared' }
    Assert-SameDisk $before.Disks[$n] $now.Disks[$n]
  }
}

function Assert-UnchangedInventory($before) {
  $now = Get-Inventory
  if ($null -eq $now) { throw 'Disk inventory unavailable' }
  Assert-Baseline $before $now
  if ($now.Disks.Count -ne $before.Disks.Count) { throw 'Disk inventory changed' }
  return $now
}

function Assert-Battery($reading, $age) {
  $level = @($reading -match '^\s*level:')
  $scale = @($reading -match '^\s*scale:')
  if ($level.Count -ne 1 -or $level[0] -notmatch '^\s*level:\s*([5-9][0-9]|100)\s*$' -or
      $scale.Count -ne 1 -or $scale[0] -notmatch '^\s*scale:\s*100\s*$' -or
      ($reading -match 'updates stopped')) { throw 'Invalid or low battery reading. Do not erase.' }
  if ($age -isnot [timespan] -or $age.Ticks -lt 0 -or $age.TotalMinutes -ge 5) {
    throw 'Stale battery reading or unknown age. Do not erase.'
  }
  Write-Host "Battery $($level[0].Trim()) / 100, age $([math]::Floor($age.TotalSeconds)) s"
}

function Confirm-EraseChecks($before, $reading, $timer) {
  Assert-Inputs
  $null = Assert-UnchangedInventory $before
  Assert-Battery $reading $timer.Elapsed
  Invoke-Checkpoint begin 01.erase
  try {
    Assert-Inputs
    $null = Assert-UnchangedInventory $before
    Assert-Battery $reading $timer.Elapsed
  } catch {
    Invoke-Checkpoint unknown 01.erase 'Post-approval checks failed. Do not erase.'
    throw
  }
}

function Find-FireDisk($before, $confirmed) {
  Assert-Binding
  $now = Get-Inventory
  Assert-Baseline $before $now
  $added = @($now.Disks.Keys | Where-Object { !$before.Disks.ContainsKey($_) })
  if ($added.Count -ne 1) { throw 'Expected exactly one added disk' }
  $number = $added[0]
  $d = $now.Disks[$number]
  if ($number -eq $now.OS -or $d.FriendlyName -cne 'Qualcomm MMC Storage') {
    throw 'Unsafe or unknown disk'
  }
  Assert-ClearFlags $d @('IsBoot','IsSystem','IsOffline','IsReadOnly') 'Unsafe or unknown disk'
  if ($d.PSObject.Properties['BootFromDisk']) {
    Assert-ClearFlags $d @('BootFromDisk') 'Unsafe or unknown disk'
  }
  if ($record.sectors -le 0 -or $d.Size -ne (512L * $record.sectors)) {
    throw 'Disk capacity differs from stage 00'
  }
  $bus = Get-OptionalProperty $d 'BusType'
  $style = Get-OptionalProperty $d 'PartitionStyle'
  $sectorSize = Get-OptionalProperty $d 'LogicalSectorSize'
  $reportedCount = Get-OptionalProperty $d 'NumberOfPartitions'
  $model = Get-OptionalProperty $d 'Model'
  if ($model) { $model = $model.Trim() }
  if (($bus -and $bus -notin 'USB','Unknown') -or ($style -and $style -ne 'GPT') -or
      ($sectorSize -and $sectorSize -ne 512) -or ($null -ne $reportedCount -and $reportedCount -ne 23) -or
      ($model -and $model -ne 'Unknown' -and $model -notmatch '^Qualcomm MMC Storage(?:\s|$)')) {
    throw 'Unexpected disk metadata'
  }
  $path = Get-OptionalProperty $d 'Path'
  $uniqueId = Get-OptionalProperty $d 'UniqueId'
  foreach ($other in $before.Disks.Values) {
    if (($path -and $path -eq (Get-OptionalProperty $other 'Path')) -or
        ($uniqueId -and $uniqueId -eq (Get-OptionalProperty $other 'UniqueId')) -or
        $other.FriendlyName -match 'Qualcomm MMC Storage') { throw 'Ambiguous Fire identity' }
  }
  $connection = Get-ConnectionEvidence $number
  if ($null -ne $confirmed) {
    Assert-SameDisk $confirmed.Disk $d
    foreach ($field in 'Id','Time','UsbSerial') {
      $saved = $confirmed.Connection.$field
      if ($saved -and $saved -cne $connection.$field) {
        throw "USB connection changed or lost ($field). Confirmation expired."
      }
    }
  }
  $parts = @{}
  foreach ($p in Get-Partition -DiskNumber $number -ErrorAction Stop) {
    $i = [int]$p.PartitionNumber
    if ($p.DiskNumber -ne $number -or $i -lt 1 -or $i -gt 23 -or $parts.ContainsKey($i) -or $p.Size -le 0) {
      throw 'Unsafe partition map'
    }
    Assert-ClearFlags $p @('IsBoot','IsSystem') 'Unsafe partition map'
    if ($i -in 6,18 -and (($p.DriveLetter -and $p.DriveLetter -cne [char]0) -or $p.AccessPaths)) {
      throw 'Target has a Windows mount path'
    }
    $parts[$i] = $p
  }
  if ($parts.Count -ne 23 -or $parts[5].Size -ne 2048 -or $parts[6].Size -ne 2097152 -or
      $parts[18].Size -ne 10485760) { throw 'Unexpected partition count or sizes' }
  # The two actual write targets must not contradict the original sysfs map.
  # This checks the destination independently of the bulk identity evidence.
  if ($record.PSObject.Properties['parts']) {
    foreach ($i in 6,18) {
      $saved = $record.parts."$i"
      if ($saved.Count -ne 2 -or $parts[$i].Offset -ne (512L * $saved[0]) -or
          $parts[$i].Size -ne (512L * $saved[1])) { throw "Write target differs from stage 00 p$i" }
    }
  }
  $end = 34L * 512
  foreach ($p in ($parts.Values | Sort-Object -Property Offset)) {
    $i = [int]$p.PartitionNumber
    if ($null -eq $p.Offset -or $p.Offset -lt $end -or $p.Offset % 512 -ne 0 -or
        $p.Size % 512 -ne 0 -or $p.Offset + $p.Size -gt $d.Size - 33L * 512) {
      throw 'Invalid partition offset or overlap'
    }
    if ($null -ne $confirmed -and
        ($confirmed.Parts[$i].Offset -ne $p.Offset -or $confirmed.Parts[$i].Size -ne $p.Size)) {
      throw 'Partition extent changed. Confirmation expired.'
    }
    $end = $p.Offset + $p.Size
  }
  if ($record.PSObject.Properties['boot_uuid']) {
    $expected = [guid]::Empty
    $actual = [guid]::Empty
    if (![guid]::TryParse([string]$record.boot_uuid, [ref]$expected) -or $expected -eq [guid]::Empty -or
        ![guid]::TryParse([string](Get-OptionalProperty $parts[8] 'Guid'), [ref]$actual) -or $actual -ne $expected) {
      throw 'Boot partition GUID differs from stage 00'
    }
  }
  [pscustomobject]@{ Disk=$d; Connection=$connection; Parts=$parts }
}

function Invoke-CheckedDd([string[]]$arguments) {
  # dd 0.5 writes its banner to stderr on success under PowerShell 5.1.
  $ErrorActionPreference='Continue'
  $global:LASTEXITCODE=-1
  & $dd @arguments 2>&1 | ForEach-Object { Write-Host "$_" }
  if ($LASTEXITCODE -ne 0) { throw "dd exit $LASTEXITCODE. Stay in bulk mode." }
}

function Write-FirePart([int]$part,[string]$source,[string]$label) {
  $step = "01.p$part"
  $number = $target.Disk.Number
  $len = (Get-Item -LiteralPath $source).Length
  if ($len -le 0 -or $len % 512 -ne 0 -or $len -gt $target.Parts[$part].Size) { throw 'Invalid size' }
  $dst = "\\?\Device\Harddisk$number\Partition$part"
  $rb = Join-Path $logs "p$part.bin"
  $null = Find-FireDisk $before $target
  Write-Host "Overwrite $len bytes of $label on Harddisk$number p$part. Previous contents lost."
  Write-Host 'Original locked state restore: Unverified. Require equal length and SHA-256 on readback.'
  Invoke-Checkpoint begin $step "Harddisk$number"
  try {
    Assert-Inputs
    $null = Find-FireDisk $before $target
    Invoke-CheckedDd @("if=$source","of=$dst",'bs=512',"count=$($len/512)")
    $null = Find-FireDisk $before $target
    Invoke-CheckedDd @("if=$dst","of=$rb",'bs=512',"count=$($len/512)")
    $null = Find-FireDisk $before $target
    if ((Get-Item -LiteralPath $rb).Length -ne $len -or
        (Get-FileHash -LiteralPath $rb -Algorithm SHA256).Hash -ne $want[$source]) {
      throw "Readback failed p$part. Do not reboot."
    }
    Invoke-Checkpoint verify $step "Readback matched $len bytes and pinned SHA-256"
    Write-Host "MATCH p$part ($len bytes)"
  } catch {
    Invoke-Checkpoint unknown $step
    throw
  }
}

Assert-Binding
$record=Get-Content -LiteralPath "$Work\inventory.json" -Raw | ConvertFrom-Json
Assert-Inputs
Write-Host 'Inputs OK'
if ($PSCmdlet.ParameterSetName -eq 'Check') { return }
if (!$Session) { throw 'Interactive session required' }
Invoke-Checkpoint require '00' verified
Invoke-Checkpoint require downloads verified
Invoke-Checkpoint require 03.preflight verified
Invoke-Checkpoint require '01' in_progress
Invoke-Checkpoint require 01.isolation verified
Invoke-Checkpoint require 01.erase not_started
Invoke-Checkpoint require 01.p6 not_started
Invoke-Checkpoint require 01.p18 not_started
& python.exe -B (Join-Path $PSScriptRoot 'identity.py') check device
if ($LASTEXITCODE -ne 0) { throw 'Stock identity check failed' }
$timer = [Diagnostics.Stopwatch]::StartNew()
$battery = @(& $env:ADB -s $record.serial shell dumpsys battery)
if ($LASTEXITCODE -ne 0) { throw 'Battery read failed. Do not erase.' }
Assert-Battery $battery $timer.Elapsed
if ((Read-Host 'After stage 01 confirms fastboot in the other window, type BASELINE') -cne 'BASELINE') {
  throw 'Fastboot not confirmed'
}
$before = Get-Inventory
if (@($before.Disks.Values | Where-Object { $_.FriendlyName -match 'Qualcomm MMC Storage' }).Count) {
  throw 'Possible Fire already present. No valid baseline.'
}
$before.Disks.Values | Select-Object Number,FriendlyName,Size | Format-Table | Out-Host
$logs = Join-Path $Work ('readback-'+[Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $logs | Out-Null
Write-Host 'BASELINE OK. Review the erase gate in stage 01.'
try {
  if ((Read-Host 'After review and fastboot identification, type CHECK for pre-erase checks') -cne 'CHECK') {
    throw 'Erase review incomplete'
  }
  Confirm-EraseChecks $before $battery $timer
  Write-Host 'ERASE CHECKS OK. Reconfirm fastboot and perform the approved erase immediately.'
  if ((Read-Host 'After erase reports OKAY, type ARM before fastboot reboot') -cne 'ARM') {
    throw 'Transition not armed'
  }
  Assert-Binding
  Invoke-Checkpoint require 01.erase in_progress
  $before = Assert-UnchangedInventory $before
  Write-Host 'REBOOT BASELINE OK. Follow the fastboot reboot step immediately.'
  if ((Read-Host 'After the approved transition and cancellation of all prompts, type SCAN') -cne 'SCAN') {
    throw 'No scan requested'
  }
  Invoke-Checkpoint require 01.erase verified
  $target = Find-FireDisk $before $null
  if ($target.Connection.UsbSerial) {
    Set-Content -LiteralPath (Join-Path $logs 'usb-serial.txt') -Encoding Ascii -Value $target.Connection.UsbSerial
  }
  Write-Host "DryRun: Harddisk$($target.Disk.Number) Qualcomm MMC Storage $($target.Disk.Size) bytes"
  foreach ($i in 5,6,18) {
    Write-Host "p$i start sector $($target.Parts[$i].Offset/512) bytes $($target.Parts[$i].Size)"
  }
  Write-FirePart 6 $aboot 'aboot'
  Invoke-Checkpoint require 01.p6 verified
  Write-FirePart 18 $twrp 'recovery'
  Write-Host 'DONE both matched'
} catch {
  Invoke-Checkpoint unknown '01' 'Bulk session stopped. Preserve power and inspect live state.'
  throw
}
