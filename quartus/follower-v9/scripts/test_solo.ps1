param([string]$Modelsim = 'C:\intelFPGA\18.1\modelsim_ase\win32aloem')
$ErrorActionPreference = 'Stop'
$project = Split-Path $PSScriptRoot
$simulation = Join-Path $project 'sim_run/solo_course'
New-Item -ItemType Directory -Force $simulation | Out-Null
Push-Location $simulation
try {
    if (!(Test-Path -LiteralPath 'work/_info')) {
        & "$Modelsim/vlib.exe" work
        if ($LASTEXITCODE -ne 0) { throw 'Could not create the simulation library.' }
    }
    $sources = @("$project/config.vhd", "$project/rtl/line_follow.vhd",
                 "$project/rtl/solo_course.vhd", "$project/sim/tb_solo_course.vhd")
    & "$Modelsim/vcom.exe" -93 -quiet @sources
    if ($LASTEXITCODE -ne 0) { throw 'Could not compile the solo simulation.' }
    @'
onerror {quit -code 1}
onbreak {quit -code 1}
set BreakOnAssertion 2
run 2 ms
quit -code 0
'@ | Set-Content -Encoding ascii check.do
    & "$Modelsim/vsim.exe" -c work.tb_solo_course -do 'do check.do' -l results.log
    if ($LASTEXITCODE -ne 0 -or !(Select-String -Path results.log -SimpleMatch 'Note: PASS tb_solo_course')) {
        throw "Solo course simulation failed. See $simulation/results.log"
    }
} finally {
    Pop-Location
}
