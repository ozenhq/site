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

    # A 32-bit window also cannot see the path of a running 64-bit ozen, which the next check needs.
    if (-not [Environment]::Is64BitProcess) { throw 'Ozen needs 64-bit Windows. If you have it, open "Windows PowerShell", not "Windows PowerShell (x86)".' }

    # Never stop it from here: it may be recording or transcribing.
    $running = Get-Process -Name ozen, rec -ErrorAction SilentlyContinue |
        Where-Object { -not $_.Path -or $_.Path.StartsWith("$ozen\", [StringComparison]::OrdinalIgnoreCase) }
    if ($running) {
        throw 'Ozen is running. Click its icon in the tray, next to the clock, and press Stop, then Quit. Wait until it finishes transcribing, then run this command again.'
    }

    $hasFfmpeg = { [bool](Get-Command ffmpeg -CommandType Application -ErrorAction SilentlyContinue) }
    # A window that was open before an install has the old PATH: read it again.
    $reloadPath = {
        $env:Path = (@($env:Path) + ('Machine', 'User' | ForEach-Object { [Environment]::GetEnvironmentVariable('Path', $_) })) -join ';'
    }
    if (-not (& $hasFfmpeg)) { & $reloadPath }
    if (-not (& $hasFfmpeg)) {
        $byHand = 'Install ffmpeg yourself from https://ffmpeg.org/download.html, add its folder to PATH, open a new PowerShell window and run this command again.'
        if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
            throw "Ozen needs ffmpeg, and winget is not here to install it. Install 'App Installer' from the Microsoft Store and run this command again. Or: $byHand"
        }
        Write-Host 'Installing ffmpeg...'
        winget install --id Gyan.FFmpeg -e --accept-source-agreements --accept-package-agreements
        if ($LASTEXITCODE -ne 0) { throw "winget could not install ffmpeg (code $LASTEXITCODE). $byHand" }
        & $reloadPath
        if (-not (& $hasFfmpeg)) {
            throw "ffmpeg is installed, but this window does not find it. Open a new PowerShell window and run this command again. If it still fails: $byHand"
        }
    }

    $zip = Join-Path ([IO.Path]::GetTempPath()) "ozen-$([guid]::NewGuid()).zip"
    try {
        Write-Host 'Downloading Ozen...'
        Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $zip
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
    } finally {
        Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
    }

    $link = (New-Object -ComObject WScript.Shell).CreateShortcut(
        (Join-Path ([Environment]::GetFolderPath('Programs')) 'Ozen.lnk'))
    $link.TargetPath = $exe
    $link.Arguments = 'app'
    $link.WorkingDirectory = Split-Path $exe
    $link.WindowStyle = 7 # minimized
    $link.Save()

    $version = (Get-Content -LiteralPath (Join-Path $ozen '.version') -Raw).Trim()
    Write-Host "Ozen $version is installed. Open Ozen from the Start menu."
}
Install-Ozen
