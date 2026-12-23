param(
    [switch]$c,
    [string]$Serial,
    [string]$AdbPath = "adb"
)

$ErrorActionPreference = "Stop"
$adbArgs = @()
if ($Serial) {
    $adbArgs += @("-s", $Serial)
}

$settings = [ordered]@{
    "debug.oculus.cpuLevel" = @(2, -1)
    "debug.oculus.gpuLevel" = @(2, -1)
    "debug.oculus.textureWidth" = @(1440, 0)
    "debug.oculus.textureHeight" = @(1584, 0)
    "debug.oculus.foveation.dynamic" = @(0, 1)
    "debug.oculus.foveation.level" = @(3, 0)
}
$index = if ($c) { 1 } else { 0 }

foreach ($property in $settings.Keys) {
    $value = $settings[$property][$index]
    & $AdbPath @adbArgs shell setprop $property $value
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to set $property. A previous property may already have changed."
    }
    Write-Host "${property}: $value"
}
