import 'package:flutter/material.dart';
import 'package:glass_kit/glass_kit.dart';
import '../../models/home_section.dart';

/// Horizontal scroll section widget for home screen
class BrowseSectionWidget extends StatelessWidget {
  final HomeSection section;
  final Function(HomeSectionItem item) onItemTap;
  final VoidCallback? onSeeAllTap;

  const BrowseSectionWidget({
    super.key,
    required this.section,
    required this.onItemTap,
    this.onSeeAllTap,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Section Header
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  section.title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (onSeeAllTap != null)
                TextButton(
                  onPressed: onSeeAllTap,
                  child: const Text(
                    'See All',
                    style: TextStyle(color: Colors.white70),
                  ),
                ),
            ],
          ),
        ),
        // Horizontal Scroll Items
        SizedBox(
          height: 200,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: section.items.length,
            itemBuilder: (context, index) {
              final item = section.items[index];
              return _buildItemCard(context, item);
            },
          ),
        ),
      ],
    );
  }

  Widget _buildItemCard(BuildContext context, HomeSectionItem item) {
    final isArtist = item.objectType == 'Artist';

    return GestureDetector(
      onTap: () => onItemTap(item),
      child: Container(
        width: 140,
        margin: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Image
            ClipRRect(
              borderRadius: BorderRadius.circular(isArtist ? 70 : 8),
              child: Container(
                width: 140,
                height: 140,
                decoration: BoxDecoration(
                  color: Colors.grey.shade800,
                  borderRadius: BorderRadius.circular(isArtist ? 70 : 8),
                ),
                child: item.imageUrl != null
                    ? Image.network(
                        item.imageUrl!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => _placeholderIcon(item),
                      )
                    : _placeholderIcon(item),
              ),
            ),
            const SizedBox(height: 8),
            // Name
            Text(
              item.name,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            // Subtitle
            if (_getSubtitle(item) != null)
              Text(
                _getSubtitle(item)!,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.6),
                  fontSize: 11,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
          ],
        ),
      ),
    );
  }

  Widget _placeholderIcon(HomeSectionItem item) {
    IconData icon;
    switch (item.objectType) {
      case 'Playlist':
        icon = Icons.queue_music;
        break;
      case 'Album':
        icon = Icons.album;
        break;
      case 'Artist':
        icon = Icons.person;
        break;
      default:
        icon = Icons.music_note;
    }
    return Center(
      child: Icon(icon, color: Colors.white54, size: 48),
    );
  }

  String? _getSubtitle(HomeSectionItem item) {
    switch (item.objectType) {
      case 'Playlist':
        return item.owner?.displayName ?? 'Playlist';
      case 'Album':
        return item.artists?.map((a) => a.name).join(', ') ?? 'Album';
      case 'Artist':
        return 'Artist';
      default:
        return null;
    }
  }
}
