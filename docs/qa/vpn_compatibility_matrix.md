# Airo TV / IPTV VPN Compatibility Test Matrix & Hardening Guide (#1621)

## Overview & Scope

IPTV streaming over commercial and private VPN connections frequently encounters:
1. **Provider-side VPN blocking**: Datacenter IP ranges blacklisted by providers yielding HTTP 403 Forbidden or silent connection aborts (`ENDED(4)`).
2. **DNS Resolution Failures**: VPN DNS leak protection or custom tunnels failing to resolve private CDN hostnames.
3. **TLS Handshake Failures**: MTU truncation or MITM certificate verification rejections on encrypted HLS/DASH endpoints.
4. **Infinite Buffering on Stalled Tunnels**: Video player stalls without recovery decisions, leaving users on an indefinite spinner.
5. **Local Network Isolation**: mDNS / SSDP local Cast discovery blocked by tunnel routing.

This document records the reproducible test matrix, protocol coverage, device qualification gates, and architectural protections.

---

## 1. Reproducible Test Matrix

### Tested Physical & Virtual Hardware
| Device | OS Version | Hardware Tier | Primary VPN Profile |
|---|---|---|---|
| **Onn 4K Pro** | Android 14 (TV) | Amlogic S905X4 / 3 GB RAM | WireGuard (Native kernel & Userspace) |
| **Fire TV Stick 4K (2nd Gen)** | Fire OS 8 (Android 11/12 base) | MediaTek MT8696 / 2 GB RAM | OpenVPN (UDP 1194 & TCP 443) |
| **Pixel 9** | Android 15 | Google Tensor G4 / 12 GB RAM | WireGuard + System Always-On VPN |
| **iPad Air / macOS** | iPadOS 18 / macOS 15 | Apple Silicon M-series | IKEv2 / IPsec & WireGuard |

### Protocol Matrix
| Protocol | Tunnel MTU | DNS Configuration | Provider Behavior Under Test | Expected Airo Diagnostic Code |
|---|---|---|---|---|
| **WireGuard** | 1420 | 1.1.1.1 / 8.8.8.8 | Standard Clean IP | Normal Playback (`playing`) |
| **WireGuard** | 1420 | 10.0.0.1 (Unreachable) | DNS resolution fails | `dnsResolutionFailed` / `vpnConnectionBlocked` |
| **WireGuard** | 1420 | Provider Datacenter IP | HTTP 403 Forbidden | `vpnConnectionBlocked` |
| **OpenVPN (UDP)** | 1500 | Tunnel DNS | Provider drops TCP reset after 13s | `streamStalled` / `vpnConnectionBlocked` |
| **OpenVPN (TCP)** | 1450 | Strict TLS Inspection | Self-signed / untrusted CA | `tlsHandshakeFailed` / `vpnConnectionBlocked` |
| **Always-On Killswitch**| System | Any | Network dropped (fail-closed) | `isOfflineProvider = true` / clean disconnect |

---

## 2. Hardened Runtime Behaviors

1. **Elimination of Infinite Buffering**:
   - `VideoPlayerStreamingService._trackStall` enforces a hard 15-second threshold on sustained buffering when no multi-source failover controller is attached.
   - Buffer monitoring aborts the dead stream and triggers `AiroPlaybackDiagnosticCode.streamStalled` or `vpnConnectionBlocked` with a remote-accessible **Try Again** button.

2. **VPN-Aware Diagnostic Mapping**:
   - `mapStreamingErrorToDiagnostic(error, isVpnActive: isVpnActive)` inspects device connectivity state via `isVpnActiveProvider`.
   - When a VPN tunnel is active:
     - HTTP 403 maps directly to `AiroPlaybackDiagnosticCode.vpnConnectionBlocked`:
       > *"Playback failed on VPN. Your provider may block VPN or proxy connections."*
     - DNS failures (`SocketException`, `Failed host lookup`) map to `AiroPlaybackDiagnosticCode.vpnConnectionBlocked` or `dnsResolutionFailed`.
     - TLS handshake drops map to `AiroPlaybackDiagnosticCode.tlsHandshakeFailed` / `vpnConnectionBlocked`.
   - Messages strictly conform to the 80-character maximum TV display standard.

3. **Local Cast Discovery Under VPN**:
   - The Cast device picker sheet informs users that VPN interfaces isolate local subnet mDNS discovery and guides them to split-tunnel or temporarily bypass VPN for Cast target pairing.

---

## 3. QA Regression Suite Coverage

The following automated regression test suites guard against VPN regressions:
- `packages/platform_player/test/playback_recovery_test.dart`:
  - Validates `AiroPlaybackDiagnosticCode.vpnConnectionBlocked`, `dnsResolutionFailed`, and `tlsHandshakeFailed` mappings and length constraints.
- `packages/platform_media/test/streaming_error_diagnostic_mapping_test.dart`:
  - Validates pattern matching for DNS exceptions, TLS handshake errors, explicit VPN signals, and `isVpnActive` contextual overrides.
- `packages/feature_iptv/test/vpn_playback_compatibility_test.dart`:
  - Validates `isVpnActiveProvider` stream reactivity and full IPTV service error mapping under active VPN.
