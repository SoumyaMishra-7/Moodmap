#Requires -Version 5.1
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$cluster = 'moodmap-demo-' + [guid]::NewGuid().ToString('N').Substring(0, 8)
$work = Join-Path ([IO.Path]::GetTempPath()) $cluster
$imageContext = Join-Path $work 'image'
New-Item -ItemType Directory $imageContext -Force | Out-Null

function Invoke-DemoCommand {
    param([string]$Command, [string[]]$Arguments)

    $display = $Arguments | ForEach-Object { "'$($_.Replace("'", "''"))'" }
    Write-Host ("> $Command " + ($display -join ' '))
    & $Command @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Command exited with code $LASTEXITCODE."
    }
}

function Get-VerifiedDownload {
    param([string]$Url, [string]$Path)

    Invoke-DemoCommand curl.exe @('-fsSL', '--retry', '2', $Url, '-o', $Path)
    $checksum = Invoke-DemoCommand curl.exe @('-fsSL', "$Url.sha256sum")
    $expected = ([string]$checksum -split '\s+')[0]
    if ((Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash -ne $expected) {
        throw "Checksum mismatch for $Url."
    }
}

$oldPath = $env:Path
$oldKubeconfig = $env:KUBECONFIG
$createdCluster = $false
$target = @{ Context = "kind-$cluster"; Namespace = 'moodmap-demo'; Timeout = '150s' }
$kube = @('--context', $target.Context, '--namespace', $target.Namespace)
$node = "$cluster-control-plane"

function Show-Traffic {
    param([string]$Color)

    $service = Invoke-DemoCommand kubectl ($kube + @('get', 'service', 'moodmap', '-o', 'json')) | ConvertFrom-Json
    $selector = $service.spec.selector.'moodmap.dev/color'
    if ($selector -cne $Color -or -not $service.spec.clusterIP) {
        throw "Expected the Service to select '$Color', but it selects '$selector'."
    }
    Write-Host "Service moodmap | IP $($service.spec.clusterIP) | Color $selector"

    $check = @'
const expected = process.argv[1];
async function check() {
    for (let attempt = 0; attempt < 20; attempt++) {
        try {
            const response = await fetch('http://moodmap/deployment-check.txt', { signal: AbortSignal.timeout(1000) });
            if (response.ok && (await response.text()).trim() === expected) {
                console.log('HTTP response: ' + expected);
                return;
            }
        } catch {
            // Retry while Kubernetes updates the Service endpoints.
        }
        await new Promise(resolve => setTimeout(resolve, 1000));
    }
    throw new Error('The Service did not serve ' + expected);
}
check().catch(error => { console.error(error); process.exitCode = 1; });
'@
    Invoke-DemoCommand kubectl ($kube + @('exec', 'deployment/moodmap-blue', '--', 'node', '-e', $check, $Color)) |
        Out-Host
    return $service.spec.clusterIP
}

try {
    foreach ($command in 'docker', 'kubectl') {
        if (-not (Get-Command $command -ErrorAction SilentlyContinue)) {
            throw "Install Docker Desktop with the $command CLI on PATH."
        }
    }
    $engine = Invoke-DemoCommand docker @('info', '--format', '{{.OSType}}')
    if ($engine -ne 'linux') { throw 'Switch Docker Desktop to Linux containers.' }

    $env:Path = "$work;$env:Path"
    if (-not (Get-Command kind -ErrorAction SilentlyContinue)) {
        Get-VerifiedDownload 'https://github.com/kubernetes-sigs/kind/releases/download/v0.33.0/kind-windows-amd64' (Join-Path $work 'kind.exe')
    }
    if (-not (Get-Command helm -ErrorAction SilentlyContinue)) {
        $archive = Join-Path $work 'helm.zip'
        Get-VerifiedDownload 'https://get.helm.sh/helm-v3.19.0-windows-amd64.zip' $archive
        Expand-Archive -LiteralPath $archive -DestinationPath $work
        $env:Path = "$(Join-Path $work 'windows-amd64');$env:Path"
    }

    $env:KUBECONFIG = Join-Path $work 'kubeconfig'
    $createdCluster = $true
    Invoke-DemoCommand kind @('create', 'cluster', '--name', $cluster, '--wait', '150s')
    if ((Invoke-DemoCommand kubectl @('config', 'current-context')) -cne $target.Context) {
        throw 'The kubeconfig is not pointing to the demo cluster.'
    }
    Invoke-DemoCommand kubectl @('--context', $target.Context, 'create', 'namespace', $target.Namespace)
    Invoke-DemoCommand kubectl @('--context', $target.Context, 'version')
    Invoke-DemoCommand helm @('version', '--short')

    $base = "${cluster}:base"
    Invoke-DemoCommand docker @('build', '-t', $base, $repoRoot)
    @("FROM $base", 'COPY deployment-check.txt /app/public/deployment-check.txt') |
        Set-Content -Encoding ASCII -Path (Join-Path $imageContext 'Dockerfile')

    $repository = "docker.io/$cluster/moodmap"
    $images = @{}
    foreach ($color in 'blue', 'green') {
        $tag = "${repository}:$color"
        Set-Content -Encoding ASCII -Path (Join-Path $imageContext 'deployment-check.txt') -Value $color
        Invoke-DemoCommand docker @('build', '--provenance=false', '-t', $tag, $imageContext)
        Invoke-DemoCommand kind @('load', 'docker-image', '--name', $cluster, $tag)
        $row = Invoke-DemoCommand docker @('exec', $node, 'ctr', '-n', 'k8s.io', 'images', 'list') |
            Where-Object { $_ -match ('^' + [regex]::Escape($tag) + '\s') }
        $digest = [regex]::Match([string]$row, 'sha256:[0-9a-f]{64}').Value
        if (-not $digest) { throw "kind did not load the image $tag." }
        $images[$color] = "$repository@$digest"
        Invoke-DemoCommand docker @('exec', $node, 'ctr', '-n', 'k8s.io', 'images', 'tag', '--force', $tag, $images[$color])
        Invoke-DemoCommand docker @('exec', $node, 'crictl', 'inspecti', $images[$color]) | Out-Null
    }

    Write-Host "> .\scripts\Deploy.ps1 -Context $($target.Context) -Namespace $($target.Namespace) -Image $($images.blue) -Timeout $($target.Timeout) -Bootstrap"
    & (Join-Path $PSScriptRoot 'Deploy.ps1') @target -Image $images.blue -Bootstrap
    $serviceIp = Show-Traffic 'blue'

    Write-Host "> .\scripts\Deploy.ps1 -Context $($target.Context) -Namespace $($target.Namespace) -Image $($images.green) -Timeout $($target.Timeout)"
    & (Join-Path $PSScriptRoot 'Deploy.ps1') @target -Image $images.green
    if ((Show-Traffic 'green') -cne $serviceIp) { throw 'The Service IP changed during deployment.' }

    Write-Host "> .\scripts\Rollback.ps1 -Context $($target.Context) -Namespace $($target.Namespace) -Timeout $($target.Timeout)"
    & (Join-Path $PSScriptRoot 'Rollback.ps1') @target
    if ((Show-Traffic 'blue') -cne $serviceIp) { throw 'The Service IP changed during rollback.' }

    Invoke-DemoCommand helm @('list', '--kube-context', $target.Context, '--namespace', $target.Namespace)
    Invoke-DemoCommand kubectl ($kube + @('get', 'deployments'))
    Write-Host "PASS: Blue -> Green -> Blue through Service IP $serviceIp."
}
finally {
    try {
        if ($createdCluster) {
            Write-Host "> kind delete cluster --name $cluster"
            & kind delete cluster --name $cluster
            if ($LASTEXITCODE) { Write-Warning "Could not clean up demo cluster '$cluster'." }
        }
    }
    finally {
        $env:KUBECONFIG = $oldKubeconfig
        $env:Path = $oldPath
    }
}
