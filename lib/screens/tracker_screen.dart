import '../widgets/trail_sketch.dart';

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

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
    walkTimer?.cancel();
    map.dispose();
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
        showSavedRoute();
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
      follow = true;
      walking = false;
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
          followFix();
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
      if (mounted && trip.fixes.length > 1) {
        map.fitCamera(routeFit(trip.fixes.map((f) => f.point).toList()));
      }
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
        showSavedRoute();
        current = file;
      }
      warning = null;
    } catch (_) {
      warning = 'Riwayat tidak tersedia.';
    }
    if (mounted) setState(() => busy = false);
  }

  Timer? walkTimer;
  bool walking = false;
  final map = MapController();
  bool follow = true;
  LatLng? preview;
  bool locating = false;
  double get bottomInset => MediaQuery.paddingOf(context).bottom;
  Offset get focusOffset =>
      Offset(0, -(MediaQuery.sizeOf(context).height * .115).clamp(30.0, 98.0));
  void centerOn(LatLng p, double zoom) =>
      map.move(p, zoom, offset: focusOffset);

  Future<void> locate() async {
    setState(() {
      locating = true;
      warning = null;
    });
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        warning = 'Aktifkan GPS perangkat.';
        return;
      }
      var access = await Geolocator.checkPermission();
      if (access == LocationPermission.denied) {
        access = await Geolocator.requestPermission();
      }
      if (access != LocationPermission.whileInUse &&
          access != LocationPermission.always) {
        warning = 'Izinkan akses lokasi untuk melihat posisimu.';
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );
      if (!mounted || active || trip.fixes.isNotEmpty) return;
      preview = LatLng(pos.latitude, pos.longitude);
      centerOn(preview!, 17);
    } catch (_) {
      warning = 'GPS belum tersedia. Coba lagi di area terbuka.';
    } finally {
      if (mounted) setState(() => locating = false);
    }
  }

  void followFix() {
    walkTimer?.cancel();
    walking = trip.fixes.length > 1;
    walkTimer = Timer(const Duration(seconds: 7), () {
      if (mounted) setState(() => walking = false);
    });
    if (follow) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && active && trip.fixes.isNotEmpty) {
          centerOn(
            trip.fixes.last.point,
            trip.fixes.length == 1 ? 17 : map.camera.zoom,
          );
        }
      });
    }
  }

  Future<void> history() async {
    final choice = await showModalBottomSheet<(File, bool)>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .7,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 28),
            children: [
              Text(
                'Riwayat perjalanan',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 10),
              const Text('Rute disimpan di perangkat ini untuk akunmu.'),
              const SizedBox(height: 18),
              if (files.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 36),
                  child: Center(child: Text('Belum ada perjalanan tersimpan.')),
                ),
              for (final f in files)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(
                    Icons.route_rounded,
                    color: DiscordColors.blurple,
                  ),
                  title: Text(
                    stamp(
                      DateTime.fromMillisecondsSinceEpoch(
                        int.parse(f.uri.pathSegments.last.split('.').first),
                      ),
                    ),
                  ),
                  onTap: () => Navigator.pop(ctx, (f, false)),
                  trailing: IconButton(
                    tooltip: 'Hapus perjalanan',
                    onPressed: () => Navigator.pop(ctx, (f, true)),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (mounted && choice != null) await select(choice.$1, delete: choice.$2);
  }

  Color get panelInk => context.isDark ? Colors.white : Colors.black;
  Color get panelShade => context.isDark ? Colors.black : Colors.white;
  Color get secondaryInk => panelInk.withValues(alpha: .75);

  Widget metric(String label, String value) {
    return Expanded(
      child: Column(
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: secondaryInk,
            ),
          ),
          const SizedBox(height: 5),
          FittedBox(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 23,
                letterSpacing: -.8,
                fontWeight: FontWeight.w800,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void showSavedRoute() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || active || trip.fixes.isEmpty) return;
      if (trip.fixes.length == 1) {
        centerOn(trip.fixes.first.point, 17);
      } else {
        map.fitCamera(routeFit(trip.fixes.map((f) => f.point).toList()));
      }
    });
  }

  CameraFit routeFit(List<LatLng> points) {
    final h = MediaQuery.sizeOf(context).height;
    return CameraFit.coordinates(
      coordinates: points,
      padding: EdgeInsets.fromLTRB(
        46,
        (MediaQuery.paddingOf(context).top + 104).clamp(0, h * .31),
        46,
        (bottomInset + 283).clamp(0, h * .48),
      ),
      maxZoom: 18,
    );
  }

  Widget roundButton(
    String label,
    IconData icon,
    VoidCallback? onTap, {
    bool loading = false,
  }) => Material(
    color: context.dc.surface,
    elevation: 4,
    shadowColor: Colors.black38,
    shape: const CircleBorder(),
    child: IconButton(
      tooltip: label,
      onPressed: onTap,
      icon: loading
          ? const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(icon, color: context.dc.ink),
    ),
  );

  Widget routeMap(List<LatLng> points) {
    final end = points.lastOrNull ?? preview;
    final toLeft =
        points.length > 1 &&
        points.last.longitude < points[points.length - 2].longitude;

    return FlutterMap(
      mapController: map,
      options: MapOptions(
        initialCenter: end ?? const LatLng(-6.1783, 106.6319),
        initialZoom: end == null ? 13 : 17,
        onPositionChanged: (_, gesture) {
          if (gesture) follow = false;
        },
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.fikribintang.login_firebase',
        ),
        if (points.length > 1)
          PolylineLayer(
            polylines: [
              Polyline(
                points: points,
                color: DiscordColors.blurple,
                strokeWidth: 6,
                borderColor: Colors.white,
                borderStrokeWidth: 2,
              ),
            ],
          ),
        MarkerLayer(
          markers: [
            if (points.length > 1)
              Marker(
                point: points.first,
                width: 18,
                height: 18,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.black,
                    shape: BoxShape.circle,
                    border: Border.all(width: 3, color: Colors.white),
                  ),
                ),
              ),
            if (end != null)
              Marker(
                point: end,
                width: 76,
                height: 76,
                alignment: const Alignment(0, -.84),
                rotate: true,
                child: TrailWalker(moving: active && walking, left: toLeft),
              ),
          ],
        ),
      ],
    );
  }

  Widget controls(List<LatLng> points) => Row(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      const ColoredBox(
        color: Colors.white,
        child: Text(
          ' © OpenStreetMap contributors ',
          style: TextStyle(color: Colors.black, fontSize: 10),
        ),
      ),
      const Spacer(),
      roundButton(
        points.isEmpty ? 'Lokasi saya' : 'Pusatkan peta',
        points.length > 1 && !active ? Icons.fit_screen : Icons.my_location,
        locating || busy
            ? null
            : () {
                follow = true;
                if (points.isEmpty) {
                  if (!active) locate();
                  return;
                }
                if (active || points.length == 1) {
                  centerOn(points.last, 17);
                } else {
                  map.fitCamera(routeFit(points));
                }
              },
        loading: locating || (active && points.isEmpty),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final points = trip.fixes.map((f) => f.point).toList();
    final duration = trip.elapsed;
    final pace = trip.meters > 0
        ? (duration.inMilliseconds / trip.meters).round()
        : 0;
    final clock =
        '${two(duration.inHours)}:${two(duration.inMinutes % 60)}:${two(duration.inSeconds % 60)}';
    final gpsLabel = points.isEmpty
        ? (active
              ? 'Mencari GPS…'
              : locating
              ? 'Mencari lokasi…'
              : 'Siap merekam')
        : (active
              ? 'GPS ±${trip.fixes.last.accuracy.round()} m'
              : 'Rute tersimpan');
    final panel = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              active
                  ? Icons.gps_fixed
                  : points.isEmpty
                  ? Icons.directions_walk_rounded
                  : Icons.check_circle_outline,
              color: context.isDark
                  ? const Color(0xffb3bcff)
                  : DiscordColors.blurple,
              size: 18,
            ),
            const SizedBox(width: 6),
            Text(gpsLabel, style: const TextStyle(fontWeight: FontWeight.w700)),
            if (points.isNotEmpty)
              Text(
                '   ·   ${points.length} titik',
                style: TextStyle(color: secondaryInk),
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  (trip.meters / 1000).toStringAsFixed(2).replaceAll('.', ','),
                  style: const TextStyle(
                    fontSize: 60,
                    height: 1.2,
                    letterSpacing: -4,
                    fontWeight: FontWeight.w900,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  'km',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 21,
                    color: secondaryInk,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 9),
        Row(
          children: [
            metric('Waktu rute', clock),
            Container(
              height: 42,
              width: 1,
              color: panelInk.withValues(alpha: .25),
            ),
            metric(
              'Pace rata-rata',
              pace == 0 ? '–:–– /km' : '${pace ~/ 60}:${two(pace % 60)} /km',
            ),
          ],
        ),
        const SizedBox(height: 18),
        if (warning != null)
          TextButton(
            onPressed: active ? null : Geolocator.openAppSettings,
            child: Text(
              warning!,
              style: TextStyle(
                color: context.isDark
                    ? const Color(0xffffb8b8)
                    : const Color(0xffa1112b),
              ),
              textAlign: TextAlign.center,
            ),
          ),
        if (points.isNotEmpty && !active)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              '${stamp(trip.fixes.first.time)} – ${stamp(trip.fixes.last.time).split(" ").last}',
              style: TextStyle(fontSize: 12, color: secondaryInk),
            ),
          ),
        SizedBox(
          width: double.infinity,
          height: 56,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: active ? panelInk : DiscordColors.blurple,
              foregroundColor: active ? panelShade : Colors.white,
              elevation: 6,
              shadowColor: Colors.black87,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            onPressed: busy || locating
                ? null
                : active
                ? () => stop()
                : store == null
                ? load
                : start,
            icon: Icon(
              active ? Icons.stop_rounded : Icons.play_arrow_rounded,
              size: 28,
            ),
            label: Text(
              active
                  ? 'Hentikan dan simpan'
                  : store == null
                  ? 'Coba lagi'
                  : points.isEmpty
                  ? 'Mulai perjalanan'
                  : 'Perjalanan baru',
              style: const TextStyle(
                fontFamily: "Roboto",
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
        if (busy) const LinearProgressIndicator(),
        const SizedBox(height: 14),
      ],
    );
    return PopScope(
      canPop: !active && !busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && active) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Hentikan rekaman sebelum kembali.')),
          );
        }
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.dark.copyWith(
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarIconBrightness: context.isDark
              ? Brightness.light
              : Brightness.dark,
        ),
        child: Scaffold(
          extendBody: true,
          body: LayoutBuilder(
            builder: (context, bounds) {
              final insets = MediaQuery.paddingOf(context);
              final compact = bounds.maxHeight < 490;
              final maxHeight = bounds.maxHeight - insets.vertical - 78;
              return Stack(
                fit: StackFit.expand,
                children: [
                  routeMap(points),
                  Positioned(
                    top: insets.top + 10,
                    left: insets.left + 16,
                    right: insets.right + 16,
                    child: Row(
                      children: [
                        roundButton(
                          'Kembali',
                          Icons.arrow_back_rounded,
                          () => Navigator.maybePop(context),
                        ),
                        const Spacer(),
                        if (!active)
                          roundButton(
                            'Riwayat perjalanan',
                            Icons.history_rounded,
                            busy || locating ? null : history,
                          ),
                      ],
                    ),
                  ),
                  Positioned(
                    bottom: 0,
                    left: 0,
                    right: 0,
                    child: Stack(
                      alignment: Alignment.bottomCenter,
                      children: [
                        Positioned.fill(
                          child: IgnorePointer(child: _MapShade(panelShade)),
                        ),
                        SafeArea(
                          top: false,
                          minimum: const EdgeInsets.symmetric(horizontal: 20),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(height: compact ? 0 : 34),
                              controls(points),
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxHeight: (maxHeight - (compact ? 48 : 82))
                                      .clamp(80.0, 440.0),
                                  maxWidth: 520,
                                ),
                                child: SingleChildScrollView(
                                  child: DefaultTextStyle.merge(
                                    style: TextStyle(
                                      color: panelInk,
                                      shadows: [
                                        Shadow(
                                          color: panelShade.withValues(
                                            alpha: .7,
                                          ),
                                          blurRadius: 7,
                                          offset: const Offset(0, 1),
                                        ),
                                      ],
                                    ),
                                    child: panel,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _MapShade extends StatelessWidget {
  final Color color;
  const _MapShade(this.color);
  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      // Nested filters gradually soften the map behind the readouts.
      for (final (start, blur) in const [
        (0.10, 1.0),
        (.18, 2.0),
        (.26, 4.0),
        (.34, 7.0),
      ])
        Align(
          alignment: Alignment.bottomCenter,
          child: FractionallySizedBox(
            heightFactor: 1 - start,
            widthFactor: 1,
            child: ClipRect(
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
      DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              for (final alpha in const [0.0, .36, .84, .98])
                color.withValues(alpha: alpha),
            ],
            stops: const [0, .14, .29, 1],
          ),
        ),
      ),
    ],
  );
}
