import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcast_shared/mcast_shared.dart';

void main() {
  test('McastSnapshot parses JSON fields and helpers', () {
    const raw = '''
    {
      "phase": "streaming",
      "status": "正在投屏",
      "pairingCode": "",
      "gpuName": "RTX 5060",
      "streaming": true,
      "videoW": 1368,
      "videoH": 3192,
      "options": 127,
      "alwaysOnTop": true,
      "swapNavKeys": true,
      "closeToTray": true,
      "resolution": 720,
      "linkFreq": 5180,
      "phoneStaFreq": 5785,
      "linkOwner": "pc",
      "channelTarget": 1,
      "notice": {"text": "延迟较高", "target": 1},
      "fps": 60.0,
      "mbps": 14.5,
      "rttMs": 4.2,
      "lat50Ms": 6.1,
      "lat95Ms": 12.8,
      "loss": 0.2,
      "nacks": 3,
      "dropped": 0,
      "fecRecovered": 1,
      "audioLost": 0,
      "audioRecovered": 2,
      "pairIdShort": "1389185ad8d0",
      "pairedPeers": ["1389185ad8d0"],
      "downloadDir": "C:\\\\Users\\\\demo\\\\Downloads\\\\MCAST",
      "transfers": [
        {
          "id": 1,
          "name": "photo.png",
          "size": 2048,
          "done": 1024,
          "incoming": false,
          "status": "transferring",
          "path": "C:\\\\photo.png",
          "error": ""
        }
      ]
    }
    ''';

    final s = McastSnapshot.fromJsonString(raw);
    expect(s.streaming, isTrue);
    expect(s.isConnected, isTrue);
    expect(s.isPairing, isFalse);
    expect(s.audioEnabled, isTrue);
    expect(s.alwaysOnTop, isTrue);
    expect(s.swapNavKeys, isTrue);
    expect(s.closeToTray, isTrue);
    expect(s.resolution, 720);
    expect(s.resolutionLabel, '720p');
    expect(s.linkFreq, 5180);
    expect(s.phoneStaFreq, 5785);
    expect(s.phoneStaLabel, '5G CH157');
    expect(s.linkTopologyLabel, '同频段 5G 冲突');
    expect(s.bandLabel, '5G');
    expect(s.wifiChannel, 36);
    expect(s.channelLabel, '5G CH36');
    expect(s.ownerLabel, '电脑组主');
    expect(s.videoW, 1368);
    expect(s.videoH, 3192);
    expect(s.notice?.target, 1);
    expect(s.pairedPeers, ['1389185ad8d0']);
    expect(s.downloadDir, r'C:\Users\demo\Downloads\MCAST');
    expect(s.hasActiveTransfer, isTrue);
    expect(s.transfers.length, 1);
    expect(s.transfers.first.name, 'photo.png');
    expect(s.transfers.first.progress, 0.5);
    expect(s.transfers.first.statusLabel, '50%');
  });

  test('McastCtl encodes touch, scroll, key and text identically to Rust core', () {
    final down = McastCtl.touchDown(-0.2, 1.5);
    expect(down, [1, 0, 0, 255, 255]);

    final sc = McastCtl.scroll(0.5, 0.5, -120);
    expect(sc.length, 7);
    expect(sc[0], 4);
    expect(sc[5], 0xFF);
    expect(sc[6], 0x88);

    expect(McastCtl.action(McastCtl.back), [3, 1]);
    expect(McastCtl.key(66), [6, 0, 66]);
    expect(McastCtl.text('ok'), [5, 0x6F, 0x6B]);
    expect(McastCtl.clipPull(), [14]);
    expect(McastCtl.resolution(720), [15, 0x02, 0xD0]);
    expect(McastOpt.defaultAll, 127);
  });

  test('McastSnapshot parses transport mode, LAN IPs and hotspot fields', () {
    const lanRaw = '''
    {
      "phase": "streaming",
      "streaming": true,
      "transportMode": 1,
      "localIps": ["192.168.0.103"],
      "peerIp": "192.168.0.88",
      "linkOwner": "lan",
      "hotspotActive": false,
      "hotspotBusy": false,
      "hotspotSsid": "",
      "hotspotPass": "",
      "hotspotIp": "",
      "hotspotError": ""
    }
    ''';
    final lanSnap = McastSnapshot.fromJsonString(lanRaw);
    expect(lanSnap.transportMode, McastTransportMode.lan);
    expect(lanSnap.localIps, ['192.168.0.103']);
    expect(lanSnap.peerIp, '192.168.0.88');
    expect(lanSnap.channelLabel, '同网连接');
    expect(lanSnap.ownerLabel, '同网连接');
    expect(lanSnap.linkTopologyLabel, '同网连接');

    const hsRaw = '''
    {
      "phase": "scanning",
      "transportMode": 2,
      "localIps": ["192.168.137.1"],
      "linkOwner": "hotspot",
      "hotspotActive": true,
      "hotspotBusy": false,
      "hotspotSsid": "MCAST-PC",
      "hotspotPass": "ABCD2345",
      "hotspotIp": "192.168.137.1",
      "hotspotError": ""
    }
    ''';
    final hsSnap = McastSnapshot.fromJsonString(hsRaw);
    expect(hsSnap.transportMode, McastTransportMode.hotspot);
    expect(hsSnap.hotspotActive, isTrue);
    expect(hsSnap.hotspotSsid, 'MCAST-PC');
    expect(hsSnap.hotspotPass, 'ABCD2345');
    expect(hsSnap.hotspotIp, '192.168.137.1');
    expect(hsSnap.channelLabel, '热点连接');
    expect(hsSnap.ownerLabel, '热点连接');
    expect(hsSnap.linkTopologyLabel, '热点连接');
    expect(McastTransportMode.shortLabel(McastTransportMode.direct), '直接连接');
    expect(McastTransportMode.fullLabel(McastTransportMode.hotspot), '热点连接');

    const lan5g = McastSnapshot(linkOwner: 'lan', phoneStaFreq: 5180);
    const hs2g = McastSnapshot(linkOwner: 'hotspot', phoneStaFreq: 2462);
    expect(lan5g.channelLabel, '同网 · 5G');
    expect(hs2g.channelLabel, '热点 · 2.4G');
  });

  test('McastThemeMode and light/dark palettes map properly', () {
    expect(McastThemeMode.toFlutterThemeMode(McastThemeMode.system), ThemeMode.system);
    expect(McastThemeMode.toFlutterThemeMode(McastThemeMode.light), ThemeMode.light);
    expect(McastThemeMode.toFlutterThemeMode(McastThemeMode.dark), ThemeMode.dark);
    expect(McastThemeMode.items.map((e) => e.label).toList(), ['浅色', '深色', '跟随系统']);

    final snap = McastSnapshot.fromJsonString('{"themeMode": 2}');
    expect(snap.themeMode, McastThemeMode.dark);

    final light = mcastTheme();
    final dark = mcastDarkTheme();
    expect(light.brightness, Brightness.light);
    expect(dark.brightness, Brightness.dark);
    expect(light.extension<McastPalette>(), McastPalette.light);
    expect(dark.extension<McastPalette>(), McastPalette.dark);
    expect(McastPalette.dark.bg, isNot(McastPalette.light.bg));
    expect(McastPalette.dark.tooltipFg, isNot(McastPalette.dark.tooltipBg));
  });
}
