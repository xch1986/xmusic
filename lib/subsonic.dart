import 'dart:convert';
import 'dart:math';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'lyrics.dart';

class SubsonicException implements Exception {
  SubsonicException(this.message);
  final String message;
  @override
  String toString() => message;
}

class Album {
  const Album({
    required this.id,
    required this.name,
    required this.artist,
    this.coverArt,
    this.songCount,
    this.year,
    this.starred = false,
  });

  final String id;
  final String name;
  final String artist;
  final String? coverArt;
  final int? songCount;
  final int? year;
  final bool starred;

  factory Album.fromJson(Map<String, dynamic> j) => Album(
        id: j['id'].toString(),
        name: (j['name'] ?? j['title'] ?? '').toString(),
        artist: (j['artist'] ?? '').toString(),
        coverArt: j['coverArt']?.toString(),
        songCount: (j['songCount'] as num?)?.toInt(),
        year: (j['year'] as num?)?.toInt(),
        starred: j['starred'] != null,
      );
}

class Artist {
  const Artist({
    required this.id,
    required this.name,
    this.albumCount,
    this.coverArt,
  });

  final String id;
  final String name;
  final int? albumCount;
  final String? coverArt;

  factory Artist.fromJson(Map<String, dynamic> j) => Artist(
        id: j['id'].toString(),
        name: (j['name'] ?? '').toString(),
        albumCount: (j['albumCount'] as num?)?.toInt(),
        coverArt: j['coverArt']?.toString(),
      );
}

class Playlist {
  const Playlist({
    required this.id,
    required this.name,
    this.songCount,
    this.coverArt,
    this.comment,
  });

  final String id;
  final String name;
  final int? songCount;
  final String? coverArt;
  final String? comment;

  factory Playlist.fromJson(Map<String, dynamic> j) => Playlist(
        id: j['id'].toString(),
        name: (j['name'] ?? '').toString(),
        songCount: (j['songCount'] as num?)?.toInt(),
        coverArt: j['coverArt']?.toString(),
        comment: j['comment']?.toString(),
      );
}

class Song {
  const Song({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    this.albumId,
    this.durationSec,
    this.coverArt,
    this.starred = false,
    this.coverUrl,
    this.streamUrl,
    this.fromExternal = false,
    this.externalSource,
    this.lrcUrl,
    this.year,
  });

  final String id;
  final String title;
  final String artist;
  final String album;
  final String? albumId;
  final int? durationSec;
  final String? coverArt;
  final bool starred;
  /// Direct cover image URL (external songs). Takes priority over [coverArt].
  final String? coverUrl;
  /// Direct stream URL (external songs). Takes priority over server stream.
  final String? streamUrl;
  final bool fromExternal;
  final String? externalSource;
  /// 外源歌曲自带歌词直链（如 LX/meting 的 lrc 接口），有则播放页直接用，不再走通用歌词查询。
  final String? lrcUrl;
  /// 发行年份（1995 前视为老歌，用于过滤；缺失为 null 不参与过滤）。
  final int? year;

  factory Song.fromJson(Map<String, dynamic> j) => Song(
        id: j['id'].toString(),
        title: (j['title'] ?? '').toString(),
        artist: (j['artist'] ?? '').toString(),
        album: (j['album'] ?? '').toString(),
        albumId: j['albumId']?.toString(),
        durationSec: (j['duration'] as num?)?.toInt(),
        coverArt: j['coverArt']?.toString(),
        starred: j['starred'] != null,
        year: (j['year'] as num?)?.toInt(),
      );
}

class SearchResults {
  const SearchResults({this.songs = const [], this.albums = const [], this.artists = const []});
  final List<Song> songs;
  final List<Album> albums;
  final List<Artist> artists;
}

/// Subsonic / OpenSubsonic client (works with Navidrome).
class SubsonicClient {
  SubsonicClient({
    required String baseUrl,
    required this.username,
    required this.salt,
    required this.token,
  }) : baseUrl = baseUrl.replaceAll(RegExp(r'/+$'), '') {
    // 启动即解析 A 记录并缓存，供原生播放/封面 URL 使用（绕开 AAAA/IPv6 黑洞）。
    prepareIpv4();
  }

  final String baseUrl;
  final String username;
  final String salt;
  final String token;

  /// NAS 专用 HTTP 客户端：强制 IPv4 连接，绕开域名 AAAA/IPv6 黑洞。
  /// 2026-12-02 根因：5G 默认 DNS 返回 AAAA 后手机优先走不通的 IPv6，
  /// Subsonic getPlaylists 报 Connection refused errno=111。
  http.Client? _nasHttp;
  http.Client get _nasHttpOrCreate {
    _nasHttp ??= IOClient(HttpClient()..connectionFactory = _connectIpv4);
    return _nasHttp!;
  }

  /// 缓存的 A 记录（IPv4 字面量）：供 streamUrl/coverUrl 生成 IP URL，
  /// 让原生播放器与图片组件也绕开系统 DNS 的 AAAA 陷阱。
  String? _ipv4Host;

  /// 解析域名 A 记录：阿里 DoH 优先，系统 IPv4 DNS 兜底；已是 IP 则原样返回。
  static Future<InternetAddress?> _resolveA(String host) async {
    final direct = InternetAddress.tryParse(host);
    if (direct != null) return direct;
    try {
      final r = await http
          .get(Uri.parse('https://dns.alidns.com/resolve?name=$host&type=A'))
          .timeout(const Duration(seconds: 6));
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      for (final a in ((j['Answer'] as List?) ?? const [])) {
        if ((a['type'] as num?)?.toInt() == 1) {
          final ip = InternetAddress.tryParse((a['data'] ?? '').toString());
          if (ip != null && ip.type == InternetAddressType.IPv4) return ip;
        }
      }
    } catch (_) {}
    try {
      final list = await InternetAddress.lookup(host,
          type: InternetAddressType.IPv4);
      if (list.isNotEmpty) return list.first;
    } catch (_) {}
    return null;
  }

  /// HttpClient.connectionFactory：所有 NAS 连接只解析 A 记录。
  static Future<ConnectionTask<Socket>> _connectIpv4(
      Uri url, String? proxyHost, int? proxyPort) async {
    final ip = await _resolveA(url.host);
    if (ip == null) {
      throw SocketException('IPv4 解析失败：${url.host}');
    }
    return Socket.startConnect(ip, url.port);
  }

  /// 缓存 NAS 域名的 IPv4 字面量；失败则保持 null（URL 回退到域名）。
  Future<void> prepareIpv4() async {
    final host = Uri.parse(baseUrl).host;
    if (host.isEmpty) return;
    final ip = await _resolveA(host);
    if (ip != null) _ipv4Host = ip.address;
  }

  static String makeToken(String password, String salt) =>
      md5.convert(utf8.encode(password + salt)).toString();

  static String randomSalt([int length = 12]) {
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final rnd = Random.secure();
    return List.generate(length, (_) => chars[rnd.nextInt(chars.length)])
        .join();
  }

  Uri _uri(String method, [Map<String, String> extra = const {}]) {
    var base = Uri.parse(baseUrl);
    final ip = _ipv4Host;
    if (ip != null && base.scheme == 'http' &&
        InternetAddress.tryParse(base.host) == null) {
      base = base.replace(host: ip);
    }
    return Uri.parse('$base/rest/$method').replace(queryParameters: {
      'u': username,
      't': token,
      's': salt,
      'v': '1.16.1',
      'c': 'my_stream_player',
      'f': 'json',
      ...extra,
    });
  }

  /// 安全 GET：手动处理 3xx，绕开服务端“307 丢路径”造成的重定向死循环。
  /// Location 为裸域名（无路径）时补回原请求路径+查询；自环/超次抛可诊断错误。
  Future<http.Response> _getSafe(Uri uri) async {
    var current = uri;
    for (var i = 0; i < 5; i++) {
      // 用 Request 级 followRedirects=false 关掉自动跟随（package:http
      // 的 BaseRequest 支持；HttpClient 本身没有该 setter）。
      final req = http.Request("GET", current)..followRedirects = false;
      final streamed = await _nasHttpOrCreate
          .send(req)
          .timeout(const Duration(seconds: 15));
      final res = await http.Response.fromStream(streamed)
          .timeout(const Duration(seconds: 15));
      final code = res.statusCode;
      if (code != 301 && code != 302 && code != 303 &&
          code != 307 && code != 308) {
        return res;
      }
      final loc = res.headers['location'];
      if (loc == null || loc.isEmpty) {
        throw SubsonicException('重定向 $code 缺少 Location: $current');
      }
      var next = current.resolve(loc);
      // 服务端把路径跳丢了：补回原路径与查询，避免落到 Web UI 根
      if ((next.path.isEmpty || next.path == '/') &&
          current.path.isNotEmpty && current.path != '/') {
        next = next.replace(path: current.path, query: current.query);
      }
      if (next == current) {
        throw SubsonicException('服务端重定向自环：$current → $loc');
      }
      current = next;
    }
    throw SubsonicException('重定向超过 5 次，最后: $current');
  }

  Future<Map<String, dynamic>> _get(String method,
      [Map<String, String> extra = const {}]) async {
    final res = await _getSafe(_uri(method, extra));
    if (res.statusCode != 200) {
      throw SubsonicException('HTTP ${res.statusCode}');
    }
    final body = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    final root = body['subsonic-response'] as Map<String, dynamic>;
    if (root['status'] != 'ok') {
      final err = root['error'] as Map<String, dynamic>?;
      throw SubsonicException((err?['message'] ?? 'Unknown error').toString());
    }
    return root;
  }

  Future<void> ping() => _get('ping');

  // ---- 专辑列表 ----
  Future<List<Album>> albumList({
    String type = 'newest',
    int size = 60,
    int offset = 0,
  }) async {
    final root = await _get('getAlbumList2', {
      'type': type,
      'size': '$size',
      'offset': '$offset',
    });
    final list = (root['albumList2']?['album'] as List?) ?? const [];
    return list.map((e) => Album.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<List<Album>> newestAlbums({int size = 30}) =>
      albumList(type: 'newest', size: size);

  Future<List<Album>> recentAlbums({int size = 30}) =>
      albumList(type: 'recent', size: size);

  Future<List<Album>> frequentAlbums({int size = 30}) =>
      albumList(type: 'frequent', size: size);

  Future<List<Album>> randomAlbums({int size = 30}) =>
      albumList(type: 'random', size: size);

  // ---- 歌手 ----
  Future<List<Artist>> artists() async {
    final root = await _get('getArtists');
    final indexes = (root['artists']?['index'] as List?) ?? const [];
    final out = <Artist>[];
    for (final idx in indexes) {
      final list = (idx['artist'] as List?) ?? const [];
      for (final a in list) {
        out.add(Artist.fromJson(a as Map<String, dynamic>));
      }
    }
    return out;
  }

  Future<List<Album>> artistAlbums(String artistId) async {
    final root = await _get('getArtist', {'id': artistId});
    final list = (root['artist']?['album'] as List?) ?? const [];
    return list.map((e) => Album.fromJson(e as Map<String, dynamic>)).toList();
  }

  // ---- 歌单 ----
  Future<List<Playlist>> playlists() async {
    final root = await _get('getPlaylists');
    final list = (root['playlists']?['playlist'] as List?) ?? const [];
    return list.map((e) => Playlist.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<List<Song>> playlistSongs(String playlistId) async {
    final root = await _get('getPlaylist', {'id': playlistId});
    final raw = root['playlist']?['entry'];
    final list = raw is List ? raw : (raw is Map ? [raw] : const []);
    return list.map((e) => Song.fromJson(e as Map<String, dynamic>)).toList();
  }

  // ---- 专辑歌曲 ----
  Future<List<Song>> albumSongs(String albumId) async {
    final root = await _get('getAlbum', {'id': albumId});
    final list = (root['album']?['song'] as List?) ?? const [];
    return list.map((e) => Song.fromJson(e as Map<String, dynamic>)).toList();
  }

  // ---- 搜索 ----
  Future<SearchResults> search(String query, {int count = 30}) async {
    if (query.trim().isEmpty) return const SearchResults();
    final root = await _get('search3', {
      'query': query.trim(),
      'songCount': '$count',
      'albumCount': '$count',
      'artistCount': '$count',
    });
    final sr = (root['searchResult3'] as Map<String, dynamic>?) ?? const {};
    final songs = ((sr['song'] as List?) ?? const [])
        .map((e) => Song.fromJson(e as Map<String, dynamic>))
        .toList();
    final albums = ((sr['album'] as List?) ?? const [])
        .map((e) => Album.fromJson(e as Map<String, dynamic>))
        .toList();
    final artists = ((sr['artist'] as List?) ?? const [])
        .map((e) => Artist.fromJson(e as Map<String, dynamic>))
        .toList();
    return SearchResults(songs: songs, albums: albums, artists: artists);
  }

  /// 歌手页：按歌手名直接查该歌手的歌曲（歌单优先于专辑列表）。
  Future<List<Song>> artistSongs(String artistName, {int count = 500}) async {
    if (artistName.trim().isEmpty) return const [];
    final root = await _get('search3', {
      'query': artistName.trim(),
      'songCount': '$count',
      'albumCount': '0',
      'artistCount': '0',
    });
    final sr = (root['searchResult3'] as Map<String, dynamic>?) ?? const {};
    return ((sr['song'] as List?) ?? const [])
        .map((e) => Song.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  // ---- 随机/收藏 ----
  Future<List<Song>> randomSongs({int size = 50}) async {
    final root = await _get('getRandomSongs', {'size': '$size'});
    final list = (root['randomSongs']?['song'] as List?) ?? const [];
    return list.map((e) => Song.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<List<Song>> starredSongs() async {
    final root = await _get('getStarred2');
    final list = (root['starred2']?['song'] as List?) ?? const [];
    return list.map((e) => Song.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<List<Album>> starredAlbums() async {
    final root = await _get('getStarred2');
    final list = (root['starred2']?['album'] as List?) ?? const [];
    return list.map((e) => Album.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<void> starSong(String id) => _get('star', {'id': id});
  Future<void> unstarSong(String id) => _get('unstar', {'id': id});

  Future<void> addToPlaylist(String playlistId, String songId) =>
      _get('updatePlaylist', {'playlistId': playlistId, 'songIdToAdd': songId});

  // ---- 播放/封面/歌词 ----
  Uri streamUrl(String songId) => _uri('stream', {'id': songId});

  Uri? coverUrl(String? coverId, {int size = 600}) {
    if (coverId == null || coverId.isEmpty) return null;
    return _uri('getCoverArt', {'id': coverId, 'size': '$size'});
  }

  /// Tries OpenSubsonic `getLyricsBySongId` first, then classic `getLyrics`.
  Future<Lyrics?> lyricsFor(Song song) async {
    try {
      final root = await _get('getLyricsBySongId', {'id': song.id});
      final list = (root['lyricsList']?['structuredLyrics'] as List?) ?? const [];
      if (list.isNotEmpty) {
        final maps = list.cast<Map<String, dynamic>>();
        final pick = maps.firstWhere(
          (m) => m['synced'] == true,
          orElse: () => maps.first,
        );
        final synced = pick['synced'] == true;
        final lines = ((pick['line'] as List?) ?? const [])
            .cast<Map<String, dynamic>>()
            .map((l) => LyricLine(
                  Duration(milliseconds: (l['start'] as num?)?.toInt() ?? 0),
                  (l['value'] ?? '').toString(),
                ))
            .toList();
        if (lines.isNotEmpty) return Lyrics(lines, synced: synced);
      }
    } catch (_) {
      // Server may not support the OpenSubsonic endpoint; fall through.
    }

    try {
      final root = await _get('getLyrics', {
        'artist': song.artist,
        'title': song.title,
      });
      final text = root['lyrics']?['value']?.toString() ?? '';
      if (text.trim().isNotEmpty) return Lyrics.fromLrc(text);
    } catch (_) {}

    return null;
  }
}
