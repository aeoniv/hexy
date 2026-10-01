# Usage: tools\install_gate.ps1 [-Godot <path>]   (else $env:GODOT)
param([string]$Godot = $env:GODOT)
if (-not $Godot) { Write-Error "pass -Godot <binary> or set GODOT"; exit 2 }
$root = Split-Path -Parent $PSScriptRoot
git -C $root config core.hooksPath tools/hooks
git -C $root config hexy.godot $Godot
$env:GODOT = $Godot
bash "$root/tools/gate.sh"
exit $LASTEXITCODE
