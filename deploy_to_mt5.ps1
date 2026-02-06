# deploy_to_mt5.ps1
# Full Cycle Deployment: Source -> MT5 -> Compile -> Backup to _build

param (
    [switch]$SkipCompile = $false
)

$ErrorActionPreference = "Stop"

# --- PATH CONFIG ---
$repoRoot = Get-Location
$sourceDir = Join-Path $repoRoot "SourceCode"
$buildDir = Join-Path $repoRoot "_build"

# Auto-detect MQL5 Data Root (Assuming repo is at MQL5/Experts/RepoName)
$repoDir = Get-Item $repoRoot
$expertsDir = $repoDir.Parent
$mql5Dir = $expertsDir.Parent
$dataFolderDir = $mql5Dir.Parent

$mql5Root = $mql5Dir.FullName
$terminalContainer = $dataFolderDir.FullName 

if ([string]::IsNullOrWhiteSpace($terminalContainer)) {
    Write-Warning "Could not detect Terminal Data Folder."
    # We can still proceed if we just skip the origin check later, 
    # but let's just warn for now.
}

if (-not (Test-Path (Join-Path $mql5Root "Indicators"))) {
    Write-Warning "Could not detect MQL5 root structure."
    Write-Warning "Please ensure this script is run from MQL5/Experts/[YourRepo]"
    exit 1
}

# Define File Mappings [SourceFile -> Subfolder]
$mappings = @{
    "SupplyDemandLevels.mq5"  = "Indicators"
    "ProfitLossEstimator.mq5" = "Experts"
}

# --- FUNCTIONS ---

function Get-InstallDirFromOrigin {
    $originFile = Join-Path $terminalContainer "origin.txt"
    if (Test-Path $originFile) {
        try {
            # origin.txt contains the path to the installation directory
            $installPath = Get-Content $originFile -TotalCount 1
            $installPath = $installPath.Trim()
            if (Test-Path $installPath) {
                return $installPath
            }
        }
        catch {
            Write-Warning "Creating origin.txt failed or path invalid."
        }
    }
    return $null
}

function Find-MetaEditor {
    $candidates = @()

    # 1. Try Origin (Best method)
    $originPath = Get-InstallDirFromOrigin
    if ($originPath) {
        $candidates += Join-Path $originPath "metaeditor64.exe"
        $candidates += Join-Path $originPath "metaeditor.exe"
    }

    # 2. Standard paths
    $candidates += "C:\Program Files\MetaTrader 5\metaeditor64.exe"
    $candidates += "C:\Program Files\MetaTrader 5\metaeditor.exe"
    $candidates += "C:\Program Files (x86)\MetaTrader 5\metaeditor.exe"

    foreach ($path in $candidates) {
        if (Test-Path $path) { return $path }
    }

    # 3. Aggressive Search (Slow fallback)
    Write-Host "MetaEditor not found in standard paths. Searching..." -ForegroundColor Yellow
    $searchPaths = @("C:\Program Files", "C:\Program Files (x86)")
    
    foreach ($root in $searchPaths) {
        if (Test-Path $root) {
            $found = Get-ChildItem -Path $root -Filter "metaeditor64.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($found) { return $found.FullName }
        }
    }

    return $null
}

function Deploy-Source {
    Write-Host "`n--- [1] Deploying Source Code ---" -ForegroundColor Cyan
    
    foreach ($file in $mappings.Keys) {
        $subfolder = $mappings[$file]
        $srcPath = Join-Path $sourceDir $file
        $destDir = Join-Path $mql5Root $subfolder
        $destPath = Join-Path $destDir $file
        
        if (Test-Path $srcPath) {
            Write-Host "Copying $file -> $subfolder..." -NoNewline
            Copy-Item -Path $srcPath -Destination $destPath -Force
            Write-Host " [OK]" -ForegroundColor Green
        }
        else {
            Write-Error "Source file missing: $srcPath"
        }
    }
}

function Compile-Code {
    if ($SkipCompile) { return }

    Write-Host "`n--- [2] Compiling ---" -ForegroundColor Cyan
    
    $editor = Find-MetaEditor
    
    if (-not $editor) {
        Write-Warning "MetaEditor executable not found."
        Write-Warning "SKIPPING AUTO-COMPILE."
        Write-Host "ACTION REQUIRED: Open MetaEditor manually and compile." -ForegroundColor Yellow
        return
    }

    Write-Host "Found MetaEditor: $editor" -ForegroundColor Green
    
    foreach ($file in $mappings.Keys) {
        $subfolder = $mappings[$file]
        $mq5Path = Join-Path $mql5Root "$subfolder\$file"
        $logPath = Join-Path $repoRoot "compile.log"
        
        # Clean compile log
        if (Test-Path $logPath) { Remove-Item $logPath -Force }

        Write-Host "Compiling $file..." -NoNewline
        
        # /compile:"file" /log:"logfile"
        $proc = Start-Process -FilePath $editor -ArgumentList "/compile:`"$mq5Path`" /log:`"$logPath`"" -PassThru -Wait -WindowStyle Minimized
        
        # Verify .ex5 exists
        $ex5Path = $mq5Path.Replace(".mq5", ".ex5")
        
        if (Test-Path $ex5Path) {
            # Check if log has errors despite file existing (sometimes happens with warnings)
            if (Test-Path $logPath) {
                $logContent = Get-Content $logPath -Raw
                if ($logContent -match "error") {
                    Write-Host " [ERRORS]" -ForegroundColor Red
                    Write-Host $logContent -ForegroundColor Red
                }
                else {
                    Write-Host " [OK]" -ForegroundColor Green
                }
            }
            else {
                Write-Host " [OK]" -ForegroundColor Green
            }
        }
        else {
            Write-Host " [FAILED]" -ForegroundColor Red
            if (Test-Path $logPath) {
                Write-Host "--- Compile Log ---" -ForegroundColor Yellow
                Get-Content $logPath | Write-Host
                Write-Host "-------------------" -ForegroundColor Yellow
            }
            else {
                Write-Host "No compile log generated." -ForegroundColor Yellow
            }
        }
    }
    
    # Clean up log
    if (Test-Path "compile.log") { Remove-Item "compile.log" -ErrorAction SilentlyContinue }
}

function Backup-Binaries {
    Write-Host "`n--- [3] Backing up Binaries (.ex5) ---" -ForegroundColor Cyan
    
    # Ensure _build folders exist
    New-Item -ItemType Directory -Path (Join-Path $buildDir "Indicators") -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $buildDir "Experts") -Force | Out-Null
    
    foreach ($file in $mappings.Keys) {
        $subfolder = $mappings[$file]
        $mq5Name = $file
        $ex5Name = $mq5Name.Replace(".mq5", ".ex5")
        
        $srcEx5 = Join-Path $mql5Root "$subfolder\$ex5Name"
        $destEx5 = Join-Path $buildDir "$subfolder\$ex5Name"
        
        if (Test-Path $srcEx5) {
            Write-Host "Backing up $ex5Name..." -NoNewline
            Copy-Item -Path $srcEx5 -Destination $destEx5 -Force
            Write-Host " [OK]" -ForegroundColor Green
        }
        else {
            Write-Host " Skipped (Binary Missing)" -ForegroundColor DarkGray
        }
    }
}

# --- EXECUTION FLOW ---

Deploy-Source
Compile-Code
Backup-Binaries

Write-Host "`n=== Deployment Complete ===" -ForegroundColor Green
