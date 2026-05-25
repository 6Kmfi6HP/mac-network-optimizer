# Linux BBR/FQ Reference

This skill supports BBR/FQ only on Linux.

## Evidence Summary

- Linux exposes the selected TCP congestion control through `net.ipv4.tcp_congestion_control` and available algorithms through `net.ipv4.tcp_available_congestion_control`.
- Linux exposes the default qdisc through `net.core.default_qdisc`. Kernel documentation notes that physical multi-queue interfaces still use `mq` as the root qdisc and the default qdisc is used for leaves; virtual devices may ignore it.
- `fq` is a classless fair queue scheduler designed for locally generated traffic and per-flow pacing. It respects pacing requirements set by the TCP stack.
- Google's BBR quick start says TCP BBR is in Linux v4.9 and later. It also says Linux v4.20 and later no longer strictly require installing the `fq` qdisc for BBR, though `fq` can perform better on highly loaded servers.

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

## Diagnostics

```bash
uname -r
sysctl net.ipv4.tcp_available_congestion_control
sysctl net.ipv4.tcp_congestion_control
sysctl net.core.default_qdisc
lsmod | grep '^tcp_bbr' || true
tc qdisc show
```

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

The bundled `linux-bbr-fq.sh` script does this with a backup file and validation.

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
- Do not apply this branch to macOS, Windows, routers running OpenWrt without checking their own queue-management policy, or systems where provider policy forbids kernel networking changes.

## Primary Sources

- Linux `default_qdisc`: https://www.kernel.org/doc/html/latest/admin-guide/sysctl/net.html
- Linux IP sysctls: https://www.kernel.org/doc/html/latest/networking/ip-sysctl.html
- `tc-fq(8)`: https://www.man7.org/linux/man-pages/man8/FQ.8.html
- Google BBR quick start: https://github.com/google/bbr/blob/master/Documentation/bbr-quick-start.md
