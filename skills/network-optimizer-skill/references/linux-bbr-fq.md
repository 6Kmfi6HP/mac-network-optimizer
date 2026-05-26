# Linux BBR/FQ Reference

This skill supports BBR/FQ only on Linux.

## Evidence Summary

- Linux exposes the selected TCP congestion control through `net.ipv4.tcp_congestion_control` and available algorithms through `net.ipv4.tcp_available_congestion_control`.
- Linux exposes the default qdisc through `net.core.default_qdisc`. Kernel documentation notes that physical multi-queue interfaces still use `mq` as the root qdisc and the default qdisc is used for leaves; virtual devices may ignore it.
- `fq` is a classless fair queue scheduler designed for locally generated traffic and per-flow pacing. It respects pacing requirements set by the TCP stack.
- Google's BBR quick start says TCP BBR is in Linux v4.9 and later. It also says Linux v4.20 and later no longer strictly require installing the `fq` qdisc for BBR, though `fq` can perform better on highly loaded servers.
- Google publishes a separate TCP BBR v3 release branch for Linux research and testing. Do not infer BBRv3 from the kernel version alone unless the vendor or kernel source confirms that the in-tree `bbr` implementation is BBRv3.

## Modes

`bbr`:

```text
net.ipv4.tcp_congestion_control=bbr
```

`bbr-fq`:

```text
net.core.default_qdisc=fq
net.ipv4.tcp_congestion_control=bbr
```

`extended`:

```text
net.core.default_qdisc=fq
net.ipv4.tcp_congestion_control=bbr
net.ipv4.tcp_fastopen=3
net.ipv4.tcp_mtu_probing=1
net.ipv4.tcp_slow_start_after_idle=0
net.ipv4.tcp_no_metrics_save=1
net.core.rmem_max=16777216
net.core.wmem_max=16777216
net.ipv4.tcp_rmem=4096 131072 16777216
net.ipv4.tcp_wmem=4096 16384 16777216
net.core.netdev_max_backlog=5000
net.core.somaxconn=4096
```

Use `extended` only for server-style workloads where the operator has reviewed each sysctl. It is not a generic desktop fix.

## BBRv3 Notes

BBRv3 improves fairness and loss behavior compared with earlier BBR generations, but a host cannot reliably identify BBRv3 by `uname -r` alone. The bundled helper therefore reports a BBR implementation hint instead of promising that a particular kernel version maps to a BBR generation.

When BBRv3 specifically matters:

```bash
uname -r
sysctl net.ipv4.tcp_available_congestion_control
modinfo tcp_bbr 2>/dev/null || true
```

Then confirm the distribution/vendor kernel changelog or the actual `net/ipv4/tcp_bbr.c` source. If the evidence is not available, describe the setting as Linux `bbr`, not BBRv3.

## Diagnostics

```bash
uname -r
sysctl net.ipv4.tcp_available_congestion_control
sysctl net.ipv4.tcp_congestion_control
sysctl net.core.default_qdisc
lsmod | grep '^tcp_bbr' || true
tc qdisc show
ss -ti 2>&1 | head -c 4000
ip -s link show 2>&1 | head -c 4000
```

If `sysctl` is not installed, read `/proc/sys/net/...` directly for diagnosis. The bundled helper does this automatically.

If `bbr` is missing from `tcp_available_congestion_control`, a root user can try:

```bash
sudo modprobe tcp_bbr
sysctl net.ipv4.tcp_available_congestion_control
```

If it is still missing, do not proceed. The kernel may be too old or built without BBR.

## Safe Apply Pattern

Use a managed sysctl file rather than appending to `/etc/sysctl.conf`:

```bash
sudo tee /etc/sysctl.d/90-network-optimizer-bbr.conf >/dev/null <<'EOF'
net.core.default_qdisc=fq
net.ipv4.tcp_congestion_control=bbr
EOF
sudo sysctl --system
```

The bundled `linux-bbr-fq.sh` script does this with a backup file, container/namespace warnings, post-apply validation, and an `extended` mode that skips unavailable sysctls rather than writing unsupported keys.

## Extended Sysctl Rationale

Extended mode is based on these conservative server-side defaults:

| Parameter | Recommended value | Why it exists |
| --- | --- | --- |
| `net.ipv4.tcp_fastopen` | `3` | Enable client and server TCP Fast Open where supported. |
| `net.ipv4.tcp_mtu_probing` | `1` | Recover from PMTUD black holes after detection. |
| `net.ipv4.tcp_slow_start_after_idle` | `0` | Avoid restarting slow start for long-lived idle server flows. |
| `net.ipv4.tcp_no_metrics_save` | `1` | Avoid stale cached route metrics on changing paths. |
| `net.core.rmem_max` / `net.core.wmem_max` | `16777216` | Allow 16 MB socket buffers for higher-BDP links. |
| `net.ipv4.tcp_rmem` | `4096 131072 16777216` | Keep Linux default receive auto-tuning shape with a 16 MB max. |
| `net.ipv4.tcp_wmem` | `4096 16384 16777216` | Keep Linux default send auto-tuning shape with a 16 MB max. |
| `net.core.netdev_max_backlog` | `5000` | Give busy hosts more room in the network device backlog. |
| `net.core.somaxconn` | `4096` | Raise the listen backlog ceiling for server workloads. |

These are not always improvements. Memory pressure, provider policy, container restrictions, workload fairness, and router AQM can all make a smaller change better.

## Rollback Pattern

Restore the previous live values:

```bash
sudo sysctl -w net.ipv4.tcp_congestion_control=PREVIOUS_CC
sudo sysctl -w net.core.default_qdisc=PREVIOUS_QDISC
```

Then disable or remove the managed sysctl file:

```bash
sudo mv /etc/sysctl.d/90-network-optimizer-bbr.conf /etc/sysctl.d/90-network-optimizer-bbr.conf.disabled-$(date +%Y%m%d-%H%M%S)
```

## Cautions

- BBR is not a universal acceleration switch. It changes TCP congestion-control behavior and can affect fairness and latency.
- `fq` is usually reasonable for host/server locally generated TCP traffic. Do not blindly replace `cake`, `fq_codel`, or router shaping qdiscs when they are intentionally configured.
- `net.core.default_qdisc=fq` does not necessarily replace every live qdisc immediately, especially on multi-queue devices.
- `extended` mode changes more than congestion control. Get separate approval and keep the backup file.
- In containers or Kubernetes pods, `net.core.*` values may be node-level or blocked. Apply host tuning from the node or provider control plane when needed.
- Do not apply this branch to macOS, Windows, routers running OpenWrt without checking their own queue-management policy, or systems where provider policy forbids kernel networking changes.

## Primary Sources

- Linux `default_qdisc`: https://www.kernel.org/doc/html/latest/admin-guide/sysctl/net.html
- Linux IP sysctls: https://www.kernel.org/doc/html/latest/networking/ip-sysctl.html
- `tc-fq(8)`: https://www.man7.org/linux/man-pages/man8/FQ.8.html
- Google BBR quick start: https://github.com/google/bbr/blob/master/Documentation/bbr-quick-start.md
- Google TCP BBR v3 release: https://github.com/google/bbr/blob/v3/README.md
