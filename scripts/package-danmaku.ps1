param(
    [string]$NodeLicense
)

$ErrorActionPreference = 'Stop'

$project = Split-Path -Parent $PSScriptRoot
$service = Join-Path $project 'third_party\danmaku-service'
$release = Join-Path $project 'build\windows\x64\runner\Release'
$executable = Join-Path $release 'kazumi_playable_test.exe'
if (!(Test-Path -LiteralPath $executable -PathType Leaf)) {
    throw 'Build the Windows release before packaging the danmaku service.'
}

$node = (Get-Command node.exe -ErrorAction Stop).Source
$version = & $node --version
if ($LASTEXITCODE -ne 0 -or $version -notmatch '^v24\.') {
    throw 'Use Node.js 24 LTS to package the danmaku service.'
}
$nodeFolder = Split-Path -Parent $node
if (!$NodeLicense) {
    $NodeLicense = Join-Path $nodeFolder 'LICENSE'
}
if (!(Test-Path -LiteralPath $nodeLicense -PathType Leaf)) {
    throw 'Pass -NodeLicense with the LICENSE from the same Node.js distribution.'
}

$destination = Join-Path $release 'danmaku-service'
New-Item -ItemType Directory -Path $destination -Force | Out-Null
foreach ($entry in @('config', 'danmu_api', 'forward', 'package.json',
        'package-lock.json', 'local-danmaku-bridge.mjs', 'public-danmaku-model.mjs',
        'LICENSE', 'LOCAL_CHANGES.md')) {
    Copy-Item -LiteralPath (Join-Path $service $entry) -Destination $destination -Recurse -Force
}

& npm.cmd --prefix $destination ci --omit=dev
if ($LASTEXITCODE -ne 0) { throw "Installing danmaku dependencies failed with exit code $LASTEXITCODE." }
Copy-Item -LiteralPath $node -Destination (Join-Path $destination 'node.exe') -Force
Copy-Item -LiteralPath $nodeLicense -Destination (Join-Path $destination 'LICENSE-Node.txt') -Force
Write-Output "Danmaku service packaged in $destination"
