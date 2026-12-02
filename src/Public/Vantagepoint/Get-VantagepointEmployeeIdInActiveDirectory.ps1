<#PSScriptInfo

.VERSION 1.0.1

.GUID 3e2ed133-be0e-44d8-907a-c0550f1d0226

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
Get AD users with an employeeid set in the format required by Vantagepoint

#>

param (
  [string]$SearchBase,
  [string]$Filter = "*"
)
$GetAdUser = @{
  Properties = "employeeid"
  Filter     = $Filter
}
if ($SearchBase) { $GetAdUser.SearchBase = $SearchBase }
$UsersTotal = Get-ADUser @GetAdUser
$UsersWithId = $UsersTotal | Where-Object employeeId -like "*|*"
return @{
  Completed  = $UsersWithId.Count
  Total      = $UsersTotal.Count
  Percentage = $UsersWithId.Count / $UsersTotal.Count * 100
}

