<#PSScriptInfo

.VERSION 1.1.26

.GUID 688addc9-7585-4953-b9ab-c99d55df2729

.AUTHOR Jason Cook

.COMPANYNAME Tectic

.COPYRIGHT Copyright (c) TectTectic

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

#Requires -Module Microsoft.Graph.Users

<#

.DESCRIPTION
This will upload all profile photos to Office 365. It will match the filename to the mailbox identity. This can be used along with Set-AdPhotos to sync photos with Active Directory.

.SYNOPSIS
This will upload all profile photos to Office 365.
.PARAMETER Photos
An array of photos to process. Photo names should match the user principal name, excluding the file extension.
.PARAMETER Substitute
An array of substitutions to make in the between the file name and the user principal name. Can be used to upload for guest accounts.
.PARAMETER Suffix
The suffix to add to the end of the mailbox identity. Can be used to upload for guest accounts.
.EXAMPLE
Set-AzureAdPhoto -Path C:\Photos\
.EXAMPLE
Set-AzureAdPhoto -Path C:\Photos\ -Suffix "_fabrikam.com#EXT#@contoso.com"
.LINK
https://www.michev.info/Blog/Post/3908/updating-your-profile-photo-as-guest-via-the-microsoft-graph-sdk-for-powershell
#>
[CmdletBinding(SupportsShouldProcess = $true)]
Param(
  $Photos = (Get-ChildItem -Recurse -File),
  [hashtable]$Substitute,
  [string]$Suffix
)

$MgContext = Get-MgContext
if (-not $MgContext) { throw 'Please run Connect-MgGraph -Scopes "User.ReadWrite.All"' } 
elseif ($MgContext.Scopes -notcontains "User.ReadWrite.All") { throw "This script requires the User.ReadWrite.All scope." }

$Photos | ForEach-Object {
  $count++ ; Progress -Index $count -Total $Photos.count -Activity "Uploading profile photos." -Name $_.Name

  Clear-Variable -ErrorAction SilentlyContinue -Name UploadError
  Clear-Variable -ErrorAction SilentlyContinue -Name User

  Write-Debug "Adding `'$Suffix`' to `$UserId"
  $UserId = ([System.IO.Path]::GetFileNameWithoutExtension($_) + $Suffix)

  If ($Substitute) {
    $Substitute.GetEnumerator() | ForEach-Object {
      Write-Debug "Replacing $($_.Name) with $($_.Value)"
      $UserId = $UserId -replace $_.Name, $_.Value
    }
  }
  $User = Get-MgUser -UserId $UserId -ErrorAction SilentlyContinue

  If ($PSCmdlet.ShouldProcess($User.DisplayName, "Set-MgUserPhotoContent")) {
    if ($User.Id) {
      Set-MgUserPhotoContent -UserId $User.Id -InFile $_.FullName -ErrorVariable UploadError
      return [PSCustomObject]@{
        UserId       = $User.Id
        DisplayName  = $User.DisplayName
        EmailAddress = $User.Mail
        Photo        = $_.FullName
        PhotoDate    = $_.LastWriteTime
        Error        = $UploadError[0]
      }
    }
    else {
      return [PSCustomObject]@{
        UserId       = $UserId
        DisplayName  = $null
        EmailAddress = $null
        Photo        = $_.FullName
        PhotoDate    = $_.LastWriteTime
        Error        = "User does not exist."
      }
    }
  }
}


