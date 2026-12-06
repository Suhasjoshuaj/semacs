<#
.SYNOPSIS
  Everything semacs uses, on Windows, in one run (start it with install.cmd).

.DESCRIPTION
  winget: Emacs and Git for Windows (the paths windows.el expects).
  MSYS2 UCRT64, only when missing: gcc (tree-sitter grammars) and
  clangd / clang-format.
  Scoop (user-level, no admin): ripgrep, fd, Node.js, Python, Go, rustup,
  JDK 21, direnv, aspell, graphviz, shfmt, the Iosevka NF font.
  Then the language servers (npm, go, rustup, jdtls), and finally the
  config is loaded once in batch Emacs: every package, the terminal's
  native module, the grammars, and the doctor report.

  Safe to run again: whatever is present is skipped. Do not run it as
  administrator; winget asks for elevation itself where it needs it.

.PARAMETER Skip
  Groups to leave out: python, go, rust, java, cpp, fonts, extras.

.PARAMETER ConfigOnly
  Only the Emacs side (packages, terminal module, grammars).

.PARAMETER DryRun
  Show what would happen, change nothing.

.EXAMPLE
  install.cmd
  install.cmd -Skip rust,java
  install.cmd -ConfigOnly
#>
param(
  [string[]]$Skip = @(),
  [switch]$ConfigOnly,
  [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'   # Invoke-WebRequest is 10x slower with it
$ConfigDir = $PSScriptRoot
$Failed = New-Object System.Collections.Generic.List[string]
# "-Skip rust,java" from cmd.exe arrives as one string.
$Skip = @($Skip | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() })

function Write-Step([string]$Message) { Write-Host "`n==> $Message" -ForegroundColor Cyan }
function Write-Warn([string]$Message) { Write-Host "  ! $Message" -ForegroundColor Yellow }
function Test-Wanted([string]$Group) { -not ($Skip -contains $Group) }
function Test-Command([string]$Name) { [bool](Get-Command $Name -ErrorAction SilentlyContinue) }

# Run ACTION; a failure is remembered and reported at the end, never fatal.
function Invoke-Step([string]$What, [scriptblock]$Action) {
  if ($DryRun) { Write-Host "  would: $What"; return }
  Write-Host "  - $What"
  try {
    $global:LASTEXITCODE = 0
    & $Action
    if ($LASTEXITCODE -ne 0) { throw "exit code $LASTEXITCODE" }
  } catch {
    Write-Warn "$What FAILED: $_"
    $Failed.Add($What)
  }
}

# PATH of this session = machine + user PATH, so new tools are found at once.
function Update-SessionPath {
  $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' +
              [Environment]::GetEnvironmentVariable('Path', 'User')
}

function Add-UserPath([string]$Dir) {
  $user = [Environment]::GetEnvironmentVariable('Path', 'User')
  $parts = @($user -split ';' | Where-Object { $_ })
  if ($parts -notcontains $Dir) {
    if ($DryRun) { Write-Host "  would: add $Dir to your PATH"; return }
    [Environment]::SetEnvironmentVariable('Path', (($parts + $Dir) -join ';'), 'User')
    Write-Host "  - added $Dir to your PATH"
  }
  Update-SessionPath
}

function Install-Winget([string]$Id, [string]$What) {
  if (-not (Test-Command winget)) {
    Write-Warn "winget is missing (App Installer from the Microsoft Store): install $What yourself"
    $Failed.Add($What); return
  }
  Invoke-Step "$What (winget $Id)" {
    winget install --id $Id --exact --silent --accept-package-agreements --accept-source-agreements
  }
  Update-SessionPath
}

function Install-Scoop([string]$Package, [string]$Command) {
  if ($Command -and (Test-Command $Command)) { Write-Host "  $Command present"; return }
  Invoke-Step "$Package (scoop)" { scoop install $Package }
  Update-SessionPath
}

# The Microsoft Store "python" alias is a stub that only opens the Store.
function Test-RealPython {
  $c = Get-Command python -ErrorAction SilentlyContinue
  return [bool]($c -and $c.Source -notlike '*WindowsApps*')
}

# Major version from a tool's version output, 0 when it is missing.
# `java -version' writes to stderr, which 'Stop' would turn into an
# exception: relaxed for this function only.
function Get-MajorVersion([string]$Command, [string]$Argument, [string]$Pattern) {
  if (-not (Test-Command $Command)) { return 0 }
  $ErrorActionPreference = 'Continue'
  $out = (& $Command $Argument 2>&1 | ForEach-Object { "$_" }) -join ' '
  if ($out -match $Pattern) { return [int]$Matches[1] }
  return 0
}

function Find-Emacs {
  $c = Get-Command emacs.exe -ErrorAction SilentlyContinue
  if ($c) { return $c.Source }
  $hits = @(Get-ChildItem "$env:ProgramFiles\Emacs\emacs-*\bin\emacs.exe" -ErrorAction SilentlyContinue |
            Sort-Object FullName -Descending)
  if ($hits.Count) { return $hits[0].FullName }
  return $null
}

if (-not $ConfigOnly) {

  # ============================================================
  # EMACS, GIT, MSYS2 (winget)
  # ============================================================

  Write-Step 'Emacs, Git for Windows, C compiler'
  if (Find-Emacs) { Write-Host '  Emacs present' } else { Install-Winget 'GNU.Emacs' 'Emacs' }
  if (Test-Path "$env:ProgramFiles\Git\usr\bin\bash.exe") { Write-Host '  Git for Windows present' }
  else { Install-Winget 'Git.Git' 'Git for Windows' }

  # A C compiler builds the tree-sitter grammars; clangd/clang-format serve
  # C and C++. When either is missing they come from MSYS2 UCRT64, the
  # install windows.el points clangd at for the system headers.
  $missing = @()
  if (-not ((Test-Command gcc) -or (Test-Command cc))) { $missing += 'mingw-w64-ucrt-x86_64-gcc' }
  if ((Test-Wanted 'cpp') -and -not (Test-Command clangd)) { $missing += 'mingw-w64-ucrt-x86_64-clang-tools-extra' }
  if ($missing.Count) {
    $msys = 'C:\msys64'
    if (-not (Test-Path "$msys\usr\bin\bash.exe")) { Install-Winget 'MSYS2.MSYS2' 'MSYS2' }
    Invoke-Step "MSYS2: $($missing -join ' ')" {
      & "$msys\usr\bin\bash.exe" -lc "pacman -S --needed --noconfirm $($missing -join ' ')"
    }
    Add-UserPath "$msys\ucrt64\bin"
  } else {
    Write-Host '  C compiler and clangd present'
  }

  # ============================================================
  # SCOOP
  # ============================================================

  Write-Step 'Scoop packages'
  if (-not (Test-Command scoop)) {
    Invoke-Step 'Scoop (user-level package manager)' {
      Set-ExecutionPolicy -Scope CurrentUser RemoteSigned -Force
      $installer = Invoke-RestMethod 'https://get.scoop.sh'
      $admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
                 [Security.Principal.WindowsBuiltInRole]::Administrator)
      if ($admin) { & ([scriptblock]::Create($installer)) -RunAsAdmin }
      else { & ([scriptblock]::Create($installer)) }
    }
    Update-SessionPath
  }
  if (Test-Command scoop) {
    $buckets = @(scoop bucket list | ForEach-Object { $_.Name })
    foreach ($b in @('extras', 'java', 'nerd-fonts')) {
      if ($buckets -notcontains $b) { Invoke-Step "scoop bucket $b" { scoop bucket add $b } }
    }

    Install-Scoop 'ripgrep' 'rg'
    Install-Scoop 'fd' 'fd'
    # The language servers need Node 20+ and jdtls a JDK 21+.
    $nodeMajor = Get-MajorVersion 'node' '--version' 'v(\d+)'
    if ($nodeMajor -ge 20) { Write-Host "  node $nodeMajor present" }
    else { Install-Scoop 'nodejs-lts' $null }
    if (Test-Wanted 'python') {
      if (Test-RealPython) { Write-Host '  python present' } else { Install-Scoop 'python' $null }
      Install-Scoop 'pipx' 'pipx'
    }
    if (Test-Wanted 'go')     { Install-Scoop 'go' 'go' }
    if (Test-Wanted 'rust')   { Install-Scoop 'rustup' 'rustup' }
    if (Test-Wanted 'java') {
      $javaMajor = Get-MajorVersion 'java' '-version' 'version "(\d+)'
      if ($javaMajor -ge 21) { Write-Host "  java $javaMajor present" }
      else { Install-Scoop 'java/temurin21-jdk' $null }
    }
    if (Test-Wanted 'extras') {
      Install-Scoop 'direnv' 'direnv'
      Install-Scoop 'aspell' 'aspell'
      Install-Scoop 'graphviz' 'dot'
      Install-Scoop 'shfmt' 'shfmt'
    }
    if (Test-Wanted 'fonts') {
      $font = Get-ChildItem "$env:LOCALAPPDATA\Microsoft\Windows\Fonts", "$env:windir\Fonts" `
                -Filter 'IosevkaNerdFont*' -ErrorAction SilentlyContinue | Select-Object -First 1
      if ($font) { Write-Host '  Iosevka NF present' } else { Install-Scoop 'nerd-fonts/Iosevka-NF' $null }
    }
  } else {
    Write-Warn 'Scoop is not available: the tools above were skipped'
    $Failed.Add('Scoop packages')
  }

  # ============================================================
  # LANGUAGE SERVERS AND FORMATTERS
  # ============================================================

  Write-Step 'Language servers on Node'
  $npm = @()
  $wanted = [ordered]@{
    'typescript-language-server'  = 'typescript-language-server'
    'tsc'                         = 'typescript'
    'yaml-language-server'        = 'yaml-language-server'
    'bash-language-server'        = 'bash-language-server'
    'vscode-json-language-server' = 'vscode-langservers-extracted'
    'docker-langserver'           = 'dockerfile-language-server-nodejs'
    'prettier'                    = 'prettier'
    'tombi'                       = 'tombi'
  }
  if (Test-Wanted 'python') { $wanted['pyright-langserver'] = 'pyright' }
  foreach ($cmd in $wanted.Keys) { if (-not (Test-Command $cmd)) { $npm += $wanted[$cmd] } }
  if (-not $npm.Count) { Write-Host '  all present' }
  elseif ((Test-Command npm) -or $DryRun) {
    Invoke-Step "npm -g: $($npm -join ' ')" { npm install -g --no-fund --no-audit --loglevel=error @npm }
  } else { Write-Warn 'npm missing: language servers skipped'; $Failed.Add('npm packages') }

  if (Test-Wanted 'python') {
    Write-Step 'Python tools'
    if (Test-Command black) { Write-Host '  black present' }
    elseif ((Test-Command pipx) -or $DryRun) {
      Invoke-Step 'black (pipx)' { pipx install black }
      Add-UserPath "$env:USERPROFILE\.local\bin"
    } else { Write-Warn 'pipx missing: black not installed'; $Failed.Add('black') }
    Write-Host "  (debugpy for SPC d: install it in each project's virtualenv)"
  }

  if (Test-Wanted 'go') {
    Write-Step 'Go tools'
    Add-UserPath "$env:USERPROFILE\go\bin"
    if (Test-Command gopls) { Write-Host '  gopls present' }
    else { Invoke-Step 'gopls' { go install golang.org/x/tools/gopls@latest } }
    if (Test-Command dlv) { Write-Host '  dlv present' }
    else { Invoke-Step 'delve (debugger)' { go install github.com/go-delve/delve/cmd/dlv@latest } }
  }

  if (Test-Wanted 'rust') {
    Write-Step 'Rust'
    if ((Test-Command rust-analyzer) -and (Test-Command rustfmt)) { Write-Host '  rust-analyzer and rustfmt present' }
    elseif ((Test-Command rustup) -or $DryRun) {
      Invoke-Step 'stable toolchain + rust-analyzer + rustfmt' {
        # The GNU toolchain links with its own bundled MinGW: no Visual
        # Studio Build Tools needed. Only chosen when no toolchain exists.
        if (-not (rustup toolchain list | Select-String 'stable')) {
          rustup toolchain install stable-x86_64-pc-windows-gnu --profile minimal
          rustup default stable-x86_64-pc-windows-gnu
        }
        rustup component add rust-analyzer rustfmt
      }
      Add-UserPath "$env:USERPROFILE\.cargo\bin"
    }
  }

  if (Test-Wanted 'java') {
    Write-Step 'Java language server'
    $jdtls = Join-Path $env:LOCALAPPDATA 'jdtls'
    if (Test-Command jdtls) { Write-Host '  jdtls present' }
    else {
      Invoke-Step "jdtls into $jdtls" {
        $tgz = Join-Path $env:TEMP 'jdtls.tar.gz'
        Invoke-WebRequest 'https://download.eclipse.org/jdtls/snapshots/jdt-language-server-latest.tar.gz' -OutFile $tgz
        if (Test-Path $jdtls) { Remove-Item -Recurse -Force $jdtls }
        New-Item -ItemType Directory -Force $jdtls | Out-Null
        & "$env:SystemRoot\System32\tar.exe" -xzf $tgz -C $jdtls
        Remove-Item $tgz
      }
      Add-UserPath "$jdtls\bin"
    }
    if (-not (Test-RealPython)) { Write-Warn 'jdtls starts through Python: keep the python group' }
  }
}

# ============================================================
# EMACS -- packages, terminal module, grammars, health report
# ============================================================

Write-Step 'Emacs'
$emacs = Find-Emacs
$version = $null
if ($emacs) { try { $version = & $emacs --batch --eval '(princ emacs-version)' } catch { } }
if (-not $version) {
  Write-Warn 'Emacs not found. Install Emacs 31.1+, then run: install.cmd -ConfigOnly'
  $Failed.Add('Emacs 31.1+')
} elseif ([version]$version -lt [version]'31.1') {
  Write-Warn "Emacs $version is too old (semacs needs 31.1+). Update it, then run: install.cmd -ConfigOnly"
  $Failed.Add("Emacs 31.1+ (found $version)")
} elseif ($DryRun) {
  Write-Host '  would: load the config once (packages, terminal module, grammars)'
} else {
  Write-Host "  Emacs ${version}: installing packages, terminal module and grammars..."
  $bootstrap = Join-Path $env:TEMP 'semacs-bootstrap.el'
  @'
;; -*- lexical-binding: t -*-
;; Written by install.ps1: load the config once so every package, the
;; terminal's native module and the tree-sitter grammars get installed.
(load (expand-file-name "early-init.el" user-emacs-directory) nil t)
(load (expand-file-name "init.el" user-emacs-directory) nil t)
(message "semacs: packages %s"
         (if suhas--package-install-failed "INCOMPLETE (network or proxy?)" "installed"))
(condition-case err
    (when (require 'ghostel nil t)
      (let* ((dir (ghostel--module-directory))
             (module (expand-file-name (concat "ghostel-module" module-file-suffix) dir)))
        (if (file-exists-p module)
            (message "semacs: terminal native module present")
          (ghostel--download-module dir))))
  (error (message "semacs: terminal module not downloaded (%s); the first SPC t t offers it"
                  (error-message-string err))))
(suhas/treesit-install)
(princ (suhas/doctor--report))
(terpri)
'@ | Set-Content -Encoding ascii $bootstrap
  $global:LASTEXITCODE = 0
  & $emacs --batch "--init-directory=$($ConfigDir -replace '\\', '/')" -l $bootstrap
  if ($LASTEXITCODE -ne 0) { $Failed.Add('Emacs bootstrap') }
  Remove-Item $bootstrap -ErrorAction SilentlyContinue
}

# ============================================================
# SUMMARY
# ============================================================

Write-Step 'Done'
if ($Failed.Count) {
  Write-Warn 'Not completed:'
  $Failed | ForEach-Object { Write-Warn "  $_" }
  Write-Warn 'Fix those, then run install.cmd again (it skips what is already there).'
}
Write-Host 'Open a new terminal (and restart Emacs) so the PATH changes apply.'
if ($Failed.Count) { exit 1 }
