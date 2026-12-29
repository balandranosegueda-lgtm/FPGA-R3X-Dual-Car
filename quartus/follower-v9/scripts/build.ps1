param([ValidateSet("current","SOLO","PAIR_ONE","PAIR_THREE")] [string]$Mode="current",
      [ValidateSet("LEADER","FOLLOWER")] [string]$Car="LEADER",
      [string]$Quartus="C:\intelFPGA\18.1\quartus\bin64")
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot
$dst=$root
if($Mode -ne 'current'){
    $dst=Join-Path $root "build/$($Mode)_$Car"
    New-Item -ItemType Directory -Force "$dst/rtl" | Out-Null
    Copy-Item "$root/car.qpf","$root/car.qsf","$root/car.sdc" -Destination $dst -Force
    Copy-Item "$root/rtl/*.vhd" -Destination "$dst/rtl" -Force
    $cfg=[IO.File]::ReadAllText("$root/config.vhd")
    $cfg=$cfg -replace '(constant PROFILE : profile_t := )\w+',('${1}'+$Mode)
    $cfg=$cfg -replace '(constant ROLE : role_t := )\w+',('${1}'+$Car)
    [IO.File]::WriteAllText("$dst/config.vhd",$cfg)
}
Push-Location $dst
try{
  & "$Quartus/quartus_sh.exe" --flow compile car 2>&1 | Tee-Object -FilePath compile.log
  if($LASTEXITCODE -ne 0){throw "Build failed. See $dst/compile.log"}
  Get-Content output_files/car.fit.summary,output_files/car.sta.summary
  if(Select-String -Path output_files/car.sta.summary -Pattern 'Slack\s*:\s*-'){throw 'Timing failed'}
}finally{Pop-Location}
