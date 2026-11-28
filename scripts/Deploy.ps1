[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Context,
    [Parameter(Mandatory)][string]$Namespace,
    [Parameter(Mandatory)]
    [ValidatePattern('^[a-z0-9][a-zA-Z0-9._:/-]*@sha256:[0-9a-f]{64}$', Options = 'None')]
    [string]$Image,
    [ValidatePattern('^[a-z]([a-z0-9-]{0,45}[a-z0-9])?$', Options = 'None')]
    [string]$ReleaseName = 'moodmap',
    [string]$Timeout = '6m',
    [string]$WorkloadValues,
    [switch]$Bootstrap
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'BlueGreen.Common.ps1')

$service = Get-RoutingService
if (-not $service) {
    if (-not $Bootstrap) {
        throw "Service '$ReleaseName' is absent. Use -Bootstrap for the initial installation."
    }

    Invoke-Checked helm ($helmTarget + @(
        'install', $ReleaseName, (Join-Path $chartRoot 'moodmap-routing'),
        '--timeout', $Timeout, '--set-string', 'activeColor=pending'
    )) | Out-Host
    $service = Get-RoutingService
    if (-not $service) {
        throw "Helm did not create Service '$ReleaseName'."
    }
}

$active = $service.spec.selector.$colorKey
if ($Bootstrap -and $active -cne 'pending') {
    throw "Service '$ReleaseName' is initialized. Run without -Bootstrap to deploy a new image."
}
if (-not $Bootstrap -and $active -ceq 'pending') {
    throw "Service '$ReleaseName' is awaiting initialization. Rerun the initial command with -Bootstrap."
}

$operation = [guid]::NewGuid().ToString()
Lock-RoutingService $service $operation
try {
    if ($Bootstrap) {
        Install-Color blue $Image $WorkloadValues
        Install-Color green $Image $WorkloadValues
        Switch-Color $service $operation 'blue'
        return
    }

    $activeImage = Get-ColorImage $active
    if ($activeImage -ceq $Image) {
        Write-Host "Image '$Image' is already active on '$active'."
        return
    }

    $candidate = if ($active -ceq 'blue') { 'green' } else { 'blue' }
    $activeRevision = Get-ColorRevision $active
    Install-Color $candidate $Image $WorkloadValues
    Switch-Color $service $operation $candidate $activeImage $activeRevision
}
finally {
    Unlock-RoutingService $operation
}
