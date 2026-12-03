<#PSScriptInfo

.VERSION 1.0.5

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
<#

.DESCRIPTION
Converts to a PSCredential.

.PARAMETER JSON
A JSON string with the credentials.
.PARAMETER JsonSecureString
A SecureString which contains a JSON string with the credentials.
.PARAMETER UsernameKey
The key that contains the username value.
.PARAMETER PasswordKey
The key that contains the password value.
#>
[CmdletBinding()]
param (
  [switch]$SkipRemoval, [switch]$SkipUpdate,
  [switch]$ForceUpdate, [switch]$DoNotForceRemoval,

  [ValidateScript( { Test-Path -Path $_ -PathType Container })]
  [string]$Path
)


if ($Path) {
  Write-Verbose "Managing modules in $Path"
  $Modules = Get-ChildItem -Path $Path -Directory 
}
else {
  Write-Verbose "Managing installed modules."
  $Modules = Get-InstalledModule 
}

  
if (-not $SkipUpdate) {
  [int]$count = 0

  $Modules | ForEach-Object {
    $count++ ; Progress -Index $count -Total $Modules.count -Activity "Updating modules." -Name $_.Name
    if ($Path) {
      $Latest = Find-Module -Name $_.Name
      $LocalVersions = Get-ChildItem -Path $_.FullName -Directory | Select-Object -ExpandProperty Name
      if (-not $ForceUpdate -and $LocalVersions -contains $Latest.Version.ToString()) {
        Write-Verbose "$($_.Name) $($Latest.Version) is already saved. Skipping."
        return
      }
      return $Latest | Save-Module -Path $Path -Force:$ForceUpdate
    }
    else { return $_ | Update-Module -Force:$ForceUpdate -Verbose:$VerbosePreference }
  }
  Remove-Variable count

  if ($Path) {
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
    else { return     Get-InstalledModule -Name $_.Name -AllVersions | Where-Object { $_.Version -ne $_.Version } | Uninstall-Module -Force:$ForceRemoval }
  }
  Remove-Variable count
}





