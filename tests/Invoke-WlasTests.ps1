# Runs one WLAS test suite with Pester 5 and turns each failure into a GitHub
# Actions annotation, so failures show on the run page without opening the log.
#
#   .\tests\Invoke-WlasTests.ps1 -Suite Unit
#   .\tests\Invoke-WlasTests.ps1 -Suite Integration -ResultPath results.xml
param (
    [ValidateSet('Unit', 'Integration')]
    [string]$Suite = 'Unit',

    [string]$ResultPath
)

$ErrorActionPreference = 'Stop'
Import-Module Pester -MinimumVersion 5.5.0

function ConvertTo-AnnotationText {
    param ([string]$Text)
    return $Text.Replace('%', '%25').Replace("`r", '%0D').Replace("`n", '%0A')
}

$config = New-PesterConfiguration
$config.Run.Path = Join-Path $PSScriptRoot "$Suite.Tests.ps1"
$config.Run.PassThru = $true
$config.Output.Verbosity = 'Detailed'
if ($ResultPath) {
    $config.TestResult.Enabled = $true
    $config.TestResult.OutputPath = $ResultPath
    $config.TestResult.OutputFormat = 'NUnitXml'
}

$result = Invoke-Pester -Configuration $config
$host_ = "$($PSVersionTable.PSEdition) $($PSVersionTable.PSVersion) on $([Environment]::OSVersion.VersionString)"

foreach ($test in @($result.Failed)) {
    $message = (@($test.ErrorRecord) | ForEach-Object { "$($_.Exception.Message)" }) -join ' | '
    Write-Output ("::error title={0} test failed::{1} [{2}]: {3}" -f $Suite, (ConvertTo-AnnotationText $test.ExpandedPath), $host_, (ConvertTo-AnnotationText $message))
}
foreach ($block in @($result.FailedBlocks)) {
    $message = (@($block.ErrorRecord) | ForEach-Object { "$($_.Exception.Message)" }) -join ' | '
    Write-Output ("::error title={0} setup failed::{1} [{2}]: {3}" -f $Suite, (ConvertTo-AnnotationText $block.ExpandedPath), $host_, (ConvertTo-AnnotationText $message))
}
foreach ($container in @($result.FailedContainers)) {
    $message = (@($container.ErrorRecord) | ForEach-Object { "$($_.Exception.Message)" }) -join ' | '
    Write-Output ("::error title={0} file failed::{1} [{2}]: {3}" -f $Suite, (ConvertTo-AnnotationText "$($container.Item)"), $host_, (ConvertTo-AnnotationText $message))
}
foreach ($test in @($result.Skipped)) {
    Write-Output ("::notice title={0} test skipped::{1} [{2}]" -f $Suite, (ConvertTo-AnnotationText $test.ExpandedPath), $host_)
}

Write-Output ("{0}: {1} passed, {2} failed, {3} skipped ({4})" -f $Suite, $result.PassedCount, $result.FailedCount, $result.SkippedCount, $host_)
if ($result.Result -ne 'Passed') { exit 1 }
