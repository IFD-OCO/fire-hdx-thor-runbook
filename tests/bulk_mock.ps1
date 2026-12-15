# Run from the checkout with Windows PowerShell 5.1. No connected device is used.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

# Load only the production validation functions. Never execute bulk_write.ps1's
# interactive entry point or load its raw-write functions into this process.
$scriptPath = Join-Path $PSScriptRoot '..\scripts\bulk_write.ps1'
$tokens = $null
$parseErrors = $null
$ast = [Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count) { throw ($parseErrors | Out-String) }
$functionNames = 'Get-OptionalProperty','Assert-ClearFlags','Assert-SameDisk','Assert-Baseline',
  'Assert-UnchangedInventory','Assert-Battery','Confirm-EraseChecks','Find-FireDisk'
foreach ($name in $functionNames) {
  $definition = $ast.Find({
    param($node)
    $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
  }, $false)
  if ($null -eq $definition) { throw "Validation function missing: $name" }
  . ([scriptblock]::Create($definition.Extent.Text))
}

function Assert-Binding {}
function Assert-Inputs {}
function Invoke-Checkpoint($action,$step) {
  if ($step -cne '01.erase') { throw 'Unexpected checkpoint' }
  $script:events += $action
  if ($action -eq 'begin') { & $script:duringApproval }
}
function Get-Inventory { $script:mockInventory }
function Get-ConnectionEvidence([int]$number) { $script:mockConnection }
function Get-Partition([int]$DiskNumber, $ErrorAction) {
  if ($DiskNumber -ne 7) { throw "Unexpected partition query for disk $DiskNumber" }
  $script:mockParts
}

function Assert-Rejected([string]$label, [string]$message, [scriptblock]$operation) {
  try {
    $null = & $operation
  } catch {
    if ($_.Exception.Message -notlike "*$message*") { throw }
    Write-Host "PASS $label"
    return
  }
  throw "Unexpected acceptance: $label"
}

$record = [pscustomobject]@{ sectors=122142720 }
$osDisk = [pscustomobject]@{
  Number=0; Size=500000000000L; FriendlyName='Windows disk'; IsBoot=$true; IsSystem=$true
}
$fire = [pscustomobject]@{
  Number=7; Size=62537072640L; FriendlyName='Qualcomm MMC Storage'
  IsBoot=$false; IsSystem=$false; IsOffline=$false; IsReadOnly=$false
}
$boot = [datetime]'2026-12-13T00:01:00Z'
$before = [pscustomobject]@{ Disks=@{ 0=$osDisk }; OS=0; Boot=$boot }
$script:mockInventory = $before
$script:events = @()
$script:duringApproval = {}
$timer = [pscustomobject]@{ Elapsed=[timespan]::FromSeconds(30) }
$battery = @('  level: 50','  scale: 100')
Confirm-EraseChecks $before $battery $timer
if (($events -join ',') -cne 'begin') { throw 'Expected one approval' }
Write-Host 'PASS fresh 50 percent battery and unchanged disks'

$script:events = @()
Assert-Rejected 'missing battery' 'Invalid or low' { Confirm-EraseChecks $before @() $timer }
Assert-Rejected 'low battery' 'Invalid or low' { Confirm-EraseChecks $before @('level: 49','scale: 100') $timer }
Assert-Rejected 'wrong scale' 'Invalid or low' { Confirm-EraseChecks $before @('level: 60','scale: 200') $timer }
Assert-Rejected 'ambiguous battery' 'Invalid or low' { Confirm-EraseChecks $before ($battery + 'level: 80') $timer }
$timer.Elapsed = $null
Assert-Rejected 'missing age' 'unknown age' { Confirm-EraseChecks $before $battery $timer }
$timer.Elapsed = [timespan]::FromMinutes(5)
Assert-Rejected 'expired before approval' 'Stale battery' { Confirm-EraseChecks $before $battery $timer }
$timer.Elapsed = [timespan]::FromSeconds(299)
$script:mockInventory = $null
Assert-Rejected 'no inventory' 'inventory unavailable' { Confirm-EraseChecks $before $battery $timer }
$replacement = $osDisk.PSObject.Copy()
$replacement.Size += 512
$script:mockInventory = [pscustomobject]@{ Disks=@{ 0=$replacement }; OS=0; Boot=$boot }
Assert-Rejected 'changed disk at same number' 'Disk changed: Size' { Confirm-EraseChecks $before $battery $timer }
$script:mockInventory = [pscustomobject]@{ Disks=@{ 0=$osDisk; 7=$fire }; OS=0; Boot=$boot }
Assert-Rejected 'disk added before approval' 'Disk inventory changed' { Confirm-EraseChecks $before $battery $timer }
if ($events.Count) { throw 'Requested approval with invalid evidence' }

$addedDisk = $mockInventory
$script:mockInventory = $before
$script:duringApproval = { $script:mockInventory = $addedDisk }
Assert-Rejected 'disk added during approval' 'Disk inventory changed' { Confirm-EraseChecks $before $battery $timer }
if (($events -join ',') -cne 'begin,unknown') { throw 'Disk change did not invalidate approval' }
$script:events = @()
$script:mockInventory = $before
$script:duringApproval = { $timer.Elapsed = [timespan]::FromMinutes(5) }
Assert-Rejected 'battery expired during approval' 'Stale battery' { Confirm-EraseChecks $before $battery $timer }
if (($events -join ',') -cne 'begin,unknown') { throw 'Stale reading did not invalidate approval' }
$script:mockInventory = $addedDisk
$script:mockConnection = [pscustomobject]@{ Id=$null; Time=$null; UsbSerial=$null }
$observedSizes = @{ 5=2048L; 6=2097152L; 18=10485760L }
$offset = 17408L
$script:mockParts = foreach ($n in 1..23) {
  $size = if ($observedSizes.ContainsKey($n)) { $observedSizes[$n] } else { 4096L }
  [pscustomobject]@{
    PartitionNumber=$n; DiskNumber=7; Offset=$offset; Size=$size
    IsBoot=$false; IsSystem=$false; DriveLetter=[char]0; AccessPaths=$null
  }
  $offset += $size
}

$target = Find-FireDisk $before $null
if ($target.Disk.Number -ne 7 -or $target.Parts.Count -ne 23) { throw 'Wrong selected disk' }
$null = Find-FireDisk $before $target
Write-Host 'PASS observed sizes and disk name without GUID, USB serial or arrival time'

# The remaining extents are synthetic. Also exercise the saved target map.
$map = [pscustomobject]@{
  '6'=@(($target.Parts[6].Offset / 512),4096)
  '18'=@(($target.Parts[18].Offset / 512),20480)
}
$record | Add-Member -MemberType NoteProperty -Name parts -Value $map
$null = Find-FireDisk $before $null
$map.'6'[0] += 1
Assert-Rejected 'wrong original write offset' 'Write target differs from stage 00' { Find-FireDisk $before $null }
$map.'6'[0] -= 1

$mockInventory.Disks[8] = $fire
Assert-Rejected 'two disks appeared' 'exactly one added disk' { Find-FireDisk $before $null }
$mockInventory.Disks.Remove(8)

$fire.Size += 512
Assert-Rejected 'whole disk capacity mismatch' 'capacity differs from stage 00' { Find-FireDisk $before $null }
$fire.Size -= 512
$fire | Add-Member -MemberType NoteProperty -Name NumberOfPartitions -Value 24
Assert-Rejected 'reported partition count disagrees' 'Unexpected disk metadata' { Find-FireDisk $before $null }
$fire.NumberOfPartitions = 23
$fire | Add-Member -MemberType NoteProperty -Name Model -Value 'Another model'
Assert-Rejected 'reported model disagrees' 'Unexpected disk metadata' { Find-FireDisk $before $null }
$fire.Model = 'Qualcomm MMC Storage USB Device'
$target.Parts[18].Size -= 512
Assert-Rejected 'p18 capacity mismatch' 'partition count or sizes' { Find-FireDisk $before $null }
$target.Parts[18].Size += 512

$fire.IsSystem = $true
Assert-Rejected 'system disk excluded' 'Unsafe or unknown disk' { Find-FireDisk $before $null }
$fire.IsSystem = $false
$mockInventory.OS = 7
Assert-Rejected 'Windows OS moved to candidate' 'OS disk changed' { Find-FireDisk $before $null }
$mockInventory.OS = 0
$fire.IsBoot = $true
Assert-Rejected 'boot disk excluded' 'Unsafe or unknown disk' { Find-FireDisk $before $null }
$fire.IsBoot = $null
Assert-Rejected 'unknown boot flag excluded' 'Unsafe or unknown disk' { Find-FireDisk $before $null }
$fire.IsBoot = ''
Assert-Rejected 'untyped boot flag excluded' 'Unsafe or unknown disk' { Find-FireDisk $before $null }
$fire.IsBoot = $false
$target.Parts[6].AccessPaths = @('T:\')
Assert-Rejected 'mounted write target excluded' 'Windows mount path' { Find-FireDisk $before $null }
$target.Parts[6].AccessPaths = $null

$movedPart = $target.Parts[23]
$mockParts[22] = $movedPart.PSObject.Copy()
$mockParts[22].Offset += 512
Assert-Rejected 'partition moved after scan' 'Partition extent changed' { Find-FireDisk $before $target }
$mockParts[22] = $movedPart

$record | Add-Member -MemberType NoteProperty -Name boot_uuid -Value 'd6bf7181-e486-4f31-96db-8c22f83f0b59'
Assert-Rejected 'recorded GUID absent from bulk disk' 'GUID differs from stage 00' { Find-FireDisk $before $null }
$target.Parts[8] | Add-Member -MemberType NoteProperty -Name Guid -Value 'ca90ceee-4688-4ad9-bd58-38051bb0b431'
Assert-Rejected 'recorded GUID differs' 'GUID differs from stage 00' { Find-FireDisk $before $null }
$target.Parts[8].Guid = $record.boot_uuid
$null = Find-FireDisk $before $null
Write-Host 'PASS recorded GUID matches'

$script:mockConnection = [pscustomobject]@{ Id='mock-device'; Time=$boot; UsbSerial='mock-serial' }
$null = Find-FireDisk $before $target
Write-Host 'PASS optional connection evidence unavailable at selection'
$target = Find-FireDisk $before $null
$null = Find-FireDisk $before $target
Write-Host 'PASS unchanged connection evidence'
$changed = @{ Id='other-device'; Time=$boot.AddMinutes(1); UsbSerial='other-serial' }
foreach ($field in $changed.Keys) {
  $script:mockConnection = $target.Connection.PSObject.Copy()
  $mockConnection.$field = $null
  Assert-Rejected "lost $field" "lost ($field)" { Find-FireDisk $before $target }
  $mockConnection.$field = $changed[$field]
  Assert-Rejected "changed $field" "lost ($field)" { Find-FireDisk $before $target }
}
