#requires -Version 5.1
# Double-click KoLMafia-Updater.cmd to update and launch.
# -Offline uses local files. -Rollback launches the previous revision once.
param(
    [switch]$Offline,
    [switch]$Rollback
)

$ErrorActionPreference = 'Stop'
$latestPath = Join-Path $PSScriptRoot 'KoLmafia-latest.jar'
$jarPattern = '^KoLmafia-([0-9]+)\.jar$'
$releaseUri = 'https://api.github.com/repos/kolmafia/kolmafia/releases/latest'

function Get-Revisions {
    Get-ChildItem -LiteralPath $PSScriptRoot -File -Filter 'KoLmafia-*.jar' |
        Where-Object { $_.Name -match $jarPattern } |
        Sort-Object { [long]$_.BaseName.Substring('KoLmafia-'.Length) } -Descending
}

function Test-Jar($Path, $Asset) {
    if (!(Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
    if ($Asset) {
        if ((Get-Item -LiteralPath $Path).Length -ne $Asset.size) { return $false }
        if ($Asset.digest) {
            $hash = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
            if ("sha256:$hash" -ne $Asset.digest) { return $false }
        }
    }
    try {
        $archive = [System.IO.Compression.ZipFile]::OpenRead($Path)
        try {
            return ($null -ne $archive.GetEntry('META-INF/MANIFEST.MF') -and
                    $null -ne $archive.GetEntry('net/sourceforge/kolmafia/KoLmafia.class'))
        } finally {
            $archive.Dispose()
        }
    } catch {
        return $false
    }
}

function Install-Jar($TempPath, $Destination) {
    if (Test-Path -LiteralPath $Destination) {
        $backup = "$TempPath.bak"
        [System.IO.File]::Replace($TempPath, $Destination, $backup)
        [System.IO.File]::Delete($backup)
    } else {
        [System.IO.File]::Move($TempPath, $Destination)
    }
}

function Set-CurrentJar($Source) {
    $temp = Join-Path $PSScriptRoot ([System.IO.Path]::GetRandomFileName())
    try {
        [System.IO.File]::Copy($Source, $temp)
        Install-Jar $temp $latestPath
    } finally {
        [System.IO.File]::Delete($temp)
    }
}

function Save-Release($Asset, $Destination) {
    $temp = Join-Path $PSScriptRoot ([System.IO.Path]::GetRandomFileName())
    $request = [System.Net.WebRequest]::Create($Asset.browser_download_url)
    $request.UserAgent = 'KoLmafia-Updater'
    $request.Timeout = 30000
    $request.ReadWriteTimeout = 30000
    $response = $null
    $output = $null
    $activity = "Downloading $($Asset.name)"
    try {
        $response = $request.GetResponse()
        $stream = $response.GetResponseStream()
        $output = [System.IO.File]::OpenWrite($temp)
        $buffer = New-Object byte[] 65536
        $lastPercent = -1
        while (($count = $stream.Read($buffer, 0, $buffer.Length)) -gt 0) {
            $output.Write($buffer, 0, $count)
            if ($output.Position -gt $Asset.size) { throw 'Download exceeds release size.' }
            $percent = [int][Math]::Floor(100.0 * $output.Position / $Asset.size)
            if ($percent -ne $lastPercent) {
                Write-Progress -Activity $activity -Status "$percent%" -PercentComplete $percent
                $lastPercent = $percent
            }
        }
        $output.Dispose()
        if (!(Test-Jar $temp $Asset)) { throw 'Downloaded JAR failed verification.' }
        Install-Jar $temp $Destination
    } finally {
        if ($output) { $output.Dispose() }
        if ($response) { $response.Close() }
        Write-Progress -Activity $activity -Completed
        [System.IO.File]::Delete($temp)
    }
}

function Update-KoLmafia {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $release = Invoke-RestMethod -Uri $releaseUri -TimeoutSec 20 -UserAgent 'KoLmafia-Updater'
    $assets = @($release.assets | Where-Object { $_.name -match $jarPattern })
    if ($assets.Count -ne 1) { throw 'Expected exactly one numbered KoLmafia JAR.' }
    $asset = $assets[0]
    if ($asset.size -le 0 -or $asset.browser_download_url -notlike 'https://github.com/kolmafia/kolmafia/releases/download/*') {
        throw 'Invalid release metadata.'
    }
    $script:releaseAsset = $asset
    if (!$asset.digest) { Write-Warning 'No GitHub digest. Checking file size and JAR contents only.' }
    $path = Join-Path $PSScriptRoot $asset.name
    if (!(Test-Jar $path $asset)) {
        Save-Release $asset $path
    }
    if (!(Test-Jar $latestPath $asset) -or (!$asset.digest -and
        (Get-FileHash -LiteralPath $latestPath).Hash -ne (Get-FileHash -LiteralPath $path).Hash)) {
        Set-CurrentJar $path
    }
    Write-Host "Current release: $($asset.name)"
    # Only prune numbered releases after a successful install.
    Get-Revisions | Where-Object { $_.Name -ne $asset.name } |
        Select-Object -Skip 2 | ForEach-Object {
            Remove-Item -LiteralPath $_.FullName -ErrorAction Continue
        }
}

function Test-LocalJar($Path) {
    if ($script:releaseAsset -and (Split-Path -Leaf $Path) -eq $script:releaseAsset.name) {
        return (Test-Jar $Path $script:releaseAsset)
    }
    return (Test-Jar $Path)
}

try {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $java = (Get-Command javaw.exe -CommandType Application | Select-Object -First 1).Source
    $launchPath = $latestPath
    if ($Rollback) {
        $valid = @(Get-Revisions | Where-Object { Test-Jar $_.FullName } | Select-Object -First 2)
        if ($valid.Count -lt 2) { throw 'Rollback requires two valid numbered KoLmafia JARs.' }
        $launchPath = $valid[1].FullName
    } else {
        if (!$Offline) {
            try {
                Update-KoLmafia
            } catch {
                Write-Warning "Update failed: $($_.Exception.Message) Trying local KoLmafia."
            }
        }
        if (!(Test-Jar $latestPath)) {
            $local = Get-Revisions | Where-Object { Test-LocalJar $_.FullName } | Select-Object -First 1
            if (!$local) { throw 'No usable local KoLmafia JAR. Run the updater with internet access.' }
            Set-CurrentJar $local.FullName
        }
    }
    Write-Host "Launching $launchPath"
    Start-Process -FilePath $java -ArgumentList ('-jar "{0}"' -f $launchPath) -WorkingDirectory $PSScriptRoot
} catch {
    Write-Host "KoLmafia launcher failed: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
exit 0
