import 'package:flutter/material.dart';
import '../../services/lyrics_service.dart';
import '../theme/glass_theme.dart';
import 'lyrics_search_delegate.dart';

/// Lyrics menu widget using MenuAnchor like BloomeeTunes
class LyricsMenu extends StatefulWidget {
  final String trackName;
  final String artistName;
  final String trackId;
  final LyricsResult? currentLyrics;
  final VoidCallback? onReset;
  final VoidCallback? onSave;
  final Function(LyricsResult)? onLyricsSelected;

  const LyricsMenu({
    super.key,
    required this.trackName,
    required this.artistName,
    required this.trackId,
    this.currentLyrics,
    this.onReset,
    this.onSave,
    this.onLyricsSelected,
  });

  @override
  State<LyricsMenu> createState() => _LyricsMenuState();
}

class _LyricsMenuState extends State<LyricsMenu> {
  final FocusNode _buttonFocusNode = FocusNode(debugLabel: 'LyricsMenu');

  @override
  void dispose() {
    _buttonFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MenuAnchor(
      childFocusNode: _buttonFocusNode,
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(Colors.grey[900]),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      menuChildren: [
        // Search Lyrics
        MenuItemButton(
          onPressed: () async {
            final result = await showSearch<LyricsResult?>(
              context: context,
              delegate: LyricsSearchDelegate(
                trackName: widget.trackName,
                artistName: widget.artistName,
              ),
              query: '${widget.trackName} ${widget.artistName}',
            );
            if (result != null) {
              widget.onLyricsSelected?.call(result);
            }
          },
          child: const Row(
            children: [
              Icon(Icons.search, color: Colors.white, size: 18),
              SizedBox(width: 12),
              Text('Search Lyrics',
                  style: TextStyle(color: Colors.white, fontSize: 13)),
            ],
          ),
        ),
        // Reset Lyrics
        MenuItemButton(
          onPressed: widget.onReset,
          child: const Row(
            children: [
              Icon(Icons.refresh, color: Colors.white, size: 18),
              SizedBox(width: 12),
              Text('Reset Lyrics',
                  style: TextStyle(color: Colors.white, fontSize: 13)),
            ],
          ),
        ),
        // Save Lyrics
        if (widget.currentLyrics?.hasLyrics == true)
          MenuItemButton(
            onPressed: widget.onSave,
            child: const Row(
              children: [
                Icon(Icons.save, color: Colors.white, size: 18),
                SizedBox(width: 12),
                Text('Save Lyrics',
                    style: TextStyle(color: Colors.white, fontSize: 13)),
              ],
            ),
          ),
      ],
      builder: (context, MenuController controller, Widget? child) {
        return Tooltip(
          message: 'Lyrics Menu',
          child: IconButton(
            focusNode: _buttonFocusNode,
            onPressed: () {
              if (controller.isOpen) {
                controller.close();
              } else {
                controller.open();
              }
            },
            icon: const Icon(Icons.edit, size: 20),
            color: Colors.white.withOpacity(0.9),
          ),
        );
      },
    );
  }
}
