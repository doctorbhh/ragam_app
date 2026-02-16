import 'dart:async';
import 'package:flutter/material.dart';
import '../../services/lyrics_service.dart';
import '../theme/glass_theme.dart';

/// Custom search delegate for lyrics search - opens as separate route
/// Uses debouncing and optimized scaffold for smooth keyboard animation
class LyricsSearchDelegate extends SearchDelegate<LyricsResult?> {
  final String trackName;
  final String artistName;
  final LyricsService _lyricsService = LyricsService();

  // Debounce timer to prevent excessive API calls
  Timer? _debounceTimer;
  List<LyricsResult> _cachedResults = [];
  String _lastQuery = '';
  bool _isSearching = false;

  LyricsSearchDelegate({
    required this.trackName,
    required this.artistName,
  }) : super(
          searchFieldLabel: 'Search lyrics...',
          keyboardType: TextInputType.text,
          textInputAction: TextInputAction.search,
        );

  @override
  ThemeData appBarTheme(BuildContext context) {
    final theme = Theme.of(context);
    return theme.copyWith(
      // Key: Prevent scaffold from resizing when keyboard appears
      scaffoldBackgroundColor: Colors.grey[900],
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.grey[900],
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      inputDecorationTheme: InputDecorationTheme(
        hintStyle: TextStyle(color: Colors.grey[500]),
        border: InputBorder.none,
      ),
      textTheme: const TextTheme(
        titleLarge: TextStyle(color: Colors.white, fontSize: 18),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: GlassTheme.primaryColor,
        selectionColor: GlassTheme.primaryColor.withOpacity(0.3),
        selectionHandleColor: GlassTheme.primaryColor,
      ),
    );
  }

  @override
  List<Widget>? buildActions(BuildContext context) {
    return [
      if (query.isNotEmpty)
        IconButton(
          onPressed: () {
            query = '';
            _cachedResults = [];
          },
          icon: const Icon(Icons.close, color: Colors.white),
          tooltip: 'Clear',
        ),
    ];
  }

  @override
  Widget? buildLeading(BuildContext context) {
    return IconButton(
      onPressed: () {
        _debounceTimer?.cancel();
        close(context, null);
      },
      icon: const Icon(Icons.arrow_back, color: Colors.white),
      tooltip: 'Back',
    );
  }

  @override
  Widget buildResults(BuildContext context) {
    // Use cached results if available for same query
    if (query == _lastQuery && _cachedResults.isNotEmpty) {
      return _buildResultsList(context);
    }

    return FutureBuilder<List<LyricsResult>>(
      future: _lyricsService.searchLyrics(query),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return _buildLoadingState();
        }

        if (!snapshot.hasData || snapshot.data!.isEmpty) {
          return _buildEmptyState('No results found');
        }

        _cachedResults = snapshot.data!;
        _lastQuery = query;
        return _buildResultsList(context);
      },
    );
  }

  @override
  Widget buildSuggestions(BuildContext context) {
    if (query.isEmpty) {
      return _buildInitialState();
    }

    // Return cached results immediately if we have them
    if (query == _lastQuery && _cachedResults.isNotEmpty) {
      return _buildResultsList(context);
    }

    // Use StatefulBuilder to handle debounced search
    return StatefulBuilder(
      builder: (context, setState) {
        // Cancel previous timer
        _debounceTimer?.cancel();

        // Start new debounce timer (300ms delay)
        _debounceTimer = Timer(const Duration(milliseconds: 300), () async {
          if (query.isNotEmpty && query != _lastQuery) {
            setState(() => _isSearching = true);

            final results = await _lyricsService.searchLyrics(query);

            if (context.mounted) {
              setState(() {
                _cachedResults = results;
                _lastQuery = query;
                _isSearching = false;
              });
            }
          }
        });

        // Show loading or cached results
        if (_isSearching) {
          return _buildLoadingState();
        }

        if (_cachedResults.isEmpty) {
          return _buildLoadingState();
        }

        return _buildResultsList(context);
      },
    );
  }

  Widget _buildInitialState() {
    return Container(
      color: Colors.grey[900],
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.search, size: 64, color: Colors.grey[600]),
            const SizedBox(height: 16),
            Text(
              'Search for "$trackName"',
              style: TextStyle(color: Colors.grey[500], fontSize: 16),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Press Enter to search',
              style: TextStyle(color: Colors.grey[600], fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLoadingState() {
    return Container(
      color: Colors.grey[900],
      child: const Center(
        child: CircularProgressIndicator(color: Colors.white),
      ),
    );
  }

  Widget _buildEmptyState(String message) {
    return Container(
      color: Colors.grey[900],
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.search_off, size: 64, color: Colors.grey[600]),
            const SizedBox(height: 16),
            Text(
              message,
              style: TextStyle(color: Colors.grey[500], fontSize: 16),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildResultsList(BuildContext context) {
    return Container(
      color: Colors.grey[900],
      child: ListView.builder(
        // Use physics that feel snappy
        physics: const BouncingScrollPhysics(),
        itemCount: _cachedResults.length,
        itemBuilder: (context, index) {
          final result = _cachedResults[index];
          return ListTile(
            title: Text(
              result.trackName ?? 'Unknown',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w500,
              ),
            ),
            subtitle: Text(
              result.artistName ?? '',
              style: TextStyle(color: Colors.grey[500]),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (result.isSynced)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: GlassTheme.primaryColor,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Text(
                      'SYNCED',
                      style: TextStyle(fontSize: 10, color: Colors.white),
                    ),
                  ),
                IconButton(
                  onPressed: () => _showLyricsPreview(context, result),
                  icon:
                      Icon(Icons.visibility, color: Colors.grey[400], size: 20),
                  tooltip: 'Preview',
                ),
              ],
            ),
            onTap: () => close(context, result),
          );
        },
      ),
    );
  }

  void _showLyricsPreview(BuildContext context, LyricsResult result) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.grey[850],
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              result.trackName ?? 'Unknown',
              style: const TextStyle(color: Colors.white, fontSize: 16),
            ),
            Text(
              result.artistName ?? '',
              style: TextStyle(color: Colors.grey[500], fontSize: 12),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Icon(
                  result.isSynced ? Icons.check_circle : Icons.circle_outlined,
                  size: 14,
                  color: result.isSynced ? Colors.greenAccent : Colors.grey,
                ),
                const SizedBox(width: 4),
                Text(
                  result.isSynced ? 'Synced Lyrics' : 'Plain Lyrics',
                  style: TextStyle(
                    color:
                        result.isSynced ? Colors.greenAccent : Colors.grey[500],
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ],
        ),
        content: SizedBox(
          width: double.maxFinite,
          height: 300,
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            child: Text(
              result.lyrics,
              style: TextStyle(color: Colors.grey[300], height: 1.6),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              close(context, result);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: GlassTheme.primaryColor,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: const Text('Use'),
          ),
        ],
      ),
    );
  }
}
