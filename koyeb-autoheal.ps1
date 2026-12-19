# koyeb-autoheal.ps1
# Tu dong kiem tra service Koyeb cua 9router; neu UNHEALHY hoac deployment ERROR
# (crash loop: hypervisor khong khoi dong duoc instance sau khi wake up) thi tu redeploy.
# Chay dinh ky moi 15 phut qua Windows Task Scheduler (ten tac vu: "Koyeb Auto-Heal").
# Khong chua bat ky secret nao — token doc tu file config Koyeb cua user (~\.koyeb.yaml).
$ErrorActionPreference = "Continue"

$ServiceRef = "9router/3cb3a97c"
$LogPath = Join-Path $env:LOCALAPPDATA "koyeb-autoheal.log"

function Write-Log([string]$msg) {
    $line = "{0:yyyy-MM-dd HH:mm:ss} {1}" -f (Get-Date), $msg
    Add-Content -Path $LogPath -Value $line -Encoding UTF8
    # Gioi han kich thuoc log (gioi han ~1MB roi cat bo cu)
    if ((Test-Path $LogPath) -and ((Get-Item $LogPath).Length -gt 1MB)) {
        Get-Content $LogPath -Tail 500 | Set-Content $LogPath -Encoding UTF8
    }
}

# Tim koyeb binary (PATH truoc, sau do cac duong dan thuong gap)
$KoyebBin = $null
$cmd = Get-Command koyeb -ErrorAction SilentlyContinue
if ($cmd) { $KoyebBin = $cmd.Source }
else {
    foreach ($p in @(
        (Join-Path $env:LOCALAPPDATA "koyeb\bin\koyeb.exe"),
        (Join-Path $env:USERPROFILE ".koyeb\bin\koyeb.exe")
    )) {
        if (Test-Path $p) { $KoyebBin = $p; break }
    }
}
if (-not $KoyebBin) { Write-Log "ERROR: khong tim thay koyeb CLI"; exit 1 }

# Doc trang thai service + deployment moi nhat
$svcJson = & $KoyebBin service get $ServiceRef -o json 2>$null | ConvertFrom-Json -ErrorAction SilentlyContinue
if (-not $svcJson -or -not $svcJson.status) { Write-Log "ERROR: khong doc duoc trang thai service"; exit 1 }

$status = $svcJson.status
$latest = $svcJson.latest_deployment_id
$depJson = $null
if ($latest) { $depJson = & $KoyebBin deployment get $latest -o json 2>$null | ConvertFrom-Json -ErrorAction SilentlyContinue }
$depStatus = if ($depJson) { $depJson.status } else { "UNKNOWN" }
$depMsg = if ($depJson -and $depJson.messages) { ($depJson.messages -join " | ") } else { "" }

# Dang build/khoi dong binh thuong → chua can lam gi
if ($depStatus -in @("PROVISIONING", "STARTING")) {
    Write-Log "SKIP service=$status dep=$depStatus (dang trien khai)"
    exit 0
}

if ($depStatus -eq "ERROR" -or $status -eq "UNHEALTHY") {
    Write-Log "PHAT HIEN LOI service=$status dep=$depStatus msg=$depMsg -> redeploy"
    $out = & $KoyebBin service redeploy $ServiceRef 2>&1 | Out-String
    if ($out -match "redeployed") {
        Write-Log "OK da gui redeploy"
    } else {
        Write-Log "WARN ket qua redeploy: $($out.Trim())"
    }
} else {
    Write-Log "OK service=$status dep=$depStatus"
}
