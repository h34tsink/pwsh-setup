# PowerShell Profile - Terminal Enhancement Suite
# Source: https://github.com/h34tsink/pwsh-setup

# Lives in ~\.config\powershell (local disk). $PROFILE is only a stub that dot-sources this file,
# because Documents may be redirected to a network drive (G:), which made startup slow.
# SMT 2026-12-21
$env:PSModulePath = "$HOME\.config\powershell\Modules;$env:PSModulePath"

# Read native-command output as UTF-8 (default is the OEM code page, which garbles Nerd Font icons
# from oh-my-posh / eza when PowerShell captures them). Skipped when no console is attached. SMT 2026-12-21
if ($Host.Name -eq 'ConsoleHost' -and -not [Console]::IsOutputRedirected) {
    [Console]::OutputEncoding = $OutputEncoding = [Text.UTF8Encoding]::new($false)
}

# --- Sync: notify-only, apply by hand ---
# After the first prompt a background check (at most every 12 h) compares local profile.ps1 and the theme
# with GitHub main and records what differs; the NEXT shell prints a one-line notice. Nothing is downloaded
# into place automatically, because this file runs in every shell:
#     Sync-Profile          # shows a diff per changed file, asks y/N before writing it
# Applied changes take effect in the next shell. Offline = silent. SMT 2026-12-21
function Sync-Profile {
    param([switch]$Check)
    $dir = "$HOME\.config\powershell"; $stamp = "$dir\.sync.json"
    $state = if (Test-Path $stamp) { Get-Content $stamp -Raw | ConvertFrom-Json -AsHashtable } else { @{} }
    if ($Check -and $state.checked -and ([datetime]$state.checked) -gt (Get-Date).AddHours(-12)) { return }
    $base = 'https://api.github.com/repos/h34tsink/pwsh-setup/contents'   # API, not raw.githubusercontent (its CDN lags ~5 min)
    $files = @{ 'profile.ps1' = "$dir\profile.ps1"; 'custom-blue.omp.json' = "$HOME\.poshthemes\custom-blue.omp.json" }
    foreach ($t in 'rounded','minimal','slant','arrow') { $files["themes/$t.omp.json"] = "$HOME\.poshthemes\$t.omp.json" }
    $norm = { param($s) ($s -replace "`r`n", "`n").TrimEnd() }
    $changed = @{}
    foreach ($name in $files.Keys) {
        try { $remote = [Text.Encoding]::UTF8.GetString((Invoke-WebRequest "$base/${name}?ref=main" -Headers @{ Accept = 'application/vnd.github.raw+json' } -UseBasicParsing -TimeoutSec 4 -ErrorAction Stop).Content) } catch { return }  # offline
        $local = if (Test-Path $files[$name]) { Get-Content $files[$name] -Raw } else { '' }
        if ((& $norm $local) -ne (& $norm $remote)) { $changed[$name] = & $norm $remote }
    }
    if ($Check) {
        $state.checked = (Get-Date).ToString('o'); $state | ConvertTo-Json | Set-Content $stamp
        if ($changed.Count) { Set-Content "$dir\.sync-pending" @($changed.Keys) } else { Remove-Item "$dir\.sync-pending" -ErrorAction SilentlyContinue }
        return
    }
    foreach ($name in $changed.Keys) {
        $tmp = New-TemporaryFile; Set-Content $tmp $changed[$name] -Encoding utf8
        Write-Host "`n=== $name  (- local, + GitHub main)" -ForegroundColor Cyan
        if (Get-Command git -ErrorAction SilentlyContinue) { git -c core.safecrlf=false --no-pager diff --no-index --color -- $files[$name] $tmp } else { Compare-Object (Get-Content $files[$name]) (Get-Content $tmp) | Format-Table -AutoSize }
        if ((Read-Host "Apply $name? [y/N]") -eq 'y') { Move-Item $tmp $files[$name] -Force; Write-Host "  updated" -ForegroundColor Green } else { Remove-Item $tmp }
    }
    if (-not $changed.Count) { Write-Host 'Profile is up to date.' -ForegroundColor Green }
    $state.checked = (Get-Date).ToString('o'); $state | ConvertTo-Json | Set-Content $stamp
    Remove-Item "$dir\.sync-pending" -ErrorAction SilentlyContinue
}
# Notice from the previous background check (one tiny local file, no network, no JSON)
$pendFile = "$HOME\.config\powershell\.sync-pending"
if (Test-Path $pendFile) { Write-Host "Profile update available ($((Get-Content $pendFile) -join ', ')). Review and apply:  Sync-Profile" -ForegroundColor Yellow }
# --- Oh My Posh ---
# Theme choice is saved in ~\.config\powershell\theme (default custom-blue). Switch with Set-Theme, preview with Show-Themes.
$script:ThemeFile = "$HOME\.config\powershell\theme"
$script:ThemeName = if (Test-Path $script:ThemeFile) { (Get-Content $script:ThemeFile -Raw).Trim() } else { 'custom-blue' }
if (-not (Test-Path "$HOME\.poshthemes\$script:ThemeName.omp.json")) { $script:ThemeName = 'custom-blue' }
if (Get-Command oh-my-posh -ErrorAction SilentlyContinue) {
    oh-my-posh init pwsh --config "$HOME\.poshthemes\$script:ThemeName.omp.json" | Invoke-Expression
}
function Show-Themes {   # renders each theme's prompt (as after a failed 3.5 s command) without switching
    foreach ($f in Get-ChildItem "$HOME\.poshthemes\*.omp.json" | Where-Object Name -notlike '*.bak*') {
        $n = $f.Name -replace '\.omp\.json$', ''
        Write-Host ("`n  {0}{1}" -f $n, $(if ($n -eq $script:ThemeName) { '   (current)' })) -ForegroundColor DarkGray
        (oh-my-posh print primary --config $f.FullName --shell pwsh --status 1 --execution-time 3500 | Out-String) -replace "`e\][^\a]*\a", '' | Write-Host
    }
}
function Set-Theme {     # Set-Theme rounded   (takes effect now and in new shells)
    param([Parameter(Mandatory)][ArgumentCompleter({ param($c, $p, $w) (Get-ChildItem "$HOME\.poshthemes\*.omp.json").BaseName -replace '\.omp$' | Where-Object { $_ -like "$w*" } })][string]$Name)
    $f = "$HOME\.poshthemes\$Name.omp.json"
    if (-not (Test-Path $f)) { Write-Warning "No theme '$Name'. Try Show-Themes."; return }
    Set-Content $script:ThemeFile $Name -Encoding utf8
    $script:ThemeName = $Name
    oh-my-posh init pwsh --config $f | Invoke-Expression
}

# --- PSReadLine (Predictive IntelliSense) ---
# Guard against non-interactive / redirected sessions (e.g. piped scripts, VS Code tasks)
# where PSReadLine prediction and virtual-terminal features are unavailable.
if ($Host.Name -eq 'ConsoleHost' -and [System.Environment]::UserInteractive -and
    -not [Console]::IsOutputRedirected) {
    Set-PSReadLineOption -PredictionSource HistoryAndPlugin
    Set-PSReadLineOption -PredictionViewStyle ListView
    Set-PSReadLineOption -MaximumHistoryCount 10000
    Set-PSReadLineOption -BellStyle None
    Set-PSReadLineOption -Colors @{
        Command            = '#87CEEB'
        Parameter          = '#98FB98'
        Operator           = '#FFB6C1'
        Variable           = '#DDA0DD'
        String             = '#FFDAB9'
        Number             = '#B0E0E6'
        Type               = '#F0E68C'
        Comment            = '#D3D3D3'
        Keyword            = '#b4befe'
        Error              = '#FF6347'
        InlinePrediction   = '#5a6a9f'
        ListPrediction     = '#c4a7fa'
        ListPredictionSelected = '#7b5cf5'
    }

    # Key bindings
    Set-PSReadLineKeyHandler -Key UpArrow -Function HistorySearchBackward
    Set-PSReadLineKeyHandler -Key DownArrow -Function HistorySearchForward
    Set-PSReadLineKeyHandler -Chord 'Ctrl+d' -Function DeleteChar
    Set-PSReadLineKeyHandler -Chord 'Ctrl+w' -Function BackwardDeleteWord
    Set-PSReadLineKeyHandler -Chord 'Alt+d' -Function DeleteWord
    Set-PSReadLineKeyHandler -Chord 'Ctrl+LeftArrow' -Function BackwardWord
    Set-PSReadLineKeyHandler -Chord 'Ctrl+RightArrow' -Function ForwardWord
    Set-PSReadLineKeyHandler -Chord 'Ctrl+z' -Function Undo
    Set-PSReadLineKeyHandler -Chord 'Ctrl+y' -Function Redo

    # Don't save sensitive commands to history
    Set-PSReadLineOption -AddToHistoryHandler {
        param($line)
        $sensitive = @('password', 'secret', 'token', 'apikey', 'connectionstring')
        $hasSensitive = $sensitive | Where-Object { $line -match $_ }
        return ($null -eq $hasSensitive)
    }
}

# --- Heavy modules: load after the first prompt appears ---
# Terminal-Icons / PSFzf / PSCompletions are slow to import; deferring keeps the prompt instant.
Set-PSReadLineKeyHandler -Key Tab -Function MenuComplete   # fallback until PSFzf loads
$null = Register-EngineEvent -SourceIdentifier PowerShell.OnIdle -MaxTriggerCount 1 -Action {
    Sync-Profile -Check
    if (Get-Module -ListAvailable -Name Terminal-Icons) { Import-Module Terminal-Icons -Global }
    if (Get-Module -ListAvailable -Name PSCompletions)  { Import-Module PSCompletions -Global }
    if (Get-Module -ListAvailable -Name gsudoModule) { Import-Module gsudoModule -Global }
    elseif (Test-Path "$HOME\scoop\modules\gsudoModule") { Import-Module "$HOME\scoop\modules\gsudoModule" -Global }
    # PSFzf throws on import if fzf isn't in PATH (common in VS Code terminal)
    if ((Get-Module -ListAvailable -Name PSFzf) -and (Get-Command fzf -ErrorAction SilentlyContinue)) {
        Import-Module PSFzf -Global
        Set-PsFzfOption -PSReadlineChordProvider 'Ctrl+t' -PSReadlineChordReverseHistory 'Ctrl+r'
        Set-PSReadLineKeyHandler -Key Tab -ScriptBlock { Invoke-FzfTabCompletion }
    }
}

# --- Zoxide (init script cached; rebuilt when zoxide.exe changes) ---
if ($zx = Get-Command zoxide -ErrorAction SilentlyContinue) {
    $zc = "$HOME\.config\powershell\zoxide-init.ps1"
    if (-not (Test-Path $zc) -or (Get-Item $zc).LastWriteTime -lt (Get-Item $zx.Source).LastWriteTime) {
        zoxide init --cmd z powershell | Set-Content $zc -Encoding utf8
    }
    . $zc
}

# --- Delta (git pager) ---
if (Get-Command delta -ErrorAction SilentlyContinue) {
    $env:GIT_PAGER = 'delta'
}

# --- Aliases ---
if (Get-Command bat -ErrorAction SilentlyContinue) {
    Set-Alias -Name cat -Value bat -Option AllScope
}
if (Get-Command eza -ErrorAction SilentlyContinue) {
    function ls { eza --icons --group-directories-first @args }
    function ll { eza --icons --group-directories-first -la @args }
    function lt { eza --icons --group-directories-first --tree --level=2 @args }
}
# (no `find` -> fd alias: it shadows find.exe; call fd directly) SMT 2026-12-21
if (Get-Command lazygit -ErrorAction SilentlyContinue) {
    Set-Alias -Name lg -Value lazygit
}
if (Get-Command yazi -ErrorAction SilentlyContinue) {
    function y {
        $tmp = [System.IO.Path]::GetTempFileName()
        yazi $args --cwd-file="$tmp"
        $cwd = Get-Content $tmp -ErrorAction SilentlyContinue
        if ($cwd -and $cwd -ne $PWD.Path) { Set-Location $cwd }
        Remove-Item $tmp -ErrorAction SilentlyContinue
    }
}

# --- Project shortcuts (SMT 2026-12-21) ---
function sirf  { Set-Location C:\working_copy\shop1-analytics }
function s1fl  { Set-Location C:\working_copy\Shop1FinishLine }
function newtop { Set-Location C:\working_copy\newtop }
function wc    { Set-Location C:\working_copy }

# --- Update-Tools: refresh scoop apps (eza, bat, delta, fzf, zoxide, ...), oh-my-posh and the profile ---
function Update-Tools {
    if (Get-Command scoop -ErrorAction SilentlyContinue) { scoop update; scoop update * }
    if (Get-Command winget -ErrorAction SilentlyContinue) { winget upgrade JanDeDobbeleer.OhMyPosh --silent }
    Sync-Profile
}
