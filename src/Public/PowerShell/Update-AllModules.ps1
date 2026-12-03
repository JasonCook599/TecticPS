<#PSScriptInfo

.VERSION 1.0.6

.GUID b38a21f3-9578-45aa-88ca-7e8e4cb442ec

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

#Requires -Module Microsoft.PowerShell.PSResourceGet

<#

.DESCRIPTION
Updates all PowerShell modules.

.PARAMETER SkipRemoval
Don't remove old versions.
.PARAMETER SkipUpdate
Don't update to the current version.
.PARAMETER ForceUpdate
Force the update to a new version.
.PARAMETER DoNotForceRemoval
Do not force the removal of old versions.
.PARAMETER TrustRepository
Trust the remote repository.
.PARAMETER Path
Update modules in the specified folder.
.PARAMETER RemovePSGetModuleInfo
Remove the PSGetModuleInfo.xml file left by Save-Module
#>
[CmdletBinding()]
param (
  [switch]$SkipRemoval, [switch]$SkipUpdate,
  [switch]$ForceUpdate, [switch]$DoNotForceRemoval,

  [switch]$TrustRepository,

  [ValidateScript( { Test-Path -Path $_ -PathType Container })]
  [string]$Path,

  [switch]$RemovePSGetModuleInfo
)


if ($Path) {
  Write-Verbose "Managing modules in $Path"
  $Modules = Get-ChildItem -Path $Path -Directory 
}
else {
  Write-Verbose "Managing installed modules."
  $Modules = Get-InstalledPSResource
}

  
if (-not $SkipUpdate) {
  [int]$count = 0
  $Modules | ForEach-Object {
    $count++ ; Progress -Index $count -Total $Modules.count -Activity "Updating modules." -Name $_.Name
    if ($Path) {
      $Latest = Find-PSResource -Name $_.Name
      $LocalVersions = Get-ChildItem -Path $_.FullName -Directory | Select-Object -ExpandProperty Name
      if (-not $ForceUpdate -and $LocalVersions -contains $Latest.Version.ToString()) {
        Write-Verbose "$($_.Name) $($Latest.Version) is already saved. Skipping."
        return
      }
      return $Latest | Save-PSResource -Path $Path -TrustRepository:$TrustRepository
    }
    else { return $_ | Update-PSResource -Force:$ForceUpdate -TrustRepository:$TrustRepository -Verbose:$VerbosePreference }
  }
  Remove-Variable count

  if ($Path -and $RemovePSGetModuleInfo) {
    Get-ChildItem -Path $Path -Filter PSGetModuleInfo.xml -Recurse -Force | Remove-Item -Force
  }
}

if (-not $SkipRemoval) {
  [int]$count = 0
  [bool]$ForceRemoval = !$DoNotForceRemoval
  
  $Modules | ForEach-Object {
    $count++ ; Progress -Index $count -Total $Modules.count -Activity "Removing old module versions." -Name $_.Name
    if ($Path) {
      $Versions = Get-ChildItem -Path $_.FullName -Directory | Where-Object { $_.Name -as [version] } | Sort-Object { [version]$_.Name } -Descending
      return $Versions | Select-Object -Skip 1 | ForEach-Object {
        Write-Verbose "Removing $($_.FullName)"
        Remove-Item -Path $_.FullName -Recurse -Force:$ForceRemoval
      }
    }
    else { return Get-InstalledPSResource -Name $_.Name -AllVersions | Where-Object { $_.Version -ne $_.Version } | Uninstall-Module -Force:$ForceRemoval }
  }
  Remove-Variable count
}






