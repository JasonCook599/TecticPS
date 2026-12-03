<#PSScriptInfo

.VERSION 1.0.9

.GUID d0fb264e-9af1-41c0-a450-07209b948336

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

#Requires -Module PowerNetbox,DnsServer

<#

.DESCRIPTION
Sync Netbox DNS with Windows DNS.

.PARAMETER Actions
A list of actions to perform.

.PARAMETER ComputerName
The name of the Windows DNS server to use.

.PARAMETER AdDomains
A list of Active Directory domains to avoid updating common records. Used in conjunction with the SkipAdRecords switch.

.PARAMETER SkipAdRecords
Skip records commonly managed by Active Directory.

.PARAMETER IncludedZones
A list of zones to include in the updates.

.PARAMETER ExcludedZones
A list of zones to exclude from the update.

.PARAMETER ExcludedHostNameRegex
A regex of host names to exclude from updating. Can be used to avoid updating records for Active Directory Domain Controllers.

.PARAMETER ManageDynamicRecords
Manage records set dynamically by host devices. By default, records with a timestamp value will be skipped.

.PARAMETER ManageApexNsSoa
Manage the NS and SOA records at the apex of the domains. These are typically handled automatically by the DNS server itself.

.PARAMETER DeduplicateAdRecords
Deduplicate records fetched from Windows DNS. Commonly a problem when fetching over a CIM instance.


.PARAMETER NetboxRecords
The DNS records from Netbox.

#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
  [ValidateSet('Create', 'Update', 'Delete')]
  [string[]]$Actions,

  [string]$ComputerName,
  
  [string[]]$AdDomains,
  [switch]$SkipAdRecords,
    
  [string[]]$IncludedZones,
  
  [string[]]$ExcludedZones,

  [string]$ExcludedHostNameRegex,
  
  [switch]$ManageDynamicRecords,
  [switch]$ManageApexNsSoa,
  [array]$NetboxRecords,
  [switch]$DeduplicateAdRecords  
)

# Defining supported record types. Other record types should be skipped.
[array]$SupportedRecordTypes = @("A", "AAAA", "CNAME", "PTR", "SRV")

if (-not (Test-NBAPIConnected)) { throw "Please run Connect-NBAPI" } 

if (-not $NetboxRecords) { 
  Write-Debug "Fetching records from Netbox."
  $NetboxRecords = Get-NBDNSRecords -View Internal -Fields id, type, name, fqdn, value, ttl, "absolute_value", zone 
}

if (-not $ManageApexNsSoa) { 
  Write-Debug "Filtering Netbox apex NS ans SOA records."
  $NetboxRecords = $NetboxRecords | Where-Object { -not ($_.name -eq "@" -and $_.type -in "NS", "SOA") }
}

# Filtering zones
$NetboxZones = $NetboxRecords.zone.name | Select-Object -Unique
if ($IncludedZones) { $NetboxZones = $NetboxZones | Where-Object { $_ -in $IncludedZones } }
if ($ExcludedZones) { $NetboxZones = $NetboxZones | Where-Object { $_ -notin $ExcludedZones } }

# Defining params for *-DnsServerResourceRecord
$DnsServerResourceRecord = @{}
if ($ComputerName) { 
  Write-Debug "[$ZoneName] Using $ComputerName as the Windows DNS server."
  $DnsServerResourceRecord.ComputerName = $ComputerName 
}

function NormalizeRecord {
  param(
    [Parameter(Mandatory = $true)]
    [array]$Record,
    
    [Parameter(Mandatory = $true)]
    [ValidateSet('Create', 'Update', 'Delete')]
    [string]$Action,

    [Parameter(Mandatory = $true, ParameterSetName = 'Netbox')]
    [switch]$Netbox,

    [Parameter(Mandatory = $true, ParameterSetName = 'Windows')]
    [switch]$Windows,

    [Parameter(Mandatory = $true, ParameterSetName = 'Windows')]
    [string]$ZoneName
  )
  if ($Source -eq "Netbox") {
    return [PSCustomObject]@{
      Zone   = $Record.zone.name
      Name   = $Record.name
      Type   = $Record.type
      Value  = $Record.value
      Action = $Action
    }
  }
  elseif ($Source -eq "Windows") {
    $Value = switch ($Record.RecordType) {
      A { $Record.RecordData.IPv4Address }
      AAAA { $Record.RecordData.IPv6Address }
      CNAME { $Record.RecordData.HostNameAlias }
      PTR { $Record.RecordData.PtrDomainName }
      SRV { "$($Record.RecordData.Priority) $($_.RecordData.Weight) $($_.RecordData.Port) $($DuplicateAdRecord.RecordData.DomainName)" }
      Default {}
    }
    return [PSCustomObject]@{
      Zone   = $ZoneName
      Name   = $Record.HostName
      Type   = $Record.RecordType
      Value  = $Value
      Action = "Delete"
    }
  }
  else { throw "$Source is not a valid source." }
}

$NetboxZones | ForEach-Object {
  $ZoneName = $_
  #region Zone Setup and Filtering
  try {
    Write-Verbose "[$ZoneName] Getting records from Windows DNS."
    $DnsServerResourceRecord.ZoneName = $ZoneName
    [array]$AdRecords = Get-DnsServerResourceRecord @DnsServerResourceRecord -ErrorAction Stop
    [array]$AdRecordsFiltered = $AdRecords.Clone()
  }
  catch {
    return $_
  }

  if (-not $ManageDynamicRecords) { 
    Write-Verbose "[$ZoneName] Filtering dynamic records."
    [array]$AdRecordsFiltered = $AdRecordsFiltered | Where-Object Timestamp -like '' 
  }

  if (-not $ManageApexNsSoa) { 
    Write-Verbose "[$ZoneName] Filtering apex NS ans SOA records."
    [array]$AdRecordsFiltered = $AdRecordsFiltered | Where-Object { -not ($_.HostName -eq "@" -and $_.RecordType -in "NS", "SOA") }
  }

  if ($ExcludedHostNameRegex) {
    Write-Verbose "[$ZoneName] Filtering records with a hostname matching $ExcludedHostNameRegex"
    [array]$AdRecordsFiltered = $AdRecordsFiltered | Where-Object HostName -NotMatch $ExcludedHostNameRegex
  }

  if ($DeduplicateAdRecords) {
    Write-Debug "[$ZoneName] Filtering duplicate records."
    # https://stackoverflow.com/questions/74817387/strange-dns-record-duplication-with-powershell
    [array]$DeduplicateAdRecords = @() ; [int]$count = 0
    foreach ($Record in $AdRecordsFiltered) {
      $count++ ; Progress -Index $count -Total $AdRecords.count -Activity "Removing duplicate records" -Name $_.Name
      if (Test-AdObject $Record.DistinguishedName) {
        $DeduplicateAdRecords += $Record
      }
      [array]$AdRecordsFiltered = $DeduplicateAdRecords
    }
  }
  elseif ($false) {
    Write-Debug "[$ZoneName] Naively removing duplicate records."
    [array]$AdRecordsFiltered = $AdRecordsFiltered | Where-Object HostName -NotLike "*.$ZoneName"
  }

  if ($SkipAdRecords -and
    ($null -eq $AdDomains -or # If domains is empty, assume all domains.
    $ZoneName -in $AdDomains)
  ) {
    Write-Verbose "[$ZoneName] Filtering AD records."
    [array]$AdRecordsFiltered = $AdRecordsFiltered |
    Where-Object HostName -ne "@" |
    Where-Object HostName -ne "_msdcs.*" |
    Where-Object HostName -ne "_msdcs" |
    Where-Object HostName -ne "$ZoneName" |
    Where-Object HostName -NotLike "*.$ZoneName" |
    Where-Object HostName -NotLike "_gc.*" |
    Where-Object HostName -NotLike "_ldap.*" |
    Where-Object HostName -NotLike "_kerberos.*" |
    Where-Object HostName -NotLike "*ForestDnsZones*" |
    Where-Object HostName -NotLike "*DomainDnsZones*" |
    Sort-Object RecordType, HostName
  }
  Write-Verbose "[$ZoneName] Managing $($AdRecordsFiltered.count) of $($AdRecords.Count) records."
  #endregion

  #region Create and Update
  if (
    $Actions -contains "Create" -or
    $Actions -contains "Update"
  ) {
    Write-Debug "[$ZoneName] Creating or updating records."

    #Filtering to zone records.
    $NetboxRecords | Where-Object { $_.zone.name -eq $ZoneName }  | ForEach-Object {
      $Record = $_  
      if ($Record.type -notin $SupportedRecordTypes) {
        Write-Warning "[$ZoneName] $($Record.name) will be skipped because $($Record.type) types are not supported."
        return
      }
    
      if ( 
        $Record.name -in $AdRecords.HostName -and 
        $Record.name -notin $AdRecordsFiltered.HostName
      ) {
        Write-Debug "[$ZoneName] $($Record.name) will be skipped because it exists and is not static."  
        return
      }
    
      Write-Debug "[$ZoneName] $($Record.name) Selecting matching AD records."
      $AdRecord = $AdRecordsFiltered | Where-Object HostName -eq $Record.name | Where-Object RecordType -eq $Record.type
      $AdRecordSameHost = $AdRecordsFiltered | Where-Object HostName -eq $Record.name | Where-Object RecordType -in "A", "AAAA", "CNAME"
      $AdRecordTypeChange = (-not $AdRecord -and $AdRecordSameHost)

      if (
        $Actions -contains "Update" -and 
        (
          $null -eq $ADRecord.count -or # No count because it is a single object not array.
          1 -eq $ADRecord.count
        ) -and 
        $null -ne $ADRecord # Not null, because one object exists.
      ) {
        Write-Debug "[$ZoneName] $($Record.name) exists in AD once. Cloning AD record."
        $AdRecordNew = [ciminstance]::new($AdRecord)

        Write-Debug "[$ZoneName] $($Record.name) Updating new AD record."
        if ($Record.type -eq "A") {
          [ipaddress]$NetboxAddress = $Record.value
          if ($NetboxAddress.AddressFamily -ne 'InterNetwork') {
            Write-Error "[$ZoneName] $($Record.name) has a value of $($Record.value) which is not a valid legacy IPv4 address."
            return
          }
          $AdRecordNew.RecordData.IPv4Address = [ipaddress]$Record.value
        }
        elseif ($Record.type -eq "AAAA") {
          [ipaddress]$NetboxAddress = $Record.value
          if ($NetboxAddress.AddressFamily -ne 'InterNetworkV6') {
            Write-Error "[$ZoneName] $($Record.name) has a value of $($Record.value) which is not a valid IPv6 address."
            return
          }
          $AdRecordNew.RecordData.IPv6Address = [ipaddress]$Record.value
        }
        elseif ($Record.type -eq "CNAME") {
          $AdRecordNew.RecordData.HostNameAlias = [string]$Record.value
        }
        elseif ($Record.type -eq "PTR") {
          $AdRecordNew.RecordData.PtrDomainName = [string]$Record.value
        }
        elseif ($Record.type -eq "SRV") {
          $SRV = ConvertFrom-DnsSrvRecord $Record.value
          if ( $SRV ) {
            $AdRecordNew.RecordData.DomainName = $SRV.Target
            $AdRecordNew.RecordData.Port = $SRV.Port
            $AdRecordNew.RecordData.Priority = $SRV.Priority
            $AdRecordNew.RecordData.Weight = $SRV.Weight
          }
          else { return }
        }
        else {
          Write-Warning "[$ZoneName] $($Record.name) is an $($Record.type) record. Skipping."
          return
        }
      
        if (
          $AdRecord.HostName -eq $AdRecordNew.Hostname -and
          $AdRecord.RecordType -eq $AdRecordNew.RecordType -and
          $AdRecord.TimeToLive -eq $AdRecordNew.TimeToLive -and 
          $AdRecord.RecordData.IPv4Address -eq $AdRecordNew.RecordData.IPv4Address -and 
          $AdRecord.RecordData.IPv6Address -eq $AdRecordNew.RecordData.IPv6Address -and 
          $AdRecord.RecordData.HostNameAlias -eq $AdRecordNew.RecordData.HostNameAlias -and 
          $AdRecord.RecordData.PrtDomainName -eq $AdRecordNew.RecordData.PrtDomainName
        
        ) {
          Write-Debug "[$ZoneName] $($Record.name) already match. No updates needed."
          return
        }

        Write-Verbose "[$ZoneName] $($Record.name) changing to $($Record.value)."
        Set-DnsServerResourceRecord -NewInputObject $AdRecordNew -OldInputObject $AdRecord -ZoneName $ZoneName -ComputerName $ComputerName -PassThru -WhatIf:$WhatIfPreference
        return NormalizeRecord -Record $Record -Netbox -Action Update
      }
      elseif (
        $Actions -contains "Create" -and
        $AdRecord.count -eq 0
      ) {

        if ($AdRecordTypeChange) {
          Write-Verbose "[$ZoneName] $($Record.name) is changing from $($AdRecordSameHost.RecordType) to $($Record.type). Deleting existing $($AdRecordSameHost.RecordType) record."
          $AdRecordSameHost | Remove-DnsServerResourceRecord @DnsServerResourceRecord -WhatIf:$WhatIfPreference -Force
          $AdRecordSameHost | Add-Member -MemberType NoteProperty -Name ZoneName -Value $ZoneName
          return NormalizeRecord -Record $AdRecordSameHost -Windows -Action Delete -ZoneName $ZoneName
        }
        else {
          Write-Verbose "[$ZoneName] $($Record.name) does not exist in AD. Creating." 
        }
        
        if ($Record.type -eq "A") {
          Add-DnsServerResourceRecord -ComputerName $ComputerName -WhatIf:$WhatIfPreference -ZoneName $ZoneName -Name $Record.name -A -IPv4Address $Record.value
          return NormalizeRecord -Record $Record -Netbox -Action Create
        }
        elseif ($Record.type -eq "AAAA") {
          Add-DnsServerResourceRecord -ComputerName $ComputerName -WhatIf:$WhatIfPreference -ZoneName $ZoneName -Name $Record.name -AAAA -IPv6Address $Record.value
          return NormalizeRecord -Record $Record -Netbox -Action Create
        }
        elseif ($Record.type -eq "CNAME") {
          Add-DnsServerResourceRecord -ComputerName $ComputerName -WhatIf:$WhatIfPreference -ZoneName $ZoneName -Name $Record.name -CName -HostNameAlias $Record.value
          return NormalizeRecord -Record $Record -Netbox -Action Create
        }
        elseif ($Record.type -eq "PTR") {
          Add-DnsServerResourceRecord -ComputerName $ComputerName -WhatIf:$WhatIfPreference -ZoneName $ZoneName -Name $Record.name -Ptr -PtrDomainName $Record.value
          return NormalizeRecord -Record $Record -Netbox -Action Create
        } 
        elseif ($Record.type -eq "SRV") {
          $SRV = ConvertFrom-DnsSrvRecord $Record.value
          if ( $SRV ) {
            Add-DnsServerResourceRecord -ComputerName $ComputerName -WhatIf:$WhatIfPreference -ZoneName $ZoneName -Name $Record.name -Srv  -DomainName $SRV.Target -Port $SRV.Port -Priority $SRV.Priority -Weight $SRV.Weight
            return NormalizeRecord -Record $Record -Netbox -Action Create
          }
          else { return }
        }
        else {
          Write-Warning "[$ZoneName] $($Record.name) is an $($Record.type) record. Skipping."
          return
        }
      }
      elseif ($AdRecord.count -gt 1) {
        Write-Debug "[$ZoneName] $($Record.name) multiple records exist in AD."
        $AdRecord | ForEach-Object {
          $DuplicateAdRecord = $_
          $DuplicateRecordValue = switch ($Record.type) {
            A { $DuplicateAdRecord.RecordData.IPv4Address }
            AAAA { $DuplicateAdRecord.RecordData.IPv6Address }
            CNAME { $DuplicateAdRecord.RecordData.HostNameAlias }
            PTR { $DuplicateAdRecord.RecordData.PtrDomainName }
            SRV { "$($DuplicateAdRecord.RecordData.Priority) $($DuplicateAdRecord.RecordData.Weight) $($DuplicateAdRecord.RecordData.Port) $($DuplicateAdRecord.RecordData.DomainName)" }
            Default {}
          }

          if ($Record.value -eq $DuplicateRecordValue) {
            Write-Debug "[$ZoneName] $($DuplicateAdRecord.HostName) with value of $DuplicateRecordValue matches this Netbox record. Skipping."
            return
          }
          elseif ($DuplicateRecordValue -in ($NetboxRecords | Where-Object name -eq $DuplicateAdRecord.HostName | Where-Object value -eq $DuplicateRecordValue).value) {
            Write-Debug "[$ZoneName] $($DuplicateAdRecord.HostName) with value of $DuplicateRecordValue matches another Netbox record. Skipping."
            return
          }
          else {
            Write-Verbose "[$ZoneName] $($DuplicateAdRecord.HostName) with value of $DuplicateRecordValue does not match a Netbox record. Deleting."
            if ($Actions -contains "Delete") {
              $DuplicateAdRecord | Remove-DnsServerResourceRecord @DnsServerResourceRecord -WhatIf:$WhatIfPreference -Force
              return NormalizeRecord -Record $DuplicateAdRecord -Windows -Action Delete -ZoneName $ZoneName
            }
          }
        }
      }
    }  
  }
  #endregion

  #region Delete
  if ($Actions -contains "Delete") {
    Write-Debug "[$ZoneName] Deleting records." 
    
    #Filter to records not in Netbox.
    $ExtraRecords = $AdRecordsFiltered | Where-object { $_.HostName -notin $NetboxRecords.name }

    if ($ExtraRecords.count -gt 0) {
      Write-Verbose "[$ZoneName] Deleting $($ExtraRecords.count) of $($AdRecordsFiltered.count) managed records." 
      $ExtraRecords | ForEach-Object {
        $Record = $_
        if ($Record.RecordType -notin $SupportedRecordTypes) {
          Write-Warning "[$ZoneName] $($Record.HostName) will be skipped because $($Record.RecordType) types are not supported." 
          return
        }
        Write-Debug "[$ZoneName] $($Record.HostName) will be deleted because it does not exist in Netbox." 
        $Record | Remove-DnsServerResourceRecord @DnsServerResourceRecord -WhatIf:$WhatIfPreference -Force
        return NormalizeRecord -Record $Record -Windows -Action Delete -ZoneName $ZoneName
      }
    }
    else { Write-Verbose "[$ZoneName] No extra records to delete." }
  }
  #endregion 
}