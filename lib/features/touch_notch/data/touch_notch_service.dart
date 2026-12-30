import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/touch_notch_models.dart';

class TouchNotchService {
  TouchNotchService(this._preferences);

  final SharedPreferences _preferences;
  static const _eventsKey = 'clipflow.touch_notch.events.v1';
  static const _notesKey = 'clipflow.touch_notch.notes.v1';
  static const _windowChannel = MethodChannel('clipflow/window');
  void Function(Map<String, dynamic>)? _mediaStateListener;

  void setMediaStateListener(void Function(Map<String, dynamic>) listener) {
    _mediaStateListener = listener;
    _windowChannel.setMethodCallHandler((call) async {
      if (call.method == 'onMediaStateChanged') {
        if (call.arguments is Map) {
          final map = Map<String, dynamic>.from(call.arguments as Map);
          _mediaStateListener?.call(map);
        }
      }
    });
  }

  Future<Map<String, dynamic>?> getMediaState() async {
    if (!Platform.isMacOS) return null;
    try {
      final res = await _windowChannel.invokeMethod<dynamic>('getMediaState');
      if (res is Map) {
        return Map<String, dynamic>.from(res);
      }
    } on Object {
      // Return null on failure
    }
    return null;
  }

  Future<NotchScreenInfo> getNotchInfo() async {
    if (!Platform.isMacOS) return const NotchScreenInfo();
    try {
      final res = await _windowChannel.invokeMethod<dynamic>('getNotchInfo');
      if (res is Map) {
        final map = Map<String, dynamic>.from(res);
        return NotchScreenInfo(
          hasNotch: map['hasNotch'] as bool? ?? false,
          topInset: (map['topInset'] as num?)?.toDouble() ?? 0.0,
          physicalNotchWidth:
              (map['physicalNotchWidth'] as num?)?.toDouble() ?? 0.0,
          screenWidth: (map['width'] as num?)?.toDouble() ?? 1800.0,
          screenHeight: (map['height'] as num?)?.toDouble() ?? 1169.0,
        );
      }
    } on Object {
      // Fallback to default
    }
    return const NotchScreenInfo();
  }

  // --- Music & Media ---
  List<MusicTrack> getSampleTracks() {
    return [
      const MusicTrack(
        id: 'track-1',
        title: 'The Fate of Ophelia',
        artist: 'Taylor Swift',
        album: 'The Life of a Poet',
        durationSeconds: 208,
        positionSeconds: 0,
        isPlaying: false,
        source: 'spotify',
        hasMedia: false,
      ),
      const MusicTrack(
        id: 'track-2',
        title: 'Midnight Rain',
        artist: 'Taylor Swift',
        album: 'Midnights',
        durationSeconds: 174,
        positionSeconds: 0,
        isPlaying: false,
        source: 'spotify',
        hasMedia: false,
      ),
      const MusicTrack(
        id: 'track-3',
        title: 'Starboy',
        artist: 'The Weeknd, Daft Punk',
        album: 'Starboy',
        durationSeconds: 230,
        positionSeconds: 0,
        isPlaying: false,
        source: 'spotify',
        hasMedia: false,
      ),
    ];
  }

  Future<void> sendMediaKey(String action, {double? position}) async {
    if (!Platform.isMacOS) return;
    try {
      if (position != null) {
        await _windowChannel.invokeMethod('mediaControl', {
          'action': action,
          'position': position,
        });
      } else {
        await _windowChannel.invokeMethod('mediaControl', action);
      }
    } on Object {
      // Graceful fallback
    }
  }

  Future<void> openMediaApp(String app) async {
    if (!Platform.isMacOS) return;
    try {
      await _windowChannel.invokeMethod('openMediaApp', app);
    } on Object {
      // Graceful fallback
    }
  }

  // --- Events ---
  List<NotchCalendarEvent> loadEvents() {
    final raw = _preferences.getString(_eventsKey);
    if (raw == null || raw.isEmpty) {
      final now = DateTime.now();
      return [
        NotchCalendarEvent(
          id: 'ev-1',
          title: 'Họp nhóm thiết kế',
          timeString: '09:30',
          colorHex: '#F56300',
          date: now,
        ),
        NotchCalendarEvent(
          id: 'ev-2',
          title: 'Review PR OneNotch',
          timeString: '15:00',
          colorHex: '#3E7EFF',
          date: now,
        ),
        NotchCalendarEvent(
          id: 'ev-3',
          title: 'Đồng bộ dữ liệu Clipboard',
          timeString: '17:30',
          colorHex: '#00CA75',
          date: now,
        ),
      ];
    }

    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((item) =>
              NotchCalendarEvent.fromJson(item as Map<String, dynamic>))
          .toList();
    } on Object {
      return [];
    }
  }

  Future<void> saveEvents(List<NotchCalendarEvent> events) async {
    final raw = jsonEncode(events.map((e) => e.toJson()).toList());
    await _preferences.setString(_eventsKey, raw);
  }

  // --- Quick Notes ---
  List<TouchNote> loadNotes() {
    final raw = _preferences.getString(_notesKey);
    if (raw == null || raw.isEmpty) {
      return [
        TouchNote(
          id: 'note-1',
          text: 'Ghi chú nhanh trên Notch: Liếc lên là thấy, bấm là dán ✨',
          createdAt: DateTime.now().subtract(const Duration(hours: 2)),
          colorHex: '#5F78FF',
          isPinned: true,
        ),
      ];
    }

    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((item) => TouchNote.fromJson(item as Map<String, dynamic>))
          .toList();
    } on Object {
      return [];
    }
  }

  Future<void> saveNotes(List<TouchNote> notes) async {
    final raw = jsonEncode(notes.map((n) => n.toJson()).toList());
    await _preferences.setString(_notesKey, raw);
  }
}
