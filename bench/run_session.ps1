# =============================================================================
# run_session.ps1 - runs ONE whole measurement session: all five tests, one after
# the other, in random order, with a cool-down pause before each test.
#
# Start it in a normal PowerShell window and then leave the PC alone:
#   powershell -ExecutionPolicy Bypass -File C:\GradWork\prog4-engine\bench\run_session.ps1 -Session 1 -Pc laptop
#
#   -Session   session number (1, 2, 3, ...)
#   -Pc        name of the computer (desktop or laptop)
#   -Runs      measured builds per build type (default 20)
#   -CoolDown  seconds of rest before each test (default 120)
#   -Tests     which tests to run (default all five)
#
# What it does:
#   1. Checks that everything is ready (Docker running, image there, no old results).
#   2. Updates both copies of the engine (git pull) and checks they are on the same commit.
#   3. Runs the five tests in random order. Before each test it waits -CoolDown seconds.
#        A, A2 : bench.ps1 on Windows                       (files in C:\GradWork\prog4-engine)
#        B     : bench.sh in Docker, started from Windows   (same Windows files, mounted in)
#        C     : bench.sh directly in WSL                   (files in ~/gradwork/prog4-engine)
#        D     : bench.sh in Docker, started from WSL       (same WSL files, mounted in)
#   4. Writes everything it does into a log file: <Results>\<Pc>\session<N>.log
# If one test fails, the others still run; the summary at the end says which failed.
# =============================================================================
param(
  [Parameter(Mandatory)][int]$Session,
  [Parameter(Mandatory)][string]$Pc,
  [int]$Runs     = 20,
  [int]$CoolDown = 120,
  [ValidateSet('A','A2','B','C','D')][string[]]$Tests = @('A','A2','B','C','D'),
  [string]$Results  = 'C:/GradWork/results',
  [string]$WinClone = 'C:/GradWork/prog4-engine',   # Windows copy of the engine (A, A2, B)
  [string]$Distro   = 'Ubuntu',                     # WSL Linux (C, D)
  [string]$Image    = 'gradwork-bench'              # Docker image (B, D)
)
$ErrorActionPreference = 'Stop'

# --- helpers -----------------------------------------------------------------
New-Item -ItemType Directory -Force "$Results/$Pc" | Out-Null
$Log = "$Results/$Pc/session$Session.log"

function Write-Log([string]$Text) {
  $line = '[{0:yyyy-MM-dd HH:mm:ss}] {1}' -f (Get-Date), $Text
  Write-Host $line
  Add-Content -LiteralPath $Log -Value $line -Encoding UTF8
}

# Runs a program, shows its output AND writes it into the log. Returns its exit code.
function Invoke-Logged([scriptblock]$Command) {
  $ErrorActionPreference = 'Continue'    # error text from a program is logged, not fatal
  & $Command 2>&1 | ForEach-Object {
    $text = "$_"
    Write-Host $text
    Add-Content -LiteralPath $Log -Value $text -Encoding UTF8
  }
  return $LASTEXITCODE
}

# C:/GradWork/results  ->  /mnt/c/GradWork/results  (how WSL sees a Windows folder)
function ConvertTo-WslPath([string]$Path) {
  $Path = $Path -replace '\\','/'
  if ($Path -notmatch '^([A-Za-z]):/(.*)$') { throw "Not a Windows path: $Path" }
  "/mnt/$($Matches[1].ToLower())/$($Matches[2])"
}

$WinClone   = $WinClone -replace '\\','/'
$Results    = $Results  -replace '\\','/'
$WslHome    = ((wsl -d $Distro -- printenv HOME) | Select-Object -First 1).Trim()
$WslClone   = "$WslHome/gradwork/prog4-engine"     # Linux copy of the engine (C, D)
$WslResults = ConvertTo-WslPath $Results

# --- 1. Checks before anything starts -----------------------------------------------------
Write-Log "=== Session $Session on ${Pc}: tests $($Tests -join ' '), $Runs runs, cool-down $CoolDown s ==="

foreach ($t in $Tests) {
  if (Test-Path "$Results/$Pc/$t/session$Session") {
    Write-Log "STOP: results for $t session $Session already exist. Pick another session number."
    exit 1
  }
}
if ($Tests | Where-Object { $_ -in 'B','D' }) {
  $ErrorActionPreference = 'Continue'   # a Docker error message should give our STOP line, not a crash
  $dockerVersion = docker version --format '{{.Server.Version}}' 2>$null
  if ($LASTEXITCODE) { Write-Log 'STOP: Docker is not running. Start Docker Desktop first.'; exit 1 }
  $imageId = docker image inspect $Image --format '{{.Id}}' 2>$null
  if ($LASTEXITCODE) { Write-Log "STOP: Docker image '$Image' not found."; exit 1 }
  $ErrorActionPreference = 'Stop'
  Write-Log "docker engine $dockerVersion, image $Image = $imageId"
}

# --- 2. Same code everywhere: update both copies and compare ------------------------------
Write-Log "git pull in $WinClone"
if (Invoke-Logged { git -C $WinClone pull --ff-only }) { Write-Log 'STOP: git pull failed (Windows copy).'; exit 1 }
Write-Log "git pull in $WslClone"
if (Invoke-Logged { wsl -d $Distro -- git -C $WslClone pull --ff-only }) { Write-Log 'STOP: git pull failed (WSL copy).'; exit 1 }

$winCommit = (git -C $WinClone rev-parse HEAD).Trim()
$wslCommit = ((wsl -d $Distro -- git -C $WslClone rev-parse HEAD) | Select-Object -First 1).Trim()
$winDirty  = git -C $WinClone status --porcelain --untracked-files=no
$wslDirty  = wsl -d $Distro -- git -C $WslClone status --porcelain --untracked-files=no
if ($winCommit -ne $wslCommit) { Write-Log "STOP: different commits (Windows $winCommit, WSL $wslCommit)."; exit 1 }
if ($winDirty -or $wslDirty)   { Write-Log 'STOP: a copy has changed files that are not committed.'; exit 1 }
Write-Log "both copies on commit $winCommit"

# --- 3. Run the tests -----------------------------------------------------------------------
# Keep the PC awake while this script runs (a safety net; sleep should be off anyway).
Add-Type -Namespace GradWork -Name Power -MemberDefinition '[DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint esFlags);'
[GradWork.Power]::SetThreadExecutionState([uint32]2147483649) | Out-Null   # CONTINUOUS + SYSTEM_REQUIRED

$order   = @($Tests | Get-Random -Count $Tests.Count)
$summary = @()
$start   = Get-Date
Write-Log "test order: $($order -join ' ')"

try {
  foreach ($t in $order) {
    Write-Log "cool-down $CoolDown s before $t"
    Start-Sleep -Seconds $CoolDown

    Write-Log "--- start test $t ---"
    $t0 = Get-Date
    switch ($t) {
      { $_ -in 'A','A2' } {
        Push-Location $WinClone
        $code = Invoke-Logged { powershell -NoProfile -ExecutionPolicy Bypass -File "$WinClone/bench/bench.ps1" `
                                  -Test $t -Session $Session -Pc $Pc -Runs $Runs -Results $Results }
        Pop-Location
      }
      'B' {
        $code = Invoke-Logged { docker run --rm -v "${WinClone}:/src" -v "${Results}:/results" `
                                  -e "PC=$Pc" -e RESULTS=/results $Image bash bench/bench.sh B $Session $Runs }
      }
      'C' {
        $code = Invoke-Logged { wsl -d $Distro --cd $WslClone -- env "PC=$Pc" "RESULTS=$WslResults" `
                                  bash bench/bench.sh C $Session $Runs }
      }
      'D' {
        $code = Invoke-Logged { wsl -d $Distro -- docker run --rm -v "${WslClone}:/src" -v "${WslResults}:/results" `
                                  -e "PC=$Pc" -e RESULTS=/results $Image bash bench/bench.sh D $Session $Runs }
      }
    }
    $minutes = ((Get-Date) - $t0).TotalMinutes
    $status  = if ($code -eq 0) { 'ok' } else { "FAILED (exit code $code)" }
    Write-Log ("--- end test {0}: {1}, {2:N1} min ---" -f $t, $status, $minutes)
    $summary += '{0,-3} {1} ({2:N1} min)' -f $t, $status, $minutes
  }
}
finally {
  [GradWork.Power]::SetThreadExecutionState([uint32]2147483648) | Out-Null  # allow sleep again
}

Write-Log ('=== Session {0} finished in {1:N0} min ===' -f $Session, ((Get-Date) - $start).TotalMinutes)
foreach ($line in $summary) { Write-Log $line }
if ($summary -match 'FAILED') { exit 1 }
