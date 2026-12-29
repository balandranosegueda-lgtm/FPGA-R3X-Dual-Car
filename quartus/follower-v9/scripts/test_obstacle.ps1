param([string]$Modelsim = 'C:\intelFPGA\18.1\modelsim_ase\win32aloem')
$ErrorActionPreference='Stop'
$project=Split-Path $PSScriptRoot
$simulation=Join-Path $project 'sim_run/obstacle'
New-Item -ItemType Directory -Force $simulation | Out-Null
Push-Location $simulation
try {
    if (!(Test-Path -LiteralPath 'work/_info')) {
        & "$Modelsim/vlib.exe" work
        if ($LASTEXITCODE -ne 0) { throw 'Cannot create work library' }
    }
    $sources=Get-Content "$project/car.qsf" | ForEach-Object {
        if ($_ -match 'VHDL_FILE (\S+)') { Join-Path $project $Matches[1] }
    }
    & "$Modelsim/vcom.exe" -93 -quiet @sources "$project/sim/tb_obstacle.vhd" "$project/sim/tb_panel_bounds.vhd" "$project/sim/tb_panel_car.vhd"
    if ($LASTEXITCODE -ne 0) { throw 'VHDL compile failed' }
    foreach ($test in @('tb_obstacle','tb_panel_bounds','tb_panel_car')) {
        $time=if($test -eq 'tb_obstacle'){'400 us'}elseif($test -eq 'tb_panel_bounds'){'3 ms'}else{'50 ms'}
        @"
onerror {quit -code 1}
onbreak {quit -code 1}
set BreakOnAssertion 2
run $time
quit -code 0
"@ | Set-Content -Encoding ascii check.do
        & "$Modelsim/vsim.exe" -c "work.$test" -do 'do check.do' -l "$test.log"
        if ($LASTEXITCODE -ne 0 -or !(Select-String -Path "$test.log" -SimpleMatch "Note: PASS $test")) {
            throw "Simulation failed: $simulation/$test.log"
        }
    }
} finally { Pop-Location }
