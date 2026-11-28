[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Context,
    [Parameter(Mandatory)][string]$Namespace,
    [ValidatePattern('^[a-z]([a-z0-9-]{0,45}[a-z0-9])?$', Options = 'None')]
    [string]$ReleaseName = 'moodmap',
    [string]$Timeout = '6m'
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'BlueGreen.Common.ps1')

$service = Get-RoutingService
if (-not $service) {
    throw "Service '$ReleaseName' is absent."
}

$operation = [guid]::NewGuid().ToString()
Lock-RoutingService $service $operation
try {
    $active = $service.spec.selector.$colorKey
    $target = $service.metadata.annotations.$previousColorKey
    $targetImage = $service.metadata.annotations.$previousImageKey
    $targetRevision = $service.metadata.annotations.$previousRevisionKey
    if ($target -cnotin @('blue', 'green') -or $target -ceq $active -or
        $targetRevision -notmatch '^[1-9][0-9]*$' -or
        $targetImage -cnotmatch '^[a-z0-9][a-zA-Z0-9._:/-]*@sha256:[0-9a-f]{64}$') {
        throw 'The Service has no valid previous deployment to restore.'
    }

    $activeImage = Get-ColorImage $active
    $activeRevision = Get-ColorRevision $active
    if ((Get-ColorRevision $target) -cne $targetRevision -or (Get-ColorImage $target) -cne $targetImage) {
        Invoke-Checked helm ($helmTarget + @(
            'rollback', "$ReleaseName-$target", $targetRevision, '--history-max', '0', '--timeout', $Timeout
        )) | Out-Host
    }
    Wait-Color $target $targetImage
    Switch-Color $service $operation $target $activeImage $activeRevision
}
finally {
    Unlock-RoutingService $operation
}
