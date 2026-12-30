import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:login_firebase/models/trip.dart';

void main() {
  Fix sample(double lng, int seconds, {double accuracy = 8}) =>
      Fix(LatLng(0, lng), DateTime.utc(2026, 1, 1, 0, 0, seconds), accuracy);
  test('Jarak menjumlahkan segmen, waktu mengikuti titik GPS', () {
    final t = Trip()
      ..add(sample(0, 0))
      ..add(sample(0.001, 10))
      ..add(sample(0, 20));
    expect(t.meters, closeTo(222.4, 1));
    expect(t.elapsed, const Duration(seconds: 20));
  });
  test('Abaikan drift, titik lawas, akurasi buruk dan loncatan', () {
    final t = Trip()..add(sample(0, 0));
    expect(t.add(sample(0.00001, 2)), isFalse);
    expect(t.add(sample(0.001, 0)), isFalse);
    expect(t.add(sample(0.001, 10, accuracy: 50)), isFalse);
    expect(t.add(sample(1, 10)), isFalse);
    expect(t.fixes, hasLength(1));
  });
  test(
    'File rute dipisah per UID dan dapat dipulihkan setelah baris terputus',
    () async {
      final dir = await Directory.systemTemp.createTemp();
      addTearDown(() => dir.delete(recursive: true));
      final db = TripStore(dir, 'u1');
      await db.history();
      final f = db.newFile();
      await db.append(f, sample(0, 0));
      await db.append(f, sample(0.001, 10));
      await f.writeAsString('[0,', mode: FileMode.append);
      expect(await TripStore(dir, 'u2').history(), isEmpty);
      final reopened = TripStore(dir, 'u1');
      final trip = await reopened.read((await reopened.history()).single);
      expect(trip.fixes, hasLength(2));
      expect(trip.meters, closeTo(111.2, 1));
    },
  );
}
