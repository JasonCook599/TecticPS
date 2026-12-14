<#PSScriptInfo

.VERSION 1.0.2

.GUID 45959e43-139d-4303-91ce-903e7c479af1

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

#Requires -Module Microsoft.Graph.Identity.DirectoryManagement
#Requires -Module Microsoft.Graph.Users

<#

.DESCRIPTION
This will find remove all direct license assignments in Microsoft 365 when a matching group assignment exists.

.PARAMETER Users
An array of users, which defaults to all users in the domains. Properties must include Id, DisplayName, UserPrincipalName, LicenseAssignmentStates. 
.PARAMETER SKUs
A hashtable of SKU IDs and SKU part numbers.
#>


[CmdletBinding()]
param(
  [array]$Users,
  [hashtable]$SKUs 
)

Test-MgGraph -Scopes  "User.ReadWrite.All", "Organization.Read.All" -Throw

if (-not $SKUs) {
  Write-Verbose "Creating a hashtable of SKUs."
  $SKUs = @{}
  Get-MgSubscribedSKU | ForEach-Object { $SKUs[$_.SKUId] = $_.SKUPartNumber }
}

if (-not $Users) {
  Write-Verbose "Getting users."
  (Get-MgUser -All -Property Id, DisplayName, UserPrincipalName, LicenseAssignmentStates)
}

$Users | ForEach-Object {
  $User = $_
  $count++ ; Progress -Index $count -Total $Users.count -Activity "Removing duplicate direct license assignments" -Name $User.UserPrincipalName
  Remove-Variable SetMgUserLicenseError -ErrorAction SilentlyContinue
    
  Write-Debug "[$($User.UserPrincipalName)] Getting direct SKUs."
  $DirectSKUs = ($User.LicenseAssignmentStates | Where-Object { $null -eq $_.AssignedByGroup }).SKUId
  
  Write-Debug "[$($User.UserPrincipalName)] Getting group SKUs."
  $GroupSKUs = ($User.LicenseAssignmentStates | Where-Object { $null -ne $_.AssignedByGroup }).SKUId

  Write-Debug "[$($User.UserPrincipalName)] Getting duplicate SKUs."
  $DuplicateSKUs = $DirectSKUs | Where-Object { $_ -in $GroupSKUs } | Select-Object -Unique

  if ($DuplicateSKUs) {
    Write-Verbose "[$($User.UserPrincipalName)] Found duplicate SKUs."
    $ReadableNames = ($DuplicateSKUs | ForEach-Object { $SKUs[$_] }) -join ", "

    if ($PSCmdlet.ShouldProcess($User.UserPrincipalName, "Remove direct licenses $ReadableNames")) {
      try {
        # Remove only the direct assignment; group assignment remains intact
        Set-MgUserLicense -UserId $User.Id -AddLicenses @() -RemoveLicenses $DuplicateSKUs -ErrorAction Stop -ErrorVariable SetMgUserLicenseError | Out-Null
        return [PSCustomObject]@{
          DisplayName       = $User.DisplayName
          UserPrincipalName = $User.UserPrincipalName
          RemovedSKUs       = $DuplicateSKUs
          Error             = $SetMgUserLicenseError
        }
      }
      catch {
        Write-Error "[$($User.UserPrincipalName)] failed: $($_.Exception.Message)"
      }
    }
  }
}


