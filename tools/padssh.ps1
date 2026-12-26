# padssh.ps1 [-f SCRIPT | COMMAND]: run a command, or a local script as root, in Linux on the tablet over USB (user muyu, password from the variable PADPW, else the first one in rootfs\初始密码.txt)
$root = Split-Path $PSScriptRoot; [Console]::OutputEncoding=[Text.Encoding]::UTF8; $OutputEncoding=New-Object Text.UTF8Encoding $false
$pw = $env:PADPW; if(-not $pw){ $pw = (Get-Content -Encoding UTF8 (Get-ChildItem "$root\rootfs\*.txt" | Where-Object Name -match '密码').FullName | Select-Object -Last 1).Trim() }
$ask = Join-Path $env:TEMP ("ask" + (Get-Random) + ".cmd");   # OpenSSH cannot start a helper from a path with Chinese characters; deleted below
 [IO.File]::WriteAllText($ask, "@echo $pw`r`n"); $env:SSH_ASKPASS=$ask; $env:SSH_ASKPASS_REQUIRE='force'; $env:DISPLAY='x'
$o = '-o','StrictHostKeyChecking=no','-o','UserKnownHostsFile=NUL','-o','ConnectTimeout=6','-o','PreferredAuthentications=password','-o','NumberOfPasswordPrompts=1','-o','LogLevel=ERROR'
try { if($args[0] -eq '-f'){ $b=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes(((Get-Content -Raw -Encoding UTF8 $args[1]) -replace "`r",''))); $c="umask 077; j=`$(mktemp /tmp/.job.XXXXXXXX) || exit 1; echo $b | base64 -d > `$j; echo '$pw' | sudo -S -p '' bash `$j; r=`$?; rm -f `$j; exit `$r" } else { $c = $args -join ' ' }
  if($c.Length -gt 7000){ $c | ssh @o muyu@172.16.42.1 'bash -s' } else { ssh @o muyu@172.16.42.1 $c } } finally { Remove-Item $ask -Force -ErrorAction SilentlyContinue }
