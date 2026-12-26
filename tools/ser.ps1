# ser.ps1 [-f FILE | COMMANDS...]: run commands (one per line in FILE) in the installer's serial shell (RAM system on the tablet) and print the answers
$dev = Get-CimInstance Win32_SerialPort | Where-Object PNPDeviceID -match 'VID_1D6B&PID_0104' | Select-Object -First 1
if(-not $dev){ 'no serial port'; exit 1 }
$p = New-Object IO.Ports.SerialPort $dev.DeviceID,115200; $p.DtrEnable=$true; $p.RtsEnable=$true; $p.ReadTimeout=500; $p.WriteTimeout=3000; $p.NewLine="`n"; $p.Encoding=[Text.Encoding]::UTF8; $p.ReadBufferSize=1MB
$cmds = $args; if($args[0] -eq '-f'){ $cmds = Get-Content -Encoding UTF8 $args[1] }
$p.Open(); $p.Write([string][char]3); Start-Sleep -Milliseconds 200; $null=$p.ReadExisting(); $n=0   # Ctrl-C: leave a half-typed line behind
foreach($c in $cmds){ $n++; $tag="END$n" + (Get-Random -Maximum 99999); $p.WriteLine("$c; echo $tag`"`""); $b=''; $t=Get-Date
  while(((Get-Date)-$t).TotalSeconds -lt 20){ $b+=$p.ReadExisting(); if($b -match "(?m)^$tag\s*$"){break}; Start-Sleep -Milliseconds 50 }
  "## $c"; (($b -replace "\x1b\[6n",'') -split "`r?`n" | Where-Object { $_ -notmatch "$tag" -and $_ -notmatch '^~ # $' }) -join "`n" }
$p.Close()
