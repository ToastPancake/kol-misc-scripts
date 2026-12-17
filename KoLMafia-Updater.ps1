# Suppress progress UI; Invoke-WebRequest is much slower with it enabled
$ProgressPreference = "SilentlyContinue"
# Set the repo name and asset pattern for later use
$repoName = "kolmafia/kolmafia"
$assetPattern = "*.jar"
# Save everything to the current directory (wherever the script is located)
$extractDirectory = Split-Path -Parent $PSCommandPath
$releasesUri = "https://api.github.com/repos/$repoName/releases/latest"
$asset = (Invoke-RestMethod -Uri $releasesUri).assets | Where-Object name -like $assetPattern
$downloadUri = $asset.browser_download_url
# Look at all the KoLmafia versions that you have already downloaded and sort them with the most recent at the top
$mafiaVersions = Get-ChildItem -File "KoLmafia-*.jar" | Where-Object {!($_.Name -ilike "*latest*" )} | Sort-Object Name -Descending
if (-not($null -eq $mafiaVersions)) {
    $latestName = ($mafiaVersions[0]).Name
}
if ($latestName -eq $asset.name) {
    Write-Output "KoLmafia is already up to date! Launching..."
    Start-Process javaw -ArgumentList "-jar KoLmafia-latest.jar" -WorkingDirectory $extractDirectory
    Exit
} else {
    $extractPath = Join-Path $extractDirectory $asset.name
    Write-Output "Downloading to: $extractPath"
    # Try to download the latest version and throw errors if something goes wrong
    try {
        Invoke-WebRequest -Uri $downloadUri -Out $extractPath -UseBasicParsing
    }
    catch {
        Write-Warning "Something went terribly wrong!"
        Write-Output "Checking URL: $releasesUri"
        Write-Output "Checking for: $assetPattern"
        Write-Output "Downloading to: $extractDirectory"
        Write-Output "That's all the information I have for you. Go forth and debug!"
    }
}
# How many versions of KoLmafia do we have already downloaded, including the new one?
$mafiaVersions = Get-ChildItem -File "KoLmafia-*.jar" | Sort-Object Name -Descending
$latestPath = Join-Path $extractDirectory "KoLmafia-latest.jar"
if ($mafiaVersions.Count -gt 1) {
    # If we have multiple versions, keep only the last three versions and copy the newest version to KoLmafia-latest.jar
    $i = 0
    ForEach ($mafiaVersion in $mafiaVersions) {
        if ($i -eq 1) {
            Write-Output "Copying $($mafiaVersion.Name) to KoLmafia-latest.jar"
            $mafiaVersion | Copy-Item -Destination $latestPath -Force
        }
        if ($i -gt 3) {
            $mafiaVersion | Remove-Item -Force
        }
        $i++
    }
} else {
    # If we have only the version we just downloaded, copy it to KoLmafia-latest.jar
    Write-Output "Copying $($mafiaVersions.Name) to KoLmafia-latest.jar"
    $mafiaVersions | Copy-Item -Destination $latestPath -Force
}

# Launch KoLmafia after downloading and updating
Start-Process javaw -ArgumentList "-jar KoLmafia-latest.jar" -WorkingDirectory $extractDirectory