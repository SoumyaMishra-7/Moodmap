# MoodMap Radio

An illustrated, Indian-nostalgia radio experience built with Next.js App Router, TypeScript, and Tailwind CSS v4.

## Run

```bash
npm install
npm run dev
```

`npm test` runs the queue utility smoke test. The three station backgrounds are stored in `public/bg/`, and the 15-track YouTube manifest is in `data/stations.json`. Tracks remain marked `unverified` until their embeds and timestamped segments have been tested in the official YouTube player.

## Blue-green deployment

The standalone container runs Next.js as a non-root user on port 3000 and includes the station backgrounds and compiled assets. The workload chart is installed twice as `moodmap-blue` and `moodmap-green`. Both colors run two replicas by default. The routing chart installs one stable ClusterIP Service named `moodmap` on port 80.

The Service selector sends traffic to one color. Deployment updates the standby color and waits for its startup and readiness probes and full rollout before changing the selector. The previous color stays running. Liveness probes restart a pod if the app stops responding. See the [Kubernetes Service documentation](https://kubernetes.io/docs/concepts/services-networking/service/) and [probe documentation](https://kubernetes.io/docs/concepts/workloads/pods/probes/).

### Run the local demo on Windows

Start Docker Desktop in Linux container mode. From the repository root, run the demo in Windows PowerShell. If kind or Helm is missing from PATH, the script downloads and verifies the Windows x64 tools in a temporary directory. The first run can take a few minutes while Docker pulls the Kubernetes node image and builds the app.

```powershell
powershell -NoProfile -ExecutionPolicy RemoteSigned -File .\scripts\Demo-BlueGreen.ps1
```

The script prints the commands and Helm rollout output, verifies the same Service IP throughout, and removes the temporary cluster when it finishes. Use `Start-Transcript` in the calling PowerShell window before invoking the script to save the demonstration output.

```text
HTTP response: blue
HTTP response: green
HTTP response: blue
PASS: Blue -> Green -> Blue through Service IP <cluster IP>.
```

### Build and publish an image

Run these commands from the repository root with Docker Buildx and PowerShell. Replace the registry and tag with your own and choose the platform that matches the cluster nodes. Authenticate to the registry before pushing.

```powershell
$repository = 'registry.example.com/team/moodmap'
$tag = 'release-001'
$metadata = [IO.Path]::GetTempFileName()
docker buildx build --platform linux/amd64 --tag "${repository}:${tag}" --push --metadata-file $metadata .
if ($LASTEXITCODE -ne 0) { throw 'Image build or push failed.' }
$digest = (Get-Content $metadata -Raw | ConvertFrom-Json).'containerimage.digest'
$image = "${repository}@$digest"
[IO.File]::Delete($metadata)
```

Repeat the build with a new tag for each release. The scripts require an immutable image digest. Keep the current and previous images available in the registry for rollback and pod rescheduling.

### Install, deploy, and roll back

Use PowerShell, Helm 3.19 or later in the Helm 3 series, and a `kubectl` version compatible with the cluster. Choose an existing namespace and context where you can manage Deployments, Services, and Helm release records. The cluster needs capacity for both colors and one extra pod during a rollout. Start in a staging context. If Windows PowerShell blocks local scripts, start the session with `powershell -NoProfile -ExecutionPolicy RemoteSigned` where your policy permits it.

```powershell
$context = 'staging-context'
$namespace = 'moodmap-staging'

# First installation only. Both colors start with $image and blue serves traffic.
./scripts/Deploy.ps1 -Context $context -Namespace $namespace -Image $image -Bootstrap

# Subsequent release. Set $image to the new digest-pinned reference first.
./scripts/Deploy.ps1 -Context $context -Namespace $namespace -Image $image

# Restore the previous live revision.
./scripts/Rollback.ps1 -Context $context -Namespace $namespace
```

Both scripts accept `-ReleaseName` and `-Timeout` (six minutes per rollout by default). Use the same release name for all operations. To set replicas, resources, or private registry credentials, pass `-WorkloadValues path/to/values.yaml` for deployments. For private images, set `imagePullSecrets` to a list such as `[{name: registry-credentials}]` using a Secret that already exists in the namespace.

Deployment and rollback take a lock on the routing Service. During bootstrap the Service has a `pending` selector, which leaves it without endpoints until both colors are ready. Rerun the bootstrap command if a workload fails during initialization. Rollback switches back to the previous color after checking readiness. If a failed deploy has overwritten that color, rollback first restores its recorded Helm revision and waits for it to become ready. Each switch records the color it replaced, so a second rollback reverses the first. Use the scripts for traffic changes. If a process is interrupted and leaves a lock behind, verify that the operation has stopped and then clear its annotation with `kubectl --context $context --namespace $namespace annotate service moodmap moodmap.dev/operation-`.

### Check traffic

```powershell
kubectl --context $context --namespace $namespace get deployment moodmap-blue moodmap-green
kubectl --context $context --namespace $namespace get service moodmap -o yaml
kubectl --context $context --namespace $namespace get endpointslice -l kubernetes.io/service-name=moodmap -o wide
kubectl --context $context --namespace $namespace port-forward service/moodmap 8080:80
```

Open `http://localhost:8080`. Restart the port-forward after switching colors so it selects a pod from the new color. For external access, point your ingress or gateway at the stable Service on port 80.

Endpoint updates propagate after a switch, and existing connections can stay with their original pods. A browser tab from the previous build may need a reload if it requests an older Next.js chunk after switching. Serving immutable assets from both builds through shared storage or a CDN can prevent those missing chunks. See the [Next.js self-hosting guide](https://nextjs.org/docs/app/guides/self-hosting#version-skew).

### Validate manifests locally

Run Helm lint and render both colors and the initial pending Service. Set the Kubernetes version to match your cluster. Validation runs locally using [kubeconform](https://github.com/yannh/kubeconform).

```powershell
$sample = 'registry.example.com/team/moodmap@sha256:' + ('a' * 64)
$kubernetesVersion = '1.36.0'
foreach ($color in 'blue', 'green') {
    helm lint --strict ./helm/moodmap-workload --set-string "image=$sample" --set-string "color=$color"
    helm template "moodmap-$color" ./helm/moodmap-workload --set-string "image=$sample" --set-string "color=$color" |
        kubeconform -strict -summary -kubernetes-version $kubernetesVersion
}
foreach ($color in 'pending', 'blue', 'green') {
    helm lint --strict ./helm/moodmap-routing --set-string "activeColor=$color"
    helm template moodmap ./helm/moodmap-routing --set-string "activeColor=$color" |
        kubeconform -strict -summary -kubernetes-version $kubernetesVersion
}
```
