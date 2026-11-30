<#PSScriptInfo

.VERSION 1.0.3

.GUID a80cfab8-5105-4122-a24c-0ecafcab54af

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
This will deduplicate DNS server records.

.LINK
https://stackoverflow.com/questions/74817387/strange-dns-record-duplication-with-powershell
#>


param (
  [Parameter(Position = 0, 
    Mandatory = $true
  )]
  [string]$ZoneName,
  [Parameter(Position = 1, 
    Mandatory = $true
  )]
  [string]$RRType,
  [Parameter(Position = 2, 
    ValueFromPipeline
  )]
  [string]$ComputerName
)

$DnsServerResourceRecord = @{ZoneName = $ZoneName }
if ($ComputerName) { $DnsServerResourceRecord.ComputerName = $ComputerName }
if ($RRType) { $DnsServerResourceRecord.RRType = $RRType }

$Records = Get-DnsServerResourceRecord @DnsServerResourceRecord

$Records | Foreach-Object {
  Write-Verbose "Checking DN $($_.DistinguishedName)"
    
  $Found = $_.DistinguishedName |
  Get-ADObject -ErrorAction SilentlyContinue

  if ($Found) {
    return $_
  }
  else {
    Write-Verbose "$_ is a duplicate"
  }
}



