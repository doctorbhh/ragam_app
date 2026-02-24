import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

/// Represents a saved playlist or album in the user's local library
class SavedLibraryItem {
  final String id;
  final String name;
  final String type; // 'Playlist' or 'Album'
  final String? imageUrl;
  final String? owner;
  final DateTime savedAt;
  final List<Map<String, dynamic>>? tracks;

  SavedLibraryItem({
    required this.id,
    required this.name,
    required this.type,
    this.imageUrl,
    this.owner,
    DateTime? savedAt,
    this.tracks,
  }) : savedAt = savedAt ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'type': type,
        'imageUrl': imageUrl,
        'owner': owner,
        'savedAt': savedAt.toIso8601String(),
        'tracks': tracks,
      };

  factory SavedLibraryItem.fromJson(Map<String, dynamic> json) {
    return SavedLibraryItem(
      id: json['id'] ?? '',
      name: json['name'] ?? 'Unknown',
      type: json['type'] ?? 'Playlist',
      imageUrl: json['imageUrl'],
      owner: json['owner'],
      savedAt: json['savedAt'] != null
          ? DateTime.tryParse(json['savedAt']) ?? DateTime.now()
          : DateTime.now(),
      tracks: json['tracks'] != null
          ? List<Map<String, dynamic>>.from(json['tracks'])
          : null,
    );
  }
}

/// Service for persisting saved playlists and albums locally
class LibraryService {
  static const String _storageKey = 'saved_library_items';
  static final LibraryService _instance = LibraryService._internal();
  factory LibraryService() => _instance;
  LibraryService._internal();

  List<SavedLibraryItem> _items = [];
  bool _initialized = false;

  /// Initialize — load saved items from SharedPreferences
  Future<void> init() async {
    if (_initialized) return;
    final prefs = await SharedPreferences.getInstance();
    final jsonStr = prefs.getString(_storageKey);
    if (jsonStr != null) {
      try {
        final List<dynamic> jsonList = jsonDecode(jsonStr);
        _items = jsonList
            .map((e) => SavedLibraryItem.fromJson(e as Map<String, dynamic>))
            .toList();
      } catch (e) {
        print('⚠️ Error loading library: $e');
        _items = [];
      }
    }
    _initialized = true;
  }

  /// Save to disk
  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    final jsonStr = jsonEncode(_items.map((e) => e.toJson()).toList());
    await prefs.setString(_storageKey, jsonStr);
  }

  /// Get all saved items
  List<SavedLibraryItem> get items => List.unmodifiable(_items);

  /// Get saved playlists only
  List<SavedLibraryItem> get playlists =>
      _items.where((i) => i.type == 'Playlist').toList();

  /// Get saved albums only
  List<SavedLibraryItem> get albums =>
      _items.where((i) => i.type == 'Album').toList();

  /// Check if an item is saved
  bool isSaved(String id) => _items.any((i) => i.id == id);

  /// Get a specific saved item
  SavedLibraryItem? getItem(String id) {
    try {
      return _items.firstWhere((i) => i.id == id);
    } catch (_) {
      return null;
    }
  }

  /// Save a playlist or album
  Future<void> save(SavedLibraryItem item) async {
    // Don't duplicate
    if (isSaved(item.id)) return;
    _items.insert(0, item); // Add to top
    await _persist();
  }

  /// Remove a saved item
  Future<void> remove(String id) async {
    _items.removeWhere((i) => i.id == id);
    await _persist();
  }

  /// Toggle save/unsave and return new state
  Future<bool> toggle(SavedLibraryItem item) async {
    if (isSaved(item.id)) {
      await remove(item.id);
      return false;
    } else {
      await save(item);
      return true;
    }
  }
}

/// Global singleton
final libraryService = LibraryService();
