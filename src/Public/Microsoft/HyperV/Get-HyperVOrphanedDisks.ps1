<#PSScriptInfo

.VERSION 1.0.2

.GUID 91726261-d7da-434c-a753-da4fd2cb7c5f

.AUTHOR Jason Cook

.COMPANYNAME Tectic

.COPYRIGHT Copyright (c) Tectic 2026

.TAGS 

.LICENSEURI 

.PROJECTURI 

.ICONURI 

.EXTERNALMODULEDEPENDENCIES 

.REQUIREDSCRIPTS 

.EXTERNALSCRIPTDEPENDENCIES 

.RELEASENOTES


.PRIVATEDATA


#>
<#

.DESCRIPTION
Get all orphaned Hyper-V disks in a cluster or on a single host.

.PARAMETER ClusterName
The hostname of the cluster to run against.
.PARAMETER Cluster
Run against the local cluster.
.PARAMETER ComputerName
The name of a single standalone Hyper-V host to run against. If neither a cluster nor a computer is specified, the local computer is checked.
When used with -Cluster or -ClusterName, an array of cluster nodes to check instead of all online nodes.
.PARAMETER Path
An array of paths to search for disks. For clusters, defaults to all Cluster Shared Volumes. For a single host, defaults to the host's default virtual hard disk path and the folders of all attached disks.
.PARAMETER FileTypes
An array of file types to include.
.EXAMPLE
Get-HyperVOrphanedClusterDisks -Cluster
Check the local cluster.
.EXAMPLE
Get-HyperVOrphanedClusterDisks -Cluster -ComputerName HV01, HV02
Check the local cluster, only gathering active disks from the specified nodes.
.EXAMPLE
Get-HyperVOrphanedClusterDisks -ComputerName HV01
Check a single remote host.
.EXAMPLE
Get-HyperVOrphanedClusterDisks
Check the local computer.
#>

[CmdletBinding(DefaultParameterSetName = 'StandaloneLocal')]
param (
  [Parameter(ParameterSetName = 'ClusterName',
    Mandatory = $true)]
  [ValidateNotNullOrEmpty()]
  [string]$ClusterName,

  [Parameter(ParameterSetName = 'ClusterLocal',
    Mandatory = $true)]
  [switch]$Cluster,

  [Parameter(ParameterSetName = 'StandaloneName',
    Mandatory = $true)]
  [Parameter(ParameterSetName = 'ClusterName')]
  [Parameter(ParameterSetName = 'ClusterLocal')]
  [ValidateNotNullOrEmpty()]
  [string[]]$ComputerName,

  [string[]]$Path,

  [string[]]$FileTypes = ("*.vhd", "*.vhdx", "*.avhdx" )

)
[bool]$IsCluster = $PSCmdlet.ParameterSetName -in "ClusterName", "ClusterLocal"
[hashtable]$ClusterParams = @{}
[hashtable]$InvokeParams = @{}

if ($IsCluster) {
  Import-Module FailoverClusters -ErrorAction Stop

  if ($PSCmdlet.ParameterSetName -eq "ClusterName") {
    Write-Debug "Setting cluster params"
    [string]$ClusterParams.Cluster = $ClusterName
  }

  if (-not $ComputerName) {
    Write-Verbose "Getting online cluster nodes"
    [string[]]$ComputerName = (Get-ClusterNode @ClusterParams | Where-Object { $_.State -eq 'Up' }).Name
  }
  
  [string[]]$InvokeParams.ComputerName = $ComputerName
}
elseif ($PSCmdlet.ParameterSetName -eq "StandaloneName") {
  if ($ComputerName.Count -gt 1) {
    throw "Only one ComputerName can be specified without -Cluster or -ClusterName." 
  }
  [string]$InvokeParams.ComputerName = $ComputerName
}

Write-Verbose "Gathering active VHD/VHDX/AVHDX paths."
[string[]]$ActiveDisks = Invoke-Command @InvokeParams -ScriptBlock {
  [string[]]$DrivePaths = (Get-VM | Get-VMHardDiskDrive).Path
  [string[]]$SnapshotPaths = (Get-VM | Get-VMSnapshot | Get-VMHardDiskDrive).Path
  [string[]]$Attached = ($DrivePaths + $SnapshotPaths) | Where-Object { $_ } | Select-Object -Unique

  Write-Debug "Tracing checkpoint paths."
  [string[]]$FullChain = $Attached | ForEach-Object {
    [string]$CurrentPath = $_
    while ($CurrentPath -and (Test-Path $CurrentPath)) {
      $CurrentPath
      [string]$CurrentPath = (Get-VHD -Path $CurrentPath -ErrorAction SilentlyContinue).ParentPath
    }
  }
  $FullChain
} | Select-Object -Unique

if (-not $Path) {
  if ($IsCluster) {
    Write-Debug "Getting all CSV paths."
    [string[]]$Path = (Get-ClusterSharedVolume @ClusterParams).SharedVolumeInfo.FriendlyVolumeName
  }
  else {
    Write-Debug "Getting default VHD path and folders of active disks."
    [string]$DefaultPath = Invoke-Command @InvokeParams -ScriptBlock { (Get-VMHost).VirtualHardDiskPath }
    [string[]]$Path = @($DefaultPath) + @($ActiveDisks | Split-Path -Parent) | Where-Object { $_ } | Sort-Object -Unique
  }
}

Write-Debug "Normalize disk paths for comparison."
[string[]]$ActiveDisks = $ActiveDisks | ForEach-Object { $_.ToLower().Trim() }

if ($InvokeParams.ComputerName) { 
  Write-Debug "Selecting first node to scan shared storage."
  [string]$InvokeParams.ComputerName = $InvokeParams.ComputerName | Select-Object -First 1 
}

Write-Verbose "Getting $($FileTypes -join ",") files in $($Path -join ", ")."
[array]$AllDisks = Invoke-Command @InvokeParams -ArgumentList $Path, $FileTypes -ScriptBlock {
  param ([string[]]$Path, [string[]]$FileTypes)
  $Path | ForEach-Object {
    Get-ChildItem -Path $_ -Include $FileTypes -Recurse -File -ErrorAction SilentlyContinue
  }
}

Write-Verbose "Filtering out active disks."
[array]$OrphanedDisks = $AllDisks | Where-Object {
  $_.FullName.ToLower().Trim() -notin $ActiveDisks
} | Sort-Object FullName -Unique

return $OrphanedDisks


