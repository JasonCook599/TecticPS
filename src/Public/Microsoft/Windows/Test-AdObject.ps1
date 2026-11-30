<#PSScriptInfo

.VERSION 1.0.3

.GUID f9ff1047-c2ec-4800-8dac-99ff4f49ca47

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
Test is an AD object exists.

#>
param (
  [Parameter(Position = 0, 
    Mandatory = $true
  )]
  [string]$DistinguishedName
)

$Records | Foreach-Object {
  Write-Verbose "Checking $($_.DistinguishedName)"
    
  $Found = Get-ADObject -Identity $DistinguishedName -ErrorAction SilentlyContinue

  if ($Found) { return $true }
  else { return $false }
}



