$kubeTarget = @('--context', $Context, '--namespace', $Namespace)
$helmTarget = @('--kube-context', $Context, '--namespace', $Namespace)
$chartRoot = Join-Path (Split-Path -Parent $PSScriptRoot) 'helm'
$colorKey = 'moodmap.dev/color'
$lockKey = 'moodmap.dev/operation'
$previousColorKey = 'moodmap.dev/previous-color'
$previousImageKey = 'moodmap.dev/previous-image'
$previousRevisionKey = 'moodmap.dev/previous-revision'

function Invoke-Checked {
    param([string]$Command, [string[]]$Arguments)

    & $Command @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Command $($Arguments[4]) failed with exit code $LASTEXITCODE."
    }
}

function Get-RoutingService {
    $json = Invoke-Checked kubectl ($kubeTarget + @('get', 'service', $ReleaseName, '--ignore-not-found', '-o', 'json'))
    if (-not $json) {
        return
    }

    $service = $json | ConvertFrom-Json
    $selector = $service.spec.selector
    if ($service.metadata.annotations.'meta.helm.sh/release-name' -cne $ReleaseName -or
        $service.metadata.annotations.'meta.helm.sh/release-namespace' -cne $Namespace -or
        $selector.'app.kubernetes.io/name' -cne 'moodmap' -or
        $selector.'app.kubernetes.io/instance' -cne $ReleaseName -or
        $selector.$colorKey -cnotin @('blue', 'green', 'pending')) {
        throw "Service '$ReleaseName' does not match the MoodMap routing chart."
    }
    return $service
}

function Get-ColorImage {
    param([string]$Color)

    $name = "$ReleaseName-$Color"
    $deployment = Invoke-Checked kubectl ($kubeTarget + @('get', 'deployment', $name, '-o', 'json')) |
        ConvertFrom-Json
    $image = ($deployment.spec.template.spec.containers | Where-Object name -CEQ 'moodmap').image
    if ($image -cnotmatch '^[a-z0-9][a-zA-Z0-9._:/-]*@sha256:[0-9a-f]{64}$' -or
        $deployment.metadata.annotations.'meta.helm.sh/release-name' -cne $name -or
        $deployment.spec.selector.matchLabels.$colorKey -cne $Color -or
        $deployment.spec.selector.matchLabels.'app.kubernetes.io/instance' -cne $ReleaseName) {
        throw "Deployment '$name' does not match the pinned MoodMap workload chart."
    }
    return $image
}

function Wait-Color {
    param([string]$Color, [string]$Image)

    Invoke-Checked kubectl ($kubeTarget + @('rollout', 'status', "deployment/$ReleaseName-$Color", '--timeout', $Timeout)) |
        Out-Host
    if ((Get-ColorImage $Color) -cne $Image) {
        throw "The image for '$Color' changed during rollout."
    }
}

function Get-ColorRevision {
    param([string]$Color)

    $release = Invoke-Checked helm ($helmTarget + @('status', "$ReleaseName-$Color", '-o', 'json')) |
        ConvertFrom-Json
    if ($release.version -lt 1) {
        throw "Helm did not report a revision for '$ReleaseName-$Color'."
    }
    return [string]$release.version
}

function Install-Color {
    param([string]$Color, [string]$Image, [string]$ValuesFile)

    $arguments = $helmTarget + @(
        'upgrade', '--install', "$ReleaseName-$Color", (Join-Path $chartRoot 'moodmap-workload'),
        '--reset-then-reuse-values', '--history-max', '0', '--timeout', $Timeout,
        '--set-string', "instance=$ReleaseName", '--set-string', "color=$Color", '--set-string', "image=$Image"
    )
    if ($ValuesFile) {
        $arguments += @('--values', $ValuesFile)
    }
    Invoke-Checked helm $arguments | Out-Host
    Wait-Color $Color $Image
}

function Update-RoutingService {
    param($Service, [hashtable]$Annotations, [string]$Color)

    $patch = @{
        metadata = @{
            resourceVersion = $Service.metadata.resourceVersion
            annotations = $Annotations
        }
    }
    if ($Color) {
        $patch.spec = @{ selector = @{ $colorKey = $Color } }
    }

    $path = [IO.Path]::GetTempFileName()
    try {
        [IO.File]::WriteAllText($path, (ConvertTo-Json -InputObject $patch -Depth 6 -Compress))
        Invoke-Checked kubectl ($kubeTarget + @('patch', 'service', $ReleaseName, '--type', 'merge', '--patch-file', $path)) |
            Out-Host
    }
    finally {
        [IO.File]::Delete($path)
    }
}

function Lock-RoutingService {
    param($Service, [string]$Operation)

    if ($Service.metadata.annotations.$lockKey) {
        throw "Another operation holds the lock on Service '$ReleaseName'."
    }
    Update-RoutingService $Service @{ $lockKey = $Operation }
}

function Unlock-RoutingService {
    param([string]$Operation)

    try {
        $service = Get-RoutingService
        if ($service.metadata.annotations.$lockKey -ceq $Operation) {
            Update-RoutingService $service @{ $lockKey = $null }
        }
    }
    catch {
        Write-Warning "Could not clear operation lock '$Operation' on Service '$ReleaseName'. See the README recovery steps."
    }
}

function Switch-Color {
    param($Service, [string]$Operation, [string]$TargetColor, [string]$PreviousImage, [string]$PreviousRevision)

    $latest = Get-RoutingService
    $previousColor = $Service.spec.selector.$colorKey
    if ($latest.metadata.uid -cne $Service.metadata.uid -or
        $latest.metadata.annotations.$lockKey -cne $Operation -or
        $latest.spec.selector.$colorKey -cne $previousColor) {
        throw 'The routing Service changed during rollout. Traffic was not switched.'
    }

    $annotations = @{ $lockKey = $null }
    if ($previousColor -cne 'pending') {
        $annotations[$previousColorKey] = $previousColor
        $annotations[$previousImageKey] = $PreviousImage
        $annotations[$previousRevisionKey] = $PreviousRevision
    }
    Update-RoutingService $latest $annotations $TargetColor
    Write-Host "Service '$ReleaseName' now selects '$TargetColor'."
}
