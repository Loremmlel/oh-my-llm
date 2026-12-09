<# 默认递增 patch，-Minor 或 -Major 升级对应版本，-Build 只递增构建号。
   每次升号都递增 Android versionCode。 #>
[CmdletBinding(DefaultParameterSetName = 'Patch')]
param(
    [Parameter(Mandatory, ParameterSetName = 'Minor')][switch]$Minor,
    [Parameter(Mandatory, ParameterSetName = 'Major')][switch]$Major,
    [Parameter(Mandatory, ParameterSetName = 'Build')][switch]$Build
)

$pubspecPath = Join-Path $PSScriptRoot '..' 'pubspec.yaml'
$content = [IO.File]::ReadAllText($pubspecPath)
$versionPattern = [regex]'(?m)^version:[ \t]+(\d+)\.(\d+)\.(\d+)\+(\d+)(?=[ \t]*(?:#.*)?\r?$)'
$match = $versionPattern.Match($content)
if (-not $match.Success) {
    throw '无法解析 pubspec.yaml 的 version 字段，预期格式为 x.y.z+n。'
}

$majorNum, $minorNum, $patchNum, $buildNum = $match.Groups[1..4].Value -as [int[]]
if ($Major) {
    $majorNum++
    $minorNum = $patchNum = 0
} elseif ($Minor) {
    $minorNum++
    $patchNum = 0
} elseif (-not $Build) {
    $patchNum++
}
$buildNum++
$newVersion = "$majorNum.$minorNum.$patchNum+$buildNum"
$updated = $versionPattern.Replace($content, "version: $newVersion", 1)
[IO.File]::WriteAllText($pubspecPath, $updated, [Text.UTF8Encoding]::new($false))
Write-Host "$($match.Value) -> $newVersion"
