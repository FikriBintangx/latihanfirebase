import 'dart:convert';
import 'dart:io';

import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

class Fix {
  final LatLng point;
  final DateTime time;
  final double accuracy;
  const Fix(this.point, this.time, this.accuracy);
  String encode() => jsonEncode([
    point.latitude,
    point.longitude,
    time.millisecondsSinceEpoch,
    accuracy,
  ]);
  factory Fix.decode(String line) {
    final v = jsonDecode(line) as List;
    return Fix(
      LatLng((v[0] as num).toDouble(), (v[1] as num).toDouble()),
      DateTime.fromMillisecondsSinceEpoch(v[2] as int),
      (v[3] as num).toDouble(),
    );
  }
}

class Trip {
  final List<Fix> fixes = [];
  double meters = 0;
  Duration get elapsed => fixes.length < 2
      ? Duration.zero
      : fixes.last.time.difference(fixes.first.time);
  bool add(Fix fix) {
    if (!fix.accuracy.isFinite || fix.accuracy < 0 || fix.accuracy > 40) {
      return false;
    }
    if (fixes.isNotEmpty) {
      final prev = fixes.last;
      final seconds = fix.time.difference(prev.time).inMilliseconds / 1000;
      if (seconds <= 0) return false;
      final d = Geolocator.distanceBetween(
        prev.point.latitude,
        prev.point.longitude,
        fix.point.latitude,
        fix.point.longitude,
      );
      if (d < 5 || d / seconds > 70) return false;
      meters += d;
    }
    fixes.add(fix);
    return true;
  }
}

class TripStore {
  final Directory directory;
  TripStore(Directory root, String uid)
    : directory = Directory(
        '${root.path}/trips/${base64Url.encode(utf8.encode(uid))}',
      );

  Future<List<File>> history() async {
    await directory.create(recursive: true);
    final files = await directory
        .list()
        .where((e) => e is File && e.path.endsWith('.jsonl'))
        .cast<File>()
        .toList();
    return files..sort((a, b) => b.path.compareTo(a.path));
  }

  File newFile() =>
      File('${directory.path}/${DateTime.now().millisecondsSinceEpoch}.jsonl');
  Future<void> append(File file, Fix fix) async {
    await file.writeAsString(
      '${fix.encode()}\n',
      mode: FileMode.append,
      flush: true,
    );
  }

  Future<Trip> read(File file) async {
    final trip = Trip();
    for (final line in await file.readAsLines()) {
      try {
        trip.add(Fix.decode(line));
      } on FormatException {
        continue;
      }
    }
    return trip;
  }
}
