<#PSScriptInfo

.VERSION 1.0.2

.GUID 12632f61-6d46-41b3-bfec-bb226b510e86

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
Test the MgGraph context. Verifies the required scopes.

.PARAMETER Scopes
An array of the required scopes.
.PARAMETER Throw
If specified, it will throw. Otherwise, it will output an error and return false.
.PARAMETER Context
A specific context to check. Otherwise, it will use Get-MgContext
#>
[CmdletBinding()]
param (
  [array]$Scopes,
  [switch]$Throw,
  [array]$MgContext = (Get-MgContext)
)

[string]$Message = "Please run Connect-MgGraph"

if ($Scopes) {
  Write-Verbose "Checking for these scopes: $($Scopes -join ",")"
  [bool]$Connected = -not ($Scopes | Where-Object { $_ -notin $MgContext.Scopes })
  [string]$Message += " -Scopes $($Scopes -join "," )"
}
elseif ( $null -ne $MgContext ) {
  Write-Verbose "Checking for connection."
  [bool]$Connected = $true
}
else { 
  Write-Verbose "Not connected."
  [bool]$Connected = $false 
}

if (-not $Connected -and $Throw) {
  throw $Message
}
elseif (-not $Connected) {
  Write-Error $Message
  return $false
}
else {
  return $true
}


