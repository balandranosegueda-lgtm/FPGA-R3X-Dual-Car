$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $PSScriptRoot
if (!(Test-Path work)) { vlib work; if ($LASTEXITCODE) {throw 'vlib failed'} }
$files = @(Get-Content ../car.qsf | ForEach-Object {
    if ($_ -match 'VHDL_FILE (\S+)') {"../" + $Matches[1]}
})
vcom -93 -quiet @files
if ($LASTEXITCODE) {throw 'vcom RTL failed'}
foreach ($bench in @('tb_uart','tb_leader','tb_panel')) {
    vcom -93 -quiet "$bench.vhd"
    if ($LASTEXITCODE) {throw 'vcom bench failed'}
    vsim -c -quiet -l "$bench.log" "work.$bench" -do 'set BreakOnAssertion 2; run -all; quit -f'
    if ($LASTEXITCODE -or !(Select-String -Path "$bench.log" -SimpleMatch "PASS $bench") -or (Select-String -Path "$bench.log" -Pattern '\*\* (Error|Failure|Fatal)')) {throw "$bench failed"}
}

