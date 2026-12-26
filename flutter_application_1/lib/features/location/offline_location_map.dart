// Paylaşılan konumu haritada gösterir.
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

/// Sokak ayrıntılı OpenStreetMap haritası. Karo alınamazsa (internet yok ve
/// önbellekte de yok) çevrimdışı haritaya döner.
class StreetLocationMap extends StatefulWidget {
  final double latitude;
  final double longitude;
  final DateTime expiresAt;
  final bool preview;

  /// Testler için; boşsa flutter_map'in önbellekli ağ sağlayıcısı kullanılır.
  final TileProvider? tileProvider;
  const StreetLocationMap({
    super.key,
    required this.latitude,
    required this.longitude,
    required this.expiresAt,
    this.preview = false,
    this.tileProvider,
  });
  @override
  State<StreetLocationMap> createState() => _StreetLocationMapState();
}

class _StreetLocationMapState extends State<StreetLocationMap> {
  final _map = MapController();
  bool _ready = false;
  bool _loaded = false;
  bool _offline = false;
  // Kullanıcı haritayı kaydırınca canlı konum ekranı geri çekmez.
  bool _follow = true;

  LatLng get _point => LatLng(widget.latitude, widget.longitude);

  @override
  void didUpdateWidget(StreetLocationMap old) {
    super.didUpdateWidget(old);
    final moved =
        old.latitude != widget.latitude || old.longitude != widget.longitude;
    if (moved && _follow && _ready && !_offline) {
      _map.move(_point, _map.camera.zoom);
    }
  }

  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_offline) {
      return OfflineLocationMap(
        key: ValueKey('${widget.latitude},${widget.longitude}'),
        latitude: widget.latitude,
        longitude: widget.longitude,
        expiresAt: widget.expiresAt,
        preview: widget.preview,
      );
    }
    return Stack(
      children: [
        FlutterMap(
          mapController: _map,
          options: MapOptions(
            initialCenter: _point,
            initialZoom: 16,
            minZoom: 2,
            maxZoom: 19,
            onMapReady: () => _ready = true,
            onPositionChanged: (_, hasGesture) {
              if (hasGesture && _follow) setState(() => _follow = false);
            },
          ),
          children: [
            // OSM karo kuralları: uygulamaya özgü User-Agent, görünür atıf,
            // yalnızca ekranda görünen karolar (toplu indirme yok).
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.melek.stargaleri',
              tileProvider: widget.tileProvider,
              tileBuilder: (_, child, tile) {
                if (tile.loadFinishedAt != null && !tile.loadError) {
                  _loaded = true;
                }
                return child;
              },
              errorTileCallback: (_, _, _) => scheduleMicrotask(() {
                if (mounted && !_loaded) setState(() => _offline = true);
              }),
            ),
            MarkerLayer(
              markers: [
                Marker(
                  point: _point,
                  width: 48,
                  height: 48,
                  alignment: Alignment.topCenter,
                  child: const Icon(
                    Icons.location_pin,
                    color: Colors.red,
                    size: 48,
                  ),
                ),
              ],
            ),
          ],
        ),
        Positioned(
          right: 0,
          bottom: 0,
          child: GestureDetector(
            onTap: () => launchUrl(
              Uri.parse('https://www.openstreetmap.org/copyright'),
              mode: LaunchMode.externalApplication,
            ).catchError((_) => false),
            child: const ColoredBox(
              color: Color(0xccffffff),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Text(
                  '© OpenStreetMap katkıcıları',
                  style: TextStyle(fontSize: 10, color: Colors.black87),
                ),
              ),
            ),
          ),
        ),
        if (!_follow)
          Positioned(
            right: 12,
            bottom: 32,
            child: FloatingActionButton.small(
              heroTag: null,
              tooltip: 'Konuma dön',
              onPressed: () {
                setState(() => _follow = true);
                _map.move(_point, _map.camera.zoom);
              },
              child: const Icon(Icons.my_location),
            ),
          ),
      ],
    );
  }
}

class OfflineLocationMap extends StatefulWidget {
  final double latitude;
  final double longitude;
  final DateTime expiresAt;

  /// Mesaj kartındaki küçük önizleme: açıklama satırları gösterilmez.
  final bool preview;
  const OfflineLocationMap({
    super.key,
    required this.latitude,
    required this.longitude,
    required this.expiresAt,
    this.preview = false,
  });
  @override
  State<OfflineLocationMap> createState() => _OfflineLocationMapState();
}

class _OfflineLocationMapState extends State<OfflineLocationMap> {
  static final Future<Map<String, dynamic>> _data = rootBundle
      .loadString('assets/maps/world.json')
      .then((text) => jsonDecode(text) as Map<String, dynamic>);
  Timer? _timer;
  @override
  void initState() {
    super.initState();
    final remaining = widget.expiresAt.difference(DateTime.now());
    _timer = Timer(remaining.isNegative ? Duration.zero : remaining, () {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.expiresAt.isAfter(DateTime.now())) {
      return const Center(child: Text('Konum paylaşımı sona erdi'));
    }
    return FutureBuilder<Map<String, dynamic>>(
      future: _data,
      builder: (_, snapshot) {
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final data = snapshot.data!;
        return Column(
          children: [
            if (!widget.preview) const Padding(
              padding: EdgeInsets.all(8),
              child: Text(
                'Çevrimdışı harita • Sokak ayrıntısı yok',
                style: TextStyle(fontSize: 12),
              ),
            ),
            Expanded(
              child: FlutterMap(
                options: MapOptions(
                  initialCenter: LatLng(widget.latitude, widget.longitude),
                  initialZoom: 5,
                  minZoom: 2,
                  maxZoom: 12,
                  backgroundColor: const Color(0xffc3e0ee),
                ),
                children: [
                  PolygonLayer(
                    polygons: [
                      for (final ring in data['polygons'] as List)
                        Polygon(
                          points: [
                            for (final point in ring as List)
                              LatLng(
                                (point[1] as num).toDouble(),
                                (point[0] as num).toDouble(),
                              ),
                          ],
                          color: const Color(0xffe4e9d9),
                          borderColor: const Color(0xff929d87),
                          borderStrokeWidth: 1,
                        ),
                    ],
                  ),
                  MarkerLayer(
                    markers: [
                      for (final city in data['cities'] as List)
                        Marker(
                          point: LatLng(
                            (city['point'][1] as num).toDouble(),
                            (city['point'][0] as num).toDouble(),
                          ),
                          width: 100,
                          height: 22,
                          child: Text(
                            city['name'] as String,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 10,
                              color: Colors.black87,
                            ),
                          ),
                        ),
                      Marker(
                        point: LatLng(widget.latitude, widget.longitude),
                        width: 48,
                        height: 48,
                        alignment: Alignment.topCenter,
                        child: const Icon(
                          Icons.location_pin,
                          color: Colors.red,
                          size: 48,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (!widget.preview) const Text(
              'Harita: Natural Earth · Konum dış servise gönderilmez',
              style: TextStyle(fontSize: 10),
            ),
          ],
        );
      },
    );
  }
}
