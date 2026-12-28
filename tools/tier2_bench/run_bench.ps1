param(
    [string]$OmegaExe = $(if ($env:OMEGA_EXE) { $env:OMEGA_EXE } else { "omega" }),
    [string]$OmegaLibraryRoot = $(if ($env:OMEGA_LIBRARY_ROOT) { $env:OMEGA_LIBRARY_ROOT } else { "" })
)

$ErrorActionPreference = "Stop"

if ($OmegaLibraryRoot -ne "") {
    $env:OMEGA_LIBRARY_ROOT = $OmegaLibraryRoot
}

$benchDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot = (Resolve-Path (Join-Path $benchDir "..\..")).Path
$tempDir = Join-Path $env:TEMP ("silicon-tier2-bench-" + [System.Guid]::NewGuid().ToString("N").Substring(0, 8))
$emitBuildDir = Join-Path $tempDir "emit_build"
$runnerDir = Join-Path $tempDir "runner"
$runnerBuildDir = Join-Path $tempDir "runner_build"

New-Item -ItemType Directory -Force -Path $emitBuildDir | Out-Null
New-Item -ItemType Directory -Force -Path $runnerDir | Out-Null
New-Item -ItemType Directory -Force -Path $runnerBuildDir | Out-Null

try {
    Write-Host "[1/4] Building tier2_emit..."
    & $OmegaExe build --build-dir $emitBuildDir (Join-Path $benchDir "build.omg")
    if ($LASTEXITCODE -ne 0) { throw "Failed to build tier2_emit (exit $LASTEXITCODE)" }

    $emitExe = Join-Path $emitBuildDir "tier2_emit.exe"
    if (-not (Test-Path $emitExe)) {
        $emitExe = Join-Path $emitBuildDir "tier2_emit"
    }

    Write-Host "[2/4] Emitting ARM7TDMI, PowerPC 750 & 3 Retail GameCube Tier 2 Omega superblock modules..."
    $armGenPath = Join-Path $runnerDir "arm_tier2_superblock.omg"
    $ppcGenPath = Join-Path $runnerDir "ppc_tier2_superblock.omg"
    $gcAudioPath = Join-Path $runnerDir "gc_audio_tier2.omg"
    $gcClearPath = Join-Path $runnerDir "gc_clear_tier2.omg"
    $gcSkinPath = Join-Path $runnerDir "gc_skin_tier2.omg"

    $armSrc = & $emitExe arm
    if ($LASTEXITCODE -ne 0) { throw "tier2_emit arm failed (exit $LASTEXITCODE)" }
    [System.IO.File]::WriteAllText($armGenPath, ($armSrc -join "`n") + "`n", (New-Object System.Text.UTF8Encoding($false)))

    $ppcSrc = & $emitExe ppc
    if ($LASTEXITCODE -ne 0) { throw "tier2_emit ppc failed (exit $LASTEXITCODE)" }
    [System.IO.File]::WriteAllText($ppcGenPath, ($ppcSrc -join "`n") + "`n", (New-Object System.Text.UTF8Encoding($false)))

    $gcAudioSrc = & $emitExe gc_audio
    if ($LASTEXITCODE -ne 0) { throw "tier2_emit gc_audio failed (exit $LASTEXITCODE)" }
    [System.IO.File]::WriteAllText($gcAudioPath, ($gcAudioSrc -join "`n") + "`n", (New-Object System.Text.UTF8Encoding($false)))

    $gcClearSrc = & $emitExe gc_clear
    if ($LASTEXITCODE -ne 0) { throw "tier2_emit gc_clear failed (exit $LASTEXITCODE)" }
    [System.IO.File]::WriteAllText($gcClearPath, ($gcClearSrc -join "`n") + "`n", (New-Object System.Text.UTF8Encoding($false)))

    $gcSkinSrc = & $emitExe gc_skin
    if ($LASTEXITCODE -ne 0) { throw "tier2_emit gc_skin failed (exit $LASTEXITCODE)" }
    [System.IO.File]::WriteAllText($gcSkinPath, ($gcSkinSrc -join "`n") + "`n", (New-Object System.Text.UTF8Encoding($false)))

    Write-Host ("  Emitted " + (Get-Item $armGenPath).Length + " bytes -> arm_tier2_superblock.omg")
    Write-Host ("  Emitted " + (Get-Item $ppcGenPath).Length + " bytes -> ppc_tier2_superblock.omg")
    Write-Host ("  Emitted " + (Get-Item $gcAudioPath).Length + " bytes -> gc_audio_tier2.omg")
    Write-Host ("  Emitted " + (Get-Item $gcClearPath).Length + " bytes -> gc_clear_tier2.omg")
    Write-Host ("  Emitted " + (Get-Item $gcSkinPath).Length + " bytes -> gc_skin_tier2.omg")

    Copy-Item (Join-Path $benchDir "workloads.omg") (Join-Path $runnerDir "workloads.omg")
    Copy-Item (Join-Path $benchDir "gc_bench_runner.omg") (Join-Path $runnerDir "gc_bench_runner.omg")
    Copy-Item (Join-Path $benchDir "bench_runner.omg") (Join-Path $runnerDir "bench_runner.omg")

    $corePath = (Join-Path $repoRoot "core").Replace("\", "/")
    $execPath = (Join-Path $repoRoot "execution").Replace("\", "/")
    $armPath = (Join-Path $repoRoot "processors\arm").Replace("\", "/")
    $ppcPath = (Join-Path $repoRoot "processors\ppc").Replace("\", "/")

    $runnerBuildOmg = @"
use bench_runner.omg as app;
use {omega}/build/dependency.omg;
use {omega}/language/core/authority/process_authority.omg as process;
use {omega}/language/core/process/process_exit.omg as exit;
use {system}/time/time_host.omg;

machine build(
    builder: @mutable BuildPlan
) {
    builder.product = BuildProduct::Application { name: "tier2_bench_runner" };
    let allowed: [BoundaryServiceReference; 3] = [
        Build::service::<|process|::StandardOutput>(builder),
        Build::service::<|time_host|::TimeHost>(builder),
        Build::service::<|exit|::ProcessExit>(builder)
    ];
    _ = |dependency|::add(builder, |dependency|::from_source(Source::Bundled { name: "system" }), @allowed[..]);
    _ = |dependency|::add(builder, |dependency|::from_source(Source::Path { location: "$corePath" }));
    _ = |dependency|::add(builder, |dependency|::from_source(Source::Path { location: "$execPath" }));
    _ = |dependency|::add(builder, |dependency|::from_source(Source::Path { location: "$armPath" }));
    _ = |dependency|::add(builder, |dependency|::from_source(Source::Path { location: "$ppcPath" }));
    Build::bind(builder, windows_x86_64::ProgramEntry, |app|::main);
    Build::bind(builder, windows_arm64::ProgramEntry, |app|::main);
    Build::bind(builder, linux_x86_64::ProgramEntry, |app|::main);
    Build::bind(builder, linux_arm64::ProgramEntry, |app|::main);
    Build::bind(builder, macos_arm64::ProgramEntry, |app|::main);
    Build::bind(builder, macos_x86_64::ProgramEntry, |app|::main);
}
"@
    [System.IO.File]::WriteAllText((Join-Path $runnerDir "build.omg"), $runnerBuildOmg, (New-Object System.Text.UTF8Encoding($false)))

    Write-Host "[3/4] Compiling generated Tier 2 modules + benchmark runner natively..."
    & $OmegaExe build --build-dir $runnerBuildDir (Join-Path $runnerDir "build.omg")
    if ($LASTEXITCODE -ne 0) { throw "Failed to build tier2_bench_runner (exit $LASTEXITCODE)" }

    $runnerExe = Join-Path $runnerBuildDir "tier2_bench_runner.exe"
    if (-not (Test-Path $runnerExe)) {
        $runnerExe = Join-Path $runnerBuildDir "tier2_bench_runner"
    }

    Write-Host "[4/4] Running native Tier 0 / Tier 1 / Tier 2 equivalence proof & benchmark..."
    & $runnerExe
    if ($LASTEXITCODE -ne 0) { throw "tier2_bench_runner failed (exit $LASTEXITCODE)" }
}
finally {
    if (Test-Path $tempDir) {
        Remove-Item -Recurse -Force $tempDir
    }
}
