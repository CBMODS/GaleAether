# DroidSpace container support checklist

GaleAether enables the kernel primitives required by DroidSpace-style containers while
keeping the rest of the GKI/MediaTek configuration intact. `scripts/validate_config.sh`
checks every symbol below in the final built `.config`.

## Cgroups / namespaces / security

| Symbol | Base GKI 6.6.143 | GaleAether |
|---|---|---|
| `CONFIG_CGROUPS` | y | y |
| `CONFIG_CPUSETS` | y | y |
| `CONFIG_MEMCG` | y | y |
| `CONFIG_BLK_CGROUP` | y | y |
| `CONFIG_CGROUP_PIDS` | not set | **y** (fragment) |
| `CONFIG_CGROUP_DEVICE` | optional | **y** (fragment) |
| `CONFIG_NAMESPACES` | y | y |
| `CONFIG_UTS_NS` | y | y |
| `CONFIG_TIME_NS` | y | y |
| `CONFIG_IPC_NS` | y | y |
| `CONFIG_NET_NS` | y | y |
| `CONFIG_USER_NS` | n | **y** (fragment) |
| `CONFIG_PID_NS` | not set (prompt) | **y** (fragment) |
| `CONFIG_SYSVIPC` | absent | **y** (fragment) |
| `CONFIG_POSIX_MQUEUE` | absent | **y** (fragment) |
| `CONFIG_SECCOMP` / `CONFIG_SECCOMP_FILTER` | y | y |
| `CONFIG_OVERLAY_FS` | y | y |

## Networking (IPv4/IPv6, NAT, hotspot/tethering, netns)

| Symbol | Base GKI 6.6.143 | GaleAether |
|---|---|---|
| `CONFIG_NETFILTER`, `CONFIG_NF_CONNTRACK` | y | y |
| `CONFIG_IP_NF_IPTABLES`, `CONFIG_IP_NF_NAT`, `CONFIG_IP_NF_TARGET_MASQUERADE` | y | y |
| `CONFIG_IP_NF_FILTER` | y | y |
| `CONFIG_IPV6`, `CONFIG_IPV6_MULTIPLE_TABLES` | y | y |
| `CONFIG_IP6_NF_IPTABLES` | y | y |
| `CONFIG_IP6_NF_NAT` | not set | **y** (fragment) |
| `CONFIG_BRIDGE` | y | y |
| `CONFIG_TUN` | y | y |
| `CONFIG_VETH` | y | y |

This covers container networking, NAT/forwarding, Wi-Fi hotspot/tethering (IPv4 and IPv6)
and network namespaces. Vendor MediaTek connectivity drivers are untouched.

## Notes

- `CONFIG_USER_NS=y` widens kernel attack surface; it is required for rootless container
  user mappings. Documented here for transparency.
- Seccomp filtering, overlayfs and namespace support are validated from the actual built
  `.config` (`out/state/config-validation.txt` is uploaded with build logs).
- No SELinux or Android security policy bypass is added by this project.
