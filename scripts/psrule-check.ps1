#Requires -Version 7.0
<#
.SYNOPSIS
  PSRule for Azure policy check for GuardianMesh Bicep (AB#905).
.DESCRIPTION
  Compiles every infra/**/main.bicep with each *.bicepparam file next to it, expands the
  compiled ARM template into resources with Export-AzRuleTemplateData, and runs PSRule for
  Azure with the options in ps-rule.yaml. Exits 1 when any rule fails. Read-only: it never
  signs in to Azure and never creates or changes resources.
.PARAMETER OutputDir
  Folder for compiled templates and the Markdown summary (default: out/psrule, git-ignored).
.EXAMPLE
  pwsh -File scripts/psrule-check.ps1
#>
[CmdletBinding()]
param(
    [string]$OutputDir = 'out/psrule'
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

foreach ($module in 'PSRule', 'PSRule.Rules.Azure') {
    if (-not (Get-Module -ListAvailable -Name $module)) {
        throw "$module is not installed. Run: Install-Module PSRule.Rules.Azure -Scope CurrentUser"
    }
}
Import-Module PSRule.Rules.Azure

$outPath = Join-Path $root $OutputDir
if (Test-Path $outPath) { Remove-Item -Recurse -Force $outPath }
New-Item -ItemType Directory -Path $outPath | Out-Null

$mains = @(Get-ChildItem -Path (Join-Path $root 'infra') -Recurse -Filter 'main.bicep' | Sort-Object FullName)
if ($mains.Count -eq 0) { Write-Output 'No infra/**/main.bicep files found.'; exit 0 }

$summary = [System.Collections.Generic.List[string]]::new()
$summary.Add('| Template | Parameters | Passed | Failed |')
$summary.Add('|---|---|---|---|')
$failed = 0

foreach ($main in $mains) {
    $rel = [System.IO.Path]::GetRelativePath($root, $main.FullName)
    $label = ($rel -replace '[\\/]', '-') -replace '\.bicep$', ''
    $template = Join-Path $outPath "$label.json"
    & az bicep build --file $main.FullName --outfile $template
    if ($LASTEXITCODE -ne 0) { throw "bicep build failed for $rel" }

    $paramFiles = @(Get-ChildItem -Path $main.DirectoryName -Filter '*.bicepparam' | Sort-Object Name)
    if ($paramFiles.Count -eq 0) { $paramFiles = @($null) }

    foreach ($pf in $paramFiles) {
        $exportArgs = @{ TemplateFile = $template; OutputPath = (Join-Path $outPath "exp-$label") }
        $paramLabel = '(defaults)'
        if ($null -ne $pf) {
            $paramLabel = [System.IO.Path]::GetRelativePath($root, $pf.FullName)
            $paramsJson = Join-Path $outPath ("$label-" + $pf.BaseName + '.params.json')
            & az bicep build-params --file $pf.FullName --outfile $paramsJson
            if ($LASTEXITCODE -ne 0) { throw "bicep build-params failed for $paramLabel" }
            $exportArgs.ParameterFile = $paramsJson
            $exportArgs.OutputPath = Join-Path $outPath ("exp-$label-" + $pf.BaseName)
        }
        Export-AzRuleTemplateData @exportArgs | Out-Null
        $exports = @(Get-ChildItem -Path $exportArgs.OutputPath -Filter '*.json')
        if ($exports.Count -eq 0) { throw "No resources exported for $rel" }

        $pass = 0; $fail = 0
        foreach ($e in $exports) {
            $results = @(Invoke-PSRule -InputPath $e.FullName -Outcome All -WarningAction SilentlyContinue)
            $pass += @($results | Where-Object Outcome -eq 'Pass').Count
            $bad = @($results | Where-Object { $_.Outcome -in 'Fail', 'Error' })
            $fail += $bad.Count
            foreach ($b in $bad) {
                Write-Output ("FAIL {0} on {1} ({2})" -f $b.RuleName, $b.TargetName, $b.TargetType)
                foreach ($reason in $b.Reason) { Write-Output "     $reason" }
            }
        }
        if ($fail -gt 0) { $failed = 1 }
        $bt = [char]96
        $summary.Add("| $bt$rel$bt | $bt$paramLabel$bt | $pass | $fail |")
        Write-Output ("{0} + {1}: passed={2} failed={3}" -f $rel, $paramLabel, $pass, $fail)
    }
}

$summary | Set-Content -Path (Join-Path $outPath 'psrule-summary.md')
Write-Output ''
$summary | ForEach-Object { Write-Output $_ }
Write-Output ''
if ($failed) { Write-Output 'PSRule for Azure: FAILED'; exit 1 }
Write-Output 'PSRule for Azure: all checks passed (documented exceptions are listed in ps-rule.yaml).'
exit 0
