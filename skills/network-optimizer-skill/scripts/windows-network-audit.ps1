param(
  [string]$Phase = "before",
  [string]$BaseDir = ".",
  [string]$Domain = "www.microsoft.com",
  [string[]]$PublicDns = @("1.1.1.1", "8.8.8.8", "9.9.9.9", "208.67.222.222"),
  [string[]]$Ipv6Targets = @("2606:4700:4700::1111", "2001:4860:4860::8888"),
  [int]$MaxChars = 4000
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
  $parent = Split-Path -Parent $path
  if ($parent) {
    New-Item -ItemType Directory -Force -Path $parent | Out-Null
  }
  "# captured_at: $(Get-Date -Format o)" | Out-File -FilePath $path -Encoding utf8
  "" | Out-File -FilePath $path -Append -Encoding utf8
  try {
    $text = & $Command 2>&1 | Out-String -Width 240
    if ($text.Length -gt $MaxChars) {
      $text = $text.Substring(0, $MaxChars) + "`n`n# output_truncated_at_chars: $MaxChars"
    }
    $text | Out-File -FilePath $path -Append -Encoding utf8
  } catch {
    $text = $_ | Out-String -Width 240
    if ($text.Length -gt $MaxChars) {
      $text = $text.Substring(0, $MaxChars) + "`n`n# output_truncated_at_chars: $MaxChars"
    }
    $text | Out-File -FilePath $path -Append -Encoding utf8
  }
}

function Safe-Name {
  param([string]$Value)
  return ($Value -replace '[^A-Za-z0-9._-]', '-')
}

Write-Capture "system.txt" { Get-CimInstance Win32_OperatingSystem | Select-Object Caption, Version, BuildNumber, OSArchitecture }
Write-Capture "powershell-version.txt" { $PSVersionTable | Format-List * }
Write-Capture "net-adapter.txt" { Get-NetAdapter | Sort-Object Status, Name | Format-Table -AutoSize }
Write-Capture "net-ip-configuration.txt" { Get-NetIPConfiguration | Format-List * }
Write-Capture "default-routes.txt" { Get-NetRoute -DestinationPrefix "0.0.0.0/0" | Sort-Object RouteMetric | Format-Table -AutoSize }
Write-Capture "ipv6-default-routes.txt" { Get-NetRoute -AddressFamily IPv6 -DestinationPrefix "::/0" -ErrorAction SilentlyContinue | Sort-Object RouteMetric | Format-Table -AutoSize }
Write-Capture "dns-client-server-address.txt" { Get-DnsClientServerAddress | Format-List * }
Write-Capture "dns-client.txt" { Get-DnsClient | Format-List * }
Write-Capture "proxy-winhttp.txt" { netsh winhttp show proxy }
Write-Capture "proxy-wininet.txt" { Get-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings" | Select-Object ProxyEnable, ProxyServer, AutoConfigURL }
Write-Capture "vpn-connections.txt" { Get-VpnConnection -AllUserConnection -ErrorAction SilentlyContinue | Format-List * }
Write-Capture "net-ip-interface.txt" { Get-NetIPInterface | Sort-Object InterfaceMetric | Format-Table -AutoSize }
Write-Capture "tcp-global.txt" { netsh int tcp show global }
Write-Capture "tcp-settings.txt" { Get-NetTCPSetting -ErrorAction Stop | Format-List * }
Write-Capture "offload-settings.txt" { Get-NetOffloadGlobalSetting -ErrorAction Stop | Format-List * }
Write-Capture "background-network-processes.txt" { Get-Process | Where-Object { $_.ProcessName -match 'vpn|tailscale|wireguard|openvpn|clash|surge|stash|sing-box|xray|v2ray|dropbox|onedrive|aria2|qbittorrent|transmission|download' } | Select-Object ProcessName, Id, CPU, Path | Format-Table -AutoSize }

foreach ($target in $PublicDns) {
  Write-Capture (Join-Path "ping" ("public-" + (Safe-Name $target) + ".txt")) {
    Test-NetConnection -ComputerName $target -InformationLevel Detailed
  }
}

foreach ($target in $Ipv6Targets) {
  Write-Capture (Join-Path "ping" ("ipv6-" + (Safe-Name $target) + ".txt")) {
    Test-NetConnection -ComputerName $target -InformationLevel Detailed
  }
}

Write-Capture "ipv6-dns-resolution.txt" {
  Resolve-DnsName -Name $Domain -Type AAAA -DnsOnly -ErrorAction Stop
}

Write-Capture "mtu-test-1472.txt" {
  ping -f -l 1472 1.1.1.1 -n 1
}

Write-Capture "mtu-test-1400.txt" {
  ping -f -l 1400 1.1.1.1 -n 1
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

Write-Capture "dns-benchmark.txt" {
  $domains = @("example.com", "google.com", "github.com")
  foreach ($resolver in $PublicDns) {
    "--- Resolver: $resolver ---"
    $total = 0.0
    $count = 0
    foreach ($name in $domains) {
      for ($i = 1; $i -le 3; $i++) {
        try {
          $elapsed = Measure-Command { Resolve-DnsName -Name $name -Server $resolver -Type A -DnsOnly -ErrorAction Stop | Out-Null }
          $ms = [math]::Round($elapsed.TotalMilliseconds, 1)
          "  $name (#$i): ${ms}ms"
          $total += $ms
          $count += 1
        } catch {
          "  $name (#$i): timeout/unavailable"
        }
      }
    }
    if ($count -gt 0) {
      "  Average: $([math]::Round($total / $count, 1))ms ($count queries)"
    } else {
      "  Average: n/a"
    }
    ""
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
- IPv6 ping targets: $($Ipv6Targets -join ', ')
- Output cap: $MaxChars chars per captured file

## Next Step

Run the matching after audit after approved changes, then compare with:

````bash
python3 skills/network-optimizer-skill/scripts/compare-network-runs.py BEFORE_DIR AFTER_DIR
````
"@ | Out-File -FilePath (Join-Path $outDir "SUMMARY.md") -Encoding utf8

Write-Output $outDir
