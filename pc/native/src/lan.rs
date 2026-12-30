//! Multi-NIC IPv4 inspection and UDP LAN discovery/setup listener for MCAST PC.

use std::net::{IpAddr, Ipv4Addr, SocketAddr, UdpSocket};
use std::time::{Duration, Instant};

use mcast_core::{DISCOVERY_PORT, LanPacket, PORT, PairId, discovery, mode};
use windows::Win32::Foundation::ERROR_BUFFER_OVERFLOW;
use windows::Win32::NetworkManagement::IpHelper::{
    GAA_FLAG_INCLUDE_GATEWAYS, GetAdaptersAddresses, IF_TYPE_IEEE80211, IP_ADAPTER_ADDRESSES_LH,
};
use windows::Win32::NetworkManagement::Ndis::IfOperStatusUp;
use windows::Win32::Networking::WinSock::{AF_INET, SOCKADDR_IN};

const VIRTUAL_KEYWORDS: [&str; 11] = [
    "vmware",
    "virtualbox",
    "vethernet",
    "hyper-v",
    "wsl",
    "tap-",
    "wintun",
    "zerotier",
    "tailscale",
    "bluetooth",
    "loopback",
];

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct LocalNic {
    pub ip: Ipv4Addr,
    pub prefix: u8,
    pub gateway: Option<Ipv4Addr>,
    pub friendly: String,
    pub desc: String,
    pub is_wifi: bool,
    pub is_virtual: bool,
    pub is_hotspot_iface: bool,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct LanPeer {
    pub remote_ip: IpAddr,
    pub remote_port: u16,
    pub name: String,
}

fn is_virtual_name(friendly: &str, desc: &str) -> bool {
    let f = friendly.to_ascii_lowercase();
    let d = desc.to_ascii_lowercase();
    VIRTUAL_KEYWORDS.iter().any(|k| f.contains(k) || d.contains(k))
}

fn is_hotspot_adapter(ip: Ipv4Addr, friendly: &str, desc: &str) -> bool {
    if ip == Ipv4Addr::new(192, 168, 137, 1) {
        return true;
    }
    let f = friendly.to_lowercase();
    let d = desc.to_ascii_lowercase();
    d.contains("microsoft wi-fi direct virtual adapter")
        || f.contains("local area connection*")
        || f.contains("本地连接*")
}

fn sockaddr_ipv4(ptr: *const windows::Win32::Networking::WinSock::SOCKADDR) -> Option<Ipv4Addr> {
    if ptr.is_null() {
        return None;
    }
    unsafe {
        if (*ptr).sa_family != AF_INET {
            return None;
        }
        let sa_in = ptr.cast::<SOCKADDR_IN>();
        let bytes = (*sa_in).sin_addr.S_un.S_addr.to_ne_bytes();
        Some(Ipv4Addr::from(bytes))
    }
}

fn is_usable_ipv4(ip: Ipv4Addr) -> bool {
    !ip.is_loopback() && !ip.is_unspecified() && !ip.is_link_local()
}

pub fn list_nics() -> Vec<LocalNic> {
    let mut size: u32 = 16 * 1024;
    let mut buf = vec![0u8; size as usize];
    for _ in 0..3 {
        let ret = unsafe {
            GetAdaptersAddresses(
                AF_INET.0 as u32,
                GAA_FLAG_INCLUDE_GATEWAYS,
                None,
                Some(buf.as_mut_ptr().cast::<IP_ADAPTER_ADDRESSES_LH>()),
                &mut size,
            )
        };
        if ret == ERROR_BUFFER_OVERFLOW.0 {
            buf.resize(size as usize, 0);
            continue;
        }
        if ret != 0 {
            return Vec::new();
        }
        break;
    }

    let mut out = Vec::new();
    let mut cur = buf.as_ptr().cast::<IP_ADAPTER_ADDRESSES_LH>();
    while !cur.is_null() {
        unsafe {
            let a = &*cur;
            if a.OperStatus == IfOperStatusUp {
                let friendly = if a.FriendlyName.is_null() {
                    String::new()
                } else {
                    a.FriendlyName.to_string().unwrap_or_default()
                };
                let desc = if a.Description.is_null() {
                    String::new()
                } else {
                    a.Description.to_string().unwrap_or_default()
                };
                let is_wifi = a.IfType == IF_TYPE_IEEE80211;
                let is_virtual = is_virtual_name(&friendly, &desc);

                let mut gateway = None;
                let mut gw = a.FirstGatewayAddress;
                while !gw.is_null() {
                    if let Some(ip) = sockaddr_ipv4((*gw).Address.lpSockaddr) {
                        if !ip.is_unspecified() && !ip.is_loopback() {
                            gateway = Some(ip);
                            break;
                        }
                    }
                    gw = (*gw).Next;
                }

                let mut uc = a.FirstUnicastAddress;
                while !uc.is_null() {
                    if let Some(ip) = sockaddr_ipv4((*uc).Address.lpSockaddr) {
                        if is_usable_ipv4(ip) {
                            let is_hotspot_iface = is_hotspot_adapter(ip, &friendly, &desc);
                            out.push(LocalNic {
                                ip,
                                prefix: (*uc).OnLinkPrefixLength,
                                gateway,
                                friendly: friendly.clone(),
                                desc: desc.clone(),
                                is_wifi,
                                is_virtual,
                                is_hotspot_iface,
                            });
                        }
                    }
                    uc = (*uc).Next;
                }
            }
            cur = a.Next;
        }
    }
    out
}

pub fn rank_display_ips(nics: &[LocalNic], transport_mode: u8) -> Vec<String> {
    let mut ranked: Vec<&LocalNic> = nics.iter().collect();
    if transport_mode == mode::HOTSPOT {
        ranked.sort_by_key(|n| {
            (
                !n.is_hotspot_iface,
                n.is_virtual,
                n.gateway.is_none(),
                !n.is_wifi,
                n.ip.octets(),
            )
        });
    } else {
        ranked.sort_by_key(|n| {
            (
                n.is_virtual,
                n.is_hotspot_iface,
                n.gateway.is_none(),
                !n.is_wifi,
                n.ip.octets(),
            )
        });
    }

    let primary: Vec<String> = ranked
        .iter()
        .filter(|n| {
            if transport_mode == mode::HOTSPOT {
                n.is_hotspot_iface || (!n.is_virtual && n.gateway.is_some())
            } else {
                !n.is_virtual && !n.is_hotspot_iface
            }
        })
        .map(|n| n.ip.to_string())
        .collect();

    if !primary.is_empty() {
        return dedup_keep_order(primary);
    }
    let non_virtual: Vec<String> = ranked
        .iter()
        .filter(|n| !n.is_virtual)
        .map(|n| n.ip.to_string())
        .collect();
    if !non_virtual.is_empty() {
        return dedup_keep_order(non_virtual);
    }
    dedup_keep_order(ranked.into_iter().map(|n| n.ip.to_string()).collect())
}

fn dedup_keep_order(items: Vec<String>) -> Vec<String> {
    let mut out = Vec::with_capacity(items.len());
    for item in items {
        if !out.contains(&item) {
            out.push(item);
        }
    }
    out
}

pub fn find_hotspot_ip(nics: &[LocalNic]) -> Option<String> {
    let mut cands: Vec<&LocalNic> = nics
        .iter()
        .filter(|n| n.is_hotspot_iface && !n.is_virtual)
        .collect();
    cands.sort_by_key(|n| (n.ip != Ipv4Addr::new(192, 168, 137, 1), n.ip.octets()));
    cands.first().map(|n| n.ip.to_string())
}

pub fn hotspot_iface_ip() -> Option<String> {
    find_hotspot_ip(&list_nics())
}

pub fn display_ips(transport_mode: u8) -> Vec<String> {
    rank_display_ips(&list_nics(), transport_mode)
}

pub fn gateway_ips() -> Vec<Ipv4Addr> {
    let mut out = Vec::new();
    for nic in list_nics() {
        if nic.is_virtual || nic.is_hotspot_iface {
            continue;
        }
        if let Some(gw) = nic.gateway {
            if is_usable_ipv4(gw) && !out.contains(&gw) {
                out.push(gw);
            }
        }
    }
    out
}

pub fn computer_name() -> String {
    std::env::var("COMPUTERNAME")
        .ok()
        .filter(|s| !s.trim().is_empty())
        .unwrap_or_else(|| "MCAST-PC".into())
}

pub struct LanListener {
    sock: UdpSocket,
    name: String,
    last_announce: Option<Instant>,
    pending_resps: Vec<(Instant, SocketAddr, Vec<u8>)>,
    buf: [u8; 512],
}

impl LanListener {
    pub fn bind_default() -> std::io::Result<Self> {
        Self::bind(SocketAddr::from((Ipv4Addr::UNSPECIFIED, DISCOVERY_PORT)))
    }

    pub fn bind(addr: SocketAddr) -> std::io::Result<Self> {
        let sock = UdpSocket::bind(addr)?;
        let _ = sock.set_broadcast(true);
        sock.set_read_timeout(Some(Duration::from_millis(150)))?;
        Ok(LanListener {
            sock,
            name: computer_name(),
            last_announce: None,
            pending_resps: Vec::new(),
            buf: [0u8; 512],
        })
    }

    fn flush_pending(&mut self) {
        if self.pending_resps.is_empty() {
            return;
        }
        let now = Instant::now();
        let mut i = 0;
        while i < self.pending_resps.len() {
            if now >= self.pending_resps[i].0 {
                let (_, to, pkt) = self.pending_resps.swap_remove(i);
                let _ = self.sock.send_to(&pkt, to);
            } else {
                i += 1;
            }
        }
        let timeout = if self.pending_resps.is_empty() {
            Duration::from_millis(150)
        } else {
            Duration::from_millis(25)
        };
        let _ = self.sock.set_read_timeout(Some(timeout));
    }

    pub fn poll_once(&mut self, expected_mode: u8, announce_gw: bool, trusted: &[PairId]) -> Option<LanPeer> {
        self.flush_pending();

        if expected_mode == mode::HOTSPOT
            && announce_gw
            && self.last_announce.is_none_or(|t| t.elapsed() >= Duration::from_millis(1000))
        {
            self.last_announce = Some(Instant::now());
            let pkt = LanPacket::PcAnnounce {
                mode: mode::HOTSPOT,
                port: PORT,
                name: self.name.clone(),
            }
            .encode();
            for gw in gateway_ips() {
                let _ = self.sock.send_to(&pkt, SocketAddr::new(IpAddr::V4(gw), DISCOVERY_PORT));
            }
        }

        let Ok((n, from)) = self.sock.recv_from(&mut self.buf) else {
            self.flush_pending();
            return None;
        };
        let pkt = LanPacket::decode(&self.buf[..n])?;
        match pkt {
            LanPacket::DiscoverReq { mode: m, hint, .. } if m == expected_mode => {
                let nonce = [hint[0], hint[1], hint[2], hint[3]];
                let resp = LanPacket::DiscoverResp {
                    mode: m,
                    nonce,
                    port: PORT,
                    name: self.name.clone(),
                }
                .encode();
                let is_trusted = !trusted.is_empty() && discovery::match_ble_hint(&hint, trusted).is_some();
                if is_trusted {
                    let _ = self.sock.send_to(&resp, from);
                } else {
                    self.pending_resps.push((Instant::now() + Duration::from_millis(60), from, resp));
                    let _ = self.sock.set_read_timeout(Some(Duration::from_millis(25)));
                }
                None
            }
            LanPacket::ConnectReq { mode: m, hint, port, name } if m == expected_mode => {
                let nonce = [hint[0], hint[1], hint[2], hint[3]];
                let ack = LanPacket::ConnectAck {
                    mode: m,
                    nonce,
                    port: PORT,
                }
                .encode();
                let _ = self.sock.send_to(&ack, from);
                std::thread::sleep(Duration::from_millis(15));
                let _ = self.sock.send_to(&ack, from);
                Some(LanPeer {
                    remote_ip: from.ip(),
                    remote_port: if port == 0 { PORT } else { port },
                    name,
                })
            }
            _ => None,
        }
    }
}
