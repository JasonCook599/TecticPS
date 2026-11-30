<#PSScriptInfo

.VERSION 1.0.3

.GUID 0f4bae44-1663-4e79-8ee9-e62a143bbbbe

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
This will convert a DNS SRV record from a string to a structured object.

.PARAMETER Value
The SRV record as a string.
#>
param (
  [Parameter(Position = 0, 
    Mandatory = $true,
    ValueFromPipeline
  )]
  [string]$Value
)

if ($Value -match '^(?<Priority>\d+)\s+(?<Weight>\d+)\s+(?<Port>\d+)\s+(?<DomainName>\S+)$') {
  return [PSCustomObject]@{
    Priority = [int]$Matches['Priority']
    Weight   = [int]$Matches['Weight']
    Port     = [int]$Matches['Port']
    Target   = $Matches['DomainName'].TrimEnd('.')
  }
}
else { 
  Write-Warning "$($Record.name) is not a valid SRV record."
  return $false 
}



