# daily_push.ps1
# Usage:
#   Right click > Run with PowerShell
#   OR in terminal: powershell -ExecutionPolicy Bypass -File .\daily_push.ps1
# Optional:
#   .\daily_push.ps1 -Message "Update homepage content"

param(
    [string]$Message = ""
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

Write-Host "=== Daily Push ===" -ForegroundColor Cyan
Write-Host "Folder: $(Get-Location)`n"

# 1) Verify git repo
try {
    git rev-parse --is-inside-work-tree | Out-Null
}
catch {
    Write-Host "ERROR: This folder is not a Git repository." -ForegroundColor Red
    Write-Host "Tip: Run 'git init' and set remote first." -ForegroundColor Yellow
    exit 1
}

# 2) Show status
Write-Host "`n--- Git Status ---" -ForegroundColor Cyan
git status

# 3) Check if there are changes
$porcelain = git status --porcelain
if ([string]::IsNullOrWhiteSpace($porcelain)) {
    Write-Host "`nNothing to commit. Working tree clean" -ForegroundColor Green
    exit 0
}

# 4) Safety: warn if .env files are tracked (should be ignored)
$trackedEnv = git ls-files | Select-String -Pattern '^\.env' -SimpleMatch
if ($trackedEnv) {
    Write-Host "`nWARNING: Some .env* files are TRACKED by git. This can leak secrets." -ForegroundColor Yellow
    Write-Host "Run: git rm --cached .env.local (or the file) and commit again." -ForegroundColor Yellow
    exit 1
}

# 5) Stage all changes
Write-Host "`n--- Staging changes ---" -ForegroundColor Cyan
git add -A

# 6) Commit message
if ([string]::IsNullOrWhiteSpace($Message)) {
    $inputMsg = Read-Host "Enter commit message (leave empty to auto-generate)"
    if ([string]::IsNullOrWhiteSpace($inputMsg)) {
        $Message = "Daily update - " + (Get-Date -Format "yyyy-MM-dd HH:mm")
    }
    else {
        $Message = $inputMsg
    }
}

Write-Host "`n--- Committing ---" -ForegroundColor Cyan
git commit -m "$Message"

# 7) Push
Write-Host "`n--- Pushing to origin/main ---" -ForegroundColor Cyan
git push origin main

Write-Host "`nDone Pushed successfully." -ForegroundColor Green