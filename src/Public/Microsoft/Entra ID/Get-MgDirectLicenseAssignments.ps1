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
This will find all direct license assignments in Microsoft 365. 

.PARAMETER Users
An array of users, which defaults to all users in the domains. Properties must include Id, DisplayName, UserPrincipalName, LicenseAssignmentStates. 
.PARAMETER SKUs
A hashtable of SKU IDs and SKU part numbers.
#>

# SkipLoadDefaults: true

[CmdletBinding()]
[Alias("Get-AzureAdDirectLicenseAssignments")]
param(
  [array]$Users,
  [hashtable]$SKUs 
)


if ( 
  (-not ($Users -and $Skus)) -and # No need to connect if already providing the data.
  (-not (Test-MgGraph -Scopes  "User.Read.All", "Organization.Read.All")) # Check if connected with the correct scopes.
) { 
  throw 'Please run Connect-MgGraph -Scopes "User.Read.All", "Organization.Read.All"'
}

if (-not $SKUs) {
  Write-Verbose "Creating a hashtable of SKUs."
  $SKUs = @{}
  Get-MgSubscribedSku | ForEach-Object { $SKUs[$_.SkuId] = $_.SkuPartNumber }
}

if (-not $Users) {
  Write-Verbose "Getting users."
  (Get-MgUser -All -Property Id, DisplayName, UserPrincipalName, LicenseAssignmentStates)
}

$Users | ForEach-Object {
  $User = $_
  $count++ ; Progress -Index $count -Total $Users.count -Activity "Checking for direct license assignments" -Name $User.UserPrincipalName
  try {
    $User.LicenseAssignmentStates | ForEach-Object {
      # A null AssignedByGroup indicates a direct assignment
      if ($null -eq $_.AssignedByGroup) {
        return [PSCustomObject]@{
          DisplayName       = $User.DisplayName
          UserPrincipalName = $User.UserPrincipalName
          LicenseSku        = $SKUs[$_.SkuId]
          SkuId             = $_.SkuId
          State             = $_.State
          Error             = $_.Error
        }
      }
    }
  }
  catch { Write-Warning "Failed check on $($User.UserPrincipalName)" }
}


