# Run from an elevated PowerShell session. No service wrapper or third-party download.
$ErrorActionPreference = 'Stop'
$release = 'https://github.com/Joan-bbs/komari-install/releases/download/komari-1.2.5-agent-1.2.13-r7'
$cfg = @{disable_auto_update=$true; disable_web_ssh=$true; month_rotate=1}
$prefix = ''
$task = 'Komari-Joan-Agent'
$dir = Join-Path $env:ProgramFiles 'KomariJoan'
for ($i=0; $i -lt $args.Count; $i++) {
    $flag = $args[$i]
    switch ($flag) {
        '--disable-web-ssh' {$cfg.disable_web_ssh=$true}
        '--enable-web-ssh' {$cfg.disable_web_ssh=$false}
        '--enable-auto-update' {$cfg.disable_auto_update=$false}
        '--ignore-unsafe-cert' {$cfg.ignore_unsafe_cert=$true}
        '--disable-auto-update' {$cfg.disable_auto_update=$true}
        '--memory-include-cache' {$cfg.memory_include_cache=$true}
        '--get-ip-addr-from-nic' {$cfg.get_ip_addr_from_nic=$true}
        '--gpu' {$cfg.enable_gpu=$true}
        default {
            $i++
            if ($i -ge $args.Count) { throw 'Missing argument' }
            $v = $args[$i]
            switch ($flag) {
                '--install-dir' {
                    if ($v -notmatch '^[a-zA-Z0-9_-]+$') {
                        if ([IO.Path]::GetDirectoryName($v) -ne $env:ProgramFiles -or [IO.Path]::GetFileName($v) -notmatch '^[a-zA-Z0-9_-]+$') {throw 'Use a new folder under Program Files'}
                        $v = [IO.Path]::GetFileName($v)
                    }
                    $dir = Join-Path $env:ProgramFiles $v
                }
                '--install-service-name' {if ($v -notmatch '^[a-zA-Z0-9][a-zA-Z0-9_-]{0,62}$') {throw 'Invalid task'}; $task=$v}
                '--install-ghproxy' {if ($v -notmatch '^https://[a-zA-Z0-9.-]+(:[0-9]+)?(/[a-zA-Z0-9._/-]*)?$') {throw 'Invalid HTTPS proxy'}; $prefix=$v.TrimEnd('/')+'/'}
                '-e' {$cfg.endpoint=$v}
                '-t' {$cfg.token=$v}
                '--auto-discovery' {$cfg.auto_discovery_key=$v}
                '--include-nics' {$cfg.include_nics=$v}
                '--exclude-nics' {$cfg.exclude_nics=$v}
                '--include-mountpoint' {$cfg.include_mountpoints=$v}
                '--month-rotate' {$cfg.month_rotate=[int]$v}
                '-i' {$cfg.interval=[double]::Parse($v,[Globalization.CultureInfo]::InvariantCulture)}
                default { throw 'Unsupported argument' }
            }
        }
    }
}
if ($cfg.endpoint -notmatch '^https?://\S+$' -or ([bool]$cfg.token -eq [bool]$cfg.auto_discovery_key)) {throw 'Panel and one authentication method required'}
if ($cfg.month_rotate -lt 0 -or $cfg.month_rotate -gt 31 -or ($cfg.ContainsKey('interval') -and $cfg.interval -lt 1)) {throw 'Invalid month or interval'}
$principal = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
if (!$principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {throw 'Run PowerShell as administrator'}
$cpu = if ($env:PROCESSOR_ARCHITEW6432) {$env:PROCESSOR_ARCHITEW6432} else {$env:PROCESSOR_ARCHITECTURE}
$arch = switch ($cpu) {'AMD64' {'amd64'} 'ARM64' {'arm64'} 'x86' {'386'} default {throw 'Unsupported CPU'}}
$file = "komari-agent-windows-$arch.exe"
if ((Test-Path $dir) -or (Get-ScheduledTask -TaskName $task -ErrorAction SilentlyContinue)) {throw 'Existing installation found'}
New-Item -ItemType Directory -Path $dir | Out-Null
& icacls.exe $dir /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' | Out-Null
if ($LASTEXITCODE -ne 0) {throw 'Cannot protect configuration directory'}
$exe = Join-Path $dir 'agent.exe'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$manifest = Join-Path $dir 'SHA256SUMS'
Invoke-WebRequest -UseBasicParsing -Uri "$release/SHA256SUMS" -OutFile $manifest
$matchesForFile = @(Get-Content $manifest | Where-Object {($_ -split '\s+')[1] -eq $file})
if ($matchesForFile.Count -ne 1) {throw 'Missing checksum'}
Invoke-WebRequest -UseBasicParsing -Uri "${prefix}$release/$file" -OutFile $exe
if ((Get-FileHash -Path $exe -Algorithm SHA256).Hash -ne ($matchesForFile[0] -split '\s+')[0]) {throw 'Checksum mismatch'}
[IO.File]::WriteAllText((Join-Path $dir 'agent.json'),($cfg | ConvertTo-Json -Compress),[Text.UTF8Encoding]::new($false))
$action = New-ScheduledTaskAction -Execute $exe -Argument '--config agent.json' -WorkingDirectory $dir
$trigger = New-ScheduledTaskTrigger -AtStartup
$options = New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 10 -RestartInterval (New-TimeSpan -Minutes 1) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
Register-ScheduledTask -TaskName $task -Action $action -Settings $options -Trigger $trigger -User 'SYSTEM' -Description 'Komari monitoring agent 1.2.13 / Joan-bbs R7' | Out-Null
Start-ScheduledTask -TaskName $task
Start-Sleep -Seconds 4
if ((Get-ScheduledTask -TaskName $task).State -ne 'Running') {throw 'Agent not running. Check Task Scheduler.'}
Write-Host 'Agent 1.2.13 started. Confirm connectivity on the panel.'
