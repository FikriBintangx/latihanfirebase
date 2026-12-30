import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:path_provider/path_provider.dart';

import '../models/trip.dart';
import '../theme/app_theme.dart';

class TrackerScreen extends StatefulWidget {
  final String uid;
  const TrackerScreen({super.key, required this.uid});
  @override
  State<TrackerScreen> createState() => _TrackerScreenState();
}

class _TrackerScreenState extends State<TrackerScreen> {
  TripStore? store;
  List<File> files = [];
  Trip trip = Trip();
  File? current;
  StreamSubscription<Position>? gps;
  Future<void> writes = Future.value();
  bool busy = true;
  String? warning;
  bool get active => gps != null;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    gps?.cancel();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final db = TripStore(await getApplicationSupportDirectory(), widget.uid);
      files = await db.history();
      store = db;
      if (files.isNotEmpty) {
        current = files.first;
        trip = await db.read(current!);
      }
    } catch (_) {
      warning = 'Riwayat gagal dimuat. Periksa ruang penyimpanan.';
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> start() async {
    setState(() {
      busy = true;
      warning = null;
    });
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        warning = 'Aktifkan lokasi di pengaturan perangkat.';
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission != LocationPermission.always &&
          permission != LocationPermission.whileInUse) {
        warning = 'Izinkan lokasi presisi selama aplikasi digunakan.';
        return;
      }
      if (!mounted) return;
      final settings = Platform.isAndroid
          ? AndroidSettings(
              accuracy: LocationAccuracy.high,
              distanceFilter: 5,
              intervalDuration: const Duration(seconds: 5),
              foregroundNotificationConfig: const ForegroundNotificationConfig(
                notificationTitle: 'Perjalanan sedang direkam',
                notificationText: 'Buka tracker untuk mengakhiri perjalanan.',
                setOngoing: true,
                enableWakeLock: true,
              ),
            )
          : const LocationSettings(
              accuracy: LocationAccuracy.high,
              distanceFilter: 5,
            );
      current = store!.newFile();
      trip = Trip();
      final started = DateTime.now();
      gps = Geolocator.getPositionStream(locationSettings: settings).listen(
        (p) {
          if (!mounted ||
              !active ||
              p.timestamp.isBefore(
                started.subtract(const Duration(seconds: 5)),
              )) {
            return;
          }
          if (p.accuracy > 40) {
            setState(
              () => warning = 'Sinyal lemah. Cari area terbuka dan aktifkan lokasi presisi.',
            );
            return;
          }
          final fix = Fix(
            LatLng(p.latitude, p.longitude),
            p.timestamp,
            p.accuracy,
          );
          if (!trip.add(fix)) return;
          final file = current!;
          setState(() => warning = null);
          writes = writes.then((_) => store!.append(file, fix)).catchError((
            Object e,
          ) {
            if (mounted && active) {
              unawaited(stop('Penyimpanan gagal. Periksa ruang di perangkat.'));
            }
          });
        },
        onError: (Object e) => stop('GPS terputus. Periksa izin lokasi.'),
        onDone: () => stop('Layanan lokasi berhenti.'),
      );
    } catch (_) {
      warning = 'Tidak bisa memulai GPS. Periksa izin lokasi.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> stop([String? reason]) async {
    if (!mounted || !active) return;
    final sub = gps!;
    setState(() {
      gps = null;
      busy = true;
      warning = reason;
    });
    try {
      await sub.cancel();
      await writes;
      files = await store!.history();
      if (trip.fixes.isEmpty) {
        warning ??= 'Belum ada titik GPS yang bisa disimpan.';
      }
    } catch (_) {
      warning = 'Gagal membaca hasil perjalanan.';
    }
    if (mounted) setState(() => busy = false);
  }

  String two(int n) => n.toString().padLeft(2, '0');
  String stamp(DateTime d) =>
      '${two(d.day)}/${two(d.month)}/${d.year} · ${two(d.hour)}:${two(d.minute)}:${two(d.second)}';
  Future<void> select(File file, {bool delete = false}) async {
    if (delete) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Hapus rute dari perangkat?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Hapus'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted || busy || active) return;
    }
    setState(() => busy = true);
    try {
      if (delete) {
        await file.delete();
        files.remove(file);
        if (current?.path == file.path) {
          current = null;
          trip = Trip();
        }
      } else {
        trip = await store!.read(file);
        current = file;
      }
      warning = null;
    } catch (_) {
      warning = 'Riwayat tidak tersedia.';
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    final points = trip.fixes.map((f) => f.point).toList();
    final duration = trip.elapsed;
    return PopScope(
      canPop: !active && !busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && active) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Hentikan rekaman sebelum kembali.')),
          );
        }
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Tracker perjalanan')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                active
                    ? (points.isEmpty
                          ? 'Mencari sinyal GPS…'
                          : 'Sedang merekam')
                    : points.isEmpty
                    ? 'Siap merekam'
                    : 'Rute tersimpan',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: SizedBox(
                  height: 280,
                  child: points.isEmpty
                      ? ColoredBox(
                          color: c.surfaceAlt,
                          child: Center(
                            child: Icon(
                              Icons.route_rounded,
                              size: 68,
                              color: c.accent,
                            ),
                          ),
                        )
                      : FlutterMap(
                          key: ValueKey('${current?.path}-${points.length}'),
                          options: MapOptions(
                            initialCenter: points.first,
                            initialZoom: 17,
                            initialCameraFit: points.length < 2
                                ? null
                                : CameraFit.coordinates(
                                    coordinates: points,
                                    padding: const EdgeInsets.all(36),
                                    maxZoom: 18,
                                  ),
                          ),
                          children: [
                            TileLayer(
                              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                              userAgentPackageName:
                                  'com.fikribintang.login_firebase',
                            ),
                            if (points.length > 1)
                              PolylineLayer(
                                polylines: [
                                  Polyline(
                                    points: points,
                                    color: const Color(0xff2158dc),
                                    strokeWidth: 5,
                                  ),
                                ],
                              ),
                            MarkerLayer(
                              markers: [
                                for (final p in [
                                  points.first,
                                  if (points.length > 1) points.last,
                                ])
                                  Marker(
                                    point: p,
                                    child: Icon(
                                      Icons.location_pin,
                                      color: p == points.first
                                          ? Colors.green.shade800
                                          : Colors.red,
                                      size: 32,
                                    ),
                                  ),
                              ],
                            ),
                            const Align(
                              alignment: Alignment.bottomRight,
                              child: ColoredBox(
                                color: Colors.white,
                                child: Text(
                                  ' © OpenStreetMap contributors ',
                                  style: TextStyle(
                                    color: Colors.black,
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 16,
                runSpacing: 6,
                children: [
                  Text(
                    '${(trip.meters / 1000).toStringAsFixed(2)} km',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: c.accent,
                    ),
                  ),
                  Text('${points.length} titik'),
                  Text(
                    '${two(duration.inHours)}:${two(duration.inMinutes % 60)}:${two(duration.inSeconds % 60)}',
                  ),
                ],
              ),
              if (points.isNotEmpty) ...[
                Text('Awal  ${stamp(trip.fixes.first.time)}'),
                Text(
                  'Akhir  ${stamp(trip.fixes.last.time)}  ·  ±${trip.fixes.last.accuracy.round()} m',
                ),
              ],
              const SizedBox(height: 8),
              Text(
                'Jejak GPS disimpan di perangkat untuk akun ini. Peta memakai internet. Durasi dihitung dari titik pertama hingga terakhir.',
                style: TextStyle(color: c.muted, fontSize: 13),
              ),
              if (warning != null) ...[
                Text(warning!, style: TextStyle(color: c.danger)),
                if (!active)
                  TextButton(
                    onPressed: Geolocator.openAppSettings,
                    child: const Text('Pengaturan aplikasi'),
                  ),
              ],
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: busy
                    ? null
                    : active
                    ? () => stop()
                    : store == null
                    ? load
                    : start,
                icon: Icon(active ? Icons.stop : Icons.play_arrow),
                label: Text(
                  active
                      ? 'Hentikan dan simpan'
                      : store == null
                      ? 'Coba lagi'
                      : 'Mulai perjalanan',
                ),
              ),
              if (busy) const LinearProgressIndicator(),
              const SizedBox(height: 22),
              Text(
                'Riwayat perjalanan',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (files.isEmpty) const Text('Belum ada perjalanan tersimpan.'),
              for (final f in files)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  selected: current?.path == f.path,
                  enabled: !busy && !active,
                  leading: const Icon(Icons.route),
                  title: Text(
                    stamp(
                      DateTime.fromMillisecondsSinceEpoch(
                        int.parse(f.uri.pathSegments.last.split('.').first),
                      ),
                    ),
                  ),
                  onTap: () => select(f),
                  trailing: IconButton(
                    tooltip: 'Hapus perjalanan',
                    onPressed: busy || active
                        ? null
                        : () => select(f, delete: true),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
