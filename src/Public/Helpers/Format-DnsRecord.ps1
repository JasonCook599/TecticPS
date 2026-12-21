<#PSScriptInfo

.VERSION 2.0.3

.GUID 6287ddea-4401-448f-8ef3-d24ab1d3ec44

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
This will normalize a DNS record from various sources.

.PARAMETER Record
The DNS record to format.
.PARAMETER Netbox
The record comes from Netbox DNS.
.PARAMETER Windows
The record comes from Windows DNS.
.PARAMETER ZoneName
Specify a domain name. Windows DNS doesn't return a zone.
.PARAMETER Note
An optional note to include in the result.
#>
param(
  [Parameter(Mandatory = $true)]
  [array]$Record,

  [Parameter(Mandatory = $true, ParameterSetName = 'Netbox')]
  [switch]$Netbox,

  [Parameter(Mandatory = $true, ParameterSetName = 'Windows')]
  [switch]$Windows,
  [Parameter(Mandatory = $true, ParameterSetName = 'Windows')]
  [string]$ZoneName,

  [Parameter(Mandatory = $false)]
  [ValidateSet('Create', 'Update', 'Delete')]
  [string]$Note
)

# This block should not be hit as the built-in parameter set feature should prevent this.
if ($PSCmdlet.ParameterSetName -notin 'Netbox', 'Windows') {
  Write-Error "A valid record type was not specified." 
  return
}
elseif ($PSCmdlet.ParameterSetName -eq 'Netbox') {
  return [PSCustomObject]@{
    Zone  = $Record.zone.name
    Name  = $Record.name
    Type  = $Record.type
    Value = $Record.value
    Note  = $Note
  }
}
elseif ($PSCmdlet.ParameterSetName -eq 'Windows') {
  $Value = switch ($Record.RecordType) {
    A { $Record.RecordData.IPv4Address }
    AAAA { $Record.RecordData.IPv6Address }
    CNAME { $Record.RecordData.HostNameAlias -replace '\.$' }
    PTR { $Record.RecordData.PtrDomainName }
    SRV { "$($Record.RecordData.Priority) $($Record.RecordData.Weight) $($Record.RecordData.Port) $($Record.RecordData.DomainName -replace '\.$')" }
    Default {}
  }
  return [PSCustomObject]@{
    Zone  = $ZoneName
    Name  = $Record.HostName
    Type  = $Record.RecordType
    Value = $Value
    Note  = $Note
  }
}






