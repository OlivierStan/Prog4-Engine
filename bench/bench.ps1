# =============================================================================
# bench.ps1 - measures the build times for ONE Windows test (A or A2) in ONE session.
# It is the Windows twin of bench.sh: same steps, same build types, same tools.
#
# Run it from the engine folder (the folder that has CMakeLists.txt in it),
# in a normal PowerShell window (it sets up the Visual Studio tools itself):
#   powershell -ExecutionPolicy Bypass -File bench\bench.ps1 -Test A -Session 1 -Pc laptop
#
#   -Test     A  = Microsoft compiler (MSVC)
#             A2 = Clang 20 (with LLVM's linker lld-link and llvm-ar)
#   -Session  session number (1, 2, 3, ...)
#   -Pc       name of the computer (desktop or laptop), used in the folder name
#   -Runs     how many measured builds per build type (default 20)
#   -Results  folder where the results are saved (default C:\GradWork\results)
# =============================================================================
param(
  [Parameter(Mandatory)][ValidateSet('A','A2')][string]$Test,
  [Parameter(Mandatory)][int]$Session,
  [Parameter(Mandatory)][string]$Pc,
  [int]$Runs = 20,
  [string]$Results = 'C:/GradWork/results',
  [string]$Tools   = 'C:/GradWork/tools',          # ninja 1.11.1 + hyperfine 1.18.0 (same as Linux)
  [string]$Llvm    = 'C:/Program Files/LLVM/bin'   # Clang 20.1.2
)
$ErrorActionPreference = 'Stop'
$Warmup    = 2
$Ninja     = "$Tools/ninja.exe"
$Hyperfine = "$Tools/hyperfine.exe"

$Src   = (Get-Location).Path -replace '\\','/'      # the engine source
$Build = "$Src/build-$Test"                         # this test's own build folder
$Out   = "$Results/$Pc/$Test/session$Session"       # where this session's results go

if (-not (Test-Path "$Src/CMakeLists.txt")) { throw 'Run this from the engine folder.' }
if (Test-Path $Out) { throw "Results already exist: $Out (pick another session number)" }
foreach ($t in $Ninja, $Hyperfine) { if (-not (Test-Path $t)) { throw "Missing tool: $t" } }
New-Item -ItemType Directory -Force $Out | Out-Null

# --- 0. Load the Visual Studio 2026 tools (compiler, Windows SDK) into this window -----
# Both tests need this: Clang on Windows uses Microsoft's standard library and SDK.
$vswhereDir = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer"
$vs = & "$vswhereDir\vswhere.exe" -version '[18.0,19.0)' -products * -property installationPath | Select-Object -First 1
if (-not $vs) { throw 'Visual Studio 2026 (version 18) not found.' }
$env:PATH = "$vswhereDir;$env:PATH"
Import-Module "$vs\Common7\Tools\Microsoft.VisualStudio.DevShell.dll"
# -vcvars_ver pins the MSVC toolset: without it VS picks the newest one installed,
# so a PC with a newer toolset (e.g. 14.52) would not use the same compiler as the others.
Enter-VsDevShell -VsInstallPath $vs -SkipAutomaticLocation -DevCmdArguments '-arch=x64 -host_arch=x64 -vcvars_ver=14.50' | Out-Null
Set-Location $Src

# --- 1. Prepare: configure and build everything once (not timed) ----------------------
if (-not (Test-Path "$Build/build.ninja")) {
  if ($Test -eq 'A') { $cc = 'cl.exe';           $cxx = 'cl.exe' }
  else               { $cc = "$Llvm/clang.exe";  $cxx = "$Llvm/clang++.exe" }
  cmake -S $Src -B $Build -G Ninja -DCMAKE_BUILD_TYPE=Debug `
        "-DCMAKE_C_COMPILER=$cc" "-DCMAKE_CXX_COMPILER=$cxx" `
        "-DCMAKE_MAKE_PROGRAM=$Ninja" -DFETCHCONTENT_UPDATES_DISCONNECTED=ON
  if ($LASTEXITCODE) { throw 'cmake configure failed' }
}
& $Ninja -C $Build          # make sure everything is up to date before timing starts
if ($LASTEXITCODE) { throw 'preparation build failed' }

# --- 2. Write down versions and settings ------------------------------------------------
$cache = Get-Content "$Build/CMakeCache.txt"
& {
  "test=$Test pc=$Pc session=$Session runs=$Runs warmup=$Warmup"
  "date: $(Get-Date -Format o)"
  "commit: $(git -C $Src rev-parse HEAD)"
  "source folder: $Src"
  "ninja parallel jobs (default): $([Environment]::ProcessorCount + 2)"
  "inside docker: no   user: $env:USERNAME"
  $os = Get-CimInstance Win32_OperatingSystem
  "$($os.Caption) build $($os.BuildNumber)"
  if ($Test -eq 'A') { (cmd /c 'cl 2>&1' | Select-Object -First 1) }
  else               { (& "$Llvm/clang++.exe" --version | Select-Object -First 1) }
  $cache | Where-Object { $_ -match '^CMAKE_(CXX_COMPILER|LINKER|AR):' }
  "visual studio: $vs ($env:VCToolsVersion)"
  "$((cmake --version | Select-Object -First 1))"
  "ninja $(& $Ninja --version)"
  "$(& $Hyperfine --version)"
  $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
  "cpu: $($cpu.Name)  cores: $($cpu.NumberOfCores)  threads: $($cpu.NumberOfLogicalProcessors)"
  "ram: {0:N1} GB" -f ((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB)
  "power plan: $((powercfg /getactivescheme) -join ' ')"
  try { "defender real-time protection: $((Get-MpComputerStatus).RealTimeProtectionEnabled)" } catch { 'defender: unknown' }
} | Out-File "$Out/versions.txt" -Encoding utf8

# --- 3. Time the three build types, in random order ------------------------------------
$Obj  = "$Build/CMakeFiles"
$prep = @{
  clean       = "cmake -E rm -rf $Obj/MiniginLib.dir $Obj/minigin.dir $Obj/imgui.dir"
  incremental = "cmake -E touch $Src/Pengo/Main.cpp"
  header      = "cmake -E touch $Src/Minigin/GameObject.h"
}
foreach ($type in ('clean','incremental','header' | Get-Random -Count 3)) {
  "=== $Test $type ($Runs runs) ==="
  # -N: run ninja directly, without a shell in between (a shell would add its own time)
  # --prepare: runs before EVERY build (also warm-ups) and is NOT timed
  & $Hyperfine -N --warmup $Warmup --runs $Runs `
               --prepare $prep[$type] `
               --command-name "$Test-$type" `
               --export-json "$Out/$type.json" `
               "$Ninja -C $Build"
  if ($LASTEXITCODE) { throw "hyperfine failed for $type" }
  # ninja's own log: per file how long it took, so compile and link time can be split later
  Copy-Item "$Build/.ninja_log" "$Out/$type.ninja_log"
}
"Done. Results are in $Out"
