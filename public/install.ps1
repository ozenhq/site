# Installs or updates Ozen, without administrator rights:
#   irm https://ozenhq.com/install.ps1 | iex
# ASCII only, for Windows PowerShell 5.1 and PowerShell 7. It runs inside the user's own window: throw, never exit,
# and keep every setting inside the function. The call is the last line, so a cut download runs nothing.
function Install-Ozen {
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue' # the progress bar makes 5.1 downloads very slow
    $url = 'https://pub-c924dc0ced674b94a6c670ac43ee914b.r2.dev/ozen-latest-windows-x64.zip'
    $ozen = Join-Path $HOME 'ozen'
    $exe = Join-Path $ozen 'target\release\ozen.exe'
    # The run code ties one error message to one run, so a bug report can name it.
    $run = '{0:yyyyMMddTHHmmssZ}-{1}' -f [DateTime]::UtcNow, $PID
    $byHand = 'Install ffmpeg yourself from https://ffmpeg.org/download.html, add its folder to PATH, open a new PowerShell window and run this command again.'
    # Every error the installer can throw, by id. The id is also the error id that a caller can check.
    $errors = @{
        OzenNeeds64Bit = 'Ozen needs 64-bit Windows. If you have it, open "Windows PowerShell", not "Windows PowerShell (x86)".'
        OzenRunning = 'Ozen is running. Right-click its icon in the tray, next to the clock, and press Stop. Wait until the menu says Stopped, press Quit, then run this command again. If you do not see the icon, press the ^ arrow next to the clock. If you already pressed Quit, Ozen is still transcribing: wait 2 minutes, then run this command again.'
        OzenWingetMissing = "Ozen needs ffmpeg, and winget is not here to install it. Install 'App Installer' from the Microsoft Store and run this command again. Or: $byHand"
        OzenWingetFailed = "Ozen needs ffmpeg, and winget could not start to install it. $byHand"
        OzenFfmpegMissing = "ffmpeg is still not found in this window. Open a new PowerShell window and run this command again. If that does not help: $byHand"
        OzenDownloadFailed = 'Ozen could not be downloaded, and your Ozen install was not changed. Check your internet connection, then run this command again.'
        OzenUnpackFailed = "Ozen could not be unpacked, so the install in $ozen is not complete. Check that the disk has free space, then run this command again. Your recordings, voices and settings stay."
        OzenShortcutFailed = "Ozen is installed, but its Start menu shortcut could not be made. Run this command again, or start it with: & '$exe' app"
        OzenVersionMissing = "The install in $ozen is not complete. Run this command again."
    }
    # The one place that makes an error. $cause is an ErrorRecord or null; $detail is text (with its own leading space) or null.
    $fail = {
        param($id, $cause, $detail)
        $message = $errors[$id]
        if ($cause) { $message += " Cause: $($cause.Exception.Message)" }
        if ($detail) { $message += $detail }
        $message += " If it fails again, tell us: https://github.com/ozenhq/ozen/issues (run code $run, $id)."
        $inner = $null
        if ($cause) { $inner = $cause.Exception }
        $exception = [System.InvalidOperationException]::new($message, $inner)
        throw ([System.Management.Automation.ErrorRecord]::new($exception, $id, [System.Management.Automation.ErrorCategory]::NotSpecified, $null))
    }

    # A 32-bit window also cannot see the path of a running 64-bit ozen, which the next check needs.
    if (-not [Environment]::Is64BitProcess) { & $fail 'OzenNeeds64Bit' $null $null }

    # Never stop it from here: it may be recording or transcribing.
    # A process with a hidden path counts only in this Windows session: another user's Ozen must not block the install.
    $session = (Get-Process -Id $PID).SessionId
    $running = Get-Process -Name ozen, rec -ErrorAction SilentlyContinue | Where-Object {
        if ($_.Path) { $_.Path.StartsWith("$ozen\", [StringComparison]::OrdinalIgnoreCase) } else { $_.SessionId -eq $session }
    }
    if ($running) {
        $names = @($running | ForEach-Object { $_.ProcessName } | Sort-Object -Unique) -join ', '
        & $fail 'OzenRunning' $null " Found: $names."
    }

    $hasFfmpeg = { [bool](Get-Command ffmpeg -CommandType Application -ErrorAction SilentlyContinue) }
    # A window that was open before an install has the old PATH: read it again.
    $reloadPath = {
        $env:Path = (@($env:Path) + ('Machine', 'User' | ForEach-Object { [Environment]::GetEnvironmentVariable('Path', $_) })) -join ';'
    }
    if (-not (& $hasFfmpeg)) { & $reloadPath }
    if (-not (& $hasFfmpeg)) {
        if (-not (Get-Command winget -ErrorAction SilentlyContinue)) { & $fail 'OzenWingetMissing' $null $null }
        Write-Host 'Installing ffmpeg...'
        try {
            winget install --id Gyan.FFmpeg -e --accept-source-agreements --accept-package-agreements
        } catch {
            & $fail 'OzenWingetFailed' $_ $null
        }
        # winget can end with a code that is not 0 when the package is already there, so the PATH decides, not the code.
        $wingetCode = $LASTEXITCODE
        & $reloadPath
        if (-not (& $hasFfmpeg)) { & $fail 'OzenFfmpegMissing' $null " winget ended with code $wingetCode." }
    }

    $zip = Join-Path ([IO.Path]::GetTempPath()) "ozen-$([guid]::NewGuid()).zip"
    try {
        try {
            Write-Host 'Downloading Ozen...'
            Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $zip
        } catch {
            & $fail 'OzenDownloadFailed' $_
        }
        try {
            Write-Host 'Unpacking...'
            # Not Expand-Archive: it is a script module, and Windows blocks those until the user allows scripts.
            Add-Type -AssemblyName System.IO.Compression.FileSystem
            $archive = [IO.Compression.ZipFile]::OpenRead($zip)
            try {
                foreach ($entry in $archive.Entries) {
                    $file = Join-Path $HOME $entry.FullName
                    if (-not $entry.Name) { continue } # a folder
                    # vocab.txt is the one file in the zip that the user edits: an update leaves theirs alone.
                    if ($entry.FullName -eq 'ozen/vocab.txt' -and (Test-Path -LiteralPath $file)) { continue }
                    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($file))
                    [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $file, $true)
                }
            } finally {
                $archive.Dispose()
            }
        } catch {
            & $fail 'OzenUnpackFailed' $_
        }
    } finally {
        if (Test-Path -LiteralPath $zip) {
            # A failed delete only warns: the first error is the one the user needs to see.
            Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue -ErrorVariable removeError
            if ($removeError) { Write-Warning "Could not delete ${zip}: $($removeError[0].Exception.Message) (run code $run)" }
        }
    }

    try {
        $link = (New-Object -ComObject WScript.Shell).CreateShortcut(
            (Join-Path ([Environment]::GetFolderPath('Programs')) 'Ozen.lnk'))
        $link.TargetPath = $exe
        $link.Arguments = 'app'
        $link.WorkingDirectory = Split-Path $exe
        $link.WindowStyle = 7 # minimized
        $link.Save()
    } catch {
        & $fail 'OzenShortcutFailed' $_
    }

    try {
        $version = (Get-Content -LiteralPath (Join-Path $ozen '.version') -Raw).Trim()
    } catch {
        & $fail 'OzenVersionMissing' $_
    }
    Write-Host "Ozen $version is installed. Open Ozen from the Start menu."
}
Install-Ozen
