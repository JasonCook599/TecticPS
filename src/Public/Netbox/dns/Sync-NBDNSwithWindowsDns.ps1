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

#Requires -Module PowerNetbox

<#

.DESCRIPTION
Sync Netbox DNS with Windows DNS.

#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
  [ValidateSet('Create', 'Update', 'Delete')]
  [string[]]$Actions,
  [switch]$SkipFetch,
  [string]$ComputerName,
  [string[]]$IncludedZones,
  [string[]]$ExcludedZones,
  [string[]]$AdDomains,
  [switch]$SkipAdRecords,
  [switch]$DeduplicateAdRecords,
  [switch]$ManageDynamicRecords,
  [switch]$ManageRootNsSoa,
  [string]$ExcludedHostNameRegex
)
Write-Debug "Defining supported record types."
[array]$SupportedRecordTypes = @("A", "AAAA", "CNAME", "PTR", "SRV")

if (-not (Test-NBAPIConnected)) { throw "Please run Connect-NBAPI" } 

if (-not ($NetboxRecords -and $SkipFetch)) { $NetboxRecords = Get-NBDNSRecords -View Internal -Fields id, type, name, fqdn, value, ttl, "absolute_value", zone }

if (-not $ManageRootNsSoa) { 
  Write-Verbose "Filtering Netbox root NS ans SOA records."
  $NetboxRecords = $NetboxRecords | Where-Object { -not ($_.name -eq "@" -and $_.type -in "NS", "SOA") }
}
  


$NetboxZones = $NetboxRecords.zone.name | Select-Object -Unique
if ($IncludedZones) { $NetboxZones = $NetboxZones | Where-Object { $_ -in $IncludedZones } }
if ($ExcludedZones) { $NetboxZones = $NetboxZones | Where-Object { $_ -notin $ExcludedZones } }

$DnsServerResourceRecord = @{}
if ($ComputerName) { 
  Write-Debug "[$ZoneName] Using $ComputerName as the Windows DNS server."
  $DnsServerResourceRecord.ComputerName = $ComputerName 
}

foreach ($ZoneName in $NetboxZones ) {
  #region Zone Setup and Filtering
  Write-Verbose "[$ZoneName] Getting records from Windows DNS."
  $DnsServerResourceRecord.ZoneName = $ZoneName

  try {
    [array]$AdRecords = Get-DnsServerResourceRecord @DnsServerResourceRecord -ErrorAction Stop
    [array]$AdRecordsFiltered = $AdRecords.Clone()
  }
  catch {
    $_
    continue
  }

  if (-not $ManageDynamicRecords) { 
    Write-Verbose "[$ZoneName] Filtering dynamic records."
    [array]$AdRecordsFiltered = $AdRecordsFiltered | Where-Object Timestamp -like '' 
  }

  if (-not $ManageRootNsSoa) { 
    Write-Verbose "[$ZoneName] Filtering root NS ans SOA records."
    [array]$AdRecordsFiltered = $AdRecordsFiltered | Where-Object { -not ($_.HostName -eq "@" -and $_.RecordType -in "NS", "SOA") }
  }

  if ($ExcludedHostNameRegex) {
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
    Write-Debug "Naively removing duplicate records."
    [array]$AdRecordsFiltered = $AdRecordsFiltered | Where-Object HostName -NotLike "*.$ZoneName"
  }

  if ($SkipAdRecords -and
    ($null -eq $AdDomains -or # If domains is empty, assume all domains.
    $ZoneName -in $AdDomains)
  ) {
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
    Write-Verbose "[$ZoneName] Creating or updating records."
    $NetboxZoneRecords = $NetboxRecords | Where-Object { $_.zone.name -eq $ZoneName } 
    foreach ($Record in $NetboxZoneRecords ) {
      if ($Record.type -notin $SupportedRecordTypes) {
        Write-Warning "[$ZoneName] $($Record.name) will be skipped because $($Record.type) types are not supported." 
        continue
      }
    
      if ( 
        $Record.name -in $AdRecords.HostName -and 
        $Record.name -notin $AdRecordsFiltered.HostName
      ) {
        Write-Debug "[$ZoneName] $($Record.name) will be skipped because it exists and is not static."  
        continue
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
        Write-Debug "[$ZoneName] $($Record.name) exists in AD once. Easy."

        Write-Debug "[$ZoneName] $($Record.name) Cloning AD record."
        $AdRecordNew = [ciminstance]::new($AdRecord)

        Write-Debug "[$ZoneName] $($Record.name) Updating new AD record."
        if ($Record.type -eq "A") {
          [ipaddress]$NetboxAddress = $Record.value
          if ($NetboxAddress.AddressFamily -ne 'InterNetwork') {
            Write-Error "[$ZoneName] $($Record.name) has a value of $($Record.value) which is not a valid legacy IPv4 address."
            continue
          }
          $AdRecordNew.RecordData.IPv4Address = [ipaddress]$Record.value
        }
        elseif ($Record.type -eq "AAAA") {
          [ipaddress]$NetboxAddress = $Record.value
          if ($NetboxAddress.AddressFamily -ne 'InterNetworkV6') {
            Write-Error "[$ZoneName] $($Record.name) has a value of $($Record.value) which is not a valid IPv6 address."
            continue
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
          else { continue }
        }
        else {
          Write-Warning "[$ZoneName] $($Record.name) is an $($Record.type) record. Skipping."
          continue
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
          continue
        }

        Write-Verbose "[$ZoneName] $($Record.name) changing to $($Record.value)."
        Set-DnsServerResourceRecord -NewInputObject $AdRecordNew -OldInputObject $AdRecord -ZoneName $ZoneName -ComputerName $ComputerName -PassThru -WhatIf:$WhatIfPreference
       
      }
      elseif (
        $Actions -contains "Create" -and
        $AdRecord.count -eq 0
      ) {
        if ($AdRecordTypeChange) {
          Write-Verbose "[$ZoneName] $($Record.name) is changing from $($AdRecordSameHost.RecordType) to  $($Record.type)."
          Write-Verbose "[$ZoneName] $($Record.name) deleting existing $($AdRecordSameHost.RecordType) record."
          $AdRecordSameHost | Remove-DnsServerResourceRecord @DnsServerResourceRecord -WhatIf:$WhatIfPreference -Force
        }
        Write-Verbose "[$ZoneName] $($Record.name) does not exist in AD." 
        if ($Record.type -eq "A") {
          Add-DnsServerResourceRecord -ComputerName $ComputerName -WhatIf:$WhatIfPreference -ZoneName $ZoneName -Name $Record.name -A -IPv4Address $Record.value
        }
        elseif ($Record.type -eq "AAAA") {
          Add-DnsServerResourceRecord -ComputerName $ComputerName -WhatIf:$WhatIfPreference -ZoneName $ZoneName -Name $Record.name -AAAA -IPv6Address $Record.value
        }
        elseif ($Record.type -eq "CNAME") {
          Add-DnsServerResourceRecord -ComputerName $ComputerName -WhatIf:$WhatIfPreference -ZoneName $ZoneName -Name $Record.name -CName -HostNameAlias $Record.value
        }
        elseif ($Record.type -eq "PTR") {
          Add-DnsServerResourceRecord -ComputerName $ComputerName -WhatIf:$WhatIfPreference -ZoneName $ZoneName -Name $Record.name -Ptr -PtrDomainName $Record.value
        } 
        elseif ($Record.type -eq "SRV") {
          $SRV = ConvertFrom-DnsSrvRecord $Record.value
          if ( $SRV ) {
            Add-DnsServerResourceRecord -ComputerName $ComputerName -WhatIf:$WhatIfPreference -ZoneName $ZoneName -Name $Record.name -Srv  -DomainName $SRV.Target -Port $SRV.Port -Priority $SRV.Priority -Weight $SRV.Weight
          }
          else { continue }
        }
        else {
          Write-Warning "[$ZoneName] $($Record.name) is an $($Record.type) record. Skipping."
          continue
        }
      }
      elseif ($AdRecord.count -gt 1) {
        Write-Verbose "[$ZoneName] $($Record.name) multiple records exist in AD."
        foreach ($DuplicateAdRecord in $AdRecord) {
          $DuplicateRecordValue = switch ($Record.type) {
            A { $DuplicateAdRecord.RecordData.IPv4Address }
            AAAA { $DuplicateAdRecord.RecordData.IPv6Address }
            CNAME { $DuplicateAdRecord.RecordData.HostNameAlias }
            PTR { $DuplicateAdRecord.RecordData.PtrDomainName }
            SRV { "$($DuplicateAdRecord.RecordData.Priority) $($DuplicateAdRecord.RecordData.Weight) $($DuplicateAdRecord.RecordData.Port) $($DuplicateAdRecord.RecordData.DomainName)" }
            Default {}
          }

          if ($Record.value -eq $DuplicateRecordValue) {
            Write-Verbose "[$ZoneName] $($DuplicateAdRecord.HostName) with value of $DuplicateRecordValue matches this Netbox record. Skipping."
            continue
          }
          elseif ($DuplicateRecordValue -in ($NetboxRecords | Where-Object name -eq $DuplicateAdRecord.HostName | Where-Object value -eq $DuplicateRecordValue).value) {
            Write-Verbose "[$ZoneName] $($DuplicateAdRecord.HostName) with value of $DuplicateRecordValue matches another Netbox record. Skipping."
            continue
          }
          else {
            Write-Verbose "[$ZoneName] $($DuplicateAdRecord.HostName) with value of $DuplicateRecordValue does not match a Netbox record. Deleting."
            if ($Actions -contains "Delete") {
              $DuplicateAdRecord | Remove-DnsServerResourceRecord @DnsServerResourceRecord -WhatIf:$WhatIfPreference -Force
            }
          }
        }
      }
    }  
  }
  #endregion

  #region Delete
  if ($Actions -contains "Delete") {
    $ExtraRecords = $AdRecordsFiltered | Where-object { $_.HostName -notin $NetboxRecords.name }
    if ($ExtraRecords.count -gt 0) {
      Write-Verbose "[$ZoneName] Deleting $($ExtraRecords.count) of $($AdRecordsFiltered.count) managed records." 
      foreach ($Record in $ExtraRecords) {
        if ($Record.RecordType -notin $SupportedRecordTypes) {
          Write-Warning "[$ZoneName] $($Record.HostName) will be skipped because $($Record.RecordType) types are not supported." 
          continue
        }
        Write-Debug "[$ZoneName] $($Record.HostName) will be deleted because it does not exist in Netbox." 
        $Record | Remove-DnsServerResourceRecord @DnsServerResourceRecord -WhatIf:$WhatIfPreference -Force
      }
    }
    else { Write-Verbose "[$ZoneName] No extra records to delete." }
  }

  #endregion 
}






