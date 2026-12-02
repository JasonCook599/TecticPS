<#PSScriptInfo

.VERSION 1.0.1

.GUID fd771194-b727-4765-97a6-f7377caf9054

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
Remove invalid characters from a phone number. By default, the following characters will be allowed.
  - + only at the start of the string
  - 0-9
  - ,
  - *
  - #
  - ;

.PARAMETER PhoneNumber
A list of phone numbers to alow.
#>
[CmdletBinding()]
param (
  [Parameter(Mandatory, ValueFromPipeline)]
  [string[]]$PhoneNumber,
  [switch]$RemovePlus,
  [switch]$RemoveStar,
  [switch]$RemovePound,
  [switch]$RemovePause,
  [switch]$RemoveWait
)
begin {
  [string]$AllowedCharacters = "0-9"
  if (-not $RemovePlus) { $AllowedCharacters += "+" }
  if (-not $RemoveStar) { $AllowedCharacters += "*" }
  if (-not $RemovePound) { $AllowedCharacters += "#" }
  if (-not $RemovePause) { $AllowedCharacters += "," }
  if (-not $RemoveWait) { $AllowedCharacters += ";" }
}

process {
  foreach ($Number in $PhoneNumber) {
    ($Number -replace "[^$AllowedCharacters]", '') -replace '(?<!^)\+', ''
  }
}

