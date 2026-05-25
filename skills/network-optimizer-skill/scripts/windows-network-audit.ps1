param(
  [string]$Phase = "before",
  [string]$BaseDir = ".",
  [string]$Domain = "www.microsoft.com",
  [string[]]$PublicDns = @("1.1.1.1", "8.8.8.8")
)

$ErrorActionPreference = "Continue"
$stamp = Get-Date -Format "yyyyMMdd-HHmmss"
$outDir = Join-Path $BaseDir "network-audit-$Phase-$stamp"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $outDir "dns") | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $outDir "ping") | Out-Null

function Write-Capture {
  param(
    [string]$File,
    [scriptblock]$Command
  )
  $path = Join-Path $outDir $File
  "# captured_at: $(Get-Date -Format o)" | Out-File -FilePath $path -Encoding utf8
  "" | Out-File -FilePath $path -Append -Encoding utf8
  try {
    & $Command 2>&1 | Out-String -Width 240 | Out-File -FilePath $path -Append -Encoding utf8
  } catch {
    $_ | Out-String | Out-File -FilePath $path -Append -Encoding utf8
  }
}

function Safe-Name {
  param([string]$Value)
  return ($Value -replace '[^A-Za-z0-9._-]', '-')
}

Write-Capture "system.txt" { Get-CimInstance Win32_OperatingSystem | Select-Object Caption, Version, BuildNumber, OSArchitecture }
Write-Capture "net-adapter.txt" { Get-NetAdapter | Sort-Object Status, Name | Format-Table -AutoSize }
Write-Capture "net-ip-configuration.txt" { Get-NetIPConfiguration | Format-List * }
Write-Capture "default-routes.txt" { Get-NetRoute -DestinationPrefix "0.0.0.0/0" | Sort-Object RouteMetric | Format-Table -AutoSize }
Write-Capture "dns-client-server-address.txt" { Get-DnsClientServerAddress | Format-List * }
Write-Capture "dns-client.txt" { Get-DnsClient | Format-List * }
Write-Capture "proxy-winhttp.txt" { netsh winhttp show proxy }
Write-Capture "proxy-wininet.txt" { Get-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings" | Select-Object ProxyEnable, ProxyServer, AutoConfigURL }
Write-Capture "vpn-connections.txt" { Get-VpnConnection -AllUserConnection -ErrorAction SilentlyContinue | Format-List * }
Write-Capture "net-ip-interface.txt" { Get-NetIPInterface | Sort-Object InterfaceMetric | Format-Table -AutoSize }
Write-Capture "tcp-settings.txt" { netsh int tcp show global }
Write-Capture "background-network-processes.txt" { Get-Process | Where-Object { $_.ProcessName -match 'vpn|tailscale|wireguard|openvpn|clash|surge|stash|sing-box|xray|v2ray|dropbox|onedrive|aria2|qbittorrent|transmission|download' } | Select-Object ProcessName, Id, CPU, Path | Format-Table -AutoSize }

foreach ($target in $PublicDns) {
  Write-Capture (Join-Path "ping" ("public-" + (Safe-Name $target) + ".txt")) {
    Test-NetConnection -ComputerName $target -InformationLevel Detailed
  }
}

Write-Capture (Join-Path "dns" "default-resolver.txt") {
  $elapsed = Measure-Command { Resolve-DnsName -Name $Domain -Type A -DnsOnly -ErrorAction Stop }
  "ElapsedMilliseconds: $($elapsed.TotalMilliseconds)"
  Resolve-DnsName -Name $Domain -Type A -DnsOnly
}

foreach ($resolver in $PublicDns) {
  Write-Capture (Join-Path "dns" ((Safe-Name $resolver) + ".txt")) {
    $elapsed = Measure-Command { Resolve-DnsName -Name $Domain -Server $resolver -Type A -DnsOnly -ErrorAction Stop }
    "ElapsedMilliseconds: $($elapsed.TotalMilliseconds)"
    Resolve-DnsName -Name $Domain -Server $resolver -Type A -DnsOnly
  }
}

$defaultRoute = Get-NetRoute -DestinationPrefix "0.0.0.0/0" -ErrorAction SilentlyContinue | Sort-Object RouteMetric | Select-Object -First 1
$defaultInterface = if ($defaultRoute) { $defaultRoute.InterfaceIndex } else { "unknown" }
$defaultGateway = if ($defaultRoute) { $defaultRoute.NextHop } else { "unknown" }

@"
# Network Audit: $Phase

- OS: Windows
- Output directory: $outDir
- Captured at: $(Get-Date -Format o)
- Default interface index: $defaultInterface
- Default gateway: $defaultGateway
- DNS test domain: $Domain
- Public DNS ping targets: $($PublicDns -join ', ')

## Next Step

Run the matching after audit after approved changes, then compare with:

````bash
python3 skills/network-optimizer-skill/scripts/compare-network-runs.py BEFORE_DIR AFTER_DIR
````
"@ | Out-File -FilePath (Join-Path $outDir "SUMMARY.md") -Encoding utf8

Write-Output $outDir
